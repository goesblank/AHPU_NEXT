import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/auth/auth_exceptions.dart';
import '../../core/auth/campus_services.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/storage/hot_cache.dart';
import 'second_class_models.dart';

/// 安徽工程大学第二课堂（`2ndc`）全原生业务控制器。
class SecondClassController extends ChangeNotifier {
  SecondClassController({
    AhpuAuthEngine? auth,
    HotCache? cache,
  }) : _auth = auth ?? AhpuAuthEngine.instance,
       _cache = cache ?? HotCache.instance;

  static final SecondClassController instance = SecondClassController();
  static final ScopedLogger _log = AppLog.logger('features.second_class');
  static const SecondClassContract _contract = SecondClassContract();

  static String get baseUrl => 'http://${CampusHosts.secondClass}';
  static Uri get webEntryUri => Uri.parse('$baseUrl/login_ahpu.jsp');

  final AhpuAuthEngine _auth;
  final HotCache _cache;

  SecondClassOverview? _overview;
  GraduationWarningConfig _warningConfig = const GraduationWarningConfig();
  List<SecondClassActivity> _squareActivities = <SecondClassActivity>[];
  List<SecondClassActivity> _myActivities = <SecondClassActivity>[];
  List<SecondClassApproval> _approvals = <SecondClassApproval>[];
  SecondClassChannel _channel = SecondClassChannel.latest;
  bool _loadingOverview = false;
  bool _loadingSquare = false;
  bool _loadingMine = false;
  String? _error;

  SecondClassOverview? get overview => _overview;
  GraduationWarningConfig get warningConfig => _warningConfig;
  List<SecondClassActivity> get squareActivities =>
      List<SecondClassActivity>.unmodifiable(_squareActivities);
  List<SecondClassActivity> get myActivities =>
      List<SecondClassActivity>.unmodifiable(_myActivities);
  List<SecondClassApproval> get approvals =>
      List<SecondClassApproval>.unmodifiable(_approvals);
  SecondClassChannel get channel => _channel;
  bool get loadingOverview => _loadingOverview;
  bool get loadingSquare => _loadingSquare;
  bool get loadingMine => _loadingMine;
  String? get error => _error;

  /// 从热缓存同步预热总览与自定义预警标准。
  void hydrateSync() {
    final Object? rawOverview = _cache.getSync<Object>(
      'second_class',
      'overview',
    );
    if (rawOverview is Map) {
      try {
        _overview = SecondClassOverview.fromJson(
          Map<String, dynamic>.from(rawOverview),
        );
      } catch (_) {}
    }
    final Object? rawCfg = _cache.getSync<Object>(
      'second_class',
      'warning_cfg',
    );
    if (rawCfg is Map) {
      try {
        _warningConfig = GraduationWarningConfig.fromJson(
          Map<String, dynamic>.from(rawCfg),
        );
      } catch (_) {}
    }
  }

  Future<void> updateWarningConfig(GraduationWarningConfig next) async {
    _warningConfig = next;
    notifyListeners();
    await _cache.put('second_class', 'warning_cfg', next.toJson());
  }

