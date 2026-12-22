import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/auth_exceptions.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/net/http_pool.dart';
import '../../core/storage/hot_cache.dart';
import 'electricity_models.dart';

/// 宿舍电费状态与新中新 `:8063` 协议控制器（余额单位：元）。
class ElectricityController extends ChangeNotifier {
  ElectricityController({
    HttpPool? pool,
    HotCache? cache,
  }) : _pool = pool ?? HttpPool.instance,
       _cache = cache ?? HotCache.instance;

  static final ElectricityController instance = ElectricityController();
  static final ScopedLogger _log = AppLog.logger('features.electricity');

  static Uri get tsmApiUri =>
      Uri.parse('http://${CampusHosts.tysf}:8063/web/Common/Tsm.html');
  static Uri get checkEleUri =>
      Uri.parse('http://${CampusHosts.tysf}:8063/web/common/checkEle.html');
  static Uri get cardPortalUri =>
      Uri.parse('http://${CampusHosts.tysf}:8053/');
  static Uri get cardToElecUri =>
      Uri.parse('http://${CampusHosts.tysf}:8053/PPage/ComePage?flowID=177');

  final HttpPool _pool;
  final HotCache _cache;

  ElecRoom? _room;
  List<ElecRecord> _history = <ElecRecord>[];
  String _cardAccount = '';
  bool _loading = false;
  int _reqSeq = 0;
  bool _needsAuth = false;
  String? _error;

  ElecRoom? get room => _room;
  List<ElecRecord> get history => List<ElecRecord>.unmodifiable(_history);
  ElecRecord? get latest => _history.isEmpty ? null : _history.last;
  bool get loading => _loading;
  bool get needsAuth => _needsAuth;
  String? get error => _error;

  /// 启动期从热缓存同步恢复房间与电费历史记录。
  void hydrateSync() {
    final Object? rawRoom = _cache.getSync<Object>('electricity', 'room');
    if (rawRoom is Map) {
      try {
        _room = ElecRoom.fromJson(Map<String, dynamic>.from(rawRoom));
      } catch (_) {}
    }
    final String? savedAcc = _cache.getSync<String>('electricity', 'account');
    if (savedAcc != null) _cardAccount = savedAcc;

    final Object? rawHist = _cache.getSync<Object>('electricity', 'history');
    if (rawHist is List) {
      final List<ElecRecord> parsed = <ElecRecord>[];
      for (final Object? item in rawHist) {
        if (item is Map) {
          try {
            parsed.add(ElecRecord.fromJson(Map<String, dynamic>.from(item)));
          } catch (_) {}
        }
      }
      parsed.sort(
        (ElecRecord a, ElecRecord b) => a.recordedAt.compareTo(b.recordedAt),
      );
      _history = parsed;
    }
  }

  /// 保存或更换绑定宿舍，并立即刷新一次电费余额。
  Future<void> setRoom(ElecRoom nextRoom) async {
    final bool changed =
        _room?.building.name != nextRoom.building.name ||
        _room?.building.value != nextRoom.building.value ||
        _room?.roomNo != nextRoom.roomNo;
    _room = nextRoom;
    _reqSeq++;
    if (changed) {
      _history = <ElecRecord>[];
      await _cache.put('electricity', 'history', const <Object>[]);
    }
    await _cache.put('electricity', 'room', nextRoom.toJson());
    notifyListeners();
    await refresh(force: true);
  }

  /// 从一卡通 WebView 授权页同步 Cookie 与新中新内部 `account` 编号。
  Future<void> saveAuthorizedSession({
    required String cookieString,
    String? cardAccount,
  }) async {
    if (cookieString.trim().isNotEmpty) {
      final List<Cookie> cookies = <Cookie>[];
      for (final String part in cookieString.split(';')) {
        final int eq = part.indexOf('=');
        if (eq <= 0) continue;
        final String name = part.substring(0, eq).trim();
        final String val = part.substring(eq + 1).trim();
        if (name.isEmpty) continue;
        cookies.add(Cookie(name, val)..path = '/');
      }
      if (cookies.isNotEmpty) {
        await _pool.cookieJar.saveFromResponse(checkEleUri, cookies);
        await _pool.cookieJar.saveFromResponse(tsmApiUri, cookies);
      }
    }
    if (cardAccount != null && cardAccount.trim().isNotEmpty) {
      _cardAccount = cardAccount.trim();
      await _cache.put('electricity', 'account', _cardAccount);
    }
    _log.info(
      'electricity.auth_synced',
      fields: <String, Object?>{
        'hasJsessionId': cookieString.toUpperCase().contains('JSESSIONID='),
        'hasAccount': _cardAccount.isNotEmpty,
      },
    );
    _needsAuth = false;
    _error = null;
    notifyListeners();
    if (_room != null) {
      await refresh();
    }
  }

