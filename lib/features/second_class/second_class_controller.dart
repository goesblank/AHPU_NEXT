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
/// 完整对齐实测 `2ndc` 全部 REST 接口：
/// - 学分总览、个人画像、基础/发展学时拆分、五育预警与官方学年/毕业双预警（`getStuYjsh`）；
/// - 活动广场（5 官方榜单 + 课程分类 + 搜索 + 分页加载更多）；
/// - 完整活动详情（含多档 `credit` 认定表、预计成果、15项活动属性、课表日程钉选、收藏、报名/退报）；
/// - 课程记录（报名名单按姓名/学号搜索、签到记录、成绩公示）、10星课程评价、审批中心与官方 PDF 成绩单。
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
  List<SecondClassSchedulePin> _pinnedEvents = <SecondClassSchedulePin>[];
  SecondClassWarningConfig _warningConfig = const SecondClassWarningConfig();
  bool _syncToTimetable = false;
  bool _loadingOverview = false;
  bool _loadingSquare = false;
  bool _loadingMoreSquare = false;
  bool _hasMoreSquare = true;
  int _squarePage = 0;
  SecondClassChannel _squareChannel = SecondClassChannel.latest;
  String _squareKeyword = '';
  String _squareTopic = '';
  bool _loadingMine = false;
  bool _loadingMoreMine = false;
  bool _hasMoreMine = false;
  int _myPage = 0;
  bool _myTeamMode = false;
  int _mineReqSeq = 0;
  bool _loadingApprovals = false;
  int _approvalsReqSeq = 0;
  bool _recounting = false;
  String? _overviewError;
  String? _squareError;
  String? _mineError;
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
  List<SecondClassSchedulePin> get pinnedEvents =>
      List<SecondClassSchedulePin>.unmodifiable(_pinnedEvents);
  SecondClassWarningConfig get warningConfig => _warningConfig;
  bool get syncToTimetable => _syncToTimetable;
  bool get loadingOverview => _loadingOverview;
  bool get loadingSquare => _loadingSquare;
  bool get loadingMoreSquare => _loadingMoreSquare;
  bool get hasMoreSquare => _hasMoreSquare;
  String get squareKeyword => _squareKeyword;
  bool get isSquareSearchMode => _squareKeyword.isNotEmpty;
  bool get loadingMine => _loadingMine;
  bool get loadingMoreMine => _loadingMoreMine;
  bool get hasMoreMine => _hasMoreMine;
  bool get loadingApprovals => _loadingApprovals;
  bool get recounting => _recounting;
  String? get overviewError => _overviewError;
  String? get squareError => _squareError;
  String? get mineError => _mineError;
  String? get error => _error;

  /// 从热缓存同步预热学分总览、预警配置与已钉选课表的二课日程。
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

    final Object? rawPins = _cache.getSync<Object>(
      'second_class',
      'pinned_events',
    );
    if (rawPins is List) {
      _pinnedEvents = <SecondClassSchedulePin>[
        for (final Object? p in rawPins)
          if (p is Map)
            SecondClassSchedulePin.fromJson(Map<String, dynamic>.from(p)),
      ];
    }
  }

  /// 更新自定义毕业与学期预警标准。
  Future<void> updateWarningConfig(SecondClassWarningConfig next) async {
    _warningConfig = next;
    notifyListeners();
    await _cache.put('second_class', 'warning_config', next.toJson());
  }

  /// 开关：是否将已报名/钉选二课活动在课表轻量展示（默认关闭，绝不破坏正课格）。
  Future<void> setSyncToTimetable(bool enabled) async {
    _syncToTimetable = enabled;
    notifyListeners();
    await _cache.put('second_class', 'sync_timetable', enabled);
  }

  /// 检查某条活动是否已加入课表日程。
  bool isPinnedToTimetable(String activityId) =>
      _pinnedEvents.any((SecondClassSchedulePin e) => e.id == activityId);

  /// 切换单条二课活动加入/移出课表日程（自动开启课表日程展示）。
  Future<bool> togglePinToTimetable(SecondClassActivity activity) async {
    if (activity.id.isEmpty) return false;
    final int idx = _pinnedEvents.indexWhere(
      (SecondClassSchedulePin e) => e.id == activity.id,
    );
    final bool added;
    if (idx >= 0) {
      _pinnedEvents = <SecondClassSchedulePin>[
        ..._pinnedEvents.sublist(0, idx),
        ..._pinnedEvents.sublist(idx + 1),
      ];
      added = false;
    } else {
      _pinnedEvents = <SecondClassSchedulePin>[
        ..._pinnedEvents,
        SecondClassSchedulePin(
          id: activity.id,
          title: activity.title,
          startTime: activity.startTime,
          endTime: activity.endTime,
          location: activity.location,
          category: activity.category?.shortLabel ?? activity.categoryName,
          isLongTerm: activity.isLongTerm,
        ),
      ];
      _syncToTimetable = true;
      added = true;
    }
    notifyListeners();
    await _cache.put(
      'second_class',
      'pinned_events',
      _pinnedEvents.map((SecondClassSchedulePin e) => e.toJson()).toList(),
    );
    await _cache.put('second_class', 'sync_timetable', _syncToTimetable);
    return added;
  }

  /// 刷新学分总览、个人画像、五育明细、系统通知、待办审批数与官方学年/毕业双预警。
  Future<void> refreshOverview() async {
    if (_loadingOverview) return;
    _loadingOverview = true;
    _overviewError = null;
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
        }
      } catch (e, st) {
        _log.warning('approvals.count_fallback', error: e, stackTrace: st);
      }

      final List<String> serverWarnings = <String>[];
      final List<SecondClassStageWarning> stageWarnings =
          <SecondClassStageWarning>[];
      try {
        final Object? warnRaw = await _send(
          path: '/userService/getStuYjsh',
          method: 'GET',
          userIdParam: 'openId',
        );
        if (warnRaw is List) {
          for (final Object? item in warnRaw) {
            if (item is! Map) continue;
            final String msg =
                '${item['REMARK'] ?? item['remark'] ?? item['YJNR'] ?? item['yjnr'] ?? item['BZ'] ?? ''}'
                    .trim();
            if (msg.isNotEmpty && msg != 'null') serverWarnings.add(msg);
            final int ruleType = int.tryParse('${item['TYPE'] ?? item['type'] ?? ''}') ?? 0;
            final Object? detailField = item['DETAIL'] ?? item['detail'];
            Object? decodedDetail = detailField;
            if (detailField is String && detailField.trim().startsWith('[')) {
              try {
                decodedDetail = jsonDecode(detailField);
              } catch (_) {}
            }
            if (decodedDetail is List) {
              for (final Object? seg in decodedDetail) {
                if (seg is Map) {
                  stageWarnings.add(
                    SecondClassStageWarning.fromJson(
                      Map<String, dynamic>.from(seg),
                      parentRuleName: msg == 'null' ? '' : msg,
                      parentRuleType: ruleType,
                    ),
                  );
                }
              }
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
        stageWarnings: List<SecondClassStageWarning>.unmodifiable(stageWarnings),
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
          'stageWarnings': stageWarnings.length,
        },
      );
    } on CampusException catch (e, st) {
      _overviewError = e.message;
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
      _overviewError = '第二课堂数据同步失败，请稍后重试';
      _error = _overviewError;
      _log.warning('overview.failed', error: error, stackTrace: stackTrace);
    } finally {
      _loadingOverview = false;
      notifyListeners();
    }
  }

  /// 触发服务端重算第二课堂成绩单学分，并刷新总览。
  Future<void> recountScore() async {
    if (_recounting) return;
    _recounting = true;
    notifyListeners();
    try {
      await _send(
        path: '/userService/countScore',
        method: 'GET',
        studentIdParam: 'xh',
      );
      await refreshOverview();
    } finally {
      _recounting = false;
      notifyListeners();
    }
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
            .where(
              (SecondClassTopic t) => t.value.isNotEmpty && t.label.isNotEmpty,
            )
            .toList(growable: false);
        notifyListeners();
      }
    } catch (e, st) {
      _log.warning('topics.failed', error: e, stackTrace: st);
    }
  }

  int _squareReqSeq = 0;

  /// 按活动开始时间（缺失则回退报名开始/结束时间）倒序排列，确保 2026 等最新活动置顶。
  static List<SecondClassActivity> sortActivitiesByNewest(
    List<SecondClassActivity> list,
  ) {
    final List<SecondClassActivity> copy = List<SecondClassActivity>.from(list);
    copy.sort((SecondClassActivity a, SecondClassActivity b) {
      final DateTime? ta =
          a.startDateTime ?? a.enrolStartDateTime ?? a.endDateTime;
      final DateTime? tb =
          b.startDateTime ?? b.enrolStartDateTime ?? b.endDateTime;
      if (ta != null && tb != null) {
        final int cmp = tb.compareTo(ta);
        if (cmp != 0) return cmp;
      } else if (ta != null) {
        return -1;
      } else if (tb != null) {
        return 1;
      }
      final bool aEnded = a.statusAt() == SecondClassActivityStatus.ended;
      final bool bEnded = b.statusAt() == SecondClassActivityStatus.ended;
      if (aEnded != bEnded) return aEnded ? 1 : -1;
      return 0;
    });
    return copy;
  }

  /// 合并重复活动条目（保留信息更完整的一条）。
  static SecondClassActivity _mergeActivity(
    SecondClassActivity a,
    SecondClassActivity b,
  ) {
    return SecondClassActivity(
      id: a.id.isNotEmpty ? a.id : b.id,
      title: a.title.isNotEmpty ? a.title : b.title,
      orgCode: a.orgCode.isNotEmpty ? a.orgCode : b.orgCode,
      organizer: a.organizer.isNotEmpty ? a.organizer : b.organizer,
      categoryName: a.categoryName.isNotEmpty ? a.categoryName : b.categoryName,
      level: a.level.isNotEmpty ? a.level : b.level,
      startTime: a.startTime.isNotEmpty ? a.startTime : b.startTime,
      endTime: a.endTime.isNotEmpty ? a.endTime : b.endTime,
      enrolStart: a.enrolStart.isNotEmpty ? a.enrolStart : b.enrolStart,
      enrolEnd: a.enrolEnd.isNotEmpty ? a.enrolEnd : b.enrolEnd,
      location: a.location.isNotEmpty ? a.location : b.location,
      campus: a.campus.isNotEmpty ? a.campus : b.campus,
      audience: a.audience.isNotEmpty ? a.audience : b.audience,
      statusCode: a.statusCode ?? b.statusCode,
      statusText: a.statusText.isNotEmpty ? a.statusText : b.statusText,
      hoursText: a.hoursText.isNotEmpty ? a.hoursText : b.hoursText,
      enrolledCount:
          a.enrolledCount > 0 ? a.enrolledCount : b.enrolledCount,
      capacity: a.capacity > 0 ? a.capacity : b.capacity,
      isEnrolled: (a.isEnrollmentRejected || b.isEnrollmentRejected)
          ? false
          : (a.isEnrolled || b.isEnrolled),
      enrolStatusText: a.enrolStatusText.isNotEmpty
          ? a.enrolStatusText
          : b.enrolStatusText,
      collected: a.collected || b.collected,
      canEvaluate: a.canEvaluate || b.canEvaluate,
      signType: a.signType.isNotEmpty ? a.signType : b.signType,
      signInLimit: a.signInLimit ?? b.signInLimit,
      activityForm: a.activityForm.isNotEmpty ? a.activityForm : b.activityForm,
      activityFormCode: a.activityFormCode ?? b.activityFormCode,
      courseTypeText: a.courseTypeText.isNotEmpty
          ? a.courseTypeText
          : b.courseTypeText,
      topicLabel: a.topicLabel.isNotEmpty ? a.topicLabel : b.topicLabel,
      requiredPoints: a.requiredPoints.isNotEmpty
          ? a.requiredPoints
          : b.requiredPoints,
      advisor: a.advisor.isNotEmpty ? a.advisor : b.advisor,
      initiators: a.initiators.isNotEmpty ? a.initiators : b.initiators,
      contact: a.contact.isNotEmpty ? a.contact : b.contact,
      contactPhone: a.contactPhone.isNotEmpty ? a.contactPhone : b.contactPhone,
      description: a.description.isNotEmpty ? a.description : b.description,
      expectedOutcome: a.expectedOutcome.isNotEmpty
          ? a.expectedOutcome
          : b.expectedOutcome,
      coverUrl: a.coverUrl.isNotEmpty ? a.coverUrl : b.coverUrl,
      requiresMaterial: a.requiresMaterial || b.requiresMaterial,
      canEnrollMessage: a.canEnrollMessage.isNotEmpty
          ? a.canEnrollMessage
          : b.canEnrollMessage,
      starRating: a.starRating > 0 ? a.starRating : b.starRating,
      creditTiers: a.creditTiers.isNotEmpty ? a.creditTiers : b.creditTiers,
      serverShowEligible: a.serverShowEligible ?? b.serverShowEligible,
    );
  }

  /// 活动详情页执行报名/取消/收藏后，同步回写广场与我的活动内存列表。
  void updateCachedActivity(SecondClassActivity updated) {
    if (updated.id.isEmpty) return;
    bool changed = false;
    final List<SecondClassActivity> nextSquare = _squareActivities
        .map((SecondClassActivity a) {
          if (a.id == updated.id) {
            changed = true;
            return updated;
          }
          return a;
        })
        .toList(growable: false);
    final List<SecondClassActivity> nextMine = _myActivities
        .map((SecondClassActivity a) {
          if (a.id == updated.id) {
            changed = true;
            return updated;
          }
          return a;
        })
        .toList(growable: false);
    if (changed) {
      _squareActivities = nextSquare;
      _myActivities = nextMine;
      notifyListeners();
    }
  }

  /// 加载活动广场首页（支持 5 个官方榜单、官方分类与关键词全校混合搜索，后发切换覆盖旧请求）。
  ///
  /// 搜索模式说明：学校 `searchAcByName` 接口仅匹配活动标题且可能按历史顺序返回旧活动（2024/2025），
  /// 因此首页检索时并行拉取 `searchAcByName` 前多页 + `ActivityForStu` 最新/正在报名列表本地全字段匹配
  /// （涵盖活动名、主办班级/社团、地点、面向组织等），合并去重后严格按开始时间倒序置顶展示。
  Future<void> loadSquare({
    SecondClassChannel channel = SecondClassChannel.latest,
    String keyword = '',
    String topicValue = '',
    int pageIndex = 0,
  }) async {
    final int reqSeq = ++_squareReqSeq;
    _loadingSquare = true;
    _loadingMoreSquare = false;
    _squareChannel = channel;
    _squareKeyword = keyword.trim();
    _squareTopic = topicValue.trim();
    _squarePage = pageIndex;
    _hasMoreSquare = true;
    _squareError = null;
    _error = null;
    notifyListeners();

    try {
      final ({List<SecondClassActivity> items, bool hasMore, int nextPage}) res =
          await _fetchSquareResult(
            channel: _squareChannel,
            keyword: _squareKeyword,
            topicValue: _squareTopic,
            pageIndex: pageIndex,
          );
      if (reqSeq != _squareReqSeq) return;
      _squareActivities = res.items;
      _squarePage = res.nextPage - 1;
      _hasMoreSquare = res.hasMore;
    } on CampusException catch (e, st) {
      if (reqSeq != _squareReqSeq) return;
      _squareError = e.message;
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
      if (reqSeq != _squareReqSeq) return;
      _squareError = '活动广场加载失败，请稍后重试';
      _error = _squareError;
      _log.warning('square.failed', error: e, stackTrace: st);
    } finally {
      if (reqSeq == _squareReqSeq) {
        _loadingSquare = false;
        notifyListeners();
      }
    }
  }

  /// 活动广场加载下一页并去重追加（带请求序号防串页，瞬时失败保留重试入口）。
  Future<void> loadMoreSquare() async {
    if (_loadingSquare || _loadingMoreSquare || !_hasMoreSquare) return;
    final int reqSeq = _squareReqSeq;
    final String kw = _squareKeyword;
    final String topic = _squareTopic;
    final SecondClassChannel ch = _squareChannel;
    final int nextPage = _squarePage + 1;
    _loadingMoreSquare = true;
    _squareError = null;
    notifyListeners();
    try {
      final List<SecondClassActivity> more = await _fetchSingleSquarePage(
        channel: ch,
        keyword: kw,
        topicValue: topic,
        pageIndex: nextPage,
      );
      if (reqSeq != _squareReqSeq) return;
      final Map<String, SecondClassActivity> byId =
          <String, SecondClassActivity>{
            for (final SecondClassActivity a in _squareActivities)
              if (a.id.isNotEmpty) a.id: a,
          };
      int addedCount = 0;
      for (final SecondClassActivity a in more) {
        if (a.id.isEmpty) continue;
        final SecondClassActivity? prev = byId[a.id];
        if (prev == null) {
          byId[a.id] = a;
          addedCount++;
        } else {
          byId[a.id] = _mergeActivity(prev, a);
        }
      }
      if (addedCount == 0) {
        _hasMoreSquare = false;
      } else {
        _squarePage = nextPage;
        final List<SecondClassActivity> merged = byId.values.toList(
          growable: false,
        );
        _squareActivities = (kw.isNotEmpty || topic.isNotEmpty)
            ? sortActivitiesByNewest(merged)
            : merged;
        _hasMoreSquare = more.length >= 10;
      }
    } on CampusException catch (e) {
      if (reqSeq != _squareReqSeq) return;
      _squareError = e.message;
      _error = e.message;
    } catch (_) {
      if (reqSeq != _squareReqSeq) return;
      _squareError = '加载更多活动失败，请点击重试';
      _error = _squareError;
    } finally {
      if (reqSeq == _squareReqSeq) {
        _loadingMoreSquare = false;
        notifyListeners();
      }
    }
  }

  Future<({List<SecondClassActivity> items, bool hasMore, int nextPage})>
  _fetchSquareResult({
    required SecondClassChannel channel,
    required String keyword,
    required String topicValue,
    required int pageIndex,
  }) async {
    if (keyword.isNotEmpty && pageIndex == 0) {
      final Future<({List<SecondClassActivity> items, bool hasMore, int nextPage})>
      serverSearchFuture = _fetchSearchAcByNameWindow(keyword);
      final Future<List<SecondClassActivity>> recentScanFuture =
          _scanRecentActivitiesForKeyword(keyword);
      final List<Object?> pair = await Future.wait<Object?>(<Future<Object?>>[
        serverSearchFuture.then<Object?>((v) => v, onError: (Object e) => e),
        recentScanFuture.then<Object?>((v) => v, onError: (Object e) => e),
      ]);

      final Object? serverRes = pair[0];
      final Object? recentRes = pair[1];
      if (serverRes
              is! ({
                List<SecondClassActivity> items,
                bool hasMore,
                int nextPage,
              }) &&
          recentRes is! List<SecondClassActivity>) {
        if (serverRes != null) throw serverRes;
        throw recentRes ??
            const CampusServiceError(
              '活动检索失败，请稍后重试',
              code: 'second_class_search_failed',
            );
      }

      final Map<String, SecondClassActivity> byId =
          <String, SecondClassActivity>{};
      void mergeList(List<SecondClassActivity> list) {
        for (final SecondClassActivity a in list) {
          if (a.id.isEmpty) continue;
          final SecondClassActivity? prev = byId[a.id];
          byId[a.id] = prev == null ? a : _mergeActivity(prev, a);
        }
      }

      if (recentRes is List<SecondClassActivity>) {
        mergeList(recentRes);
      } else if (recentRes != null) {
        _log.warning('square.search_recent_partial_failed', error: recentRes);
      }
      bool hasMore = false;
      int nextPage = 1;
      if (serverRes
          is ({List<SecondClassActivity> items, bool hasMore, int nextPage})) {
        mergeList(serverRes.items);
        hasMore = serverRes.hasMore;
        nextPage = serverRes.nextPage;
      } else if (serverRes != null) {
        _log.warning('square.search_server_partial_failed', error: serverRes);
      }

      return (
        items: sortActivitiesByNewest(byId.values.toList(growable: false)),
        hasMore: hasMore,
        nextPage: nextPage,
      );
    }

    if (topicValue.isNotEmpty) {
      final List<SecondClassActivity> list = await _fetchSingleSquarePage(
        channel: channel,
        keyword: keyword,
        topicValue: topicValue,
        pageIndex: pageIndex,
      );
      return (
        items: sortActivitiesByNewest(list),
        hasMore: list.length >= 10,
        nextPage: pageIndex + 1,
      );
    }

    if (channel == SecondClassChannel.eligible) {
      // 学校服务端 ActivityForStu?type=3 恒返回空数组，改为拉取「正在报名(type=2)」
      // 多页结果并按服务端为当前账号计算的 show=1 资格标志与名额状态精确筛选。
      final String edt = _formatEdt(DateTime.now());
      final List<SecondClassActivity> eligible = <SecondClassActivity>[];
      final Set<String> seen = <String>{};
      for (int pIdx = 0; pIdx < 4; pIdx++) {
        final Object? pageRaw = await _send(
          path: '/wxController/ActivityForStu',
          method: 'GET',
          query: <String, String>{
            'pageIndex': '$pIdx',
            'type': SecondClassChannel.enrolling.typeCode,
            'hdxs': '20',
            'edt': edt,
          },
          userIdParam: 'userId',
        );
        final List<SecondClassActivity> batch = parseActivityList(pageRaw);
        for (final SecondClassActivity a in batch) {
          if (a.id.isNotEmpty && seen.add(a.id) && a.isEligibleAt()) {
            eligible.add(a);
          }
        }
        if (batch.length < 20 || eligible.length >= 20) break;
      }
      if (eligible.length < 6) {
        final Object? latestRaw = await _send(
          path: '/wxController/ActivityForStu',
          method: 'GET',
          query: const <String, String>{
            'pageIndex': '0',
            'type': '0',
            'hdxs': '20',
            'edt': '',
          },
          userIdParam: 'userId',
        );
        for (final SecondClassActivity a in parseActivityList(latestRaw)) {
          if (a.id.isNotEmpty && seen.add(a.id) && a.isEligibleAt()) {
            eligible.add(a);
          }
        }
      }
      return (items: eligible, hasMore: false, nextPage: 1);
    }

    final List<SecondClassActivity> list = await _fetchSingleSquarePage(
      channel: channel,
      keyword: keyword,
      topicValue: topicValue,
      pageIndex: pageIndex,
    );
    return (
      items: list,
      hasMore: list.length >= 10,
      nextPage: pageIndex + 1,
    );
  }

  /// 连续拉取服务端 `searchAcByName` 多页（防止第 1 页全是 2024/2025 旧活动遮蔽 2026 新活动）。
  Future<({List<SecondClassActivity> items, bool hasMore, int nextPage})>
  _fetchSearchAcByNameWindow(String keyword) async {
    const int maxInitialPages = 4;
    final Map<String, SecondClassActivity> byId =
        <String, SecondClassActivity>{};
    bool hasMore = false;
    int pagesFetched = 0;

    for (int pIdx = 0; pIdx < maxInitialPages; pIdx++) {
      final List<SecondClassActivity> batch = await _fetchSingleSquarePage(
        channel: SecondClassChannel.latest,
        keyword: keyword,
        topicValue: '',
        pageIndex: pIdx,
      );
      pagesFetched = pIdx + 1;
      if (batch.isEmpty) {
        hasMore = false;
        break;
      }
      int added = 0;
      for (final SecondClassActivity a in batch) {
        if (a.id.isEmpty) continue;
        final SecondClassActivity? prev = byId[a.id];
        if (prev == null) {
          byId[a.id] = a;
          added++;
        } else {
          byId[a.id] = _mergeActivity(prev, a);
        }
      }
      if (added == 0 || batch.length < 10) {
        hasMore = false;
        break;
      }
      hasMore = true;
    }

    return (
      items: byId.values.toList(growable: false),
      hasMore: hasMore,
      nextPage: pagesFetched,
    );
  }

  /// 并行扫描「最新活动」前 4 页与「正在报名」前 2 页并做本地全字段匹配，
  /// 弥补服务端 `searchAcByName` 仅按标题匹配或遗漏最新班级/内部活动的缺陷。
  Future<List<SecondClassActivity>> _scanRecentActivitiesForKeyword(
    String keyword,
  ) async {
    final String edt = _formatEdt(DateTime.now());
    final Map<String, SecondClassActivity> matches =
        <String, SecondClassActivity>{};
    int succeeded = 0;
    Object? firstError;

    Future<List<SecondClassActivity>> safeFetch(
      Map<String, String> query,
    ) async {
      try {
        final Object? raw = await _send(
          path: '/wxController/ActivityForStu',
          method: 'GET',
          query: query,
          userIdParam: 'userId',
        );
        succeeded++;
        return parseActivityList(raw);
      } catch (e) {
        firstError ??= e;
        return const <SecondClassActivity>[];
      }
    }

    final List<Future<List<SecondClassActivity>>> tasks =
        <Future<List<SecondClassActivity>>>[
          for (int p = 0; p < 4; p++)
            safeFetch(<String, String>{
              'pageIndex': '$p',
              'type': SecondClassChannel.latest.typeCode,
              'hdxs': '20',
              'edt': '',
            }),
          for (int p = 0; p < 2; p++)
            safeFetch(<String, String>{
              'pageIndex': '$p',
              'type': SecondClassChannel.enrolling.typeCode,
              'hdxs': '20',
              'edt': edt,
            }),
        ];

    final List<List<SecondClassActivity>> results = await Future.wait(tasks);
    if (succeeded == 0 && firstError != null) {
      throw firstError!;
    }
    for (final List<SecondClassActivity> batch in results) {
      for (final SecondClassActivity a in batch) {
        if (a.id.isNotEmpty && a.matchesKeyword(keyword)) {
          final SecondClassActivity? prev = matches[a.id];
          matches[a.id] = prev == null ? a : _mergeActivity(prev, a);
        }
      }
    }
    return matches.values.toList(growable: false);
  }

  Future<List<SecondClassActivity>> _fetchSingleSquarePage({
    required SecondClassChannel channel,
    required String keyword,
    required String topicValue,
    required int pageIndex,
  }) async {
    final Object? raw;
    if (keyword.isNotEmpty) {
      raw = await _send(
        path: '/acinfoService/searchAcByName',
        method: 'POST',
        data: <String, dynamic>{
          'lb': '1',
          'page': '${pageIndex + 1}',
          'mk': '',
          'submk': '',
          'name': keyword,
        },
        userIdParam: 'userId',
      );
    } else if (topicValue.isNotEmpty) {
      raw = await _send(
        path: '/kcrepoController/getHdByKcnr',
        method: 'GET',
        query: <String, String>{
          'page': '${pageIndex + 1}',
          'rows': '30',
          'kcnr': topicValue,
        },
        userIdParam: 'userId',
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
    return parseActivityList(raw);
  }

  /// 加载我的活动首页（`POST /acinfoService/MyActivity`，`isTeam`: `0` 个人 / `1` 团队，带竞态保护）。
  Future<void> loadMyActivities({bool isTeam = false}) async {
    final int reqSeq = ++_mineReqSeq;
    _loadingMine = true;
    _loadingMoreMine = false;
    _myTeamMode = isTeam;
    _myPage = 0;
    _hasMoreMine = false;
    _mineError = null;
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
      if (reqSeq != _mineReqSeq) return;
      final List<SecondClassActivity> parsed = parseActivityList(raw);
      _myActivities = parsed;
      _hasMoreMine = parsed.length >= 10;
    } on CampusException catch (e, st) {
      if (reqSeq != _mineReqSeq) return;
      _mineError = e.message;
      _error = e.message;
      _log.warning(
        'mine.campus_error',
        fields: <String, Object?>{'code': e.code, 'status': e.statusCode},
        error: e.cause ?? e,
        stackTrace: e.originalStackTrace ?? st,
      );
    } catch (e, st) {
      if (reqSeq != _mineReqSeq) return;
      _mineError = '我的活动加载失败，请稍后重试';
      _error = _mineError;
      _log.warning('mine.failed', error: e, stackTrace: st);
    } finally {
      if (reqSeq == _mineReqSeq) {
        _loadingMine = false;
        notifyListeners();
      }
    }
  }

  /// 我的活动加载下一页并去重追加。
  Future<void> loadMoreMyActivities() async {
    if (_loadingMine || _loadingMoreMine || !_hasMoreMine) return;
    final int reqSeq = _mineReqSeq;
    final bool isTeam = _myTeamMode;
    final int nextPage = _myPage + 1;
    _loadingMoreMine = true;
    _mineError = null;
    notifyListeners();
    try {
      final Object? raw = await _send(
        path: '/acinfoService/MyActivity',
        method: 'POST',
        data: <String, dynamic>{
          'pageIndex': '$nextPage',
          'isTeam': isTeam ? '1' : '0',
        },
        userIdParam: 'userId',
      );
      if (reqSeq != _mineReqSeq) return;
      final List<SecondClassActivity> more = parseActivityList(raw);
      final Set<String> seen = <String>{
        for (final SecondClassActivity a in _myActivities)
          if (a.id.isNotEmpty) a.id,
      };
      final List<SecondClassActivity> added = more
          .where((SecondClassActivity a) => a.id.isNotEmpty && seen.add(a.id))
          .toList(growable: false);
      if (added.isEmpty) {
        _hasMoreMine = false;
      } else {
        _myPage = nextPage;
        _myActivities = <SecondClassActivity>[..._myActivities, ...added];
        _hasMoreMine = more.length >= 10;
      }
    } on CampusException catch (e) {
      if (reqSeq != _mineReqSeq) return;
      _mineError = e.message;
      _error = e.message;
    } catch (_) {
      if (reqSeq != _mineReqSeq) return;
      _mineError = '加载更多报名记录失败，请点击重试';
      _error = _mineError;
    } finally {
      if (reqSeq == _mineReqSeq) {
        _loadingMoreMine = false;
        notifyListeners();
      }
    }
  }

  /// 获取单条活动完整详情（`/wxController/getActivity`，合并 `data` 与 `data.ac`、多档 `credit` 与评价资格）。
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
    // 确保顶层 credit / target / zdls / fqr / bmclinfo / star / canEnroll 不被 inner 空值覆盖
    for (final String k in const <String>[
      'credit',
      'target',
      'zdls',
      'fqr',
      'bmclinfo',
      'star',
      'canEnroll',
      'SUBSCRIBE',
      'subscribe',
      'show',
      'SHOW',
    ]) {
      if (map[k] != null && (merged[k] == null || '${merged[k]}'.isEmpty)) {
        merged[k] = map[k];
      }
    }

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
    final SecondClassActivity parsed = SecondClassActivity.fromServerJson(
      merged,
    );
    return SecondClassActivity(
      id: parsed.id.isNotEmpty ? parsed.id : base.id,
      title: parsed.title.isNotEmpty ? parsed.title : base.title,
      orgCode: parsed.orgCode.isNotEmpty ? parsed.orgCode : base.orgCode,
      organizer: parsed.organizer.isNotEmpty ? parsed.organizer : base.organizer,
      categoryName: parsed.categoryName.isNotEmpty
          ? parsed.categoryName
          : base.categoryName,
      level: parsed.level.isNotEmpty ? parsed.level : base.level,
      startTime: parsed.startTime.isNotEmpty ? parsed.startTime : base.startTime,
      endTime: parsed.endTime.isNotEmpty ? parsed.endTime : base.endTime,
      enrolStart:
          parsed.enrolStart.isNotEmpty ? parsed.enrolStart : base.enrolStart,
      enrolEnd: parsed.enrolEnd.isNotEmpty ? parsed.enrolEnd : base.enrolEnd,
      location: parsed.location.isNotEmpty ? parsed.location : base.location,
      campus: parsed.campus.isNotEmpty ? parsed.campus : base.campus,
      audience: parsed.audience.isNotEmpty ? parsed.audience : base.audience,
      statusCode: parsed.statusCode ?? base.statusCode,
      statusText:
          parsed.statusText.isNotEmpty ? parsed.statusText : base.statusText,
      hoursText: parsed.hoursText.isNotEmpty ? parsed.hoursText : base.hoursText,
      enrolledCount:
          parsed.enrolledCount > 0 ? parsed.enrolledCount : base.enrolledCount,
      capacity: parsed.capacity > 0 ? parsed.capacity : base.capacity,
      isEnrolled: parsed.isEnrollmentRejected ? false : parsed.isEnrolled,
      enrolStatusText: parsed.enrolStatusText.isNotEmpty
          ? parsed.enrolStatusText
          : base.enrolStatusText,
      collected: parsed.collected,
      canEvaluate: parsed.canEvaluate || parsed.isEnrolled,
      signType: parsed.signType.isNotEmpty ? parsed.signType : base.signType,
      signInLimit: parsed.signInLimit ?? base.signInLimit,
      activityForm: parsed.activityForm.isNotEmpty
          ? parsed.activityForm
          : base.activityForm,
      activityFormCode: parsed.activityFormCode ?? base.activityFormCode,
      courseTypeText: parsed.courseTypeText.isNotEmpty
          ? parsed.courseTypeText
          : base.courseTypeText,
      topicLabel:
          parsed.topicLabel.isNotEmpty ? parsed.topicLabel : base.topicLabel,
      requiredPoints: parsed.requiredPoints.isNotEmpty
          ? parsed.requiredPoints
          : base.requiredPoints,
      advisor: parsed.advisor.isNotEmpty ? parsed.advisor : base.advisor,
      initiators:
          parsed.initiators.isNotEmpty ? parsed.initiators : base.initiators,
      contact: parsed.contact.isNotEmpty ? parsed.contact : base.contact,
      contactPhone: parsed.contactPhone.isNotEmpty
          ? parsed.contactPhone
          : base.contactPhone,
      description:
          parsed.description.isNotEmpty ? parsed.description : base.description,
      expectedOutcome: parsed.expectedOutcome.isNotEmpty
          ? parsed.expectedOutcome
          : base.expectedOutcome,
      coverUrl: parsed.coverUrl.isNotEmpty ? parsed.coverUrl : base.coverUrl,
      requiresMaterial: parsed.requiresMaterial || base.requiresMaterial,
      canEnrollMessage: parsed.canEnrollMessage.isNotEmpty
          ? parsed.canEnrollMessage
          : base.canEnrollMessage,
      starRating: parsed.starRating > 0 ? parsed.starRating : base.starRating,
      creditTiers:
          parsed.creditTiers.isNotEmpty ? parsed.creditTiers : base.creditTiers,
      serverShowEligible: parsed.serverShowEligible ?? base.serverShowEligible,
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
    final int mySeq = ++_approvalsReqSeq;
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
      if (mySeq != _approvalsReqSeq) return _approvals;
      _approvals = list;
      if (spzt == 0 &&
          _overview != null &&
          _overview!.pendingApprovals != list.length) {
        _overview = SecondClassOverview(
          profile: _overview!.profile,
          items: _overview!.items,
          notices: _overview!.notices,
          pendingApprovals: list.length,
          serverWarnings: _overview!.serverWarnings,
          stageWarnings: _overview!.stageWarnings,
          fetchedAt: _overview!.fetchedAt,
        );
      }
      return list;
    } finally {
      if (mySeq == _approvalsReqSeq) {
        _loadingApprovals = false;
        notifyListeners();
      }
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

  /// 脱敏展示学号（保留前 4 位与后 3 位）。
  static String maskStudentId(String raw) {
    final String s = raw.trim();
    if (s.length <= 6) return s;
    return '${s.substring(0, 4)}****${s.substring(s.length - 3)}';
  }

  /// 纯函数解析活动报名记录（`POST /acinfoService/getActivityEnrol`）。
  static SecondClassRecordsPage parseEnrolRecords(
    Object? raw, {
    int pageSize = 20,
  }) {
    if (raw is! List) return const SecondClassRecordsPage();
    final List<SecondClassActivityRecord> items = raw
        .whereType<Map<dynamic, dynamic>>()
        .map((Map<dynamic, dynamic> m) {
          final String name =
              '${m['VALUE'] ?? m['value'] ?? m['XM'] ?? m['xm'] ?? m['NAME'] ?? ''}'
                  .trim();
          final String descRaw =
              '${m['INLINEDESC'] ?? m['BJ'] ?? m['bj'] ?? m['XY'] ?? m['BMSJ'] ?? ''}'
                  .trim();
          final String desc = descRaw == 'null' ? '' : descRaw;
          final String sid =
              '${m['XH'] ?? m['xh'] ?? m['USERID'] ?? m['CYR'] ?? ''}'.trim();
          final String badge =
              '${m['SPZT'] ?? m['spzt'] ?? m['SPZTMC'] ?? m['spztmc'] ?? '已报名'}'
                  .trim();
          final String cleanSid = sid == 'null' ? '' : sid;
          return SecondClassActivityRecord(
            title: name.isEmpty ? '学生' : name,
            subtitle: desc,
            studentIdMasked: maskStudentId(cleanSid),
            rawStudentId: cleanSid,
            badge: badge == 'null' ? '已报名' : badge,
          );
        })
        .where((SecondClassActivityRecord r) => r.title.isNotEmpty)
        .toList(growable: false);
    return SecondClassRecordsPage(
      records: items,
      hasMore: items.length >= pageSize,
    );
  }

  /// 纯函数解析活动签到记录（`POST /acinfoService/getPersonQdJl`）。
  ///
  /// 服务端真实返回：`{"qdcs":1,"qddata":[{"CYRXM":"姓名","CYSJ":"签到时间","QTSJ":"签退时间","CYR":"学号","REMARK":null}]}`。
  static SecondClassRecordsPage parseSignInRecords(
    Object? raw, {
    int pageSize = 20,
  }) {
    int? myCount;
    Object? list = raw;
    if (raw is Map) {
      myCount = int.tryParse('${raw['qdcs'] ?? raw['QDCS'] ?? ''}');
      list = raw['qddata'] ?? raw['QDDATA'];
    }
    if (list is! List) {
      return SecondClassRecordsPage(mySignInCount: myCount);
    }
    final List<SecondClassActivityRecord> items = list
        .whereType<Map<dynamic, dynamic>>()
        .map((Map<dynamic, dynamic> m) {
          final String name =
              '${m['CYRXM'] ?? m['cyrxm'] ?? m['XM'] ?? m['xm'] ?? m['VALUE'] ?? ''}'
                  .trim();
          final String signIn =
              '${m['CYSJ'] ?? m['cysj'] ?? m['QDSJ'] ?? m['qdsj'] ?? m['TIME'] ?? ''}'
                  .replaceAll('null', '')
                  .trim();
          final String signOut = '${m['QTSJ'] ?? m['qtsj'] ?? ''}'
              .replaceAll('null', '')
              .trim();
          final String sid = '${m['CYR'] ?? m['cyr'] ?? m['XH'] ?? ''}'
              .replaceAll('null', '')
              .trim();
          final String remark = '${m['REMARK'] ?? m['remark'] ?? ''}'
              .replaceAll('null', '')
              .trim();
          final String mode = '${m['QDFS'] ?? m['qdfs'] ?? ''}'
              .replaceAll('null', '')
              .trim();

          String timeSummary = '';
          if (signIn.isNotEmpty && signOut.isNotEmpty && signOut != signIn) {
            final String shortOut = signOut.length > 11
                ? signOut.substring(11)
                : signOut;
            timeSummary = '签到 $signIn · 签退 $shortOut';
          } else if (signIn.isNotEmpty) {
            timeSummary = '签到 $signIn';
          } else if (signOut.isNotEmpty) {
            timeSummary = '签退 $signOut';
          }

          return SecondClassActivityRecord(
            title: name.isEmpty ? '签到成员' : name,
            subtitle: timeSummary,
            studentIdMasked: maskStudentId(sid),
            rawStudentId: sid,
            extraMeta: remark,
            badge: mode.isEmpty ? '已签到' : mode,
          );
        })
        .where(
          (SecondClassActivityRecord r) =>
              r.title.isNotEmpty || r.subtitle.isNotEmpty,
        )
        .toList(growable: false);
    return SecondClassRecordsPage(
      records: items,
      hasMore: items.length >= pageSize,
      mySignInCount: myCount,
    );
  }

  /// 纯函数解析活动成绩公示（`POST /acinfoService/getAcCj`）。
  static SecondClassRecordsPage parseGradeRecords(
    Object? raw, {
    int pageSize = 20,
  }) {
    if (raw is! List) return const SecondClassRecordsPage();
    final List<SecondClassActivityRecord> items = raw
        .whereType<Map<dynamic, dynamic>>()
        .map((Map<dynamic, dynamic> m) {
          final String name =
              '${m['XM'] ?? m['xm'] ?? m['VALUE'] ?? '公示项'}'.trim();
          final String award =
              '${m['JX'] ?? m['jx'] ?? m['NAME'] ?? ''}'
                  .replaceAll('null', '')
                  .trim();
          final double baseXs = double.tryParse('${m['XS'] ?? m['xs'] ?? ''}') ?? 0;
          final double devXs =
              double.tryParse('${m['FZXS'] ?? m['fzxs'] ?? ''}') ?? 0;
          final String allXs = '${m['ALLXS'] ?? ''}'.replaceAll('null', '').trim();
          String fmtNum(double v) =>
              v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
          String badge;
          if (baseXs > 0 && devXs > 0) {
            badge = '基础 ${fmtNum(baseXs)} + 发展 ${fmtNum(devXs)}';
          } else if (baseXs > 0) {
            badge = '${fmtNum(baseXs)} 学时';
          } else if (devXs > 0) {
            badge = '发展 ${fmtNum(devXs)} 学时';
          } else if (allXs.isNotEmpty) {
            badge = '$allXs 学时';
          } else {
            badge = '已公示';
          }
          return SecondClassActivityRecord(
            title: name.isEmpty ? '公示项' : name,
            subtitle: award,
            badge: badge,
          );
        })
        .toList(growable: false);
    return SecondClassRecordsPage(
      records: items,
      hasMore: items.length >= pageSize,
    );
  }

  /// 分页查询课程记录（`tab`: `0` 报名名单、`1` 签到记录、`2` 成绩公示；`page` 从 `0` 开始）。
  Future<SecondClassRecordsPage> fetchActivityRecordsPage({
    required String acid,
    required String orgCode,
    required int tab,
    int page = 0,
    String query = '',
  }) async {
    const int pageSize = 20;
    if (tab == 0) {
      final Object? raw = await _send(
        path: '/acinfoService/getActivityEnrol',
        method: 'POST',
        data: <String, dynamic>{
          'hdbh': acid,
          'pageIndex': '$page',
          'rows': '$pageSize',
          'xmxh': query.trim(),
        },
        userIdParam: 'userId',
      );
      return parseEnrolRecords(raw, pageSize: pageSize);
    }
    if (tab == 1) {
      final Object? raw = await _send(
        path: '/acinfoService/getPersonQdJl',
        method: 'POST',
        data: <String, dynamic>{
          'hdbh': acid,
          'page': '${page + 1}',
          'zzbh': orgCode,
        },
        userIdParam: 'userId',
      );
      return parseSignInRecords(raw, pageSize: pageSize);
    }
    final Object? raw = await _send(
      path: '/acinfoService/getAcCj',
      method: 'POST',
      data: <String, dynamic>{
        'hdbh': acid,
        'pageIndex': '$page',
        'rows': '$pageSize',
        'xmxh': query.trim(),
      },
      userIdParam: 'userId',
    );
    return parseGradeRecords(raw, pageSize: pageSize);
  }

  /// 智能检索课程记录：先透传服务端检索参数，若服务端忽略过滤条件则自动分页扫描并在本地精确筛选。
  Future<({
    List<SecondClassActivityRecord> matches,
    List<SecondClassActivityRecord> scannedAll,
    bool scannedComplete,
    int? mySignInCount,
  })> searchActivityRecords({
    required String acid,
    required String orgCode,
    required int tab,
    required String query,
    List<SecondClassActivityRecord> cachedRecords =
        const <SecondClassActivityRecord>[],
    bool cacheComplete = false,
    int maxPages = 25,
    void Function(int scannedCount)? onProgress,
  }) async {
    final String q = query.trim();
    if (q.isEmpty) {
      return (
        matches: cachedRecords,
        scannedAll: cachedRecords,
        scannedComplete: cacheComplete,
        mySignInCount: null,
      );
    }

    // 若本地已完整拉取该标签页记录，直接 0 延迟本地过滤
    if (cacheComplete && cachedRecords.isNotEmpty) {
      return (
        matches: cachedRecords
            .where((SecondClassActivityRecord r) => r.matchesQuery(q))
            .toList(growable: false),
        scannedAll: cachedRecords,
        scannedComplete: true,
        mySignInCount: null,
      );
    }

    // 1) 报名/成绩公示先尝试服务端 xmxh 过滤（同时检验服务端是否真正生效）
    if (tab != 1) {
      final SecondClassRecordsPage firstTry = await fetchActivityRecordsPage(
        acid: acid,
        orgCode: orgCode,
        tab: tab,
        page: 0,
        query: q,
      );
      final bool serverActuallyFiltered =
          firstTry.records.isEmpty ||
          firstTry.records.every(
            (SecondClassActivityRecord r) => r.matchesQuery(q),
          );
      if (serverActuallyFiltered) {
        return (
          matches: firstTry.records,
          scannedAll: cachedRecords,
          scannedComplete: cacheComplete,
          mySignInCount: firstTry.mySignInCount,
        );
      }
    }

    // 2) 服务端忽略 xmxh（或签到记录本身无搜索参数）→ 自动分页扫描全量并在本地匹配
    final List<SecondClassActivityRecord> all =
        List<SecondClassActivityRecord>.from(cachedRecords);
    final Set<String> seenKeys = <String>{
      for (final SecondClassActivityRecord r in all)
        '${r.title}::${r.subtitle}::${r.badge}::${r.rawStudentId}::${r.extraMeta}',
    };
    int? myCount;
    bool complete = cacheComplete;
    const int pageSize = 20;
    int nextPage = all.length ~/ pageSize;
    if (all.isNotEmpty && all.length % pageSize != 0) {
      complete = true;
    }

    while (!complete && nextPage < maxPages) {
      final SecondClassRecordsPage res = await fetchActivityRecordsPage(
        acid: acid,
        orgCode: orgCode,
        tab: tab,
        page: nextPage,
      );
      if (res.mySignInCount != null) {
        myCount = res.mySignInCount;
      }
      if (res.records.isEmpty) {
        complete = true;
        break;
      }
      int addedThisPage = 0;
      for (final SecondClassActivityRecord r in res.records) {
        final String key =
            '${r.title}::${r.subtitle}::${r.badge}::${r.rawStudentId}::${r.extraMeta}';
        if (seenKeys.add(key)) {
          all.add(r);
          addedThisPage++;
        }
      }
      if (addedThisPage == 0) {
        complete = true;
        break;
      }
      onProgress?.call(all.length);
      if (!res.hasMore) {
        complete = true;
        break;
      }
      nextPage++;
    }

    return (
      matches: all
          .where((SecondClassActivityRecord r) => r.matchesQuery(q))
          .toList(growable: false),
      scannedAll: all,
      scannedComplete: complete,
      mySignInCount: myCount,
    );
  }

  /// 查询课程记录首页（兼容旧调用方）。
  Future<List<SecondClassActivityRecord>> fetchActivityRecords({
    required String acid,
    required String orgCode,
    required int tab,
    String query = '',
  }) async {
    final SecondClassRecordsPage page = await fetchActivityRecordsPage(
      acid: acid,
      orgCode: orgCode,
      tab: tab,
      page: 0,
      query: query,
    );
    return page.records;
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
            .where(
              (SecondClassEvalTag t) => t.key.isNotEmpty && t.label.isNotEmpty,
            )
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
    final Uri baseUri = Uri.parse(baseUrl);
    final Uri resolved = rawStr.startsWith('http')
        ? Uri.parse(rawStr)
        : baseUri.resolve(rawStr);
    final String scheme = resolved.scheme.toLowerCase();
    final String host = resolved.host.toLowerCase();
    final String allowedHost = CampusHosts.secondClass.toLowerCase();
    if ((scheme != 'http' && scheme != 'https') ||
        (host != allowedHost && !host.endsWith('.$allowedHost'))) {
      throw const CampusServiceError(
        '成绩单下载链接异常，已安全拦截',
        code: 'transcript_url_invalid',
      );
    }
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
    if (bytes is! List<int> || bytes.length < 5) {
      throw const CampusServiceError('成绩单 PDF 文件为空', code: 'transcript_empty');
    }
    final bool isPdf =
        bytes[0] == 0x25 && // %
        bytes[1] == 0x50 && // P
        bytes[2] == 0x44 && // D
        bytes[3] == 0x46 && // F
        bytes[4] == 0x2D; // -
    if (!isPdf) {
      throw const CampusServiceError(
        '服务端返回的不是有效 PDF 成绩单文件',
        code: 'transcript_not_pdf',
      );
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
    final Object? decoded;
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        decoded = jsonDecode(raw);
      } on FormatException catch (e) {
        throw CampusServiceError(
          '第二课堂返回异常内容，请稍后重试',
          code: 'second_class_bad_json',
          stage: path,
          cause: e,
        );
      }
    } else {
      decoded = raw;
    }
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

  static List<SecondClassActivity> parseActivityList(Object? raw) {
    final List<dynamic> list = raw is List
        ? raw
        : (raw is Map && raw['rows'] is List
              ? raw['rows'] as List<dynamic>
              : (raw is Map && raw['list'] is List
                    ? raw['list'] as List<dynamic>
                    : (raw is Map && raw['records'] is List
                          ? raw['records'] as List<dynamic>
                          : const <dynamic>[])));
    return list
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (Map<dynamic, dynamic> m) =>
              SecondClassActivity.fromServerJson(Map<String, dynamic>.from(m)),
        )
        .where((SecondClassActivity a) => a.title.isNotEmpty)
        .toList(growable: false);
  }

  static String _formatEdt(DateTime dt) {
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${p2(dt.month)}-${p2(dt.day)} ${p2(dt.hour)}:${p2(dt.minute)}:00';
  }
}
