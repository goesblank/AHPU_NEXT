import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/auth/auth_exceptions.dart';
import '../../core/auth/campus_services.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/storage/hot_cache.dart';
import 'second_class_models.dart';

/// 安徽工程大学第二课堂（`2ndc`）全原生控制器。
///
/// 严格对齐实测 `2ndc` 全部 REST 接口：学分总览、五育预警、成绩单 PDF、
/// 活动广场（5 榜单 + 课程分类 + 搜索）、报名/退报/收藏、课程记录、评价与审批中心。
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

  final AhpuAuthEngine _auth;
  final HotCache _cache;

  SecondClassOverview? _overview;
  List<SecondClassActivity> _squareActivities = <SecondClassActivity>[];
  List<SecondClassActivity> _myActivities = <SecondClassActivity>[];
  List<SecondClassTopic> _topics = <SecondClassTopic>[];
  List<SecondClassApproval> _approvals = <SecondClassApproval>[];
  SecondClassWarningConfig _warningConfig = const SecondClassWarningConfig();
  bool _syncToTimetable = false;
  bool _loadingOverview = false;
  bool _loadingSquare = false;
  bool _loadingMine = false;
  bool _loadingApprovals = false;
  String? _error;

  SecondClassOverview? get overview => _overview;
  List<SecondClassActivity> get squareActivities =>
      List<SecondClassActivity>.unmodifiable(_squareActivities);
  List<SecondClassActivity> get myActivities =>
      List<SecondClassActivity>.unmodifiable(_myActivities);
  List<SecondClassTopic> get topics =>
      List<SecondClassTopic>.unmodifiable(_topics);
  List<SecondClassApproval> get approvals =>
      List<SecondClassApproval>.unmodifiable(_approvals);
  SecondClassWarningConfig get warningConfig => _warningConfig;
  bool get syncToTimetable => _syncToTimetable;
  bool get loadingOverview => _loadingOverview;
  bool get loadingSquare => _loadingSquare;
  bool get loadingMine => _loadingMine;
  bool get loadingApprovals => _loadingApprovals;
  String? get error => _error;

  /// 从热缓存同步预热学分总览与预警配置。
  void hydrateSync() {
    final Object? rawOv = _cache.getSync<Object>('second_class', 'overview');
    if (rawOv is Map) {
      try {
        _overview = SecondClassOverview.fromJson(
          Map<String, dynamic>.from(rawOv),
        );
      } catch (_) {}
    }
    final Object? rawCfg = _cache.getSync<Object>(
      'second_class',
      'warning_config',
    );
    if (rawCfg is Map) {
      try {
        _warningConfig = SecondClassWarningConfig.fromJson(
          Map<String, dynamic>.from(rawCfg),
        );
      } catch (_) {}
    }
    final bool? savedSync = _cache.getSync<bool>(
      'second_class',
      'sync_timetable',
    );
    if (savedSync != null) _syncToTimetable = savedSync;
  }

  /// 更新自定义毕业与学期预警标准。
  Future<void> updateWarningConfig(SecondClassWarningConfig next) async {
    _warningConfig = next;
    notifyListeners();
    await _cache.put('second_class', 'warning_config', next.toJson());
  }

  /// 开关：是否将已报名二课活动同步至课表（默认关闭，不破坏原课表）。
  Future<void> setSyncToTimetable(bool enabled) async {
    _syncToTimetable = enabled;
    notifyListeners();
    await _cache.put('second_class', 'sync_timetable', enabled);
  }

  /// 刷新学分总览、个人画像、五育明细、系统通知、待办审批数与官方预警。
  Future<void> refreshOverview() async {
    if (_loadingOverview) return;
    _loadingOverview = true;
    _error = null;
    notifyListeners();

    try {
      SecondClassProfile profile =
          _overview?.profile ?? const SecondClassProfile();
      final Object? detailRaw = await _send(
        path: '/userService/userDetail',
        method: 'POST',
        data: const <String, dynamic>{'orgInfo': '2'},
        userIdParam: 'userId',
      );
      if (detailRaw is Map) {
        profile = SecondClassProfile.fromJson(
          Map<String, dynamic>.from(detailRaw),
        );
      }

      final Object? xfRaw = await _send(
        path: '/wxController/getXf',
        method: 'GET',
        userIdParam: 'openid',
      );
      final List<SecondClassCreditItem> items = _parseCreditList(xfRaw);

      List<SecondClassNotice> notices =
          _overview?.notices ?? const <SecondClassNotice>[];
      try {
        final Object? msgRaw = await _send(
          path: '/wxController/messageList',
          method: 'GET',
          query: const <String, String>{'page': '0', 'rows': '15', 'isxt': '1'},
          userIdParam: 'openId',
        );
        notices = _parseNotices(msgRaw);
      } catch (e, st) {
        _log.warning('notices.fallback', error: e, stackTrace: st);
      }

      int pendingApprovals = 0;
      try {
        final Object? flowRaw = await _send(
          path: '/wxController/flow',
          method: 'GET',
          query: const <String, String>{'pageIndex': '0', 'spzt': '0'},
          userIdParam: 'openId',
        );
        if (flowRaw is List) {
          pendingApprovals = flowRaw.length;
          _approvals = flowRaw
              .whereType<Map<dynamic, dynamic>>()
              .map(
                (Map<dynamic, dynamic> m) => SecondClassApproval.fromServerJson(
                  Map<String, dynamic>.from(m),
                  fallbackStatus: 0,
                ),
              )
              .toList(growable: false);
        }
      } catch (e, st) {
        _log.warning('approvals.count_fallback', error: e, stackTrace: st);
      }

      final List<String> serverWarnings = <String>[];
      try {
        final Object? warnRaw = await _send(
          path: '/userService/getStuYjsh',
          method: 'GET',
          userIdParam: 'openId',
        );
        if (warnRaw is List) {
          for (final Object? item in warnRaw) {
            if (item is Map) {
              final String msg =
                  '${item['YJNR'] ?? item['yjnr'] ?? item['BZ'] ?? item['bz'] ?? ''}'
                      .trim();
              if (msg.isNotEmpty) serverWarnings.add(msg);
            }
          }
        }
      } catch (_) {}

      _overview = SecondClassOverview(
        profile: profile,
        items: List<SecondClassCreditItem>.unmodifiable(items),
        notices: List<SecondClassNotice>.unmodifiable(notices),
        pendingApprovals: pendingApprovals,
        serverWarnings: List<String>.unmodifiable(serverWarnings),
        fetchedAt: DateTime.now(),
      );
      await _cache.put('second_class', 'overview', _overview!.toJson());
      _log.info(
        'overview.refreshed',
        fields: <String, Object?>{
          'items': items.length,
          'totalHours': _overview!.totalHours,
          'notices': notices.length,
          'pendingApprovals': pendingApprovals,
        },
      );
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

  /// 触发服务端重算第二课堂成绩单学分，并刷新总览。
  Future<void> recountScore() async {
    await _send(
      path: '/userService/countScore',
      method: 'GET',
      studentIdParam: 'xh',
    );
    await refreshOverview();
  }

  /// 加载活动广场官方课程内容分类（`/CylEnumService/getKcnr?flag=1`）。
  Future<void> loadTopics() async {
    if (_topics.isNotEmpty) return;
    try {
      final Object? raw = await _send(
        path: '/CylEnumService/getKcnr',
        method: 'GET',
        query: const <String, String>{'flag': '1'},
      );
      if (raw is List) {
        _topics = raw
            .whereType<Map<dynamic, dynamic>>()
            .map(
              (Map<dynamic, dynamic> m) =>
                  SecondClassTopic.fromJson(Map<String, dynamic>.from(m)),
            )
            .where((SecondClassTopic t) => t.value.isNotEmpty && t.label.isNotEmpty)
            .toList(growable: false);
        notifyListeners();
      }
    } catch (e, st) {
      _log.warning('topics.failed', error: e, stackTrace: st);
    }
  }

  /// 加载活动广场（支持 5 个官方榜单、官方分类与关键词全校搜索）。
  Future<void> loadSquare({
    SecondClassChannel channel = SecondClassChannel.latest,
    String keyword = '',
    String topicValue = '',
    int pageIndex = 0,
  }) async {
    if (_loadingSquare) return;
    _loadingSquare = true;
    _error = null;
    notifyListeners();

    try {
      final Object? raw;
      if (keyword.trim().isNotEmpty) {
        raw = await _send(
          path: '/acinfoService/searchAcByName',
          method: 'POST',
          data: <String, dynamic>{
            'lb': '1',
            'page': '${pageIndex + 1}',
            'mk': '',
            'submk': '',
            'name': keyword.trim(),
          },
        );
      } else if (topicValue.trim().isNotEmpty) {
        raw = await _send(
          path: '/kcrepoController/getHdByKcnr',
          method: 'GET',
          query: <String, String>{
            'page': '${pageIndex + 1}',
            'rows': '30',
            'kcnr': topicValue.trim(),
          },
        );
      } else {
        final String edt = channel == SecondClassChannel.enrolling
            ? _formatEdt(DateTime.now())
            : '';
        raw = await _send(
          path: '/wxController/ActivityForStu',
          method: 'GET',
          query: <String, String>{
            'pageIndex': '$pageIndex',
            'type': channel.typeCode,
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

  /// 加载我的活动（`POST /acinfoService/MyActivity`，`isTeam`: `0` 个人 / `1` 团队）。
  Future<void> loadMyActivities({bool isTeam = false}) async {
    if (_loadingMine) return;
    _loadingMine = true;
    _error = null;
    notifyListeners();
    try {
      final Object? raw = await _send(
        path: '/acinfoService/MyActivity',
        method: 'POST',
        data: <String, dynamic>{
          'pageIndex': '0',
          'isTeam': isTeam ? '1' : '0',
        },
        userIdParam: 'userId',
      );
      _myActivities = parseActivityList(raw);
    } on CampusException catch (e, st) {
      _error = e.message;
      _log.warning(
        'mine.campus_error',
        fields: <String, Object?>{'code': e.code, 'status': e.statusCode},
        error: e.cause ?? e,
        stackTrace: e.originalStackTrace ?? st,
      );
    } catch (e, st) {
      _error = '我的活动加载失败，请稍后重试';
      _log.warning('mine.failed', error: e, stackTrace: st);
    } finally {
      _loadingMine = false;
      notifyListeners();
    }
  }

  /// 获取单条活动完整详情（`/wxController/getActivity`）。
  Future<SecondClassActivity> fetchActivityDetail(
    SecondClassActivity base,
  ) async {
    final Object? raw = await _send(
      path: '/wxController/getActivity',
      method: 'GET',
      query: <String, String>{'acid': base.id},
      userIdParam: 'openId',
    );
    if (raw is! Map) return base;
    final Map<String, dynamic> map = Map<String, dynamic>.from(raw);
    final Map<String, dynamic> inner = map['ac'] is Map
        ? Map<String, dynamic>.from(map['ac'] as Map)
        : map;
    final Map<String, dynamic> merged = <String, dynamic>{...map, ...inner};
    final String plainId = '${inner['ACIDS'] ?? inner['acids'] ?? ''}'.trim();
    merged['ACIDS'] = plainId.isNotEmpty ? plainId : base.id;

    final String mySid = _auth.credential.value?.studentId ?? '';
    final Object? members = map['member'];
    if (mySid.isNotEmpty && members is List) {
      for (final Object? entry in members) {
        if (entry is! Map) continue;
        if ('${entry['XH'] ?? entry['xh'] ?? ''}'.trim() != mySid) continue;
        final String spztm = '${entry['SPZTM'] ?? entry['spztm'] ?? ''}'.trim();
        if (spztm == '0') {
          merged['enrolled'] = true;
          merged['enrolStatusText'] = '报名审核中';
        } else if (spztm == '1') {
          merged['enrolled'] = true;
          merged['enrolStatusText'] = '报名通过';
          merged['canEvaluate'] = true;
        } else if (spztm == '2') {
          merged['enrolled'] = false;
          merged['enrolStatusText'] = '报名被拒';
        }
        break;
      }
    }
    final SecondClassActivity parsed = SecondClassActivity.fromServerJson(merged);
    return SecondClassActivity(
      id: parsed.id.isNotEmpty ? parsed.id : base.id,
      title: parsed.title.isNotEmpty ? parsed.title : base.title,
      orgCode: parsed.orgCode.isNotEmpty ? parsed.orgCode : base.orgCode,
      organizer: parsed.organizer.isNotEmpty ? parsed.organizer : base.organizer,
      categoryName:
          parsed.categoryName.isNotEmpty ? parsed.categoryName : base.categoryName,
      level: parsed.level.isNotEmpty ? parsed.level : base.level,
      startTime: parsed.startTime.isNotEmpty ? parsed.startTime : base.startTime,
      endTime: parsed.endTime.isNotEmpty ? parsed.endTime : base.endTime,
      enrolStart:
          parsed.enrolStart.isNotEmpty ? parsed.enrolStart : base.enrolStart,
      enrolEnd: parsed.enrolEnd.isNotEmpty ? parsed.enrolEnd : base.enrolEnd,
      location: parsed.location.isNotEmpty ? parsed.location : base.location,
      campus: parsed.campus.isNotEmpty ? parsed.campus : base.campus,
      audience: parsed.audience.isNotEmpty ? parsed.audience : base.audience,
      statusText:
          parsed.statusText.isNotEmpty ? parsed.statusText : base.statusText,
      hoursText: parsed.hoursText.isNotEmpty ? parsed.hoursText : base.hoursText,
      enrolledCount:
          parsed.enrolledCount > 0 ? parsed.enrolledCount : base.enrolledCount,
      capacity: parsed.capacity > 0 ? parsed.capacity : base.capacity,
      isEnrolled: parsed.isEnrolled || base.isEnrolled,
      enrolStatusText: parsed.enrolStatusText.isNotEmpty
          ? parsed.enrolStatusText
          : base.enrolStatusText,
      collected: parsed.collected,
      canEvaluate: parsed.canEvaluate || parsed.isEnrolled,
      signType: parsed.signType.isNotEmpty ? parsed.signType : base.signType,
      advisor: parsed.advisor.isNotEmpty ? parsed.advisor : base.advisor,
      description:
          parsed.description.isNotEmpty ? parsed.description : base.description,
      creditTiers:
          parsed.creditTiers.isNotEmpty ? parsed.creditTiers : base.creditTiers,
    );
  }

  /// 报名参加活动（`POST /wxController/forEnrolAc`）。
  Future<String> enrolActivity(String acid) async {
    final Object? res = await _send(
      path: '/wxController/forEnrolAc',
      method: 'POST',
      data: <String, dynamic>{'relativeID': acid},
      userIdParam: 'userno',
    );
    final String msg = '$res'.trim();
    return msg.isNotEmpty && msg != 'null' && msg != 'ok' ? msg : '报名成功';
  }

  /// 取消活动报名（`POST /wxController/cancelEnrol`）。
  Future<String> cancelEnrol(String acid) async {
    final Object? res = await _send(
      path: '/wxController/cancelEnrol',
      method: 'POST',
      data: <String, dynamic>{'hdbh': acid},
      userIdParam: 'openid',
    );
    final String msg = '$res'.trim();
    return msg.isNotEmpty && msg != 'null' ? msg : '已取消报名';
  }

  /// 收藏 / 取消收藏活动（`POST /hdinfo/subcribeHd`）。
  Future<void> toggleCollect(String acid, {required bool collect}) async {
    await _send(
      path: '/hdinfo/subcribeHd',
      method: 'POST',
      data: <String, dynamic>{'hdbh': acid, 'optype': collect ? '1' : '0'},
      userIdParam: 'openid',
    );
  }

  /// 加载审批列表（`spzt`: `0` 待办、`1` 已通过、`2` 未通过）。
  Future<List<SecondClassApproval>> loadApprovals({int spzt = 0}) async {
    _loadingApprovals = true;
    notifyListeners();
    try {
      final Object? raw = await _send(
        path: '/wxController/flow',
        method: 'GET',
        query: <String, String>{'pageIndex': '0', 'spzt': '$spzt'},
        userIdParam: 'openId',
      );
      final List<SecondClassApproval> list = raw is List
          ? raw
                .whereType<Map<dynamic, dynamic>>()
                .map(
                  (Map<dynamic, dynamic> m) =>
                      SecondClassApproval.fromServerJson(
                        Map<String, dynamic>.from(m),
                        fallbackStatus: spzt,
                      ),
                )
                .toList(growable: false)
          : const <SecondClassApproval>[];
      _approvals = list;
      return list;
    } finally {
      _loadingApprovals = false;
      notifyListeners();
    }
  }

  /// 提交审批结果（`status`: `1` 同意、`2` 退回）。
  Future<String> submitApproval({
    required SecondClassApproval item,
    required int status,
    required String advice,
  }) async {
    await _send(
      path: '/wxController/flow',
      method: 'POST',
      data: <String, dynamic>{
        'nodeId': item.nodeId,
        'status': '$status',
        'advice': advice.trim(),
        'type': '${item.apType}',
      },
      userIdParam: 'openId',
    );
    return status == 1 ? '已同意该审批' : '已退回该审批';
  }

  /// 查询课程记录（`tab`: `0` 报名名单、`1` 签到记录、`2` 成绩公示）。
  Future<List<SecondClassActivityRecord>> fetchActivityRecords({
    required String acid,
    required String orgCode,
    required int tab,
  }) async {
    if (tab == 0) {
      final Object? raw = await _send(
        path: '/acinfoService/getActivityEnrol',
        method: 'POST',
        data: <String, dynamic>{
          'hdbh': acid,
          'pageIndex': '0',
          'rows': '30',
          'xmxh': '',
        },
        userIdParam: 'userId',
      );
      if (raw is! List) return const <SecondClassActivityRecord>[];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (Map<dynamic, dynamic> m) => SecondClassActivityRecord(
              title: '${m['XM'] ?? m['xm'] ?? m['NAME'] ?? '学生'}'.trim(),
              subtitle: '${m['BJ'] ?? m['bj'] ?? m['XY'] ?? m['BMSJ'] ?? ''}'.trim(),
              badge: '${m['SPZTMC'] ?? m['spztmc'] ?? '已报名'}'.trim(),
            ),
          )
          .toList(growable: false);
    }
    if (tab == 1) {
      final Object? raw = await _send(
        path: '/acinfoService/getPersonQdJl',
        method: 'POST',
        data: <String, dynamic>{'hdbh': acid, 'page': '1', 'zzbh': orgCode},
        userIdParam: 'userId',
      );
      final Object? list = raw is Map ? raw['qddata'] : raw;
      if (list is! List) return const <SecondClassActivityRecord>[];
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (Map<dynamic, dynamic> m) => SecondClassActivityRecord(
              title: '${m['XM'] ?? m['xm'] ?? '签到记录'}'.trim(),
              subtitle: '${m['QDSJ'] ?? m['qdsj'] ?? m['TIME'] ?? ''}'.trim(),
              badge: '${m['QDFS'] ?? m['qdfs'] ?? '已签到'}'.trim(),
            ),
          )
          .toList(growable: false);
    }
    final Object? raw = await _send(
      path: '/acinfoService/getAcCj',
      method: 'POST',
      data: <String, dynamic>{
        'hdbh': acid,
        'pageIndex': '0',
        'rows': '30',
        'xmxh': '',
      },
      userIdParam: 'userId',
    );
    if (raw is! List) return const <SecondClassActivityRecord>[];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (Map<dynamic, dynamic> m) => SecondClassActivityRecord(
            title: '${m['XM'] ?? m['xm'] ?? '公示项'}'.trim(),
            subtitle: '${m['JX'] ?? m['jx'] ?? m['NAME'] ?? ''}'.trim(),
            badge: '${m['XS'] ?? m['xs'] ?? m['ALLXS'] ?? ''} 学时'.trim(),
          ),
        )
        .toList(growable: false);
  }

  /// 查询活动评价与评价标签。
  Future<({List<SecondClassEvaluation> items, List<SecondClassEvalTag> tags})>
  fetchEvaluationsAndTags(String acid) async {
    List<SecondClassEvaluation> items = const <SecondClassEvaluation>[];
    List<SecondClassEvalTag> tags = const <SecondClassEvalTag>[];
    try {
      final Object? raw = await _send(
        path: '/wxController/getAEvaluate',
        method: 'POST',
        data: <String, dynamic>{'acid': acid, 'type': '2'},
        userIdParam: 'openid',
      );
      if (raw is List) {
        items = raw
            .whereType<Map<dynamic, dynamic>>()
            .map(
              (Map<dynamic, dynamic> m) =>
                  SecondClassEvaluation.fromJson(Map<String, dynamic>.from(m)),
            )
            .where((SecondClassEvaluation e) => e.content.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {}
    try {
      final Object? rawTags = await _send(
        path: '/acinfoService/getPjBq',
        method: 'POST',
        data: const <String, dynamic>{},
        userIdParam: 'userId',
      );
      if (rawTags is List) {
        tags = rawTags
            .whereType<Map<dynamic, dynamic>>()
            .map(
              (Map<dynamic, dynamic> m) =>
                  SecondClassEvalTag.fromJson(Map<String, dynamic>.from(m)),
            )
            .where((SecondClassEvalTag t) => t.key.isNotEmpty && t.label.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {}
    return (items: items, tags: tags);
  }

  /// 提交课程评价（`POST /wxController/submitEvaluate`）。
  Future<void> submitEvaluation({
    required String acid,
    required int star,
    required String content,
    List<String> tagKeys = const <String>[],
  }) async {
    await _send(
      path: '/wxController/submitEvaluate',
      method: 'POST',
      data: <String, dynamic>{
        'acid': acid,
        'star': '$star',
        'evaluate': content.trim(),
        'bq': '',
        'pjbq': tagKeys.join(','),
      },
      userIdParam: 'openid',
    );
  }

  /// 获取系统通知完整正文（`GET /wxController/getMessageById`）。
  Future<String> fetchNoticeContent(SecondClassNotice notice) async {
    if (notice.content.isNotEmpty) return notice.content;
    final Object? raw = await _send(
      path: '/wxController/getMessageById',
      method: 'GET',
      query: <String, String>{'id': notice.id},
    );
    if (raw is Map) {
      final String body =
          '${raw['CONTENT'] ?? raw['content'] ?? raw['NR'] ?? raw['nr'] ?? ''}'
              .trim();
      return body.replaceAll(RegExp(r'<[^>]+>'), '').trim();
    }
    return '';
  }

  /// 导出官方第二课堂成绩单 PDF 至本地临时文件供分享/保存。
  Future<File> downloadOfficialTranscriptPdf({String email = ''}) async {
    final Object? rawUrl = await _send(
      path: '/userService/sendMail',
      method: 'POST',
      data: <String, dynamic>{'email': email.trim()},
      userIdParam: 'userId',
    );
    final String rawStr = '$rawUrl'.trim();
    if (rawStr.isEmpty || rawStr == 'null') {
      throw const CampusServiceError(
        '服务端暂未返回官方成绩单下载链接',
        code: 'transcript_url_empty',
      );
    }
    final Uri resolved = rawStr.startsWith('http')
        ? Uri.parse(rawStr)
        : Uri.parse(baseUrl).resolve(rawStr);
    final Response<dynamic> res = await _auth.execute(
      _contract,
      () => RequestOptions(
        path: resolved.toString(),
        method: 'GET',
        responseType: ResponseType.bytes,
      ),
    );
    ServiceContract.requireOk(
      res,
      service: _contract.id,
      endpoint: 'transcript.pdf',
    );
    final Object? bytes = res.data;
    if (bytes is! List<int> || bytes.isEmpty) {
      throw const CampusServiceError('成绩单 PDF 文件为空', code: 'transcript_empty');
    }
    final Directory dir = await getApplicationCacheDirectory();
    final File out = File(
      '${dir.path}${Platform.pathSeparator}ahpu-second-class-transcript.pdf',
    );
    await out.writeAsBytes(bytes, flush: true);
    return out;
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

  static List<SecondClassCreditItem> _parseCreditList(Object? raw) {
    final List<dynamic> list = raw is List
        ? raw
        : (raw is Map && raw['rows'] is List
              ? raw['rows'] as List<dynamic>
              : const <dynamic>[]);
    return list
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (Map<dynamic, dynamic> m) =>
              SecondClassCreditItem.fromJson(Map<String, dynamic>.from(m)),
        )
        .where((SecondClassCreditItem e) => e.title.isNotEmpty)
        .toList(growable: false);
  }

  static List<SecondClassNotice> _parseNotices(Object? raw) {
    final List<dynamic> list = raw is List
        ? raw
        : (raw is Map && raw['rows'] is List
              ? raw['rows'] as List<dynamic>
              : const <dynamic>[]);
    return list
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (Map<dynamic, dynamic> m) =>
              SecondClassNotice.fromServerJson(Map<String, dynamic>.from(m)),
        )
        .toList(growable: false);
  }

  /// 解析活动列表响应（支持直接 List 或 `{rows/list: [...]}`）。
  static List<SecondClassActivity> parseActivityList(Object? raw) {
    final List<dynamic> list = raw is List
        ? raw
        : (raw is Map
              ? (raw['rows'] ?? raw['list'] ?? const <dynamic>[])
                    as List<dynamic>
              : const <dynamic>[]);
    return list
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (Map<dynamic, dynamic> m) =>
              SecondClassActivity.fromServerJson(Map<String, dynamic>.from(m)),
        )
        .where((SecondClassActivity a) => a.title.isNotEmpty)
        .toList(growable: false);
  }

  static String _formatEdt(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')} '
      '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')}:00';
}
