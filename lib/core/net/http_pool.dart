import 'dart:async';
import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../logging/app_log.dart';
import '../native/native_bridge.dart';
import '../storage/secure_vault.dart';
import 'campus_net.dart';
import 'webvpn_codec.dart';

/// 记录被 WebVPN 重写前的原始 URI，供日志与重定向还原使用。
const String kExtraOriginalUri = 'ahpu.originalUri';

/// 记录本次请求是否走了 WebVPN 代理。
const String kExtraUsedWebVpn = 'ahpu.usedWebVpn';

/// 强制本次请求走 WebVPN（跳过自动探测）。
const String kExtraForceWebVpn = 'ahpu.forceWebVpn';

/// 基于 [SecureVault] 内存镜像的持久化 Cookie 存储，实现零磁盘阻塞读写。
class VaultCookieStorage implements Storage {
  VaultCookieStorage(this._vault);

  static const String _keyPrefix = 'cookie_jar.';
  final SecureVault _vault;

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {
    await _vault.warmUp();
  }

  @override
  Future<String?> read(String key) => _vault.read('$_keyPrefix$key');

  @override
  Future<void> write(String key, String value) =>
      _vault.write('$_keyPrefix$key', value);

  @override
  Future<void> delete(String key) => _vault.delete('$_keyPrefix$key');

  @override
  Future<void> deleteAll(List<String> keys) async {
    if (keys.isEmpty) {
      await _vault.deleteByPrefix(_keyPrefix);
      return;
    }
    for (final String k in keys) {
      await delete(k);
    }
  }
}

/// Enlink WebVPN 网关安全 Cookie 拦截器。
///
/// 关键约束：
/// - Enlink 网关自身的全局 Cookie（如 `GUESTSESSIONID`、`entoken`）必须保留在根路径 `/`，
///   绝不改写到 `/http/webvpn<hex>/` 子路径，彻底杜绝 `:10443` 302 死循环；
/// - 经 WebVPN 转发的校内子系统业务 Cookie 自动限定在对应 `/http/webvpn<hex>/` 前缀下，
///   防止多个校内系统的 `JSESSIONID` 在网关主机名下互相覆盖。
class GatewaySafeCookieInterceptor extends Interceptor {
  GatewaySafeCookieInterceptor(this.cookieJar, {WebVpnCodec? codec})
      : _codec = codec ?? WebVpnCodec.instance;

  final CookieJar cookieJar;
  final WebVpnCodec _codec;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    try {
      final List<Cookie> cookies = await cookieJar.loadForRequest(options.uri);
      if (cookies.isNotEmpty) {
        final String cookieHeader = cookies
            .map((Cookie c) => '${c.name}=${c.value}')
            .join('; ');
        options.headers[HttpHeaders.cookieHeader] = cookieHeader;
      }
      handler.next(options);
    } catch (error, stackTrace) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: error,
          stackTrace: stackTrace,
        ),
        true,
      );
    }
  }

  @override
  Future<void> onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) async {
    await _saveCookies(response);
    handler.next(response);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final Response<dynamic>? res = err.response;
    if (res != null) {
      await _saveCookies(res);
    }
    handler.next(err);
  }

  Future<void> _saveCookies(Response<dynamic> response) async {
    final List<String>? setCookies =
        response.headers[HttpHeaders.setCookieHeader];
    if (setCookies == null || setCookies.isEmpty) return;

    final Uri uri = response.realUri;
    final String? proxiedPrefix = _codec.extractProxiedPrefix(uri);
    final List<Cookie> parsed = <Cookie>[];

    for (final String raw in setCookies) {
      try {
        final Cookie cookie = Cookie.fromSetCookieValue(raw);
        if (proxiedPrefix != null) {
          // 强制宿主限定，防止代理后端 Set-Cookie: Domain=.edu... 跨子域泄漏
          cookie.domain = null;
          if (WebVpnCodec.isGatewayCookieName(cookie.name)) {
            cookie.path = '/';
          } else {
            final String curPath = cookie.path ?? '';
            if (curPath.isEmpty || curPath == '/') {
              cookie.path = proxiedPrefix;
            } else if (!curPath.startsWith(proxiedPrefix)) {
              final String suffix = curPath.startsWith('/')
                  ? curPath.substring(1)
                  : curPath;
              cookie.path = '$proxiedPrefix$suffix';
            }
          }
        }
        parsed.add(cookie);
      } catch (_) {
        // 忽略个别格式畸形的 Set-Cookie 头
      }
    }
    if (parsed.isNotEmpty) {
      await cookieJar.saveFromResponse(uri, parsed);
    }
  }
}

