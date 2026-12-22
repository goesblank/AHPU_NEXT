import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../config/campus_config.dart';
import '../logging/app_log.dart';
import '../native/native_bridge.dart';
import '../net/http_pool.dart';
import '../net/webvpn_codec.dart';
import '../storage/secure_vault.dart';
import 'auth_exceptions.dart';
import 'campus_services.dart';
import 'wisedu_crypto.dart';

/// 解析后的金智 CAS 登录表单参数。
@immutable
class CasFormParams {
  const CasFormParams({
    required this.execution,
    this.salt = '',
    this.lt = '',
    this.dllt = 'generalLogin',
    this.cllt = 'userNameLogin',
    this.eventId = 'submit',
    this.rmShown = '1',
  });

  final String execution;
  final String salt;
  final String lt;
  final String dllt;
  final String cllt;
  final String eventId;
  final String rmShown;
}

/// 统一身份认证本地凭据模型（支持账密模式与纯网页会话补签模式）。
@immutable
class PortalCredential {
  const PortalCredential({
    required this.studentId,
    required this.password,
    this.displayName,
    this.isWebSession = false,
  });

  final String studentId;
  final String password;
  final String? displayName;

  /// 是否为仅通过官方网页登录同步会话的纯网页模式（不含本地明文密码）。
  final bool isWebSession;

  /// 是否具备可用的本地账密凭据（用于自动重登与导出通行密钥）。
  bool get hasPassword => !isWebSession && password.isNotEmpty;

  /// 脱敏展示学号（例如 `2025****0001`）。
  String get maskedStudentId {
    if (studentId.length < 8) return studentId;
    return '${studentId.substring(0, 4)}****${studentId.substring(studentId.length - 4)}';
  }
}

/// 全局登录状态枚举。
enum AuthStatus {
  unbound,
  bound,
  authenticating,
  credentialError,
}

/// 安徽工程大学单飞并发鉴权引擎（Single-Flight Auth Engine）。
///
/// 核心低延迟特性：
/// - 多个校园模块同时启动请求且会话失效时，CAS 登录、WebVPN `:10443` 换票与单服务建链
///   均通过单飞锁合流，同一时刻最多触发 1 次登录，杜绝并发雪崩与教务系统限流；
/// - 基于 [HttpPool] 长连接池与 [SecureVault] 内存镜像，热态请求零额外开销；
/// - 自动区分网络错误、凭据错误与验证码风控，向 UI 暴露清晰可操作的恢复提示。
class AhpuAuthEngine {
  AhpuAuthEngine({
    HttpPool? pool,
    SecureVault? vault,
    this.jwxtMinInterval = const Duration(milliseconds: 1150),
  }) : pool = pool ?? HttpPool.instance,
       vault = vault ?? SecureVault.instance;

  static final AhpuAuthEngine instance = AhpuAuthEngine();
  static final ScopedLogger _log = AppLog.logger('core.auth.engine');

  static const String _credKey = 'auth.credential.v1';
  static const String _loginPath = '/authserver/login';
  static const String _checkCaptchaPath = '/authserver/checkNeedCaptcha.htl';
  static final String _authBase = 'https://${CampusHosts.authserver}';

  final HttpPool pool;
  final SecureVault vault;

  /// 教务系统（`ahpu.jwxt`）串行请求最小间隔，避免并发撞上树维 EAMS 1 秒防抖限流。
  final Duration jwxtMinInterval;

  final ValueNotifier<AuthStatus> status = ValueNotifier<AuthStatus>(
    AuthStatus.unbound,
  );
  final ValueNotifier<PortalCredential?> credential =
      ValueNotifier<PortalCredential?>(null);

  final Map<String, Object?> _serviceSessions = <String, Object?>{};
  final Map<String, Future<Object?>> _establishInflight =
      <String, Future<Object?>>{};
  final Map<String, Future<Object?>> _forceRefreshInflight =
      <String, Future<Object?>>{};
  final Map<String, int> _serviceGen = <String, int>{};
  PortalCredential? _provisionalCredential;
  int _authEpoch = 0;
  Future<void>? _webVpnInflight;
  Future<void>? _casSubmitInflight;
  Future<void> _jwxtQueue = Future<void>.value();
  DateTime? _lastJwxtRequestAt;

  /// 当前是否已绑定统一身份认证账号。
  bool get isBound => credential.value != null;

