import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/config/campus_config.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../core/native/native_bridge.dart';
import '../../core/net/http_pool.dart';
import '../../core/net/webview_back_stack.dart';
import '../../core/net/webvpn_codec.dart';

/// 体质测试成绩双通道承载页（校内直连 + 校外 WebVPN 尝试）。
///
/// 该系统部署在校园内网私有网段（`:8003`），使用独立体测账号登录；
/// 校内自动直连，校外尝试通过 Enlink WebVPN 加密转发，若学校网关未开放该内网段权限，
/// 则展示清晰的校园网接入引导并支持手动切换直连/WebVPN 重试。
class PeTestPage extends StatefulWidget {
  const PeTestPage({super.key});

  static const String _mobileUa =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  /// 按通道模式生成实际加载地址。
  static Uri resolveEntryUri({required bool useWebVpn}) {
    final Uri origin = CampusHosts.peTestLoginUri;
    return useWebVpn ? WebVpnCodec.instance.rewriteUri(origin) : origin;
  }

  @override
  State<PeTestPage> createState() => _PeTestPageState();
}

class _PeTestPageState extends State<PeTestPage> {
  static final ScopedLogger _log = AppLog.logger('features.pe_test.page');

  final WebViewBackStackTracker _backTracker = WebViewBackStackTracker();
  WebViewController? _web;
  bool _preparing = true;
  bool _useWebVpn = false;
  bool _canGoBack = false;
  double _progress = 0;
  String? _error;
  Timer? _loadTimeoutTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_load());
    });
  }

  @override
  void dispose() {
    _loadTimeoutTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshBackState() async {
    final WebViewController? ctrl = _web;
    if (ctrl == null) return;
    try {
      final bool webCan = await ctrl.canGoBack();
      final bool can = webCan && _backTracker.canGoBack && _error == null;
      if (mounted && can != _canGoBack) {
        setState(() => _canGoBack = can);
      }
    } catch (_) {}
  }

  Future<void> _load({bool? forceWebVpn}) async {
    if (!mounted) return;
    _loadTimeoutTimer?.cancel();
    setState(() {
      _preparing = true;
      _error = null;
      _canGoBack = false;
    });
    try {
      final bool useVpn =
          forceWebVpn ?? await HttpPool.instance.detector.shouldUseWebVpn();
      _useWebVpn = useVpn;
      final Uri origin = CampusHosts.peTestLoginUri;
      final Uri target = PeTestPage.resolveEntryUri(useWebVpn: useVpn);

      if (useVpn) {
        await AhpuAuthEngine.instance.syncCookiesToWebView(
          extraUris: <Uri>[origin, target],
          ensureWebVpn: true,
        );
      }

      _backTracker.resetForEntry(target.toString());
      _log.info(
        'pe_test.load.start',
        fields: <String, Object?>{'useWebVpn': useVpn},
      );

      late final WebViewController ctrl;
      ctrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setUserAgent(PeTestPage._mobileUa)
        ..setNavigationDelegate(
          NavigationDelegate(
            onProgress: (int p) {
              if (mounted) setState(() => _progress = p / 100.0);
            },
            onPageStarted: (String url) {
              _backTracker.onNavigated(url);
              if (mounted && _error != null) setState(() => _error = null);
              unawaited(_refreshBackState());
            },
            onUrlChange: (UrlChange change) {
              final String? url = change.url;
              if (url != null) {
                _backTracker.onNavigated(url);
              }
              unawaited(_refreshBackState());
            },
            onPageFinished: (String url) {
              _loadTimeoutTimer?.cancel();
              _backTracker.onPageFinished(url);
              unawaited(NativeBridge.instance.flushWebViewCookies());
              unawaited(_refreshBackState());
            },
            onNavigationRequest: (NavigationRequest req) {
              final Uri? uri = Uri.tryParse(req.url);
              if (uri == null ||
                  (uri.scheme != 'http' && uri.scheme != 'https')) {
                return NavigationDecision.prevent;
              }
              final WebVpnCodec codec = WebVpnCodec.instance;
              if (codec.isWebVpnUri(uri)) {
                final Uri restored = codec.restoreUri(uri);
                if (restored.host.toLowerCase() ==
                        CampusHosts.authserver.toLowerCase() &&
                    restored.path.startsWith('/authserver/')) {
                  unawaited(
                    ctrl
                        .loadRequest(restored.replace(scheme: 'https'))
                        .catchError((_) {}),
                  );
                  return NavigationDecision.prevent;
                }
                return NavigationDecision.navigate;
              }
              if (_useWebVpn && codec.shouldProxyHost(uri.host)) {
                unawaited(
                  ctrl.loadRequest(codec.rewriteUri(uri)).catchError((_) {}),
                );
                return NavigationDecision.prevent;
              }
              return NavigationDecision.navigate;
            },
            onHttpError: (HttpResponseError err) {
              _loadTimeoutTimer?.cancel();
              final int status = err.response?.statusCode ?? 0;
              _log.warning(
                'pe_test.http_error',
                fields: <String, Object?>{
                  'status': status,
                  'useWebVpn': _useWebVpn,
                },
              );
              if (!mounted) return;
              if ((_useWebVpn && status == 404) ||
                  status == 403 ||
                  status == 502 ||
                  status == 503 ||
                  status == 504) {
                setState(() {
                  _error = _useWebVpn
                      ? '学校 WebVPN 暂未放行该体测内网服务（HTTP $status），且旧体测入口可能已下线或仅限特定时段校园网内访问。建议在校园 Wi-Fi 下或通过「安徽工程大学体育学院团委」公众号查询。'
                      : '体测系统暂不可用（HTTP $status），该内网入口可能已调整，建议关注体育学院官方通知查询成绩。';
                });
              }
            },
            onWebResourceError: (WebResourceError err) {
              if (err.isForMainFrame == false || !mounted) return;
              final String desc = err.description.toUpperCase();
              if (desc.contains('ERR_ABORTED') ||
                  desc.contains('ERR_UNKNOWN_URL_SCHEME')) {
                return;
              }
              _log.warning(
                'pe_test.resource_error',
                fields: <String, Object?>{
                  'code': err.errorCode,
                  'useWebVpn': _useWebVpn,
                },
                error: err.description,
              );
              setState(() {
                _error = _useWebVpn
                    ? '经校外 WebVPN 无法连通体测内网服务（${err.description}）。该系统可能仅限校园网内网直连，请连接校园 Wi-Fi 后重试。'
                    : '无法连接校园内网体测服务器（${err.description}）。请确认已连接校园 Wi-Fi，或点击下方尝试校外 WebVPN。';
              });
            },
          ),
        )
        ..loadRequest(target);

      if (!mounted) return;
      _loadTimeoutTimer = Timer(const Duration(seconds: 6), () {
        if (!mounted || _error != null || _progress >= 0.99) return;
        setState(() {
          _error = _useWebVpn
              ? '体测内网连接超时，学校 WebVPN 暂未放行该服务。请连接校园 Wi-Fi 或通过体育学院官方渠道查询。'
              : '直连校园内网体测服务器超时，请确认已连接校园 Wi-Fi（若该内网服务已停用，请通过体育学院官方渠道查询）。';
        });
      });
      setState(() {
        _web = ctrl;
        _preparing = false;
      });
    } catch (e, st) {
      _log.warning('pe_test.load.failed', error: e, stackTrace: st);
      if (!mounted) return;
      setState(() {
        _preparing = false;
        _error = '体测系统初始化失败，请确认已完成统一认证或连接校园网后重试。';
      });
    }
  }

  Future<void> _copyDirectUrl() async {
    final String url = CampusHosts.peTestLoginUri.toString();
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制体测系统地址，可在校园网浏览器中打开')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final bool canWebBack =
        _canGoBack && _backTracker.canGoBack && _error == null && !_preparing;

    return PopScope(
      canPop: !canWebBack,
      onPopInvokedWithResult: (bool didPop, _) {
        if (didPop) return;
        final NavigatorState nav = Navigator.of(context);
        final WebViewController? ctrl = _web;
        if (ctrl == null || _error != null || !_backTracker.canGoBack) {
          setState(() => _canGoBack = false);
          nav.pop();
          return;
        }
        if (_backTracker.recordBackAttempt()) {
          setState(() => _canGoBack = false);
          nav.pop();
          return;
        }
        unawaited(() async {
          if (await ctrl.canGoBack() && _backTracker.canGoBack) {
            await ctrl.goBack();
            await _refreshBackState();
          } else if (mounted) {
            setState(() => _canGoBack = false);
            nav.pop();
          }
        }());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '退出页面',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
          title: const Text('体质测试成绩'),
          actions: <Widget>[
            IconButton(
              tooltip: '复制体测地址',
              onPressed: _copyDirectUrl,
              icon: const Icon(Icons.copy_rounded),
            ),
            IconButton(
              tooltip: '刷新',
              onPressed: () => _load(forceWebVpn: _useWebVpn),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: Column(
          children: <Widget>[
            if (_progress > 0 && _progress < 1.0)
              LinearProgressIndicator(
                value: _progress,
                minHeight: 2,
                color: p.accent,
              ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: _useWebVpn ? p.warningContainer : p.accentContainer,
              child: Row(
                children: <Widget>[
                  Icon(
                    _useWebVpn ? Icons.vpn_lock_rounded : Icons.wifi_rounded,
                    size: 16,
                    color: _useWebVpn
                        ? p.onWarningContainer
                        : p.onAccentContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _useWebVpn
                          ? '校外 WebVPN 尝试中（若网关拦截请切校园网直连）'
                          : '校园网直连模式 · 使用体测独立账号登录',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTypography.caption1.copyWith(
                        color: _useWebVpn
                            ? p.onWarningContainer
                            : p.onAccentContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => _load(forceWebVpn: !_useWebVpn),
                    child: Text(_useWebVpn ? '切直连' : '试 WebVPN'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _preparing || _web == null
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: PrismCard(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Icon(
                                    Icons.router_outlined,
                                    color: p.warning,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '校园内网访问受限',
                                      style: PrismTypography.headline.copyWith(
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _error!,
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textSecondary,
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: PrismSpacing.md),
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: FilledButton(
                                      onPressed: () =>
                                          _load(forceWebVpn: false),
                                      child: const Text('校内直连重试'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => _load(forceWebVpn: true),
                                      child: const Text('尝试 WebVPN'),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: TextButton(
                                      onPressed: () async {
                                        await context.push(
                                          '/settings/portal?web=1',
                                        );
                                        if (mounted) {
                                          await _load(forceWebVpn: true);
                                        }
                                      },
                                      child: const Text('统一认证网页补签'),
                                    ),
                                  ),
                                  Expanded(
                                    child: TextButton(
                                      onPressed: _copyDirectUrl,
                                      child: const Text('复制内网地址'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : WebViewWidget(controller: _web!),
            ),
          ],
        ),
      ),
    );
  }
}
