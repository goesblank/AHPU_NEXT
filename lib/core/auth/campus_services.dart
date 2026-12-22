import 'dart:convert';

import 'package:dio/dio.dart';

import '../config/campus_config.dart';
import '../net/http_pool.dart';
import '../net/webvpn_codec.dart';
import 'auth_exceptions.dart';

/// 安徽工程大学全部校内系统的精确 CAS `service` 参数（逐字节匹配服务端校验）。
abstract final class CampusServiceUrl {
  static final String webvpn =
      'https://${CampusHosts.webvpn}:443/enclient/api/users/auth/cas/callback';
  static final String ehall = 'https://${CampusHosts.ehall}/login';
  static final String wxsmart =
      'http://${CampusHosts.wxsmart}/microcampus/api/usercas/wapLogin';
  static final String jwxt = 'http://${CampusHosts.jwxt}/ahpu/login.action';
  static final String secondClass =
      'http://${CampusHosts.secondClass}/login_ahpu.jsp';
  static final String library = 'https://${CampusHosts.library}/';
}

/// 校内子系统会话契约基类。
abstract class ServiceContract<TSession> {
  const ServiceContract();

  /// 唯一服务标识（用作单飞锁与会话缓存键）。
  String get id;

  /// CAS `service` 回调地址。
  String get casServiceUrl;

  /// 校外环境下是否需要先完成 Enlink WebVPN `:10443` 网关授权。
  bool get needsWebVpnOffCampus => true;

  /// 跟随 CAS 票据落地地址完成子系统会话建立。
  Future<TSession> establish(HttpPool pool, Uri casLandingUri);

  /// 每次业务请求前注入 Referer / 参数 / 令牌。
  void applyAuth(RequestOptions options, TSession session) {}

  /// 判定响应是否意味着该子系统会话已失效，需要重新建立。
  bool isExpired(Response<dynamic> response) => isGlobalExpired(response);

  /// 全局通用登录失效信号（401/403、重定向回 authserver 或登录页）。
  static bool isGlobalExpired(Response<dynamic> response) {
    final int status = response.statusCode ?? 0;
    if (status == 401 || status == 403) return true;
    final Uri restored = WebVpnCodec.instance.restoreUri(response.realUri);
    final String path = restored.path.toLowerCase();
    if (path.contains('/authserver/login') || path.contains('locallogin.action')) {
      return true;
    }
    if (WebVpnContract.isEnclientUri(response.realUri)) {
      return true;
    }
    return false;
  }

  /// 校验 HTTP 2xx 业务成功状态。
  static void requireOk(
    Response<dynamic> response, {
    required String service,
    required String endpoint,
  }) {
    final int status = response.statusCode ?? 0;
    if (status >= 200 && status < 300) return;
    throw CampusServiceError(
      '校园服务返回异常状态（HTTP $status），请稍后重试',
      code: 'http_status_rejected',
      stage: '$service:$endpoint',
      statusCode: status,
    );
  }
}

Map<String, dynamic>? _tryJsonMap(Object? raw) {
  Object? value = raw;
  if (value is String) {
    final String trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    try {
      value = jsonDecode(trimmed);
    } on FormatException {
      return null;
    }
  }
  return value is Map ? Map<String, dynamic>.from(value) : null;
}

/// Enlink WebVPN `:443 -> :10443` 代理网关契约。
class WebVpnContract extends ServiceContract<void> {
  const WebVpnContract();

  @override
  String get id => 'ahpu.webvpn';

  @override
  String get casServiceUrl => CampusServiceUrl.webvpn;

  @override
  bool get needsWebVpnOffCampus => false;

  static bool isEnclientUri(Uri uri) {
    final String path = uri.path.toLowerCase();
    return path == '/enclient' ||
        path.startsWith('/enclient/') ||
        path.contains('/enclient/');
  }

  static bool _isEnlinkProxied(Uri uri) {
    final String lower = uri.path.toLowerCase();
    return lower.startsWith('/http/') || lower.startsWith('/https/');
  }

  static bool isLandingFailed(Response<dynamic> response) {
    final int status = response.statusCode ?? 0;
    if (status >= 400) return true;
    final Uri restored = WebVpnCodec.instance.restoreUri(response.realUri);
    final String path = restored.path.toLowerCase();
    if (path.contains('/authserver/login') ||
        path.contains('locallogin.action') ||
        isEnclientUri(response.realUri)) {
      return true;
    }
    final Object? raw = response.data;
    if (raw is String) {
      final String lower = raw.toLowerCase();
      if (lower.contains('casloginform') ||
          lower.contains('pwdfromid') ||
          lower.contains('locallogin.action') ||
          (lower.contains('authserver/login') &&
              RegExp(r'''\bname\s*=\s*["']execution["']''').hasMatch(lower))) {
        return true;
      }
    }
    return false;
  }