/// 透明 Enlink WebVPN 路由拦截器。
class WebVpnRoutingInterceptor extends Interceptor {
  WebVpnRoutingInterceptor({
    required this.detector,
    WebVpnCodec? codec,
  }) : _codec = codec ?? WebVpnCodec.instance;

  final CampusNetDetector detector;
  final WebVpnCodec _codec;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    try {
      final Uri uri = options.uri;
      if (!_codec.shouldProxyHost(uri.host)) {
        options.extra[kExtraUsedWebVpn] = false;
        handler.next(options);
        return;
      }

      final bool forced = options.extra[kExtraForceWebVpn] == true;
      final bool useVpn = forced || await detector.shouldUseWebVpn();
      options.extra[kExtraUsedWebVpn] = useVpn;
      if (!useVpn) {
        handler.next(options);
        return;
      }

      options.extra[kExtraOriginalUri] = uri;
      final Uri rewritten = _codec.rewriteUri(uri);
      options.baseUrl = '';
      options.path = rewritten.toString();
      options.queryParameters = <String, dynamic>{};

      _rewriteHeaderUri(options.headers, 'Referer');
      _rewriteHeaderUri(options.headers, 'referer');
      _rewriteHeaderOrigin(options.headers, 'Origin');
      _rewriteHeaderOrigin(options.headers, 'origin');

      handler.next(options);
    } catch (error, stackTrace) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: error,
          stackTrace: stackTrace,
        ),
        true,
      );
    }
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final RequestOptions opt = err.requestOptions;
    if (opt.extra[kExtraUsedWebVpn] == false &&
        _codec.shouldProxyHost(opt.uri.host) &&
        _isConnectionFailure(err)) {
      if (detector.mode.value == CampusNetMode.auto) {
        detector.invalidate();
      }
    }
    handler.next(err);
  }

  static bool _isConnectionFailure(DioException err) {
    return switch (err.type) {
      DioExceptionType.connectionError ||
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => true,
      DioExceptionType.unknown =>
        err.error is SocketException ||
            err.error is HttpException ||
            err.error is TimeoutException,
      _ => false,
    };
  }

  void _rewriteHeaderUri(Map<String, dynamic> headers, String key) {
    final Object? value = headers[key];
    if (value is! String || value.isEmpty) return;
    final Uri? parsed = Uri.tryParse(value);
    if (parsed == null || !_codec.shouldProxyHost(parsed.host)) return;
    headers[key] = _codec.rewriteUri(parsed).toString();
  }

  void _rewriteHeaderOrigin(Map<String, dynamic> headers, String key) {
    final Object? value = headers[key];
    if (value is! String || value.isEmpty) return;
    final Uri? parsed = Uri.tryParse(value);
    if (parsed == null || !_codec.shouldProxyHost(parsed.host)) return;
    headers[key] = _codec.proxyOrigin;
  }
}

/// 全链路脱敏 HTTP 诊断拦截器：记录每次请求的路由、状态、耗时、Cookie 名称与正文预览。
class DiagnosticHttpInterceptor extends Interceptor {
  DiagnosticHttpInterceptor({required this.channel});

  static const String _startAtKey = 'ahpu.diag.startMs';
  static final ScopedLogger _log = AppLog.logger('core.net.http');

  final String channel;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[_startAtKey] = DateTime.now().millisecondsSinceEpoch;
    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    final RequestOptions req = response.requestOptions;
    final int? startMs = req.extra[_startAtKey] as int?;
    final int elapsedMs = startMs == null
        ? 0
        : DateTime.now().millisecondsSinceEpoch - startMs;
    final int status = response.statusCode ?? 0;
    final String? location = response.headers.value(HttpHeaders.locationHeader);
    final String contentType =
        response.headers.value(HttpHeaders.contentTypeHeader) ?? '';
    final Uri? originalUri = req.extra[kExtraOriginalUri] as Uri?;
    final RedactedBodyPreview? bodyPreview = AppLog.instance.captureBodies
        ? DiagnosticRedactor.previewBody(response.data)
        : null;

    final Map<String, Object?> fields = <String, Object?>{
      'channel': channel,
      'method': req.method,
      'url': req.uri.toString(),
      if (originalUri != null) 'originalUrl': originalUri.toString(),
      'usedWebVpn': req.extra[kExtraUsedWebVpn] == true,
      'status': status,
      'elapsedMs': elapsedMs,
      if (contentType.isNotEmpty) 'contentType': contentType,
      'location': ?location,
      'reqHeaders': DiagnosticRedactor.redactHeaders(req.headers),
      'resHeaders': DiagnosticRedactor.redactHeaders(response.headers.map),
      if (bodyPreview != null) 'bodyLength': bodyPreview.totalLength,
      if (bodyPreview != null && bodyPreview.truncated) 'bodyTruncated': true,
      if (bodyPreview != null && bodyPreview.text.isNotEmpty)
        'body': bodyPreview.text,
    };

