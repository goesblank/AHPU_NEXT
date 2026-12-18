import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/auth/campus_services.dart';
import '../../core/auth/wxsmart_hall.dart';
import '../../core/config/campus_config.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../core/net/http_pool.dart';
import '../../core/net/webvpn_codec.dart';

/// 追踪 WebView 逻辑浏览栈，吸收入口自动重定向并阻断「返回 → 反弹」死循环。
class WebViewBackStackTracker {
  WebViewBackStackTracker({
    this.autoRedirectWindow = const Duration(milliseconds: 1600),
    this.bounceWindow = const Duration(milliseconds: 1800),
  });

  final Duration autoRedirectWindow;
  final Duration bounceWindow;

  final List<String> _stack = <String>[];
  DateTime? _lastFinishedAt;
  bool _settled = false;
  bool _pendingBack = false;
  String? _lastBackFrom;
  DateTime? _lastBackAt;

  bool get canGoBack => _stack.length > 1;
  String? get currentUrl => _stack.isEmpty ? null : _stack.last;

  void resetForEntry(String url) {
    final String key = _norm(url);
    _stack.clear();
    if (key.isNotEmpty) _stack.add(key);
    _lastFinishedAt = null;
    _settled = false;
    _pendingBack = false;
    _lastBackFrom = null;
    _lastBackAt = null;
  }

  /// 记录一次即将执行的网页返回；若短时间内因反弹重复触发则返回 `true` 表示直接退出页面。
  bool recordBackAttempt({DateTime? at}) {
    final DateTime now = at ?? DateTime.now();
    final String? cur = currentUrl;
    if (cur != null &&
        _lastBackFrom == cur &&
        _lastBackAt != null &&
        now.difference(_lastBackAt!) <= bounceWindow) {
      _stack
        ..clear()
        ..add(cur);
      _pendingBack = false;
      _lastBackFrom = null;
      _lastBackAt = null;
      return true;
    }
    _pendingBack = true;
    _lastBackFrom = cur;
    _lastBackAt = now;
    return false;
  }

  bool onNavigated(String url, {DateTime? at}) {
    final String key = _norm(url);
    if (key.isEmpty) return false;
    final DateTime now = at ?? DateTime.now();
    if (_stack.isEmpty) {
      _stack.add(key);
      return false;
    }
    if (!_pendingBack &&
        _lastBackFrom != null &&
        _lastBackAt != null &&
        now.difference(_lastBackAt!) <= bounceWindow &&
        key == _lastBackFrom) {
      final int idx = _stack.indexOf(key);
      if (idx >= 0) {
        _stack.removeRange(0, idx);
      } else {
        _stack
          ..clear()
          ..add(key);
      }
      _lastBackFrom = null;
      _lastBackAt = null;
      return true;
    }
    if (_pendingBack) {
      _pendingBack = false;
      final int existing = _stack.lastIndexOf(key);
      if (existing >= 0) {
        _stack.removeRange(existing + 1, _stack.length);
      } else if (_stack.length > 1) {
        _stack.removeLast();
        _stack.add(key);
      } else {
        _stack[0] = key;
      }
      return false;
    }
    if (_stack.last == key) return false;
    final bool isEntryRedirect =
        _stack.length == 1 &&
        (!_settled ||
            (_lastFinishedAt != null &&
                now.difference(_lastFinishedAt!) <= autoRedirectWindow));
    if (isEntryRedirect) {
      _stack[0] = key;
      _lastFinishedAt = null;
      return false;
    }
    final int prev = _stack.lastIndexOf(key);
    if (prev >= 0) {
      _stack.removeRange(prev + 1, _stack.length);
      return false;
    }
    _stack.add(key);
    return false;
  }

  void onPageFinished(String url, {DateTime? at}) {
    final String key = _norm(url);
    if (key.isEmpty) return;
    if (_stack.isEmpty) {
      _stack.add(key);
    } else if (_stack.length == 1 && !_settled) {
      _stack[0] = key;
    }
    _lastFinishedAt = at ?? DateTime.now();
    _settled = true;
  }