  /// 校外首次经 WebVPN 访问子系统时，若落到 `/enclient/` 则自动触发 `:10443` 换票再落地。
  static Future<Response<dynamic>> landWithEnlinkFallback(
    HttpPool pool,
    Uri casLandingUri, {
    Map<String, dynamic>? headers,
  }) async {
    final Response<dynamic> landed = await pool.sendCampus(
      RequestOptions(
        path: casLandingUri.toString(),
        method: 'GET',
        headers: headers,
      ),
    );
    if (isEnclientUri(landed.realUri) && (landed.statusCode ?? 0) < 400) {
      final Uri proxied = pool.codec.rewriteUri(casLandingUri);
      final Response<dynamic> exchanged = await pool.sendCampus(
        RequestOptions(
          path: proxied.toString(),
          method: 'GET',
          headers: headers,
        ),
      );
      if (!isLandingFailed(exchanged)) return exchanged;
      throw CampusAuthError(
        '校园业务登录未完成，请稍后重试',
        code: 'service_establish_failed',
        stage: 'webvpn.fallback',
        statusCode: exchanged.statusCode,
      );
    }
    if (isLandingFailed(landed)) {
      throw CampusAuthError(
        '校园业务登录未完成，请稍后重试',
        code: 'service_establish_failed',
        stage: 'service.land',
        statusCode: landed.statusCode,
      );
    }
    return landed;
  }

  @override
  Future<void> establish(HttpPool pool, Uri casLandingUri) async {
    final Response<dynamic> landed = await pool.sendCampus(
      RequestOptions(path: casLandingUri.toString(), method: 'GET'),
    );
    if (!isEnclientUri(landed.realUri) && (landed.statusCode ?? 0) < 400) {
      return;
    }

    // 通过代理访问教务登录入口，驱动 :10443 完成 GUESTSESSIONID -> sso/login -> authorized 换票
    final Uri probeTarget = pool.codec.rewriteUri(
      Uri.parse('http://${CampusHosts.jwxt}/ahpu/login.action'),
    );
    Response<dynamic> res = await pool.sendCampus(
      RequestOptions(path: probeTarget.toString(), method: 'GET'),
      followRedirects: false,
    );

    bool authorized = false;
    bool ssoVisited = false;
    for (int hop = 0; hop < 8 && HttpPool.isRedirect(res.statusCode); hop++) {
      final String? loc = res.headers.value('location');
      if (loc == null || loc.isEmpty) break;
      final Uri next = res.realUri.resolve(loc.trim());
      final bool onVpn =
          next.host.toLowerCase() == pool.codec.webVpnHost.toLowerCase();

      if (onVpn && _isEnlinkProxied(next) && authorized) {
        return;
      }
      if (!onVpn) break;

      final String nextPath = next.path.toLowerCase();
      if (nextPath.contains('/enclient/api/users/sso/login')) {
        if (ssoVisited) break;
        ssoVisited = true;
      } else if (nextPath.contains('/engateway/api/sso/authorized')) {
        authorized = true;
      } else if (isEnclientUri(next)) {
        break;
      }

      res = await pool.sendCampus(
        RequestOptions(path: next.toString(), method: 'GET'),
        followRedirects: false,
      );
    }

    final int finalStatus = res.statusCode ?? 0;
    final Uri finalRestored = WebVpnCodec.instance.restoreUri(res.realUri);
    final String finalPath = finalRestored.path.toLowerCase();
    if (finalStatus >= 200 &&
        finalStatus < 300 &&
        !isEnclientUri(res.realUri) &&
        !finalPath.contains('/authserver/login')) {
      return;
    }
    throw CampusAuthError(
      '校外 WebVPN 网关换票失败，请稍后重试',
      code: 'webvpn_exchange_failed',
      stage: 'webvpn.exchange',
      statusCode: res.statusCode,
    );
  }
}

/// 融合门户会话契约。
class EhallContract extends ServiceContract<void> {
  const EhallContract();

  @override
  String get id => 'ahpu.ehall';

  @override
  String get casServiceUrl => CampusServiceUrl.ehall;

  @override
  Future<void> establish(HttpPool pool, Uri casLandingUri) async {
    await WebVpnContract.landWithEnlinkFallback(pool, casLandingUri);
  }
}

