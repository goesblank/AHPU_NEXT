import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/auth/campus_services.dart';
import '../../core/auth/wxsmart_hall.dart';
import '../../core/config/campus_config.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../core/native/native_bridge.dart';
import '../../core/net/http_pool.dart';
import '../../core/net/webview_back_stack.dart';
import '../../core/net/webvpn_codec.dart';

export '../../core/net/webview_back_stack.dart';

/// 统一校园网页服务承载页（移动教务 / 图书馆座位预约 / 学习通作业 / 体测成绩）。
///
/// 核心能力：
/// - 双向规范化 WebView 导航 URL：将 Enlink `:10443` 包装的 `authserver/login` 解包为直连
///   `https://<authserver>` 以便自动携带已同步的 `CASTGC` 无感放行，并在回调校内主机时自动套回 WebVPN；
/// - 统一注入标准移动端 Chrome UA（去除 `; wv)` 标记），避免学习通等外部站错发 PC 版或拉起自定义 Scheme；
/// - 拦截 `open.weixin.qq.com` 微信 OAuth 死路，过滤登录跳转产生的瞬态 `ERR_ABORTED` / 未知 Scheme 报错；
/// - 内置 [WebViewBackStackTracker] 与重定向死循环熔断，彻底解决多次返回无法退出的问题。
class CampusWebViewPage extends StatefulWidget {
  const CampusWebViewPage({
    super.key,
    required this.title,
    this.directUrl,
    this.wxsmartPreset,
    this.postLoginHashRoute,
    this.redirectDesktopHosts = const <String>{},
    this.mobileLandingUrl,
  });

  /// 标准 Android 移动端 Chrome UA（不含 `; wv)`，防止外部站点误判为桌面或拉起 App Scheme）。
  static const String defaultMobileUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  final String title;
  final String? directUrl;
  final WxsmartPreset? wxsmartPreset;

  /// 若登录落地后需在 SPA 内跳转指定 hash 路由（例如二课活动详情），可传入此项。
  final String? postLoginHashRoute;

  /// 登录后若误跳转至这些 PC 端主机（例如学习通 `i.chaoxing.com`），自动纠正回 [mobileLandingUrl]。
  final Set<String> redirectDesktopHosts;

  /// 纠偏目标移动端地址（配合 [redirectDesktopHosts] 使用）。
  final String? mobileLandingUrl;