  /// 刷新当前绑定宿舍的电费余额（元）并记录至 30 天本地趋势。
  Future<void> refresh({bool force = false}) async {
    final ElecRoom? target = _room;
    if (target == null || (_loading && !force)) return;

    final int mySeq = ++_reqSeq;
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      String account = _cardAccount;
      if (account.isEmpty) {
        final String? discovered = await _discoverCardAccount();
        if (mySeq != _reqSeq) return;
        if (discovered != null && discovered.isNotEmpty) {
          account = discovered;
          _cardAccount = discovered;
          await _cache.put('electricity', 'account', discovered);
        }
      }

      final double balance = await _queryRoomBalance(target, account: account);
      if (mySeq != _reqSeq) return;
      final ElecRecord record = ElecRecord(
        balanceYuan: balance,
        recordedAt: DateTime.now(),
      );
      _appendRecord(record);
      _needsAuth = false;
      await _cache.put(
        'electricity',
        'history',
        _history.map((ElecRecord e) => e.toJson()).toList(growable: false),
      );
      _log.info('electricity.refreshed');
    } on CampusAuthError catch (e, st) {
      if (mySeq != _reqSeq) return;
      _needsAuth = true;
      _error = e.message;
      _log.warning(
        'electricity.auth_required',
        fields: <String, Object?>{'code': e.code, 'status': e.statusCode},
        error: e,
        stackTrace: st,
      );
    } on CampusException catch (e, st) {
      if (mySeq != _reqSeq) return;
      _error = e.message;
      _log.warning(
        'electricity.campus_error',
        fields: <String, Object?>{
          'code': e.code,
          'stage': e.stage,
          'status': e.statusCode,
        },
        error: e.cause ?? e,
        stackTrace: e.originalStackTrace ?? st,
      );
    } catch (error, stackTrace) {
      if (mySeq != _reqSeq) return;
      _error = '宿舍电费查询失败，请检查网络或重新授权一卡通';
      _log.warning(
        'electricity.refresh_failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      if (mySeq == _reqSeq) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  void _appendRecord(ElecRecord next) {
    // 5 分钟内重复采样直接替换（排除时钟回拨导致的负差值），保留最多 90 天采样点
    if (_history.isNotEmpty) {
      final Duration diff = next.recordedAt.difference(_history.last.recordedAt);
      if (diff.inMinutes >= 0 && diff.inMinutes < 5) {
        _history[_history.length - 1] = next;
      } else {
        _history.add(next);
      }
    } else {
      _history.add(next);
    }
    final DateTime cutoff = DateTime.now().subtract(const Duration(days: 90));
    _history.removeWhere((ElecRecord r) => r.recordedAt.isBefore(cutoff));
  }

  Future<double> _queryRoomBalance(
    ElecRoom room, {
    required String account,
  }) async {
    final Response<dynamic> res = await _pool.sendCampus(
      RequestOptions(
        path: tsmApiUri.toString(),
        method: 'POST',
        data: buildRoomInfoForm(room, account: account),
        contentType: Headers.formUrlEncodedContentType,
        headers: <String, dynamic>{
          'Accept': 'application/json, text/javascript, */*; q=0.01',
          'X-Requested-With': 'XMLHttpRequest',
          'Origin': 'http://${CampusHosts.tysf}:8063',
          'Referer': checkEleUri.toString(),
        },
      ),
      followRedirects: false,
    );
    return parseRoomInfoResponse(res.data, statusCode: res.statusCode);
  }

  Future<String?> _discoverCardAccount() async {
    try {
      final Response<dynamic> res = await _pool.sendCampus(
        RequestOptions(path: checkEleUri.toString(), method: 'GET'),
        followRedirects: false,
      );
      if ((res.statusCode ?? 0) >= 200 && (res.statusCode ?? 0) < 300) {
        return extractCardAccount('${res.data ?? ''}');
      }
    } catch (_) {}
    return null;
  }

  /// 构造安工程新中新 `synjones.onecard.query.elec.roominfo` 表单参数。
  static Map<String, String> buildRoomInfoForm(
    ElecRoom room, {
    String account = '',
  }) {
    final Map<String, Object?> payload = <String, Object?>{
      'query_elec_roominfo': <String, Object?>{
        'aid': AhpuDormCatalog.aid,
        'account': account,
        'room': <String, String>{'roomid': room.roomNo, 'room': room.roomNo},
        'floor': const <String, String>{'floorid': '', 'floor': ''},
        'area': <String, String>{
          'area': room.campus.value,
          'areaname': room.campus.name,
        },
        'building': <String, String>{
          'buildingid': room.building.value,
          'building': room.building.name,
        },
      },
    };
    return <String, String>{
      'jsondata': jsonEncode(payload),
      'funname': 'synjones.onecard.query.elec.roominfo',
      'json': 'true',
    };
  }

  /// 从 `checkEle.html` 源码中提取新中新内部 `account` 编号。
  static String? extractCardAccount(String raw) {
    if (raw.trim().isEmpty) return null;
    final List<RegExp> patterns = <RegExp>[
      RegExp(r'"account"\s*:\s*"(\d{4,12})"'),
      RegExp(r"account\s*[:=]\s*['\x22](\d{4,12})['\x22]"),
      RegExp(
        r'''<(?:input|option)\b[^>]*(?:id|name)\s*=\s*["'][^"']*account[^"']*["'][^>]*value\s*=\s*["'](\d{4,12})["']''',
        caseSensitive: false,
      ),
    ];
    for (final RegExp re in patterns) {
      final String? val = re.firstMatch(raw)?.group(1)?.trim();
      if (val != null && val.isNotEmpty) return val;
    }
    return null;
  }

  /// 解析新中新 `query_elec_roominfo` 响应为余额（元）。
  static double parseRoomInfoResponse(Object? raw, {int? statusCode}) {
    if (statusCode != null &&
        (statusCode == 301 ||
            statusCode == 302 ||
            statusCode == 401 ||
            statusCode == 403)) {
      throw const CampusAuthError(
        '请先完成「一卡通电控授权」后再查询宿舍电费',
        code: 'elec_session_required',
        stage: 'tysf.balance',
      );
    }
    final String text = '${raw ?? ''}'.trim();
    final String lower = text.toLowerCase();
    if (text.isEmpty ||
        text.contains('系统异常') ||
        lower.startsWith('<!doctype') ||
        lower.startsWith('<html')) {
      throw const CampusAuthError(
        '一卡通电控会话未登录或已过期，请点击授权',
        code: 'elec_session_required',
        stage: 'tysf.balance',
      );
    }
    final Object? decoded;
    try {
      decoded = raw is String ? jsonDecode(raw) : raw;
    } on FormatException {
      throw const CampusServiceError(
        '电费接口返回格式异常',
        code: 'tysf_json_invalid',
      );
    }
    if (decoded is! Map || decoded['query_elec_roominfo'] is! Map) {
      throw const CampusAuthError(
        '请先完成「一卡通电控授权」后再查询宿舍电费',
        code: 'elec_session_required',
      );
    }
    final Map<dynamic, dynamic> info =
        decoded['query_elec_roominfo'] as Map<dynamic, dynamic>;
    final String retcode = '${info['retcode'] ?? ''}';
    final String errmsg = '${info['errmsg'] ?? ''}'.trim();
    if (retcode != '0') {
      if (retcode == '60037' ||
          errmsg.contains('登录') ||
          errmsg.contains('会话') ||
          errmsg.contains('帐户不存在') ||
          errmsg.contains('账户不存在')) {
        throw const CampusAuthError(
          '一卡通电控会话或账号未就绪，请重新授权',
          code: 'elec_session_required',
        );
      }
      throw CampusServiceError(
        errmsg.isEmpty ? '无法获取该宿舍电费信息，请核对楼栋和房间号' : '电费查询失败：$errmsg',
        code: 'elec_query_failed',
      );
    }

    final RegExpMatch? primary = RegExp(
      r'(?:剩余)?(?:电量|电费|金额|余额)\s*[:：]?\s*(-?\d+(?:\.\d+)?)',
    ).firstMatch(errmsg);
    final RegExpMatch? fallback =
        primary ?? RegExp(r'(-?\d+(?:\.\d+)?)').firstMatch(errmsg);
    final double? parsed = double.tryParse(fallback?.group(1) ?? '');
    if (parsed == null) {
      throw const CampusServiceError(
        '电费接口未返回有效余额数值',
        code: 'balance_missing',
      );
    }
    return parsed;
  }
}