  /// 拉取学分总览、五育分布、通知与待审批数。
  Future<void> refreshOverview() async {
    if (_loadingOverview) return;
    _loadingOverview = true;
    _error = null;
    notifyListeners();

    try {
      final Object? detailRaw = await _send(
        path: '/userService/userDetail',
        method: 'POST',
        data: const <String, String>{'orgInfo': '2'},
        userIdParam: 'userId',
      );
      String majorLabel = '';
      int orgCount = 0;
      if (detailRaw is Map) {
        final String zy = '${detailRaw['zymc'] ?? detailRaw['zy'] ?? ''}'.trim();
        final String bj = '${detailRaw['bjmc'] ?? detailRaw['bj'] ?? ''}'.trim();
        majorLabel = <String>[
          if (zy.isNotEmpty) zy,
          if (bj.isNotEmpty) bj,
        ].join(' · ');
        final Object? orgs = detailRaw['orgList'] ?? detailRaw['zzlist'];
        if (orgs is List) orgCount = orgs.length;
      }

      final Object? creditsRaw = await _send(
        path: '/wxController/getXf',
        method: 'GET',
        userIdParam: 'openid',
      );
      final List<SecondClassCreditItem> items = parseCreditItems(creditsRaw);
      final Map<FiveEduCategory, double> byCat = <FiveEduCategory, double>{
        for (final FiveEduCategory c in FiveEduCategory.values) c: 0.0,
      };
      double totalHours = 0.0;
      for (final SecondClassCreditItem item in items) {
        totalHours += item.hours;
        final FiveEduCategory? cat = item.category;
        if (cat != null) {
          byCat[cat] = (byCat[cat] ?? 0.0) + item.hours;
        }
      }

      List<SecondClassNotice> notices = const <SecondClassNotice>[];
      try {
        final Object? msgRaw = await _send(
          path: '/wxController/messageList',
          method: 'GET',
          query: const <String, String>{'page': '0', 'rows': '10', 'isxt': '1'},
          userIdParam: 'openId',
        );
        if (msgRaw is Map && msgRaw['rows'] is List) {
          notices = <SecondClassNotice>[
            for (final Object? row in msgRaw['rows'] as List<dynamic>)
              if (row is Map)
                SecondClassNotice.fromServerJson(
                  Map<String, dynamic>.from(row),
                ),
          ];
        }
      } catch (_) {}

      int pendingApprovals = 0;
      try {
        await loadApprovals();
        pendingApprovals = _approvals.length;
      } catch (_) {}

      _overview = SecondClassOverview(
        majorLabel: majorLabel,
        orgCount: orgCount,
        totalHours: totalHours,
        byCategory: byCat,
        items: List<SecondClassCreditItem>.unmodifiable(items),
        notices: List<SecondClassNotice>.unmodifiable(notices),
        pendingApprovals: pendingApprovals,
        fetchedAt: DateTime.now(),
      );
      await _cache.put('second_class', 'overview', _overview!.toJson());
    } on CampusException catch (e, st) {
      _error = e.message;
      _log.warning(
        'overview.campus_error',
        fields: <String, Object?>{
          'code': e.code,
          'stage': e.stage,
          'status': e.statusCode,
        },
        error: e.cause ?? e,
        stackTrace: e.originalStackTrace ?? st,
      );
    } catch (error, stackTrace) {
      _error = '第二课堂数据同步失败，请稍后重试';
      _log.warning('overview.failed', error: error, stackTrace: stackTrace);
    } finally {
      _loadingOverview = false;
      notifyListeners();
    }
  }

  /// 触发服务端重算第二课堂成绩单学分。
  Future<void> recountScore() async {
    await _send(
      path: '/userService/countScore',
      method: 'GET',
      studentIdParam: 'xh',
    );
    await refreshOverview();
  }

  /// 加载活动广场指定榜单。
  Future<void> loadSquare({
    SecondClassChannel? channel,
    String? keyword,
  }) async {
    if (channel != null) _channel = channel;
    if (_loadingSquare) return;
    _loadingSquare = true;
    _error = null;
    notifyListeners();

    try {
      final Object? raw;
      if (keyword != null && keyword.trim().isNotEmpty) {
        raw = await _send(
          path: '/acinfoService/searchAcByName',
          method: 'POST',
          data: <String, String>{'hdmc': keyword.trim()},
          userIdParam: 'userId',
        );
      } else {
        final DateTime now = DateTime.now();
        final String edt = _channel == SecondClassChannel.enrolling
            ? '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
                '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:00'
            : '';
        raw = await _send(
          path: '/wxController/ActivityForStu',
          method: 'GET',
          query: <String, String>{
            'pageIndex': '0',
            'type': _channel.typeCode,
            'hdxs': '20',
            'edt': edt,
          },
          userIdParam: 'userId',
        );
      }
      _squareActivities = parseActivityList(raw);
    } on CampusException catch (e, st) {
      _error = e.message;
      _log.warning(
        'square.campus_error',
        fields: <String, Object?>{
          'code': e.code,
          'stage': e.stage,
          'status': e.statusCode,
        },
        error: e.cause ?? e,
        stackTrace: e.originalStackTrace ?? st,
      );
    } catch (e, st) {
      _error = '活动广场加载失败，请稍后重试';
      _log.warning('square.failed', error: e, stackTrace: st);
    } finally {
      _loadingSquare = false;
      notifyListeners();
    }
  }