  /// 构造页面内导航交互兼容脚本：
  /// 1) 接管 `window.open` 与 `<a target="_blank">`，改为当前 WebView 同窗跳转；
  /// 2) 针对超星学习通（`*.chaoxing.com`）接管 `jsBridge.postNotification`（如 `CLIENT_OPEN_URL`）
  ///    与作业列表项 `li[data]` / `[data-url]` 点击事件，彻底解决移动端作业页无法点开具体内容的问题。
  static String buildInteractionCompatScript({required bool isChaoxing}) {
    final String chaoxingFlag = isChaoxing ? 'true' : 'false';
    return '''
(function() {
  if (window.__ahpuNextNavCompatInstalled) return;
  window.__ahpuNextNavCompatInstalled = true;
  var IS_CHAOXING = $chaoxingFlag;

  function normalizeTargetUrl(raw) {
    if (!raw || typeof raw !== 'string') return '';
    var s = raw.trim();
    if (!s || s === '#' || s.indexOf('javascript:') === 0 || s.indexOf('mailto:') === 0 || s.indexOf('tel:') === 0) {
      return '';
    }
    try {
      var u = new URL(s, window.location.href);
      if (u.protocol !== 'http:' && u.protocol !== 'https:') return '';
      if (u.protocol === 'http:' && (u.hostname === 'chaoxing.com' || u.hostname.slice(-13) === '.chaoxing.com')) {
        u.protocol = 'https:';
      }
      return u.href;
    } catch (_) {
      return '';
    }
  }

  function navigateSameWindow(raw) {
    var target = normalizeTargetUrl(raw);
    if (!target || target === window.location.href) return false;
    window.location.href = target;
    return true;
  }

  // 1) 统一接管 window.open，避免 WebView 默认屏蔽新窗口弹窗导致点击无反应
  var origOpen = window.open;
  window.open = function(url) {
    if (navigateSameWindow(url)) return window;
    try {
      return origOpen ? origOpen.apply(window, arguments) : null;
    } catch (_) {
      return null;
    }
  };

  // 2) 拦截带 target="_blank" 的超链接点击，改为同窗打开
  document.addEventListener('click', function(ev) {
    var el = ev.target;
    while (el && el !== document) {
      if (el.tagName === 'A') {
        var targetAttr = (el.getAttribute('target') || '').toLowerCase();
        var href = el.getAttribute('href') || '';
        if (targetAttr === '_blank' && href) {
          var normalized = normalizeTargetUrl(href);
          if (normalized) {
            ev.preventDefault();
            window.location.href = normalized;
            return;
          }
        }
        break;
      }
      el = el.parentElement;
    }
  }, true);

  if (!IS_CHAOXING) return;

  // 3) 接管超星移动端 jsBridge.postNotification（CLIENT_OPEN_URL 等桥接跳转）
  function extractBridgeUrl(params) {
    if (!params) return '';
    if (typeof params === 'string') {
      var trimmed = params.trim();
      if (trimmed.charAt(0) === '{') {
        try {
          return extractBridgeUrl(JSON.parse(trimmed));
        } catch (_) {}
      }
      return trimmed;
    }
    if (typeof params === 'object') {
      var keys = ['webUrl', 'url', 'href', 'link', 'targetUrl', 'redirectUrl'];
      for (var i = 0; i < keys.length; i++) {
        var v = params[keys[i]];
        if (typeof v === 'string' && v.trim()) return v.trim();
      }
      if (params.data) return extractBridgeUrl(params.data);
    }
    return '';
  }

  function patchBridgeObj(bridge) {
    if (!bridge || bridge.__ahpuPatched) return;
    bridge.__ahpuPatched = true;
    var origPost = typeof bridge.postNotification === 'function' ? bridge.postNotification.bind(bridge) : null;
    bridge.postNotification = function(name, params) {
      var upper = typeof name === 'string' ? name.toUpperCase() : '';
      var candidate = extractBridgeUrl(params);
      if (candidate && (upper.indexOf('OPEN') >= 0 || upper.indexOf('URL') >= 0 || upper.indexOf('WEB') >= 0 || candidate.indexOf('http') === 0 || candidate.indexOf('/') === 0)) {
        if (navigateSameWindow(candidate)) return;
      }
      if (origPost) {
        try { return origPost(name, params); } catch (_) {}
      }
    };
  }

  function tryPatchChaoxingBridges() {
    if (window.jsBridge) patchBridgeObj(window.jsBridge);
    if (window.AppUtils && typeof window.AppUtils.openUrl === 'function' && !window.AppUtils.__ahpuPatched) {
      window.AppUtils.__ahpuPatched = true;
      window.AppUtils.openUrl = function(arg) {
        var u = extractBridgeUrl(arg);
        if (u) navigateSameWindow(u);
      };
    }
  }
  tryPatchChaoxingBridges();
  var patchTries = 0;
  var patchTimer = setInterval(function() {
    tryPatchChaoxingBridges();
    if (++patchTries >= 12) clearInterval(patchTimer);
  }, 300);

  // 4) 兜底捕获超星作业/课程列表项点击（li[data] / [data-url] / [data-href]）
  function looksLikeChaoxingRoute(raw) {
    if (!raw || typeof raw !== 'string') return false;
    var s = raw.trim();
    if (/^https?:\\/\\//i.test(s)) return true;
    return /^\\/(?:work|mooc-ans|mooc2-ans|exam|mycourse|course|api|visit|ztnodedetailcontroller)/i.test(s);
  }

  document.addEventListener('click', function(ev) {
    if (ev.defaultPrevented) return;
    var target = ev.target;
    if (target && target.closest && target.closest('input, textarea, select, option, button, [role="button"], a[href]:not([href^="#"]):not([href^="javascript:"])')) {
      return;
    }
    var node = target;
    var candidate = '';
    while (node && node !== document) {
      if (node.getAttribute) {
        var attrs = ['data', 'data-url', 'data-href', 'url'];
        for (var i = 0; i < attrs.length; i++) {
          var v = node.getAttribute(attrs[i]);
          if (looksLikeChaoxingRoute(v)) {
            candidate = v.trim();
            break;
          }
        }
        if (candidate) break;
      }
      node = node.parentElement;
    }
    if (!candidate || candidate === window.location.href) return;
    var beforeHref = window.location.href;
    setTimeout(function() {
      if (window.location.href === beforeHref) {
        navigateSameWindow(candidate);
      }
    }, 120);
  }, false);
})();
''';
  }