/// 树维教务管理系统（EAMS `/ahpu/*.action`）会话契约。
class JwxtContract extends ServiceContract<void> {
  const JwxtContract({
    this.moduleId = 'default',
    this.entryPath,
    this.refererPath,
  });

  final String moduleId;
  final String? entryPath;
  final String? refererPath;

  @override
  String get id => 'ahpu.jwxt';

  @override
  String get casServiceUrl => CampusServiceUrl.jwxt;

  @override
  Future<void> establish(HttpPool pool, Uri casLandingUri) async {
    await WebVpnContract.landWithEnlinkFallback(pool, casLandingUri);
  }

  @override
  void applyAuth(RequestOptions options, void session) {
    final String? ref = refererPath;
    if (ref != null && ref.isNotEmpty) {
      final String norm = ref.startsWith('/') ? ref : '/$ref';
      options.headers['Referer'] = 'http://${CampusHosts.jwxt}$norm';
    }
  }

  @override
  bool isExpired(Response<dynamic> response) {
    if (ServiceContract.isGlobalExpired(response)) return true;
    final Uri restored = WebVpnCodec.instance.restoreUri(response.realUri);
    final String path = restored.path.toLowerCase();
    if (path.endsWith('/ahpu/login.action') ||
        path.contains('locallogin.action') ||
        path.contains('login_slogin') ||
        WebVpnContract.isEnclientUri(response.realUri)) {
      return true;
    }
    final Object? raw = response.data;
    if (raw is String) {
      if (raw.trim().isEmpty) return true;
      if (raw.contains('pwdFromId') ||
          raw.contains('authserver/login') ||
          raw.contains('localLogin.action') ||
          (raw.contains('loginForm') && raw.contains('name="password"'))) {
        return true;
      }
    }
    return false;
  }
}

/// 第二课堂已建立会话信息。
class SecondClassSession {
  const SecondClassSession({
    required this.userId,
    this.studentId = '',
    this.name = '',
    this.unreadCount = 0,
    this.unapprovedCount = 0,
  });

  final String userId;
  final String studentId;
  final String name;
  final int unreadCount;
  final int unapprovedCount;
}

/// 安徽工程大学第二课堂（`2ndc`）会话契约。
class SecondClassContract extends ServiceContract<SecondClassSession> {
  const SecondClassContract();

  static const String extraUserIdParam = 'sc.userIdParam';
  static const String extraStudentIdParam = 'sc.studentIdParam';

  static const String mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  @override
  String get id => 'ahpu.second_class';

  @override
  String get casServiceUrl => CampusServiceUrl.secondClass;

  @override
  bool get needsWebVpnOffCampus => false;

  static String? extractYbUid(Response<dynamic> response) {
    final String? fromReal = _uidFromUri(response.realUri);
    if (fromReal != null) return fromReal;
    final String? loc = response.headers.value('location');
    if (loc != null && loc.trim().isNotEmpty) {
      final String? fromLoc = _uidFromUri(response.realUri.resolve(loc.trim()));
      if (fromLoc != null) return fromLoc;
    }
    for (final RedirectRecord hop in response.redirects.reversed) {
      final String? fromHop = _uidFromUri(hop.location);
      if (fromHop != null) return fromHop;
    }
    final Object? raw = response.data;
    if (raw is String && raw.isNotEmpty) {
      final RegExpMatch? m = RegExp(
        r'(?:yb_uid|openId|userid|userId)(?:\s*=\s*|%3D)([A-Za-z0-9_-]{8,})',
        caseSensitive: false,
      ).firstMatch(raw);
      final String? val = m?.group(1)?.trim();
      if (val != null && val.isNotEmpty && val != 'null') return val;
    }
    return null;
  }