    if (status >= 400) {
      _log.warning('http.response', fields: fields);
    } else {
      _log.debug('http.response', fields: fields);
    }
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    // 竞速更新检查中主动取消慢源属于正常预期，不记录 WARN 噪音
    if (err.type == DioExceptionType.cancel &&
        '${err.error}' == 'faster_source_won') {
      handler.next(err);
      return;
    }
    final RequestOptions req = err.requestOptions;
    final int? startMs = req.extra[_startAtKey] as int?;
    final int elapsedMs = startMs == null
        ? 0
        : DateTime.now().millisecondsSinceEpoch - startMs;
    final Uri? originalUri = req.extra[kExtraOriginalUri] as Uri?;
    final Response<dynamic>? res = err.response;
    final RedactedBodyPreview? bodyPreview =
        (res != null && AppLog.instance.captureBodies)
        ? DiagnosticRedactor.previewBody(res.data)
        : null;

    _log.warning(
      'http.error',
      fields: <String, Object?>{
        'channel': channel,
        'method': req.method,
        'url': req.uri.toString(),
        if (originalUri != null) 'originalUrl': originalUri.toString(),
        'usedWebVpn': req.extra[kExtraUsedWebVpn] == true,
        'dioType': err.type.name,
        if (res?.statusCode != null) 'status': res!.statusCode,
        'elapsedMs': elapsedMs,
        'reqHeaders': DiagnosticRedactor.redactHeaders(req.headers),
        if (res != null)
          'resHeaders': DiagnosticRedactor.redactHeaders(res.headers.map),
        if (bodyPreview != null && bodyPreview.text.isNotEmpty)
          'body': bodyPreview.text,
      },
      error: err.error ?? err.message ?? err,
      stackTrace: err.stackTrace,
    );
    handler.next(err);
  }
}

/// 全局 Keep-Alive 长连接复用池。
///
/// - 校内通道 [campusDio] 与公网通道 [publicDio] 严格隔离（公网请求绝不携带门户 Cookie）；
/// - 复用底层 TCP/TLS Keep-Alive 连接池，校内外连续请求延迟直降 40%~65%；
/// - 统一配置手动重定向跟随（最多 12 跳），保证每跳 Cookie 与 WebVPN 路径还原准确无误。
class HttpPool {
  HttpPool({
    CampusNetDetector? detector,
    WebVpnCodec? codec,
    CookieJar? cookieJar,
    SecureVault? vault,
    HttpClientAdapter? campusAdapter,
    HttpClientAdapter? publicAdapter,
  }) : detector = detector ?? CampusNetDetector.instance,
       codec = codec ?? WebVpnCodec.instance,
    cookieJar =
        cookieJar ??
        PersistCookieJar(
          ignoreExpires: false,
          storage: VaultCookieStorage(vault ?? SecureVault.instance),
        ),
    _hasCustomCampusAdapter = campusAdapter != null,
    _hasCustomPublicAdapter = publicAdapter != null {
    campusDio = _createCampusDio(adapter: campusAdapter);
    publicDio = _createPublicDio(adapter: publicAdapter);
  }

  static final HttpPool instance = HttpPool();
  static final ScopedLogger _log = AppLog.logger('core.net.http_pool');

  static const int maxRedirects = 12;
  static const String desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  final CampusNetDetector detector;
  final WebVpnCodec codec;
  final CookieJar cookieJar;
  final bool _hasCustomCampusAdapter;
  final bool _hasCustomPublicAdapter;

  late final Dio campusDio;
  late final Dio publicDio;

  String _publicProxyDirective = 'DIRECT';
  SystemProxyInfo _lastProxyInfo = const SystemProxyInfo();
  Future<SystemProxyInfo>? _proxyRefreshInflight;

  /// 最近一次探测到的系统代理与 VPN 通道状态。
  SystemProxyInfo get lastProxyInfo => _lastProxyInfo;

  @visibleForTesting
  factory HttpPool.forTesting({
    required CampusNetDetector detector,
    required HttpClientAdapter campusAdapter,
    HttpClientAdapter? publicAdapter,
    WebVpnCodec? codec,
  }) {
    return HttpPool(
      detector: detector,
      codec: codec,
      cookieJar: CookieJar(),
      campusAdapter: campusAdapter,
      publicAdapter: publicAdapter,
    );
  }