  /// 判断是否为应自动纠正回移动端的桌面误入地址（例如超星登录后误入 `i.chaoxing.com` PC 空间）。
  static String? resolveMobileDesktopCorrection(
    String url, {
    required Set<String> desktopHosts,
    required String? mobileLandingUrl,
  }) {
    if (desktopHosts.isEmpty ||
        mobileLandingUrl == null ||
        mobileLandingUrl.isEmpty) {
      return null;
    }
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return null;
    final String host = uri.host.toLowerCase();
    if (!desktopHosts.contains(host)) return null;
    final String path = uri.path.toLowerCase();
    // 放行登录态桥接接口，仅纠正 PC 个人空间主入口（`/`、`/base`、`/space`）
    if (path.isEmpty ||
        path == '/' ||
        path.startsWith('/base') ||
        path.startsWith('/space')) {
      return mobileLandingUrl;
    }
    return null;
  }

  /// 是否为跳转瞬态或自定义 Scheme 导致的无害错误（不应覆盖页面显示错误卡片）。
  static bool isBenignNavigationError(WebResourceError err) {
    final String desc = err.description.toUpperCase();
    if (desc.contains('ERR_ABORTED') ||
        desc.contains('ERR_UNKNOWN_URL_SCHEME') ||
        desc.contains('ERR_CACHE_MISS')) {
      return true;
    }
    // Android WebView 常见无害中断码：-1 (ERROR_UNKNOWN on redirect cancel) / -10 (UNSUPPORTED_SCHEME)
    if (err.errorCode == -10) return true;
    final String? u = err.url;
    if (u != null) {
      final Uri? parsed = Uri.tryParse(u);
      if (parsed != null &&
          parsed.scheme.isNotEmpty &&
          parsed.scheme != 'http' &&
          parsed.scheme != 'https') {
        return true;
      }
    }
    return false;
  }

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
    final String lowerHost = uri.host.toLowerCase();
    // 3) 统一认证与超星学习通的 http 自动升级 https，彻底杜绝 Android ERR_CLEARTEXT_NOT_PERMITTED
    if (scheme == 'http' &&
        (lowerHost == CampusHosts.authserver.toLowerCase() ||
            lowerHost == 'chaoxing.com' ||
            lowerHost.endsWith('.chaoxing.com'))) {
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
  int _loadSeq = 0;
  DateTime _lastNavAt = DateTime.fromMillisecondsSinceEpoch(0);

  static String _sanitizeUrlForLog(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final Uri? u = Uri.tryParse(raw);
    if (u == null) return '';
    final String fragPath = u.fragment.split('?').first;
    return '${u.host}${u.path}${fragPath.isEmpty ? '' : '#$fragPath'}';
  }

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
    final int mySeq = ++_loadSeq;
    setState(() {
      _resolving = true;
      _error = null;
      _rapidRedirects = 0;
      _appliedPostHash = false;
    });
    try {
      final bool useWebVpn = await HttpPool.instance.detector.shouldUseWebVpn();
      if (!mounted || mySeq != _loadSeq) return;
      _useWebVpn = useWebVpn;
      Uri? target = overrideUri;
      if (target == null && widget.wxsmartPreset != null) {
        final WxsmartCatalog catalog = await WxsmartHallClient.instance
            .loadCatalog();
        if (!mounted || mySeq != _loadSeq) return;
        _catalog = catalog;
        final String? pref = await WxsmartHallClient.instance.readPreferredCode(
          widget.wxsmartPreset!.slotId,
        );
        if (!mounted || mySeq != _loadSeq) return;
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
      if (!mounted || mySeq != _loadSeq) return;
      _log.info(
        'webview.resolve.ok',
        fields: <String, Object?>{
          'title': widget.title,
          'useWebVpn': _useWebVpn,
          'targetUrl': _sanitizeUrlForLog(target.toString()),
          'finalUrl': _sanitizeUrlForLog(finalUri.toString()),
        },
      );

      _entryUri = finalUri;
      _backTracker.resetForEntry(finalUri.toString());

      late final WebViewController ctrl;
      ctrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setUserAgent(CampusWebViewPage.defaultMobileUserAgent)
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
                fields: <String, Object?>{
                  'title': widget.title,
                  'url': _sanitizeUrlForLog(url),
                },
              );
              unawaited(NativeBridge.instance.flushWebViewCookies());
              final String? corrected =
                  CampusWebViewPage.resolveMobileDesktopCorrection(
                    url,
                    desktopHosts: widget.redirectDesktopHosts,
                    mobileLandingUrl: widget.mobileLandingUrl,
                  );
              if (corrected != null && corrected != url) {
                _log.info(
                  'webview.desktop_redirect_corrected',
                  fields: <String, Object?>{
                    'title': widget.title,
                    'from': _sanitizeUrlForLog(url),
                    'to': _sanitizeUrlForLog(corrected),
                  },
                );
                _backTracker.absorbNextNavigation();
                unawaited(
                  ctrl.loadRequest(Uri.parse(corrected)).catchError((_) {}),
                );
                return;
              }
              // 注入同窗跳转与超星移动端 jsBridge 兼容脚本，确保点击具体作业/外链可正常打开
              final String lowerFinishedHost =
                  Uri.tryParse(url)?.host.toLowerCase() ?? '';
              final bool isChaoxingPage =
                  lowerFinishedHost == 'chaoxing.com' ||
                  lowerFinishedHost.endsWith('.chaoxing.com');
              unawaited(
                ctrl
                    .runJavaScript(
                      CampusWebViewPage.buildInteractionCompatScript(
                        isChaoxing: isChaoxingPage,
                      ),
                    )
                    .catchError((_) {}),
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
                final String targetHashJson = jsonEncode(targetHash);
                unawaited(
                  ctrl
                      .runJavaScript(
                        'if (window.location.hash !== $targetHashJson) { window.location.hash = $targetHashJson; }',
                      )
                      .catchError((_) {}),
                );
              }
              unawaited(_refreshCanGoBack());
            },
            onWebResourceError: (WebResourceError err) {
              // 静默忽略非主帧自定义桥接 scheme（如超星学习通 jsbridge://）与良性中断噪音
              if (err.isForMainFrame == false &&
                  CampusWebViewPage.isBenignNavigationError(err)) {
                return;
              }
              _log.warning(
                'webview.resource_error',
                fields: <String, Object?>{
                  'title': widget.title,
                  'code': err.errorCode,
                  'type': err.errorType?.name,
                  'isForMainFrame': err.isForMainFrame,
                  'url': _sanitizeUrlForLog(err.url),
                },
                error: err.description,
              );
              if (err.isForMainFrame == false || !mounted) return;
              if (CampusWebViewPage.isBenignNavigationError(err)) return;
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
              setState(() {
                _error = '网页加载失败（${err.description}），请检查网络后重试';
              });
            },
            onHttpError: (HttpResponseError err) {
              final int? status = err.response?.statusCode;
              final String errUrl = err.request?.uri.toString() ?? '';
              if (status == 404 &&
                  errUrl.toLowerCase().endsWith('/favicon.ico')) {
                return;
              }
              _log.warning(
                'webview.http_error',
                fields: <String, Object?>{
                  'title': widget.title,
                  'status': status,
                  'url': _sanitizeUrlForLog(errUrl),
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

              if (!req.isMainFrame) {
                return NavigationDecision.navigate;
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
                  'url': _sanitizeUrlForLog(req.url),
                  'isMainFrame': req.isMainFrame,
                  'rapidCount': _rapidRedirects,
                },
              );
              if (_rapidRedirects >= 10) {
                _log.warning(
                  'webview.loop_broken',
                  fields: <String, Object?>{
                    'title': widget.title,
                    'url': _sanitizeUrlForLog(req.url),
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

              final String? corrected =
                  CampusWebViewPage.resolveMobileDesktopCorrection(
                    req.url,
                    desktopHosts: widget.redirectDesktopHosts,
                    mobileLandingUrl: widget.mobileLandingUrl,
                  );
              if (corrected != null && corrected != req.url) {
                _log.info(
                  'webview.nav_desktop_corrected',
                  fields: <String, Object?>{
                    'title': widget.title,
                    'from': _sanitizeUrlForLog(req.url),
                    'to': _sanitizeUrlForLog(corrected),
                  },
                );
                _backTracker.absorbNextNavigation();
                unawaited(
                  ctrl.loadRequest(Uri.parse(corrected)).catchError((_) {}),
                );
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
                    'from': _sanitizeUrlForLog(req.url),
                    'to': _sanitizeUrlForLog(normalized),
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
      if (!mounted || mySeq != _loadSeq) return;
      setState(() {
        _web = ctrl;
        _resolving = false;
        _canGoBack = false;
      });
    } catch (e, st) {
      if (!mounted || mySeq != _loadSeq) return;
      _log.warning(
        'webview.resolve.failed',
        fields: <String, Object?>{'title': widget.title},
        error: e,
        stackTrace: st,
      );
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