  static List<Uri> extractJsRedirects(String html, Uri baseUri) {
    if (html.isEmpty) return const <Uri>[];
    final int fnIdx = html.indexOf('function login(');
    final String head = fnIdx > 0 ? html.substring(0, fnIdx) : html;
    final Set<String> seen = <String>{};
    final List<Uri> out = <Uri>[];

    void add(String? raw) {
      final String t = raw?.trim() ?? '';
      if (t.isEmpty ||
          t.startsWith('javascript:') ||
          t.contains('bindUserInfo')) {
        return;
      }
      final Uri? resolved = Uri.tryParse(t) != null
          ? baseUri.resolve(t)
          : null;
      if (resolved == null) return;
      if (resolved.scheme != 'http' && resolved.scheme != 'https') return;
      if (seen.add(resolved.toString())) out.add(resolved);
    }

    final RegExpMatch? defBranch = RegExp(
      r'''else\s*\{\s*if\s*\(\s*true\s*==\s*true\s*\)\s*\{\s*(?:window\.)?location(?:\.href)?\s*=\s*['"]([^'"]+)['"]''',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(head);
    add(defBranch?.group(1));

    final RegExp general = RegExp(
      r'''(?:window\.)?location(?:\.href)?\s*=\s*['"]([^'"]+)['"]\s*;|location\.replace\(\s*['"]([^'"]+)['"]\s*\)''',
      caseSensitive: false,
    );
    for (final RegExpMatch m in general.allMatches(head)) {
      add(m.group(1) ?? m.group(2));
    }
    return out;
  }

  static String? _uidFromUri(Uri uri) {
    final String? direct =
        uri.queryParameters['yb_uid'] ?? uri.queryParameters['openId'];
    if (direct != null && direct.trim().isNotEmpty && direct != 'null') {
      return direct.trim();
    }
    final int qIdx = uri.fragment.indexOf('?');
    if (qIdx >= 0 && qIdx + 1 < uri.fragment.length) {
      try {
        final Map<String, String> params = Uri.splitQueryString(
          uri.fragment.substring(qIdx + 1),
        );
        final String? frag = params['yb_uid'] ?? params['openId'];
        if (frag != null && frag.trim().isNotEmpty && frag != 'null') {
          return frag.trim();
        }
      } on ArgumentError {
        // 忽略畸形 percent-encoding 的 fragment
      }
    }
    return null;
  }

  @override
  Future<SecondClassSession> establish(HttpPool pool, Uri casLandingUri) async {
    final Map<String, dynamic> mobileHeaders = <String, dynamic>{
      'User-Agent': mobileUserAgent,
    };
    final Response<dynamic> landed = await WebVpnContract.landWithEnlinkFallback(
      pool,
      casLandingUri,
      headers: mobileHeaders,
    );

    String uid = extractYbUid(landed) ?? '';
    if (uid.isEmpty && landed.data is String) {
      String html = landed.data as String;
      Uri base = landed.realUri;
      for (int hop = 0; hop < 2 && uid.isEmpty; hop++) {
        final List<Uri> candidates = extractJsRedirects(html, base);
        if (candidates.isEmpty) break;
        Uri? nextFetch;
        for (final Uri u in candidates) {
          final String? direct = _uidFromUri(u);
          if (direct != null && direct.isNotEmpty) {
            uid = direct;
            break;
          }
          nextFetch ??= u;
        }
        if (uid.isNotEmpty || nextFetch == null) break;
        final Response<dynamic> followed = await pool.sendCampus(
          RequestOptions(
            path: nextFetch.toString(),
            method: 'GET',
            headers: mobileHeaders,
          ),
        );
        uid = extractYbUid(followed) ?? '';
        if (uid.isEmpty && followed.data is String) {
          html = followed.data as String;
          base = followed.realUri;
        } else {
          break;
        }
      }
    }

    if (uid.isEmpty) {
      throw CampusAuthError(
        '第二课堂未返回有效用户标识，请稍后重试',
        code: 'second_class_uid_missing',
        stage: 'second_class.establish',
        statusCode: landed.statusCode,
      );
    }

    final Response<dynamic> bindRes = await pool.sendCampus(
      RequestOptions(
        path: Uri.http(
          CampusHosts.secondClass,
          '/wxController/isUserBind',
          <String, String>{
            'userno': '',
            'userId': uid,
            'verify_request': '',
          },
        ).toString(),
        method: 'GET',
        headers: <String, dynamic>{
          ...mobileHeaders,
          'Referer': 'http://${CampusHosts.secondClass}/yb/',
        },
      ),
    );
    final Map<String, dynamic>? body = _tryJsonMap(bindRes.data);
    final Object? data = body?['data'];
    if (body == null || '${body['code']}' != '200' || data is! Map) {
      throw CampusAuthError(
        '第二课堂会话校验失败，请稍后重试',
        code: 'second_class_bind_failed',
        stage: 'second_class.establish',
        statusCode: bindRes.statusCode,
      );
    }
    final String resolvedUid = '${data['userId'] ?? ''}'.trim().isNotEmpty
        ? '${data['userId']}'.trim()
        : uid;
    final int unread = int.tryParse('${data['unread'] ?? ''}') ?? 0;
    final int unapproved = int.tryParse('${data['unapprova'] ?? ''}') ?? 0;
    return SecondClassSession(
      userId: resolvedUid,
      studentId: '${data['xh'] ?? ''}'.trim(),
      name: '${data['xm'] ?? ''}'.trim(),
      unreadCount: unread < 0 ? 0 : unread,
      unapprovedCount: unapproved < 0 ? 0 : unapproved,
    );
  }

  @override
  void applyAuth(RequestOptions options, SecondClassSession session) {
    options.headers['Referer'] = 'http://${CampusHosts.secondClass}/yb/';
    options.headers['Origin'] = 'http://${CampusHosts.secondClass}';
    final Object? userParam = options.extra[extraUserIdParam];
    if (userParam is String && userParam.isNotEmpty) {
      _injectParam(options, userParam, session.userId);
    }
    final Object? sidParam = options.extra[extraStudentIdParam];
    if (sidParam is String &&
        sidParam.isNotEmpty &&
        session.studentId.isNotEmpty) {
      _injectParam(options, sidParam, session.studentId);
    }
  }

  static void _injectParam(RequestOptions options, String key, String value) {
    if (options.method.toUpperCase() == 'GET') {
      options.queryParameters = <String, dynamic>{
        ...options.queryParameters,
        key: value,
      };
    } else if (options.data is Map) {
      options.data = <String, dynamic>{
        ...Map<String, dynamic>.from(options.data as Map),
        key: value,
      };
    } else if (options.data == null) {
      options.data = <String, dynamic>{key: value};
    } else {
      options.queryParameters = <String, dynamic>{
        ...options.queryParameters,
        key: value,
      };
    }
  }

  @override
  bool isExpired(Response<dynamic> response) {
    if (ServiceContract.isGlobalExpired(response)) return true;
    final String path = response.realUri.path.toLowerCase();
    if (path.endsWith('/login_ahpu.jsp')) return true;
    final Object? raw = response.data;
    if (raw is String) {
      final String t = raw.trim().toLowerCase();
      if (t.isEmpty) return true;
      if ((t.startsWith('<!doctype') || t.startsWith('<html')) &&
          (t.contains('pwdfromid') ||
              t.contains('authserver/login') ||
              t.contains('login_ahpu.jsp') ||
              t.contains('用户登录'))) {
        return true;
      }
    }
    final Map<String, dynamic>? body = _tryJsonMap(raw);
    if (body == null) return false;
    final String code = '${body['code'] ?? ''}';
    if (code == '401' || code == '403') return true;
    if (code != '200') {
      final String msg = '${body['msg'] ?? ''}'.toLowerCase();
      return msg.contains('未登录') ||
          msg.contains('登录超时') ||
          msg.contains('重新登录') ||
          msg.contains('unauthorized');
    }
    return false;
  }
}

/// 微校园服务大厅（`wxsmart`）会话契约，内置校外 `wxy` 跳板主机还原保护。
class WxsmartContract extends ServiceContract<void> {
  const WxsmartContract();