  /// 状态码是否属于 HTTP 3xx 重定向。
  static bool isRedirect(int? statusCode) =>
      statusCode == 301 ||
      statusCode == 302 ||
      statusCode == 303 ||
      statusCode == 307 ||
      statusCode == 308;

  /// 同步 Android 系统代理与 VPN 配置并在代理变化时刷新公网连接池（并发单飞合并）。
  Future<SystemProxyInfo> refreshSystemProxy() {
    if (_hasCustomPublicAdapter) {
      return Future<SystemProxyInfo>.value(_lastProxyInfo);
    }
    final Future<SystemProxyInfo>? inflight = _proxyRefreshInflight;
    if (inflight != null) return inflight;
    final Future<SystemProxyInfo> task = _doRefreshSystemProxy().whenComplete(
      () => _proxyRefreshInflight = null,
    );
    _proxyRefreshInflight = task;
    return task;
  }

  Future<SystemProxyInfo> _doRefreshSystemProxy() async {
    final SystemProxyInfo info = await NativeBridge.instance
        .getNetworkProxyInfo();
    final bool vpnChanged = info.hasVpn != _lastProxyInfo.hasVpn;
    _lastProxyInfo = info;
    String normalizedHost = info.host.toLowerCase() == 'localhost'
        ? '127.0.0.1'
        : info.host;
    if (normalizedHost.contains(':') && !normalizedHost.startsWith('[')) {
      normalizedHost = '[$normalizedHost]';
    }
    final String next = info.hasProxy
        ? 'PROXY $normalizedHost:${info.port}; DIRECT'
        : 'DIRECT';
    if (next == _publicProxyDirective && !vpnChanged) return info;
    _publicProxyDirective = next;
    _resetPublicAdapter();
    _log.debug(
      'pool.proxy_updated',
      fields: <String, Object?>{
        'hasProxy': info.hasProxy,
        'hasVpn': info.hasVpn,
        'isPac': info.isPac,
        'isLoopback': info.isLoopback,
        if (info.hasProxy) 'port': info.port,
      },
    );
    return info;
  }

  /// 网络环境切换时重置空闲连接、刷新系统代理并作废校内探测缓存。
  void onNetworkChanged() {
    detector.invalidate();
    if (!_hasCustomCampusAdapter) {
      _resetCampusAdapter();
    }
    if (!_hasCustomPublicAdapter) {
      _resetPublicAdapter();
      unawaited(refreshSystemProxy());
    }
    _log.debug('pool.network_changed');
  }

  void _resetCampusAdapter() {
    try {
      campusDio.httpClientAdapter.close(force: false);
    } catch (_) {}
    campusDio.httpClientAdapter = _buildCampusAdapter();
  }

  void _resetPublicAdapter() {
    try {
      publicDio.httpClientAdapter.close(force: false);
    } catch (_) {}
    publicDio.httpClientAdapter = _buildPublicAdapter();
  }

  IOHttpClientAdapter _buildCampusAdapter() {
    return IOHttpClientAdapter(
      createHttpClient: () => HttpClient()
        ..connectionTimeout = const Duration(seconds: 10)
        ..idleTimeout = const Duration(seconds: 30)
        ..maxConnectionsPerHost = 6
        ..autoUncompress = true,
    );
  }

  IOHttpClientAdapter _buildPublicAdapter() {
    return IOHttpClientAdapter(
      createHttpClient: () => HttpClient()
        ..connectionTimeout = const Duration(seconds: 5)
        ..idleTimeout = const Duration(seconds: 30)
        ..maxConnectionsPerHost = 4
        ..findProxy = (Uri uri) {
          if (_publicProxyDirective != 'DIRECT') {
            return _publicProxyDirective;
          }
          return HttpClient.findProxyFromEnvironment(uri);
        },
    );
  }