  static String _norm(String raw) {
    final String t = raw.trim();
    if (t.isEmpty || t == 'about:blank') return '';
    return t;
  }
}

/// 统一校园网页服务承载页（移动教务 / 图书馆座位预约 / 学习通作业 / 二课网页版）。
///
/// 核心能力：
/// - 双向规范化 WebView 导航 URL：将 Enlink `:10443` 包装的 `authserver/login` 解包为直连
///   `https://<authserver>` 以便自动携带已同步的 `CASTGC` 无感放行，并在回调校内主机时自动套回 WebVPN；
/// - 拦截 `open.weixin.qq.com` 微信 OAuth 死路；
/// - 内置 [WebViewBackStackTracker] 与重定向死循环熔断，彻底解决座位预约多次返回无法退出的问题。
class CampusWebViewPage extends StatefulWidget {
  const CampusWebViewPage({
    super.key,
    required this.title,
    this.directUrl,
    this.wxsmartPreset,
    this.postLoginHashRoute,
  });

  final String title;
  final String? directUrl;
  final WxsmartPreset? wxsmartPreset;

  /// 若登录落地后需在 SPA 内跳转指定 hash 路由（例如二课活动详情），可传入此项。
  final String? postLoginHashRoute;

  /// 是否为微信网页 OAuth 授权地址（在非微信 WebView 内无法完成授权）。
  static bool isWeChatOAuthUrl(String url) {
    final String? host = Uri.tryParse(url)?.host.toLowerCase();
    return host == 'open.weixin.qq.com';
  }

  /// 按当前校内外网络状态将目标地址转换为可直接加载的 URI。
  static Uri resolveRoutedUri(Uri origin, {required bool useWebVpn}) {
    if (origin.scheme.toLowerCase() == 'http' &&
        origin.host.toLowerCase() == CampusHosts.authserver.toLowerCase()) {
      return origin.replace(scheme: 'https');
    }
    final WebVpnCodec codec = WebVpnCodec.instance;
    if (useWebVpn && codec.shouldProxyHost(origin.host)) {
      return codec.rewriteUri(origin);
    }
    return origin;
  }

  /// 双向规范化 WebView 导航地址，实现校外 WebVPN 环境下一次统一认证全站免登。
  static String? normalizeNavigationUrl(
    String url, {
    required bool useWebVpn,
  }) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return null;
    final WebVpnCodec codec = WebVpnCodec.instance;

    if (codec.isWebVpnUri(uri)) {
      final Uri restored = codec.restoreUri(uri);
      // 1) Enlink 网关把统一认证包装成 :10443 代理地址时，解包回直连 https://<authserver>
      //    让 WebView 携带已注入的 CASTGC 自动 SSO 放行，不再弹出登录框！
      if (!codec.isWebVpnUri(restored) &&
          restored.host.toLowerCase() ==
              CampusHosts.authserver.toLowerCase() &&
          restored.path.startsWith('/authserver/')) {
        return Uri(
          scheme: 'https',
          host: restored.host,
          path: restored.path,
          query: restored.hasQuery ? restored.query : null,
          fragment: restored.hasFragment ? restored.fragment : null,
        ).toString();
      }
      // 2) CAS 把微校园跳板改写到 wxy 网关时，还原回 wxsmart 并按当前网络加壳，避免丢票循环
      if (!codec.isWebVpnUri(restored) &&
          restored.host.toLowerCase() == CampusHosts.wxy.toLowerCase() &&
          restored.path.startsWith('/microcampus/')) {
        final Uri wxsmartUri = WxsmartContract.normalizeLandingUri(restored);
        return resolveRoutedUri(wxsmartUri, useWebVpn: useWebVpn).toString();
      }
      return null;
    }