  @override
  String get id => 'ahpu.wxsmart';

  @override
  String get casServiceUrl => CampusServiceUrl.wxsmart;

  /// 将校外 CAS 改写的 `wxy` 落地地址还原为 `http://<wxsmart>` 并保留 `ticket`。
  static Uri normalizeLandingUri(Uri uri) {
    final String host = uri.host.toLowerCase();
    if (host == CampusHosts.wxy.toLowerCase() &&
        host != CampusHosts.wxsmart.toLowerCase()) {
      return Uri(
        scheme: 'http',
        host: CampusHosts.wxsmart,
        path: uri.path,
        query: uri.hasQuery ? uri.query : null,
        fragment: uri.hasFragment ? uri.fragment : null,
      );
    }
    return uri;
  }

  @override
  Future<void> establish(HttpPool pool, Uri casLandingUri) async {
    final Uri target = normalizeLandingUri(casLandingUri);
    await WebVpnContract.landWithEnlinkFallback(pool, target);
  }

  @override
  bool isExpired(Response<dynamic> response) {
    if (ServiceContract.isGlobalExpired(response)) return true;
    final Uri restored = WebVpnCodec.instance.restoreUri(response.realUri);
    final String path = restored.path.toLowerCase();
    if (path.contains('/usercas/waplogin') ||
        WebVpnContract.isEnclientUri(response.realUri)) {
      return true;
    }
    final Map<String, dynamic>? body = _tryJsonMap(response.data);
    return '${body?['code'] ?? ''}' == '2020';
  }
}