  /// 启动期预热：从安全存储内存镜像恢复账号凭据，无网络阻塞。
  Future<void> warmUp() async {
    await vault.warmUp();
    final String? raw = await vault.read(_credKey);
    if (raw == null || raw.isEmpty) {
      credential.value = null;
      status.value = AuthStatus.unbound;
      return;
    }
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        final String sid = '${decoded['sid'] ?? ''}'.trim();
        final String pwd = '${decoded['pwd'] ?? ''}';
        final String? name = decoded['name']?.toString().trim();
        final bool isWeb = decoded['webSession'] == true || pwd.isEmpty;
        if (sid.isNotEmpty && (pwd.isNotEmpty || isWeb)) {
          credential.value = PortalCredential(
            studentId: sid,
            password: pwd,
            displayName: (name == null || name.isEmpty) ? null : name,
            isWebSession: isWeb,
          );
          status.value = AuthStatus.bound;
          return;
        }
      }
    } catch (_) {
      // 忽略损坏数据并退回未绑定态
    }
    credential.value = null;
    status.value = AuthStatus.unbound;
  }

  /// 绑定统一身份认证账号并立即执行一次真实 CAS 验活（验证失败不落盘）。
  Future<void> bindCredentials({
    required String studentId,
    required String password,
    String? displayName,
    bool verifyOnline = true,
  }) async {
    final String sid = studentId.trim();
    if (sid.isEmpty || password.isEmpty) {
      throw const CampusCredentialError('请输入完整的学号与统一身份认证密码');
    }
    final bool hadPrev = credential.value != null;
    final PortalCredential next = PortalCredential(
      studentId: sid,
      password: password,
      displayName: displayName,
    );

    status.value = AuthStatus.authenticating;
    _authEpoch++;
    final int myEpoch = _authEpoch;
    _serviceSessions.clear();

    try {
      if (verifyOnline) {
        await pool.clearAllCookies();
        await _casAcquireLanding(CampusServiceUrl.ehall, next);
      }
      if (myEpoch != _authEpoch) return;
      await vault.write(
        _credKey,
        jsonEncode(<String, Object?>{
          'sid': next.studentId,
          'pwd': next.password,
          'webSession': next.isWebSession,
          'name': ?next.displayName,
        }),
      );
      if (myEpoch != _authEpoch) return;
      // 验证与落盘全部完成后再广播 credential，避免绑定瞬间触发业务并发冲毁 Cookie
      _serviceSessions.clear();
      credential.value = next;
      status.value = AuthStatus.bound;
      _log.info('auth.bound', fields: <String, Object?>{'verified': verifyOnline});
    } catch (error) {
      if (myEpoch == _authEpoch) {
        status.value = hadPrev ? AuthStatus.bound : AuthStatus.unbound;
      }
      rethrow;
    }
  }

  /// 从官方统一身份认证 WebView 登录结果同步会话 Cookie（含 HttpOnly `CASTGC` 与 WebVPN 票据），
  /// 同时支持「纯网页认证」和「验证码风控网页补签」。
  Future<({int cookieCount, String studentId})> bindWebSessionFromWebView({
    String? studentIdHint,
    String? passwordHint,
  }) async {
    final List<({Uri uri, Map<String, String> pathOverrides})> sources =
        <({Uri uri, Map<String, String> pathOverrides})>[
          (
            uri: Uri.parse('$_authBase$_loginPath'),
            pathOverrides: const <String, String>{'CASTGC': '/authserver'},
          ),
          (
            uri: Uri.parse('$_authBase/'),
            pathOverrides: const <String, String>{'CASTGC': '/authserver'},
          ),
          (
            uri: Uri.parse('https://${CampusHosts.webvpn}/'),
            pathOverrides: const <String, String>{
              'access_token': '/',
              'GUESTSESSIONID': '/',
              'entoken': '/',
            },
          ),
          (
            uri: Uri.parse('https://${CampusHosts.webvpn}:10443/'),
            pathOverrides: const <String, String>{
              'access_token': '/',
              'GUESTSESSIONID': '/',
              'entoken': '/',
            },
          ),
        ];

    bool hasCastgc = false;
    bool hasWebVpn = false;
    int syncedCount = 0;

    for (final src in sources) {
      final String raw = await NativeBridge.instance.getWebViewCookies(
        src.uri.toString(),
      );
      if (raw.trim().isEmpty) continue;
      final List<Cookie> parsed = parseRawCookieHeader(raw);
      if (parsed.isEmpty) continue;
      for (final Cookie c in parsed) {
        final String upper = c.name.toUpperCase();
        if (upper == 'CASTGC' && c.value.trim().isNotEmpty) {
          hasCastgc = true;
        }
        if ((upper == 'ACCESS_TOKEN' ||
                upper == 'GUESTSESSIONID' ||
                upper == 'ENTOKEN') &&
            c.value.trim().isNotEmpty) {
          hasWebVpn = true;
        }
        for (final MapEntry<String, String> ov in src.pathOverrides.entries) {
          if (ov.key.toLowerCase() == c.name.toLowerCase()) {
            c.path = ov.value;
          }
        }
      }
      await pool.cookieJar.saveFromResponse(src.uri, parsed);
      syncedCount += parsed.length;
    }

    if (!hasCastgc && !hasWebVpn) {
      throw const CampusAuthError(
        '尚未检测到统一身份认证登录会话，请先在下方官方网页完成登录',
        code: 'web_session_missing',
        stage: 'web_auth.sync',
      );
    }

    // 清理旧子系统会话标记，确保后续请求全部使用刚补签的新鲜票根
    _authEpoch++;
    final int myEpoch = _authEpoch;
    _serviceSessions.clear();

    // 尝试预热 WebVPN 并从教务学籍页自动提取学号，减少手动输入
    String resolvedSid = (studentIdHint ?? '').trim();
    if (resolvedSid.isEmpty && credential.value != null) {
      resolvedSid = credential.value!.studentId;
    }
    _provisionalCredential = PortalCredential(
      studentId: resolvedSid.isNotEmpty ? resolvedSid : 'web_probe',
      password: (passwordHint ?? '').trim(),
      isWebSession: (passwordHint ?? '').trim().isEmpty,
    );
    try {
      if (await pool.detector.shouldUseWebVpn()) {
        await _ensureWebVpnReady().timeout(const Duration(seconds: 10));
      }
      if (resolvedSid.isEmpty) {
        resolvedSid = await _tryFetchStudentIdFromJwxt() ?? '';
      }
    } catch (_) {
      // 预热失败不阻断网页同步成功
    } finally {
      if (myEpoch == _authEpoch) {
        _provisionalCredential = null;
      }
    }
    if (myEpoch != _authEpoch) {
      throw const CampusAuthError(
        '认证状态已变更，请重试',
        code: 'auth_epoch_stale',
        stage: 'web_auth.sync',
      );
    }

    final PortalCredential? prev = credential.value;
    final String pwdHint = passwordHint ?? '';
    final PortalCredential next;
    if (resolvedSid.isNotEmpty && pwdHint.isNotEmpty) {
      next = PortalCredential(
        studentId: resolvedSid,
        password: pwdHint,
        displayName: prev?.displayName,
        isWebSession: false,
      );
    } else if (prev != null && prev.hasPassword) {
      // 已有账密凭据时执行网页补签：保留原账密以便后续自动免密续期
      next = prev;
    } else {
      next = PortalCredential(
        studentId: resolvedSid.isNotEmpty ? resolvedSid : '网页认证用户',
        password: '',
        displayName: prev?.displayName,
        isWebSession: true,
      );
    }

    await vault.write(
      _credKey,
      jsonEncode(<String, Object?>{
        'sid': next.studentId,
        'pwd': next.password,
        'webSession': next.isWebSession,
        if (next.displayName != null) 'name': next.displayName,
      }),
    );
    _serviceSessions.clear();
    credential.value = next;
    status.value = AuthStatus.bound;
    _log.info(
      'auth.web_session_synced',
      fields: <String, Object?>{
        'cookieCount': syncedCount,
        'hasCastgc': hasCastgc,
        'hasWebVpn': hasWebVpn,
        'isWebSession': next.isWebSession,
      },
    );
    return (cookieCount: syncedCount, studentId: next.studentId);
  }

  /// 解析系统 WebView 返回的分号分隔原始 `Cookie` 串。
  static List<Cookie> parseRawCookieHeader(String raw) {
    final List<Cookie> out = <Cookie>[];
    for (final String part in raw.split(';')) {
      final String trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final int eq = trimmed.indexOf('=');
      if (eq <= 0) continue;
      final String name = trimmed.substring(0, eq).trim();
      final String value = trimmed.substring(eq + 1).trim();
      if (name.isEmpty) continue;
      try {
        out.add(Cookie(name, value));
      } catch (_) {}
    }
    return out;
  }

  Future<String?> _tryFetchStudentIdFromJwxt() async {
    try {
      final Response<dynamic> res = await execute(
        const JwxtContract(moduleId: 'web_auth_probe'),
        () => RequestOptions(
          path: 'http://${CampusHosts.jwxt}/ahpu/stdDetail.action',
          method: 'GET',
        ),
      ).timeout(const Duration(seconds: 8));
      final String html = '${res.data ?? ''}';
      final RegExpMatch? m = RegExp(
        r'学号[^0-9]{0,40}(\d{8,14})',
      ).firstMatch(html);
      return m?.group(1);
    } catch (_) {
      return null;
    }
  }

  /// 导出加密通行密钥（`ahpukey1:...`）。
  String exportPasskey() {
    final PortalCredential? cred = credential.value;
    if (cred == null) {
      throw const CampusCredentialError('尚未绑定统一门户，无法导出通行密钥');
    }
    if (!cred.hasPassword) {
      throw const CampusCredentialError(
        '当前为纯网页会话登录，暂不支持导出通行密钥，请改用学号密码绑定或在新设备使用网页认证',
      );
    }
    return AhpuPasskeyVault.encode(
      studentId: cred.studentId,
      password: cred.password,
      displayName: cred.displayName,
    );
  }

  /// 导入加密通行密钥并完成本地保存（默认联网校验）。
  Future<void> importPasskey(String payload, {bool verifyOnline = true}) async {
    final decoded = AhpuPasskeyVault.decode(payload);
    if (decoded == null) {
      throw const CampusCredentialError('通行密钥格式无效或已损坏，请重新导出');
    }
    await bindCredentials(
      studentId: decoded.studentId,
      password: decoded.password,
      displayName: decoded.displayName,
      verifyOnline: verifyOnline,
    );
  }

  /// 解除统一身份认证绑定并彻底清理本地凭据与 Cookie。
  Future<void> unbind() async {
    _authEpoch++;
    _provisionalCredential = null;
    credential.value = null;
    status.value = AuthStatus.unbound;
    _serviceSessions.clear();
    _establishInflight.clear();
    _forceRefreshInflight.clear();
    _serviceGen.clear();
    _webVpnInflight = null;
    _casSubmitInflight = null;
    _lastJwxtRequestAt = null;
    await vault.delete(_credKey);
    await pool.clearAllCookies();
    try {
      await WebViewCookieManager().clearCookies();
    } catch (_) {}
    _log.info('auth.unbound');
  }

  /// 将统一身份认证（`CASTGC`）、校外 WebVPN（`:443`/`:10443`）与目标业务 Cookie
  /// 同步注入 Android WebView，实现一次绑定全站网页免二次登录。
  Future<void> syncCookiesToWebView({
    List<Uri> extraUris = const <Uri>[],
    bool ensureWebVpn = true,
  }) async {
    final PortalCredential? cred = credential.value;
    if (cred != null) {
      try {
        if (ensureWebVpn && await pool.detector.shouldUseWebVpn()) {
          await _ensureWebVpnReady();
        } else {
          final List<Cookie> casCookies = await pool.cookieJar.loadForRequest(
            Uri.parse('$_authBase$_loginPath'),
          );
          final bool hasTgc = casCookies.any(
            (Cookie c) =>
                c.name.toUpperCase() == 'CASTGC' && c.value.trim().isNotEmpty,
          );
          if (!hasTgc && cred.hasPassword) {
            await _casAcquireLanding(CampusServiceUrl.ehall, cred);
          }
        }
      } catch (error, stackTrace) {
        _log.warning(
          'webview.sso_prewarm_failed',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    try {
      final WebViewCookieManager manager = WebViewCookieManager();
      final Set<Uri> targets = <Uri>{
        Uri.parse('$_authBase$_loginPath'),
        Uri.parse('$_authBase/'),
        Uri.parse('https://${CampusHosts.webvpn}/'),
        Uri.parse('https://${CampusHosts.webvpn}:10443/'),
        Uri.parse('http://${CampusHosts.jwxt}/ahpu/'),
        Uri.parse('http://${CampusHosts.secondClass}/'),
        Uri.parse('http://${CampusHosts.wxsmart}/'),
        Uri.parse('http://${CampusHosts.wxsmart}/microcampus/'),
        ...extraUris,
      };
      for (final Uri u in extraUris) {
        if (pool.codec.shouldProxyHost(u.host)) {
          targets.add(pool.codec.rewriteUri(u));
        }
      }
      int syncedCount = 0;
      final Set<String> dedupe = <String>{};
      for (final Uri uri in targets) {
        if (!uri.hasAuthority) continue;
        final List<Cookie> cookies = await pool.cookieJar.loadForRequest(uri);
        for (final Cookie c in cookies) {
          final String domain = c.domain ?? uri.host;
          final String path = c.path ?? '/';
          final String sig = '$domain|$path|${c.name}';
          if (!dedupe.add(sig)) continue;
          await manager.setCookie(
            WebViewCookie(
              name: c.name,
              value: c.value,
              domain: domain,
              path: path,
            ),
          );
          syncedCount++;
        }
      }
      await NativeBridge.instance.flushWebViewCookies();
      _log.info(
        'webview.cookies_synced',
        fields: <String, Object?>{'count': syncedCount},
      );
    } catch (error, stackTrace) {
      _log.warning(
        'webview.cookies_sync_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// 主动失效指定或全部子系统内存会话标记（不清除账号密码）。
  void invalidateService([String? serviceId]) {
    if (serviceId == null) {
      _serviceSessions.clear();
    } else {
      _serviceSessions.remove(serviceId);
    }
  }

  /// 面向全部业务模块的核心单飞执行入口：
  /// 1. 校外自动单飞完成 Enlink WebVPN `:10443` 换票；
  /// 2. 单飞建立目标子系统会话并复用；
  /// 3. 执行请求并在命中过期信号时自动单飞重登并透明重试一次。
  Future<Response<dynamic>> execute<TSession>(
    ServiceContract<TSession> contract,
    RequestOptions Function() buildRequest,
  ) async {
    final String traceId = AppLog.nextTraceId();
    for (int attempt = 0; attempt < 2; attempt++) {
      final TSession session = await ensureService(
        contract,
        forceRefresh: attempt > 0,
      );
      final RequestOptions req = buildRequest();
      contract.applyAuth(req, session);
      try {
        final Response<dynamic> res = contract.id == 'ahpu.jwxt'
            ? await _runWithJwxtThrottle(() => pool.sendCampus(req))
            : await pool.sendCampus(req);
        if (contract.isExpired(res)) {
          _log.info(
            'service.expired_retry',
            traceId: traceId,
            fields: <String, Object?>{
              'service': contract.id,
              'attempt': attempt,
              'status': res.statusCode,
            },
          );
          _serviceSessions.remove(contract.id);
          if (WebVpnContract.isEnclientUri(res.realUri)) {
            _serviceSessions.remove(const WebVpnContract().id);
          }
          if (attempt == 0) continue;
          throw CampusAuthError(
            '校园服务会话已过期，请重新登录后重试',
            code: 'session_still_expired',
            stage: contract.id,
            statusCode: res.statusCode,
          );
        }
        return res;
      } on DioException catch (err, st) {
        final CampusNetworkError wrapped = _wrapDioError(
          err,
          st,
          stage: contract.id,
        );
        _log.warning(
          'service.dio_error',
          traceId: traceId,
          fields: <String, Object?>{
            'service': contract.id,
            'attempt': attempt,
            'code': wrapped.code,
            'status': wrapped.statusCode,
          },
          error: wrapped.cause ?? wrapped,
          stackTrace: st,
        );
        throw wrapped;
      } on CampusException catch (err, st) {
        _log.warning(
          'service.campus_error',
          traceId: traceId,
          fields: <String, Object?>{
            'service': contract.id,
            'attempt': attempt,
            'code': err.code,
            'stage': err.stage,
            'status': err.statusCode,
          },
          error: err.cause ?? err,
          stackTrace: err.originalStackTrace ?? st,
        );
        rethrow;
      }
    }
    throw CampusAuthError(
      '校园服务认证未完成，请稍后重试',
      code: 'auth_retry_exhausted',
      stage: contract.id,
    );
  }

  /// 教务 `ahpu.jwxt` 串行节流队列：确保任意两次教务真实请求之间至少间隔 [jwxtMinInterval]。
  Future<T> _runWithJwxtThrottle<T>(Future<T> Function() action) {
    final int scheduledEpoch = _authEpoch;
    final Completer<T> completer = Completer<T>();
    _jwxtQueue = _jwxtQueue.then((_) async {
      if (scheduledEpoch != _authEpoch) {
        completer.completeError(
          const CampusAuthError(
            '账号状态已变更，请求已取消',
            code: 'auth_epoch_stale',
            stage: 'ahpu.jwxt',
          ),
        );
        return;
      }
      try {
        if (jwxtMinInterval > Duration.zero && _lastJwxtRequestAt != null) {
          final Duration elapsed = DateTime.now().difference(
            _lastJwxtRequestAt!,
          );
          if (elapsed < jwxtMinInterval) {
            await Future<void>.delayed(jwxtMinInterval - elapsed);
          }
        }
        if (scheduledEpoch != _authEpoch) {
          completer.completeError(
            const CampusAuthError(
              '账号状态已变更，请求已取消',
              code: 'auth_epoch_stale',
              stage: 'ahpu.jwxt',
            ),
          );
          return;
        }
        _lastJwxtRequestAt = DateTime.now();
        final T result = await action();
        _lastJwxtRequestAt = DateTime.now();
        completer.complete(result);
      } catch (error, stackTrace) {
        _lastJwxtRequestAt = DateTime.now();
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  /// 确保指定子系统已建立有效会话（并发调用及并发 forceRefresh 均共享同一单飞 Future）。
  Future<TSession> ensureService<TSession>(
    ServiceContract<TSession> contract, {
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _serviceSessions.containsKey(contract.id)) {
      return _serviceSessions[contract.id] as TSession;
    }

    if (forceRefresh) {
      final Future<Object?>? refreshing = _forceRefreshInflight[contract.id];
      if (refreshing != null) {
        return (await refreshing) as TSession;
      }
    } else {
      final Future<Object?>? inflight = _establishInflight[contract.id];
      if (inflight != null) {
        return (await inflight) as TSession;
      }
    }

    final int expectedEpoch = _authEpoch;
    final int gen = (_serviceGen[contract.id] ?? 0) + 1;
    _serviceGen[contract.id] = gen;
    late final Future<Object?> task;
    task = _doEstablish(
      contract,
      expectedEpoch: expectedEpoch,
      serviceGen: gen,
    ).whenComplete(() {
      if (identical(_establishInflight[contract.id], task)) {
        _establishInflight.remove(contract.id);
      }
      if (identical(_forceRefreshInflight[contract.id], task)) {
        _forceRefreshInflight.remove(contract.id);
      }
    });
    _establishInflight[contract.id] = task;
    if (forceRefresh) {
      _forceRefreshInflight[contract.id] = task;
    }
    return (await task) as TSession;
  }

  Future<TSession> _doEstablish<TSession>(
    ServiceContract<TSession> contract, {
    required int expectedEpoch,
    required int serviceGen,
  }) async {
    final PortalCredential? cred = credential.value ?? _provisionalCredential;
    if (cred == null) {
      throw const CampusCredentialError('请先在「我的」中绑定统一身份认证账号');
    }
    if (_provisionalCredential == null &&
        status.value == AuthStatus.credentialError) {
      throw const CampusCredentialError(
        '统一身份认证凭据已失效或有误，请重新绑定或完成网页补签',
        code: 'credential_error_paused',
      );
    }

    final bool useWebVpn =
        contract.needsWebVpnOffCampus && await pool.detector.shouldUseWebVpn();
    _log.info(
      'service.establish.start',
      fields: <String, Object?>{
        'service': contract.id,
        'useWebVpn': useWebVpn,
      },
    );
    if (useWebVpn) {
      await _ensureWebVpnReady();
    }

    // 多模块同时冷启动时，先单飞建立 CAS 票根 CASTGC，后续各服务直接 SSO 免密放行
    if (_casSubmitInflight != null) {
      await _casSubmitInflight;
    }
    try {
      final Uri landingUri = await _casAcquireLanding(
        contract.casServiceUrl,
        cred,
      );
      final TSession session = await contract.establish(pool, landingUri);
      if (expectedEpoch != _authEpoch) {
        throw CampusAuthError(
          '账号状态已变更，请重试',
          code: 'auth_epoch_stale',
          stage: contract.id,
        );
      }
      if (serviceGen == _serviceGen[contract.id]) {
        _serviceSessions[contract.id] = session;
      }
      _log.info(
        'service.establish.ok',
        fields: <String, Object?>{
          'service': contract.id,
          'landingHost': landingUri.host,
          'landingPath': landingUri.path,
        },
      );
      return session;
    } catch (error, stackTrace) {
      _log.warning(
        'service.establish.failed',
        fields: <String, Object?>{'service': contract.id},
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> _ensureWebVpnReady() async {
    const WebVpnContract vpn = WebVpnContract();
    if (_serviceSessions.containsKey(vpn.id)) return;
    if (_webVpnInflight != null) {
      await _webVpnInflight;
      return;
    }
    final PortalCredential? cred = credential.value ?? _provisionalCredential;
    if (cred == null) {
      throw const CampusCredentialError('请先绑定统一身份认证账号');
    }
    final int expectedEpoch = _authEpoch;
    late final Future<void> task;
    task = () async {
      _log.info('webvpn.establish.start');
      final Uri landing = await _casAcquireLanding(vpn.casServiceUrl, cred);
      await vpn.establish(pool, landing);
      if (expectedEpoch == _authEpoch) {
        _serviceSessions[vpn.id] = true;
      }
      _log.info(
        'webvpn.establish.ok',
        fields: <String, Object?>{
          'landingHost': landing.host,
          'landingPath': landing.path,
        },
      );
    }().whenComplete(() {
      if (identical(_webVpnInflight, task)) {
        _webVpnInflight = null;
      }
    });
    _webVpnInflight = task;
    await task;
  }

  Future<Uri> _casAcquireLanding(
    String serviceUrl,
    PortalCredential cred, {
    bool allowRetryAfterWait = true,
  }) async {
    final String loginUrl = buildCasLoginUrl(_authBase, serviceUrl);
    try {
      // 若已有全局 CAS 表单提交在途，先等待其拿到 CASTGC 再走 SSO 302 免密放行
      final Future<void>? activeSubmit = _casSubmitInflight;
      if (activeSubmit != null) {
        await activeSubmit;
        return await _casAcquireLanding(
          serviceUrl,
          cred,
          allowRetryAfterWait: false,
        );
      }

      // 已有 CASTGC 票根时直接尝试快速 SSO 换票（可并发，不触发登录页表单冲突）
      final List<Cookie> existingCookies = await pool.cookieJar.loadForRequest(
        Uri.parse(loginUrl),
      );
      final bool hasTgc = existingCookies.any(
        (Cookie c) =>
            c.name.toUpperCase() == 'CASTGC' && c.value.trim().isNotEmpty,
      );

      Response<dynamic>? prefetchedFormRes;
      if (hasTgc) {
        final (Response<dynamic> openRes, Uri openLanded) =
            await _followAuthOnlyRedirects(
              await pool.sendCampus(
                RequestOptions(
                  path: loginUrl,
                  method: 'GET',
                  headers: const <String, dynamic>{
                    'Accept': 'text/html,application/xhtml+xml',
                  },
                ),
                followRedirects: false,
              ),
            );

        // 已有有效 CASTGC 票根，服务端直接 302 派发业务 ST 票据
        if (!openLanded.path.contains(_loginPath)) {
          _log.debug(
            'cas.sso_reused',
            fields: <String, Object?>{
              'landingHost': openLanded.host,
              'landingPath': openLanded.path,
            },
          );
          return openLanded;
        }
        prefetchedFormRes = openRes;
      }

      if (!allowRetryAfterWait) {
        throw const CampusAuthError(
          '统一身份认证会话未就绪，请稍后重试',
          code: 'cas_sso_not_ready',
          stage: 'cas.opening',
        );
      }

      // 需要密码表单登录时：纯网页会话模式无法自动填密，直接引导网页补签
      if (!cred.hasPassword) {
        status.value = AuthStatus.credentialError;
        throw const CampusCredentialError(
          '网页认证会话已过期，请前往「统一身份认证 → 网页认证」重新补签',
          code: 'web_session_expired',
          stage: 'cas.opening',
        );
      }

      // 需要密码表单登录时加全局单飞锁（覆盖开表单 GET 到提交 POST，杜绝并发冲毁 JSESSIONID）
      final Future<void>? racingSubmit = _casSubmitInflight;
      if (racingSubmit != null) {
        await racingSubmit;
        return await _casAcquireLanding(
          serviceUrl,
          cred,
          allowRetryAfterWait: false,
        );
      }

      final Completer<void> gate = Completer<void>();
      unawaited(gate.future.catchError((Object _, StackTrace _) {}));
      _casSubmitInflight = gate.future;
      try {
        // 关键修复：若此前 CookieJar 残留失效 CASTGC / 冲突 SESSION，清理 authserver
        // 域 Cookie 后重新拉取干净表单再提交，彻底避免双 SESSION 触发 401 打爆验证码风控。
        final List<Cookie> staleCasCookies = await pool.cookieJar
            .loadForRequest(Uri.parse(loginUrl));
        final bool hadStaleTgc = staleCasCookies.any(
          (Cookie c) => c.name.toUpperCase() == 'CASTGC',
        );
        if (hadStaleTgc) {
          await pool.clearHostCookies(CampusHosts.authserver);
          prefetchedFormRes = null;
        }

        Response<dynamic> formRes;
        if (prefetchedFormRes != null) {
          formRes = prefetchedFormRes;
        } else {
          final (Response<dynamic> freshRes, Uri freshLanded) =
              await _followAuthOnlyRedirects(
                await pool.sendCampus(
                  RequestOptions(
                    path: loginUrl,
                    method: 'GET',
                    headers: const <String, dynamic>{
                      'Accept': 'text/html,application/xhtml+xml',
                    },
                  ),
                  followRedirects: false,
                ),
              );
          if (!freshLanded.path.contains(_loginPath)) {
            if (!gate.isCompleted) gate.complete();
            return freshLanded;
          }
          formRes = freshRes;
        }

        final String html = '${formRes.data}';
        if (isUnauthorizedServiceHtml(html)) {
          throw CampusAuthError(
            '该校内服务暂未授权当前统一身份认证回调',
            code: 'cas_service_unauthorized',
            stage: 'cas.opening',
            statusCode: formRes.statusCode,
          );
        }
        final CasFormParams? formParams = parseCasLoginForm(html);
        if (formRes.statusCode != 200 || formParams == null) {
          throw CampusAuthError(
            '统一身份认证页面异常或正在维护，请稍后重试',
            code: 'cas_form_missing',
            stage: 'cas.opening',
            statusCode: formRes.statusCode,
          );
        }

        final bool needCaptcha = await _checkNeedCaptcha(cred.studentId);
        if (needCaptcha) {
          throw const CampusAuthError(
            '统一身份认证触发验证码风控，请使用网页补签完成验证',
            code: 'captcha_required',
            stage: 'cas.captcha',
          );
        }

        final String encryptedPwd = WiseduCrypto.encryptPassword(
          cred.password,
          formParams.salt,
        );
        final Response<dynamic> postRes = await pool.sendCampus(
          RequestOptions(
            path: loginUrl,
            method: 'POST',
            data: <String, String>{
              'username': cred.studentId,
              'password': encryptedPwd,
              'captcha': '',
              'execution': formParams.execution,
              '_eventId': formParams.eventId,
              'cllt': formParams.cllt,
              'dllt': formParams.dllt,
              'rmShown': formParams.rmShown,
              'lt': formParams.lt,
            },
            contentType: Headers.formUrlEncodedContentType,
            headers: <String, dynamic>{
              'Origin': _authBase,
              'Referer': loginUrl,
              'Accept': 'text/html,application/xhtml+xml',
            },
          ),
          followRedirects: false,
        );

        if (!HttpPool.isRedirect(postRes.statusCode)) {
          _throwClassifiedCasFailure('${postRes.data}', postRes.statusCode);
        }

        final (_, Uri landed) = await _followAuthOnlyRedirects(postRes);
        if (landed.path.contains(_loginPath)) {
          throw const CampusAuthError(
            '统一身份认证提交后仍停留在登录页，请检查网络或使用网页补签',
            code: 'cas_returned_to_login',
            stage: 'cas.submit',
          );
        }
        _log.info(
          'cas.login.ok',
          fields: <String, Object?>{
            'landingHost': landed.host,
            'landingPath': landed.path,
          },
        );
        if (!gate.isCompleted) gate.complete();
        return landed;
      } catch (error, stackTrace) {
        if (!gate.isCompleted) gate.completeError(error, stackTrace);
        rethrow;
      } finally {
        if (!gate.isCompleted) gate.complete();
        if (identical(_casSubmitInflight, gate.future)) {
          _casSubmitInflight = null;
        }
      }
    } on DioException catch (err, st) {
      throw _wrapDioError(err, st, stage: 'cas');
    }
  }

  Future<(Response<dynamic>, Uri)> _followAuthOnlyRedirects(
    Response<dynamic> first,
  ) async {
    Response<dynamic> cur = first;
    for (int hop = 0; hop < HttpPool.maxRedirects; hop++) {
      if (!HttpPool.isRedirect(cur.statusCode)) {
        return (cur, cur.realUri);
      }
      final String? loc = cur.headers.value(HttpHeaders.locationHeader);
      if (loc == null || loc.isEmpty) {
        throw CampusAuthError(
          '认证跳转缺少目标地址',
          code: 'redirect_location_missing',
          stage: 'cas.redirect',
          statusCode: cur.statusCode,
        );
      }
      final Uri target = cur.realUri.resolve(loc.trim());
      final Uri restored = WebVpnCodec.instance.restoreUri(target);
      final bool isAuthHop =
          restored.host.toLowerCase() == CampusHosts.authserver.toLowerCase() &&
          restored.path.startsWith('/authserver/');
      if (!isAuthHop) {
        return (cur, target);
      }
      cur = await pool.sendCampus(
        RequestOptions(path: target.toString(), method: 'GET'),
        followRedirects: false,
      );
    }
    throw const CampusAuthError(
      '统一身份认证重定向次数过多，请稍后重试',
      code: 'redirect_limit_exceeded',
      stage: 'cas.redirect',
    );
  }

  Future<bool> _checkNeedCaptcha(String username) async {
    try {
      final int ts = DateTime.now().millisecondsSinceEpoch;
      final Response<dynamic> res = await pool.sendCampus(
        RequestOptions(
          path:
              '$_authBase$_checkCaptchaPath?username=${Uri.encodeQueryComponent(username)}&_=$ts',
          method: 'GET',
          headers: const <String, dynamic>{'X-Requested-With': 'XMLHttpRequest'},
        ),
      );
      final String raw = '${res.data}'.trim();
      if (raw == 'true') return true;
      if (raw == 'false' || raw.isEmpty) return false;
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded['isNeed'] == true || decoded['need'] == true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Never _throwClassifiedCasFailure(String body, int? statusCode) {
    final String lower = body.toLowerCase();
    if (body.contains('用户名或者密码有误') ||
        body.contains('用户名或密码错误') ||
        body.contains('密码错误') ||
        body.contains('账号被锁定') ||
        body.contains('冻结') ||
        statusCode == 401) {
      status.value = AuthStatus.credentialError;
      throw CampusCredentialError(
        '学号或统一身份认证密码错误（或账号已被锁定），请核对后重新绑定',
        code: 'invalid_credentials',
        stage: 'cas.submit',
        statusCode: statusCode,
      );
    }
    if (body.contains('验证码') ||
        lower.contains('captcha') ||
        body.contains('滑块') ||
        body.contains('动态码')) {
      throw CampusAuthError(
        '统一身份认证要求输入验证码，请点击网页补签',
        code: 'captcha_required',
        stage: 'cas.submit',
        statusCode: statusCode,
      );
    }
    throw CampusAuthError(
      '统一身份认证未通过（HTTP $statusCode），请稍后重试',
      code: 'cas_rejected',
      stage: 'cas.submit',
      statusCode: statusCode,
    );
  }

  static CampusNetworkError _wrapDioError(
    DioException err,
    StackTrace st, {
    required String stage,
  }) {
    final String msg = switch (err.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => '连接校园服务超时，请检查网络后重试',
      DioExceptionType.connectionError => '无法连接校园网络，请检查 Wi-Fi 或切换 WebVPN 模式',
      _ => '网络请求异常，请稍后重试',
    };
    return CampusNetworkError(
      msg,
      code: err.type.name,
      stage: stage,
      statusCode: err.response?.statusCode,
      cause: err,
      originalStackTrace: st,
    );
  }

  /// 构造保留 `:/` 的标准金智 CAS 登录地址。
  static String buildCasLoginUrl(String base, String service) {
    final String encoded = Uri.encodeComponent(service)
        .replaceAll('%3A', ':')
        .replaceAll('%2F', '/');
    return '$base$_loginPath?service=$encoded';
  }

  /// 判断 HTML 是否为 CAS 未授权服务页面。
  static bool isUnauthorizedServiceHtml(String html) {
    final String lower = html.toLowerCase();
    return html.contains('未认证服务') ||
        html.contains('未获授权') ||
        html.contains('应用程序未获授权') ||
        html.contains('不允许使用') ||
        lower.contains('not authorized to use cas');
  }

  static final RegExp _pwdFormRe = RegExp(
    r'''<form\b[^>]*\bid\s*=\s*["']pwdFromId["'][^>]*>[\s\S]*?</form>''',
    caseSensitive: false,
  );
  static const Set<String> _nonPasswordCllt = <String>{
    'qrLogin',
    'fidoLogin',
    'dynamicLogin',
  };

  /// 解析金智 CAS 登录页表单隐藏字段与加密盐。
  static CasFormParams? parseCasLoginForm(String html) {
    final String unescaped = html
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#x2F;', '/')
        .replaceAll('&amp;', '&');
    final String scope = _pwdFormRe.firstMatch(unescaped)?.group(0) ?? unescaped;
    final String? execution =
        _extractInput(scope, 'execution') ?? _extractInput(unescaped, 'execution');
    if (execution == null || execution.isEmpty) return null;

    final String salt =
        _extractInput(scope, 'pwdEncryptSalt') ??
        _extractInput(scope, 'pwdDefaultEncryptSalt') ??
        _extractInput(unescaped, 'pwdEncryptSalt') ??
        _extractInput(unescaped, 'pwdDefaultEncryptSalt') ??
        _extractJsVar(unescaped, 'pwdDefaultEncryptSalt') ??
        _extractJsVar(unescaped, 'pwdEncryptSalt') ??
        '';
    final String lt = _extractInput(scope, 'lt') ?? '';
    final String dllt = _extractInput(scope, 'dllt') ?? 'generalLogin';
    final String? rawCllt = _extractInput(scope, 'cllt');
    final String cllt =
        (rawCllt == null ||
            rawCllt.isEmpty ||
            _nonPasswordCllt.contains(rawCllt))
        ? 'userNameLogin'
        : rawCllt;
    final String eventId = _extractInput(scope, '_eventId') ?? 'submit';
    final String rmShown = _extractInput(scope, 'rmShown') ?? '1';

    return CasFormParams(
      execution: execution,
      salt: salt,
      lt: lt,
      dllt: dllt,
      cllt: cllt,
      eventId: eventId,
      rmShown: rmShown,
    );
  }

  static String? _extractInput(String html, String key) {
    final String esc = RegExp.escape(key);
    final List<RegExp> patterns = <RegExp>[
      RegExp(
        '''<input[^>]+(?:name|id)=["']$esc["'][^>]+value=["']([^"']*)["']''',
        caseSensitive: false,
      ),
      RegExp(
        '''<input[^>]+value=["']([^"']*)["'][^>]+(?:name|id)=["']$esc["']''',
        caseSensitive: false,
      ),
    ];
    for (final RegExp re in patterns) {
      final RegExpMatch? m = re.firstMatch(html);
      if (m != null) return m.group(1);
    }
    return null;
  }

  static String? _extractJsVar(String html, String varName) {
    final String esc = RegExp.escape(varName);
    return RegExp('''$esc\\s*=\\s*["']([^"']+)["']''')
        .firstMatch(html)
        ?.group(1);
  }
}