    final String scheme = uri.scheme.toLowerCase();
    // 3) 统一认证 http 自动升级 https
    if (scheme == 'http' &&
        uri.host.toLowerCase() == CampusHosts.authserver.toLowerCase()) {
      return uri.replace(scheme: 'https').toString();
    }
    // 4) 直连 wxy 微校园跳板还原回 wxsmart
    if ((scheme == 'http' || scheme == 'https') &&
        uri.host.toLowerCase() == CampusHosts.wxy.toLowerCase() &&
        uri.path.startsWith('/microcampus/')) {
      final Uri wxsmartUri = WxsmartContract.normalizeLandingUri(uri);
      return resolveRoutedUri(wxsmartUri, useWebVpn: useWebVpn).toString();
    }
    // 5) 校外环境下，CAS 放行回跳未加壳的校内地址时自动套回 WebVPN :10443
    if (useWebVpn &&
        (scheme == 'http' || scheme == 'https') &&
        codec.shouldProxyHost(uri.host)) {
      return codec.rewriteUri(uri).toString();
    }
    return null;
  }

  @override
  State<CampusWebViewPage> createState() => _CampusWebViewPageState();
}

class _CampusWebViewPageState extends State<CampusWebViewPage> {
  static final ScopedLogger _log = AppLog.logger('features.services.webview');