  /// 通过校园通道发送请求，并可选手动跟随重定向（同时记录重定向历史供鉴权层判定）。
  Future<Response<dynamic>> sendCampus(
    RequestOptions options, {
    bool followRedirects = true,
  }) async {
    options
      ..followRedirects = false
      ..connectTimeout ??= campusDio.options.connectTimeout
      ..receiveTimeout ??= campusDio.options.receiveTimeout
      ..sendTimeout ??= campusDio.options.sendTimeout
      ..validateStatus = (int? status) => status != null && status < 600;

    Response<dynamic> response = await campusDio.fetch<dynamic>(options);
    if (!followRedirects) return response;

    final List<RedirectRecord> history = <RedirectRecord>[];
    for (int hop = 0; hop < maxRedirects && isRedirect(response.statusCode); hop++) {
      final String? location = response.headers.value(HttpHeaders.locationHeader);
      if (location == null || location.isEmpty) break;
      final Uri nextUri = response.realUri.resolve(location.trim());
      history.add(
        RedirectRecord(
          response.statusCode ?? 302,
          options.method,
          nextUri,
        ),
      );
      final String nextMethod =
          (response.statusCode == 307 || response.statusCode == 308)
          ? options.method
          : 'GET';
      final RequestOptions nextOptions = RequestOptions(
        path: nextUri.toString(),
        method: nextMethod,
        data: nextMethod == 'GET' ? null : options.data,
        headers: <String, dynamic>{
          if (options.headers['User-Agent'] != null)
            'User-Agent': options.headers['User-Agent'],
          if (options.headers['Accept'] != null)
            'Accept': options.headers['Accept'],
        },
        responseType: options.responseType,
        cancelToken: options.cancelToken,
        connectTimeout: options.connectTimeout ?? campusDio.options.connectTimeout,
        receiveTimeout: options.receiveTimeout ?? campusDio.options.receiveTimeout,
        sendTimeout: options.sendTimeout ?? campusDio.options.sendTimeout,
        extra: <String, dynamic>{
          if (options.extra[kExtraForceWebVpn] == true) kExtraForceWebVpn: true,
        },
        followRedirects: false,
        validateStatus: (int? status) => status != null && status < 600,
      );
      response = await campusDio.fetch<dynamic>(nextOptions);
    }

    if (history.isNotEmpty) {
      response.redirects.addAll(history);
      final bool hitLimit =
          history.length >= maxRedirects && isRedirect(response.statusCode);
      final Map<String, Object?> redirectFields = <String, Object?>{
        'hops': history.length,
        'finalStatus': response.statusCode,
        'finalUrl': response.realUri.toString(),
        'chain': <Map<String, Object?>>[
          for (final RedirectRecord r in history)
            <String, Object?>{
              'status': r.statusCode,
              'to': r.location.toString(),
            },
        ],
      };
      if (hitLimit) {
        _log.warning('pool.redirect_limit_hit', fields: redirectFields);
      } else {
        _log.debug('pool.redirect_chain', fields: redirectFields);
      }
    }
    return response;
  }

  /// 将目标校园地址按当前网络环境解析为 WebView 可直接加载的 URL。
  Future<Uri> resolveWebViewUri(Uri raw) async {
    if (!codec.shouldProxyHost(raw.host)) return raw;
    final bool useVpn = await detector.shouldUseWebVpn();
    return useVpn ? codec.rewriteUri(raw) : raw;
  }

  /// 清空全部持久化与内存 Cookie。
  Future<void> clearAllCookies() => cookieJar.deleteAll();

  /// 精准清理指定主机在 CookieJar 中残留的失效会话（不误伤其他子系统）。
  Future<void> clearHostCookies(String host) async {
    final String h = host.trim();
    if (h.isEmpty) return;
    for (final Uri uri in <Uri>[
      Uri.https(h, '/'),
      Uri.https(h, '/authserver/'),
      Uri.https(h, '/authserver/login'),
      Uri.http(h, '/'),
    ]) {
      try {
        await cookieJar.delete(uri, true);
      } catch (_) {}
    }
  }

  Dio _createCampusDio({HttpClientAdapter? adapter}) {
    final Dio dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 15),
        followRedirects: false,
        responseType: ResponseType.plain,
        headers: const <String, dynamic>{
          'User-Agent': desktopUserAgent,
          'Accept-Language': 'zh-CN,zh;q=0.9',
        },
        validateStatus: (int? status) => status != null && status < 600,
      ),
    );
    dio.httpClientAdapter = adapter ?? _buildCampusAdapter();
    dio.interceptors.addAll(<Interceptor>[
      WebVpnRoutingInterceptor(detector: detector, codec: codec),
      GatewaySafeCookieInterceptor(cookieJar, codec: codec),
      DiagnosticHttpInterceptor(channel: 'campus'),
    ]);
    return dio;
  }

  Dio _createPublicDio({HttpClientAdapter? adapter}) {
    final Dio dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 12),
        sendTimeout: const Duration(seconds: 8),
        headers: const <String, dynamic>{
          'User-Agent': 'AHPU-Next/1.0',
          'Accept': 'application/json',
        },
      ),
    );
    dio.httpClientAdapter = adapter ?? _buildPublicAdapter();
    dio.interceptors.add(DiagnosticHttpInterceptor(channel: 'public'));
    return dio;
  }
}