  /// 加载我的活动列表。
  Future<void> loadMyActivities() async {
    if (_loadingMine) return;
    _loadingMine = true;
    notifyListeners();
    try {
      final Object? raw = await _send(
        path: '/acinfoService/MyActivity',
        method: 'GET',
        query: const <String, String>{'pageIndex': '0', 'hdxs': '30'},
        userIdParam: 'userId',
      );
      _myActivities = parseActivityList(raw);
    } catch (_) {
    } finally {
      _loadingMine = false;
      notifyListeners();
    }
  }

  /// 加载待审批事项列表。
  Future<void> loadApprovals() async {
    final Object? raw = await _send(
      path: '/wxController/flow',
      method: 'GET',
      query: const <String, String>{'pageIndex': '0', 'spzt': '0'},
      userIdParam: 'userId',
    );
    final List<SecondClassApproval> list = <SecondClassApproval>[];
    final List<dynamic> rows = raw is List
        ? raw
        : (raw is Map && raw['rows'] is List ? raw['rows'] as List<dynamic> : const <dynamic>[]);
    for (final Object? row in rows) {
      if (row is Map) {
        list.add(
          SecondClassApproval.fromServerJson(Map<String, dynamic>.from(row)),
        );
      }
    }
    _approvals = list;
  }

  /// 原生报名活动。
  Future<void> enrolActivity(String activityId) async {
    await _send(
      path: '/wxController/forEnrolAc',
      method: 'POST',
      data: <String, String>{'acid': activityId},
      userIdParam: 'userId',
    );
  }

  /// 原生取消报名。
  Future<void> cancelEnrol(String activityId) async {
    await _send(
      path: '/wxController/cancelEnrol',
      method: 'POST',
      data: <String, String>{'acid': activityId},
      userIdParam: 'userId',
    );
  }

  /// 提交 10 星活动评价。
  Future<void> submitEvaluation({
    required String activityId,
    required int score,
    required String comment,
  }) async {
    await _send(
      path: '/wxController/submitEvaluate',
      method: 'POST',
      data: <String, String>{
        'acid': activityId,
        'pf': '$score',
        'pjnr': comment,
      },
      userIdParam: 'userId',
    );
  }

  Future<Object?> _send({
    required String path,
    required String method,
    Map<String, String>? query,
    Map<String, dynamic>? data,
    String? userIdParam,
    String? studentIdParam,
  }) async {
    final Response<dynamic> res = await _auth.execute(
      _contract,
      () => RequestOptions(
        path: '$baseUrl$path',
        method: method,
        queryParameters: query ?? const <String, dynamic>{},
        data: data,
        contentType: method == 'POST'
            ? Headers.formUrlEncodedContentType
            : null,
        extra: <String, dynamic>{
          SecondClassContract.extraUserIdParam: ?userIdParam,
          SecondClassContract.extraStudentIdParam: ?studentIdParam,
        },
      ),
    );
    ServiceContract.requireOk(res, service: _contract.id, endpoint: path);
    final Object? raw = res.data;
    final Object? decoded = raw is String && raw.trim().isNotEmpty
        ? jsonDecode(raw)
        : raw;
    if (decoded is Map) {
      final String code = '${decoded['code'] ?? '200'}';
      if (code != '200' && code != '0' && code.isNotEmpty) {
        final String msg = '${decoded['msg'] ?? ''}'.trim();
        throw CampusServiceError(
          msg.isEmpty ? '第二课堂操作未成功（$code）' : msg,
          code: 'second_class_rejected',
        );
      }
      return decoded.containsKey('data') ? decoded['data'] : decoded;
    }
    return decoded;
  }

  static List<SecondClassCreditItem> parseCreditItems(Object? raw) {
    final List<dynamic> rows = raw is List
        ? raw
        : (raw is Map && raw['rows'] is List ? raw['rows'] as List<dynamic> : const <dynamic>[]);
    return <SecondClassCreditItem>[
      for (final Object? row in rows)
        if (row is Map)
          SecondClassCreditItem.fromJson(Map<String, dynamic>.from(row)),
    ];
  }

  static List<SecondClassActivity> parseActivityList(Object? raw) {
    final List<dynamic> rows = raw is List
        ? raw
        : (raw is Map && raw['rows'] is List
              ? raw['rows'] as List<dynamic>
              : (raw is Map && raw['list'] is List
                    ? raw['list'] as List<dynamic>
                    : const <dynamic>[]));
    return <SecondClassActivity>[
      for (final Object? row in rows)
        if (row is Map)
          SecondClassActivity.fromServerJson(Map<String, dynamic>.from(row)),
    ];
  }
}