  final WebViewBackStackTracker _backTracker = WebViewBackStackTracker();
  WebViewController? _web;
  bool _resolving = true;
  bool _useWebVpn = false;
  bool _canGoBack = false;
  bool _appliedPostHash = false;
  double _progress = 0;
  String? _error;
  Uri? _entryUri;
  WxsmartCatalog? _catalog;
  int _rapidRedirects = 0;
  DateTime _lastNavAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_resolveAndLoad());
    });
  }

  Future<void> _refreshCanGoBack() async {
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

  Future<void> _resolveAndLoad({Uri? overrideUri}) async {
    if (!mounted) return;
    setState(() {
      _resolving = true;
      _error = null;
      _rapidRedirects = 0;
      _appliedPostHash = false;
    });
    try {
      _useWebVpn = await HttpPool.instance.detector.shouldUseWebVpn();
      Uri? target = overrideUri;
      if (target == null && widget.wxsmartPreset != null) {
        final WxsmartCatalog catalog = await WxsmartHallClient.instance
            .loadCatalog();
        _catalog = catalog;
        final String? pref = await WxsmartHallClient.instance.readPreferredCode(
          widget.wxsmartPreset!.slotId,
        );
        final WxsmartAppItem? matched = widget.wxsmartPreset!.match(
          catalog.items,
          preferredCode: pref,
        );
        target = matched?.resolvedUri ?? WxsmartHallClient.hallIndexUri;
      } else if (target == null && widget.directUrl != null) {
        target = Uri.parse(widget.directUrl!);
      }

      if (target == null) {
        throw const FormatException('未找到可用的校园网页入口');
      }

      final Uri finalUri = CampusWebViewPage.resolveRoutedUri(
        target,
        useWebVpn: _useWebVpn,
      );
      final List<Uri> syncUris = <Uri>[
        target,
        finalUri,
        Uri.parse('http://${CampusHosts.wxsmart}/'),
        Uri.parse('http://${CampusHosts.wxsmart}/microcampus/'),
      ];
      await AhpuAuthEngine.instance.syncCookiesToWebView(
        extraUris: syncUris,
        ensureWebVpn: _useWebVpn,
      );
      _log.info(
        'webview.resolve.ok',
        fields: <String, Object?>{
          'title': widget.title,
          'useWebVpn': _useWebVpn,
          'targetUrl': target.toString(),
          'finalUrl': finalUri.toString(),
        },
      );

      _entryUri = finalUri;
      _backTracker.resetForEntry(finalUri.toString());

      late final WebViewController ctrl;
      ctrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(
          NavigationDelegate(
            onProgress: (int progress) {
              if (mounted) setState(() => _progress = progress / 100.0);
            },
            onPageStarted: (String url) {
              _backTracker.onNavigated(url);
              if (mounted &&
                  (_error != null || (_canGoBack && !_backTracker.canGoBack))) {
                setState(() {
                  _error = null;
                  if (!_backTracker.canGoBack) _canGoBack = false;
                });
              }
              unawaited(_refreshCanGoBack());
            },
            onUrlChange: (UrlChange change) {
              final String? url = change.url;
              if (url != null) {
                _backTracker.onNavigated(url);
                if (mounted && _canGoBack && !_backTracker.canGoBack) {
                  setState(() => _canGoBack = false);
                }
              }
              unawaited(_refreshCanGoBack());
            },
            onPageFinished: (String url) {
              _backTracker.onPageFinished(url);
              _log.debug(
                'webview.page_finished',
                fields: <String, Object?>{'title': widget.title, 'url': url},
              );
              // 若指定了登录后 SPA hash 路由（例如二课活动详情页），在进入 /yb/ 后无缝跳转
              final String? postHash = widget.postLoginHashRoute;
              if (!_appliedPostHash &&
                  postHash != null &&
                  postHash.isNotEmpty &&
                  url.contains('/yb/') &&
                  !url.contains('/authserver/')) {
                _appliedPostHash = true;
                final String targetHash = postHash.startsWith('#')
                    ? postHash
                    : '#$postHash';
                unawaited(
                  ctrl
                      .runJavaScript(
                        'if (window.location.hash !== "$targetHash") { window.location.hash = "$targetHash"; }',
                      )
                      .catchError((_) {}),
                );
              }
              unawaited(_refreshCanGoBack());
            },
            onWebResourceError: (WebResourceError err) {
              _log.warning(
                'webview.resource_error',
                fields: <String, Object?>{
                  'title': widget.title,
                  'code': err.errorCode,
                  'type': err.errorType?.name,
                  'isForMainFrame': err.isForMainFrame,
                  'url': err.url,
                },
                error: err.description,
              );
              if (err.isForMainFrame == false || !mounted) return;
              final String? rawUrl = err.url;
              if (rawUrl != null) {
                final String? normalized =
                    CampusWebViewPage.normalizeNavigationUrl(
                      rawUrl,
                      useWebVpn: _useWebVpn,
                    );
                if (normalized != null) {
                  unawaited(
                    ctrl.loadRequest(Uri.parse(normalized)).catchError((_) {}),
                  );
                  return;
                }
              }
            },
            onHttpError: (HttpResponseError err) {
              _log.warning(
                'webview.http_error',
                fields: <String, Object?>{
                  'title': widget.title,
                  'status': err.response?.statusCode,
                  'url': err.request?.uri.toString(),
                },
              );
            },
            onNavigationRequest: (NavigationRequest req) {
              if (CampusWebViewPage.isWeChatOAuthUrl(req.url)) {
                if (mounted) {
                  setState(() {
                    _error = '已拦截微信授权跳转，请使用右上角「切换入口」或刷新重试';
                  });
                }
                return NavigationDecision.prevent;
              }
              final Uri? parsed = Uri.tryParse(req.url);
              if (parsed == null ||
                  (parsed.scheme != 'http' && parsed.scheme != 'https')) {
                return NavigationDecision.prevent;
              }

              final DateTime now = DateTime.now();
              if (now.difference(_lastNavAt).inMilliseconds < 650) {
                _rapidRedirects++;
              } else {
                _rapidRedirects = 0;
              }
              _lastNavAt = now;
              _log.debug(
                'webview.nav',
                fields: <String, Object?>{
                  'title': widget.title,
                  'url': req.url,
                  'isMainFrame': req.isMainFrame,
                  'rapidCount': _rapidRedirects,
                },
              );
              if (_rapidRedirects >= 10) {
                _log.warning(
                  'webview.loop_broken',
                  fields: <String, Object?>{
                    'title': widget.title,
                    'url': req.url,
                    'rapidCount': _rapidRedirects,
                  },
                );
                if (mounted) {
                  setState(() {
                    _error = '检测到服务重定向次数过多，已主动中断循环；可点击网页补签或切换微校园入口';
                  });
                }
                return NavigationDecision.prevent;
              }

              final String? normalized =
                  CampusWebViewPage.normalizeNavigationUrl(
                    req.url,
                    useWebVpn: _useWebVpn,
                  );
              if (normalized != null && normalized != req.url) {
                _log.debug(
                  'webview.nav_rewritten',
                  fields: <String, Object?>{
                    'title': widget.title,
                    'from': req.url,
                    'to': normalized,
                  },
                );
                unawaited(
                  ctrl.loadRequest(Uri.parse(normalized)).catchError((_) {}),
                );
                return NavigationDecision.prevent;
              }
              return NavigationDecision.navigate;
            },
          ),
        );

      await ctrl.loadRequest(finalUri);
      if (!mounted) return;
      setState(() {
        _web = ctrl;
        _resolving = false;
        _canGoBack = false;
      });
    } catch (e, st) {
      _log.warning(
        'webview.resolve.failed',
        fields: <String, Object?>{'title': widget.title},
        error: e,
        stackTrace: st,
      );
      if (!mounted) return;
      setState(() {
        _resolving = false;
        _error = '打开「${widget.title}」失败，请确认已完成统一认证或点击下方网页补签';
      });
    }
  }

  void _openDirectoryPicker() {
    final WxsmartCatalog? cat = _catalog;
    if (cat == null) return;
    final Map<String, List<WxsmartAppItem>> grouped = cat.usableByCategory;
    showPrismSheet<void>(
      context: context,
      title: '切换微校园入口',
      builder: (BuildContext ctx) {
        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: grouped.entries
              .map((MapEntry<String, List<WxsmartAppItem>> e) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: PrismListGroup(
                    header: e.key,
                    children: e.value
                        .map((WxsmartAppItem item) {
                          return PrismListTile(
                            title: item.functionName,
                            onTap: () async {
                              Navigator.of(ctx).pop();
                              if (widget.wxsmartPreset != null) {
                                await WxsmartHallClient.instance
                                    .savePreferredCode(
                                      widget.wxsmartPreset!.slotId,
                                      item.functionCode,
                                    );
                              }
                              await _resolveAndLoad(
                                overrideUri: item.resolvedUri,
                              );
                            },
                          );
                        })
                        .toList(growable: false),
                  ),
                );
              })
              .toList(growable: false),
        );
      },
    );
  }

  Future<void> _goHome() async {
    final Uri? entry = _entryUri;
    final WebViewController? ctrl = _web;
    if (entry == null || ctrl == null) {
      await _resolveAndLoad();
      return;
    }
    _backTracker.resetForEntry(entry.toString());
    setState(() {
      _canGoBack = false;
      _error = null;
    });
    await ctrl.loadRequest(entry);
  }

  Future<void> _goWebAuthAndRetry() async {
    await context.push('/settings/portal?web=1');
    if (mounted) {
      await _resolveAndLoad();
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final bool canWebBack =
        _canGoBack && _backTracker.canGoBack && _error == null && !_resolving;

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
            await _refreshCanGoBack();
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
          title: Text(widget.title),
          actions: <Widget>[
            if (_web != null)
              IconButton(
                tooltip: '返回入口首页',
                onPressed: _goHome,
                icon: const Icon(Icons.home_outlined),
              ),
            if (_catalog != null)
              IconButton(
                tooltip: '切换服务入口',
                onPressed: _openDirectoryPicker,
                icon: const Icon(Icons.apps_rounded),
              ),
            IconButton(
              tooltip: '重新加载',
              onPressed: () => _resolveAndLoad(),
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
            Expanded(
              child: _resolving
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: PrismCard(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text(
                              _error!,
                              style: PrismTypography.body.copyWith(
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: PrismSpacing.md),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: FilledButton(
                                    onPressed: () => _resolveAndLoad(),
                                    child: const Text('重试加载'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: _goWebAuthAndRetry,
                                    child: const Text('网页补签'),
                                  ),
                                ),
                              ],
                            ),
                          ],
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
