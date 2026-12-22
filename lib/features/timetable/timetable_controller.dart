import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/auth/auth_exceptions.dart';
import '../../core/auth/campus_services.dart';
import '../../core/calendar/ahpu_calendar.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/native/native_bridge.dart';
import '../../core/storage/hot_cache.dart';
import 'eams_parser.dart';
import 'timetable_models.dart';

/// 12 节次完整课表与考试控制器。
///
/// 覆盖：SWR 首帧直出、树维 EAMS 多学期同步与限流退避、多时段课程精准编辑与单周删除、
/// 整天调课映射、同步/本地变动日志、官方教务课表一键无损恢复、JSON/ICS 导入导出、
/// 外观/首页/小组件全量配置及原生上课/次日提醒下发。
class TimetableController extends ChangeNotifier {
  TimetableController({
    AhpuAuthEngine? auth,
    HotCache? cache,
  }) : _auth = auth ?? AhpuAuthEngine.instance,
       _cache = cache ?? HotCache.instance;

  static final TimetableController instance = TimetableController();
  static final ScopedLogger _log = AppLog.logger('features.timetable');

  static const String _courseEntryPath = '/ahpu/courseTableForStd.action';
  static const String _courseTablePath =
      '/ahpu/courseTableForStd!courseTable.action';
  static const String _dataQueryPath = '/ahpu/dataQuery.action';
  static const String _examEntryPath = '/ahpu/stdExamTable.action';
  static const String _examTablePath = '/ahpu/stdExamTable!examTable.action';

  static const JwxtContract _courseContract = JwxtContract(
    moduleId: 'timetable',
    entryPath: _courseEntryPath,
    refererPath: _courseEntryPath,
  );
  static const JwxtContract _examContract = JwxtContract(
    moduleId: 'exams',
    entryPath: _examEntryPath,
    refererPath: _examEntryPath,
  );

  final AhpuAuthEngine _auth;
  final HotCache _cache;

  TimetableSnapshot? _snapshot;
  TimetableSnapshot? _officialBackup;
  List<EamsTermOption> _terms = <EamsTermOption>[];
  TimetableSettings _settings = const TimetableSettings();
  List<TimetableDaySwap> _daySwaps = <TimetableDaySwap>[];
  List<TimetableChangeLog> _changeLogs = <TimetableChangeLog>[];
  bool _loading = false;
  String? _error;

  TimetableSnapshot? get snapshot => _snapshot;
  TimetableSnapshot? get officialBackup => _officialBackup;
  List<EamsTermOption> get terms => List<EamsTermOption>.unmodifiable(_terms);
  TimetableSettings get settings => _settings;
  List<TimetableDaySwap> get daySwaps =>
      List<TimetableDaySwap>.unmodifiable(_daySwaps);
  List<TimetableChangeLog> get changeLogs =>
      List<TimetableChangeLog>.unmodifiable(_changeLogs);
  bool get showWeekend => _settings.showWeekend;
  bool get showNonCurrentWeek => _settings.showNonCurrentWeek;
  bool get loading => _loading;
  String? get error => _error;

  /// 读取二课模块同步到热缓存的钉选日程（解耦跨模块 import）。
  List<TimetablePinnedEvent> get pinnedSecondClassEvents {
    final bool enabled =
        _cache.getSync<bool>('second_class', 'sync_timetable') ?? false;
    if (!enabled) return const <TimetablePinnedEvent>[];
    final Object? raw = _cache.getSync<Object>('second_class', 'pinned_events');
    if (raw is! List) return const <TimetablePinnedEvent>[];
    return <TimetablePinnedEvent>[
      for (final Object? item in raw)
        if (item is Map)
          TimetablePinnedEvent.fromJson(Map<String, dynamic>.from(item)),
    ];
  }

  /// 从热缓存同步预热课表、官方备份、设置、整天调课与变动日志。
  void hydrateSync() {
    final Object? rawSnap = _cache.getSync<Object>('timetable', 'snapshot');
    if (rawSnap is Map) {
      try {
        _snapshot = TimetableSnapshot.fromJson(
          Map<String, dynamic>.from(rawSnap),
        );
      } catch (_) {}
    }
    final Object? rawBackup = _cache.getSync<Object>(
      'timetable',
      'official_backup',
    );
    if (rawBackup is Map) {
      try {
        _officialBackup = TimetableSnapshot.fromJson(
          Map<String, dynamic>.from(rawBackup),
        );
      } catch (_) {}
    }
    final Object? rawTerms = _cache.getSync<Object>('timetable', 'terms');
    if (rawTerms is List) {
      _terms = <EamsTermOption>[
        for (final Object? t in rawTerms)
          if (t is Map) EamsTermOption.fromJson(Map<String, dynamic>.from(t)),
      ];
    }
    final Object? rawCfg = _cache.getSync<Object>('timetable', 'settings_v2');
    if (rawCfg is Map) {
      try {
        _settings = TimetableSettings.fromJson(
          Map<String, dynamic>.from(rawCfg),
        );
      } catch (_) {}
    } else {
      final bool? legacyWeekend = _cache.getSync<bool>(
        'timetable',
        'show_weekend',
      );
      final bool? legacyNonCur = _cache.getSync<bool>(
        'timetable',
        'show_non_current',
      );
      if (legacyWeekend != null || legacyNonCur != null) {
        _settings = _settings.copyWith(
          showWeekend: legacyWeekend,
          showNonCurrentWeek: legacyNonCur,
        );
      }
    }
    final Object? rawSwaps = _cache.getSync<Object>('timetable', 'day_swaps');
    if (rawSwaps is List) {
      _daySwaps = <TimetableDaySwap>[
        for (final Object? s in rawSwaps)
          if (s is Map) TimetableDaySwap.fromJson(Map<String, dynamic>.from(s)),
      ];
    }
    final Object? rawLogs = _cache.getSync<Object>('timetable', 'change_logs');
    if (rawLogs is List) {
      _changeLogs = <TimetableChangeLog>[
        for (final Object? l in rawLogs)
          if (l is Map)
            TimetableChangeLog.fromJson(Map<String, dynamic>.from(l)),
      ];
    }
  }

  /// 主动请求刷新桌面小组件（触发根应用监听并立即下发最新载荷至 Android Glance）。
  void requestWidgetSync() {
    notifyListeners();
  }

  /// 更新全量课表设置并持久化，必要时同步原生提醒调度。
  Future<void> updateSettings(TimetableSettings next) async {
    final bool reminderChanged =
        next.classReminderEnabled != _settings.classReminderEnabled ||
        next.classReminderLeadMinutes != _settings.classReminderLeadMinutes ||
        next.nextDayReminderEnabled != _settings.nextDayReminderEnabled ||
        next.nextDayReminderMinute != _settings.nextDayReminderMinute;
    _settings = next;
    notifyListeners();
    await _cache.put('timetable', 'settings_v2', next.toJson());
    if (reminderChanged) {
      unawaited(pushReminderSchedule());
    }
  }

  Future<void> setShowWeekend(bool value) =>
      updateSettings(_settings.copyWith(showWeekend: value));

  Future<void> setShowNonCurrentWeek(bool value) =>
      updateSettings(_settings.copyWith(showNonCurrentWeek: value));

  /// 返回指定自然日实际应上的排课列表（自动应用「整天调课」规则）。
  List<ScheduledClass> classesForDate(DateTime date) {
    final TimetableSnapshot? snap = _snapshot;
    if (snap == null) return const <ScheduledClass>[];
    final DateTime? effectiveDate = _resolveSwappedSourceDate(date);
    if (effectiveDate == null) return const <ScheduledClass>[];
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(effectiveDate);
    final int week = sem.weekOf(effectiveDate);
    if (week < 1 || week > sem.maxWeeks) return const <ScheduledClass>[];
    return snap.classesOn(week: week, dayOfWeek: effectiveDate.weekday);
  }

  /// 查询某自然日是否受「整天调课」影响（返回提示标签，无则返回 null）。
  String? swapHintForDate(DateTime date) {
    final String iso = _isoDate(date);
    for (final TimetableDaySwap s in _daySwaps) {
      if (s.toDateIso == iso) {
        final String label =
            s.fromDateIso.length >= 5 ? s.fromDateIso.substring(5) : s.fromDateIso;
        return '补 $label 的课';
      }
      if (s.fromDateIso == iso) {
        final String label =
            s.toDateIso.length >= 5 ? s.toDateIso.substring(5) : s.toDateIso;
        return '调至 $label';
      }
    }
    return null;
  }

  DateTime? _resolveSwappedSourceDate(DateTime date) {
    final String iso = _isoDate(date);
    // 若当天是调课目标日（补课日），改取来源日的课
    for (final TimetableDaySwap s in _daySwaps) {
      if (s.toDateIso == iso) {
        return DateTime.tryParse(s.fromDateIso);
      }
    }
    // 若当天是调课来源日（放假被调走日），当天无课
    for (final TimetableDaySwap s in _daySwaps) {
      if (s.fromDateIso == iso) {
        return null;
      }
    }
    return date;
  }

  /// 新增一条整天调课规则（把 `fromDate` 当天的课整体搬到 `toDate`）。
  Future<void> addDaySwap({
    required DateTime fromDate,
    required DateTime toDate,
    String note = '',
  }) async {
    final String fromIso = _isoDate(fromDate);
    final String toIso = _isoDate(toDate);
    if (fromIso == toIso) return;
    final TimetableDaySwap swap = TimetableDaySwap(
      id: 'swap_${DateTime.now().millisecondsSinceEpoch}',
      fromDateIso: fromIso,
      toDateIso: toIso,
      note: note.trim(),
    );
    _daySwaps = <TimetableDaySwap>[
      ..._daySwaps.where(
        (TimetableDaySwap e) =>
            e.fromDateIso != fromIso && e.toDateIso != toIso,
      ),
      swap,
    ];
    await _appendLog(
      title: '整天调课',
      detail: '将 $fromIso 的课程调整至 $toIso${note.trim().isEmpty ? '' : '（${note.trim()}）'}',
      kind: 'swap',
    );
    await _cache.put(
      'timetable',
      'day_swaps',
      _daySwaps.map((TimetableDaySwap e) => e.toJson()).toList(),
    );
    notifyListeners();
    unawaited(pushReminderSchedule());
  }

  /// 撤销一条整天调课规则。
  Future<void> removeDaySwap(String swapId) async {
    TimetableDaySwap? removed;
    for (final TimetableDaySwap s in _daySwaps) {
      if (s.id == swapId) removed = s;
    }
    _daySwaps = _daySwaps
        .where((TimetableDaySwap e) => e.id != swapId)
        .toList(growable: false);
    if (removed != null) {
      await _appendLog(
        title: '撤销整天调课',
        detail: '已撤销 ${removed.fromDateIso} → ${removed.toDateIso} 调课',
        kind: 'swap',
      );
    }
    await _cache.put(
      'timetable',
      'day_swaps',
      _daySwaps.map((TimetableDaySwap e) => e.toJson()).toList(),
    );
    notifyListeners();
    unawaited(pushReminderSchedule());
  }

  /// 为天气出行轻提示构造指定日期的课程时间窗口列表。
  List<({DateTime start, DateTime end})> classWindowsForDate(DateTime date) {
    final List<ScheduledClass> items = classesForDate(date);
    final List<({DateTime start, DateTime end})> windows =
        <({DateTime start, DateTime end})>[];
    for (final ScheduledClass sc in items) {
      final int sIdx = (sc.slot.startNode - 1).clamp(
        0,
        AhpuCalendar.standardPeriods.length - 1,
      );
      final int eIdx = (sc.slot.endNode - 1).clamp(
        0,
        AhpuCalendar.standardPeriods.length - 1,
      );
      windows.add((
        start: _parseTimeOn(date, AhpuCalendar.standardPeriods[sIdx].start),
        end: _parseTimeOn(date, AhpuCalendar.standardPeriods[eIdx].end),
      ));
    }
    return windows;
  }

  /// 返回某自然日剩余未结束的排课（用于首页「显示明天的课」切换判定）。
  List<ScheduledClass> remainingClassesForDate(DateTime now) {
    final List<ScheduledClass> all = classesForDate(now);
    return all.where((ScheduledClass sc) {
      final int eIdx = (sc.slot.endNode - 1).clamp(
        0,
        AhpuCalendar.standardPeriods.length - 1,
      );
      final DateTime end = _parseTimeOn(
        now,
        AhpuCalendar.standardPeriods[eIdx].end,
      );
      return end.isAfter(now);
    }).toList(growable: false);
  }

  /// 从教务系统同步指定学期（默认当前学期）的课表与考试安排，保留手动课程并记录同步变动。
  Future<void> sync({String? termCode}) async {
    if (_loading) return;
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final String base = 'http://${CampusHosts.jwxt}';
      EamsPageContext ctx = const EamsPageContext(
        ids: '',
        tagId: '',
        currentSemesterId: '',
        examBatches: <({String id, String name})>[],
      );
      for (int attempt = 0; attempt < 2; attempt++) {
        final Response<dynamic> entryRes = await _auth.execute(
          _courseContract,
          () => RequestOptions(path: '$base$_courseEntryPath', method: 'GET'),
        );
        ServiceContract.requireOk(
          entryRes,
          service: _courseContract.id,
          endpoint: _courseEntryPath,
        );
        final String html = '${entryRes.data ?? ''}';
        ctx = EamsParser.parsePageContext(html);
        if (ctx.ids.isNotEmpty && !_isRateLimitedHtml(html)) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 1300));
      }

      // 拉取可选学期列表
      final Response<dynamic> semRes = await _auth.execute(
        _courseContract,
        () => RequestOptions(
          path: '$base$_dataQueryPath',
          method: 'POST',
          data: <String, String>{
            if (ctx.tagId.isNotEmpty) 'tagId': ctx.tagId,
            'dataType': 'semesterCalendar',
            'value': ctx.currentSemesterId,
            'empty': 'false',
          },
          contentType: Headers.formUrlEncodedContentType,
          headers: const <String, dynamic>{'X-Requested-With': 'XMLHttpRequest'},
        ),
      );
      final List<EamsTermOption> parsedTerms = EamsParser.parseSemesters(
        '${semRes.data ?? ''}',
      );
      if (parsedTerms.isNotEmpty) {
        _terms = parsedTerms;
        await _cache.put(
          'timetable',
          'terms',
          parsedTerms.map((EamsTermOption e) => e.toJson()).toList(),
        );
      }

      String targetSemId = ctx.currentSemesterId;
      String effectiveTerm =
          termCode ??
          AhpuCalendar.semesterForDate(DateTime.now()).termCode;
      if (termCode != null) {
        for (final EamsTermOption t in _terms) {
          if (t.termCode == termCode) {
            targetSemId = t.semesterId;
            effectiveTerm = t.termCode;
            break;
          }
        }
      } else {
        for (final EamsTermOption t in _terms) {
          if (t.semesterId == targetSemId) {
            effectiveTerm = t.termCode;
            break;
          }
        }
      }

      Response<dynamic> tableRes = await _fetchCourseTableOnce(
        base: base,
        targetSemId: targetSemId,
        ids: ctx.ids,
      );
      if ((tableRes.statusCode ?? 0) >= 500 ||
          _isRateLimitedHtml('${tableRes.data ?? ''}')) {
        await Future<void>.delayed(const Duration(milliseconds: 1300));
        tableRes = await _fetchCourseTableOnce(
          base: base,
          targetSemId: targetSemId,
          ids: ctx.ids,
        );
      }
      ServiceContract.requireOk(
        tableRes,
        service: _courseContract.id,
        endpoint: _courseTablePath,
      );

      final List<CourseItem> remoteCourses = EamsParser.parseCourseTableHtml(
        '${tableRes.data ?? ''}',
      );
      final bool sameTerm = _snapshot?.termCode == effectiveTerm;
      final List<ExamItem> prevManualExams = sameTerm
          ? _snapshot!.exams
              .where(
                (ExamItem e) =>
                    e.id.startsWith('exam_') || e.batchName == '手动添加',
              )
              .toList(growable: false)
          : const <ExamItem>[];

      List<ExamItem> exams = sameTerm
          ? (_snapshot?.exams ?? const <ExamItem>[])
          : const <ExamItem>[];
      List<UnscheduledExam> unscheduled = sameTerm
          ? (_snapshot?.unscheduledExams ?? const <UnscheduledExam>[])
          : const <UnscheduledExam>[];
      try {
        final examBundle = await _fetchExams(targetSemId);
        final Set<String> fetchedIds =
            examBundle.exams.map((ExamItem e) => e.id).toSet();
        exams = <ExamItem>[
          ...examBundle.exams,
          for (final ExamItem m in prevManualExams)
            if (!fetchedIds.contains(m.id)) m,
        ]..sort((ExamItem a, ExamItem b) => a.date.compareTo(b.date));
        unscheduled = examBundle.unscheduled;
      } catch (e) {
        _log.warning('exams.sync_degraded', error: e);
      }

      // 提交前重读最新手动课程，防止同步期间用户的手动增删改被覆盖
      final List<CourseItem> manualCourses =
          (_snapshot?.termCode == effectiveTerm)
          ? _snapshot!.courses.where((CourseItem c) => c.isManual).toList()
          : const <CourseItem>[];

      final DateTime now = DateTime.now();
      final TimetableSnapshot official = TimetableSnapshot(
        termCode: effectiveTerm,
        courses: List<CourseItem>.unmodifiable(remoteCourses),
        exams: List<ExamItem>.unmodifiable(exams),
        unscheduledExams: List<UnscheduledExam>.unmodifiable(unscheduled),
        fetchedAt: now,
      );

      // 记录教务课表同步差异日志
      if (_officialBackup != null && _officialBackup!.termCode == effectiveTerm) {
        final Set<String> oldNames = _officialBackup!.courses
            .map((CourseItem c) => c.name)
            .toSet();
        final Set<String> newNames = remoteCourses
            .map((CourseItem c) => c.name)
            .toSet();
        final Set<String> added = newNames.difference(oldNames);
        final Set<String> removed = oldNames.difference(newNames);
        if (added.isNotEmpty || removed.isNotEmpty) {
          final List<String> parts = <String>[
            if (added.isNotEmpty) '新增：${added.join('、')}',
            if (removed.isNotEmpty) '移除：${removed.join('、')}',
          ];
          await _appendLog(
            title: '教务课表同步变动',
            detail: parts.join('；'),
            kind: 'sync',
          );
        }
      }

      _officialBackup = official;
      _snapshot = official.copyWith(
        courses: List<CourseItem>.unmodifiable(<CourseItem>[
          ...remoteCourses,
          ...manualCourses,
        ]),
      );
      await _cache.put('timetable', 'official_backup', official.toJson());
      await _cache.put('timetable', 'snapshot', _snapshot!.toJson());
      _log.info(
        'timetable.synced',
        fields: <String, Object?>{
          'term': effectiveTerm,
          'courses': remoteCourses.length,
          'exams': exams.length,
        },
      );
      unawaited(pushReminderSchedule());
    } on CampusException catch (e, st) {
      _error = e.message;
      _log.warning(
        'timetable.campus_error',
        fields: <String, Object?>{
          'code': e.code,
          'stage': e.stage,
          'status': e.statusCode,
        },
        error: e.cause ?? e,
        stackTrace: e.originalStackTrace ?? st,
      );
    } catch (error, stackTrace) {
      _error = '课表同步失败，请检查门户绑定或网络后重试';
      _log.warning(
        'timetable.sync_failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// 手动新增一门自定义课程并持久化。
  Future<void> addManualCourse(CourseItem course) async {
    final TimetableSnapshot base =
        _snapshot ??
        TimetableSnapshot(
          termCode: AhpuCalendar.semesterForDate(DateTime.now()).termCode,
          courses: const <CourseItem>[],
          exams: const <ExamItem>[],
          unscheduledExams: const <UnscheduledExam>[],
          fetchedAt: DateTime.now(),
        );
    _snapshot = base.copyWith(
      courses: <CourseItem>[...base.courses, course],
      fetchedAt: DateTime.now(),
    );
    await _appendLog(
      title: '手动加课',
      detail: '新增课程「${course.name}」',
      kind: 'edit',
    );
    await _cache.put('timetable', 'snapshot', _snapshot!.toJson());
    notifyListeners();
    unawaited(pushReminderSchedule());
  }

  /// 编辑已有课程（兼容多时段课程：传入 [slotIndex] 仅替换目标时间槽，不丢弃该课其他时间段）。
  Future<void> updateCourse(
    CourseItem updated, {
    int? slotIndex,
    CourseSlot? updatedSlot,
  }) async {
    final TimetableSnapshot? snap = _snapshot;
    if (snap == null) return;
    _snapshot = snap.copyWith(
      courses: snap.courses
          .map((CourseItem c) {
            if (c.id != updated.id) return c;
            if (slotIndex != null &&
                updatedSlot != null &&
                slotIndex >= 0 &&
                slotIndex < c.slots.length) {
              final List<CourseSlot> nextSlots = List<CourseSlot>.from(c.slots);
              nextSlots[slotIndex] = updatedSlot;
              return CourseItem(
                id: c.id,
                name: updated.name,
                code: c.code,
                credit: c.credit,
                isManual: c.isManual,
                slots: nextSlots,
              );
            }
            return updated;
          })
          .toList(growable: false),
      fetchedAt: DateTime.now(),
    );
    await _appendLog(
      title: '编辑课程',
      detail: '修改了「${updated.name}」的上课安排',
      kind: 'edit',
    );
    await _cache.put('timetable', 'snapshot', _snapshot!.toJson());
    notifyListeners();
    unawaited(pushReminderSchedule());
  }

  /// 删除整门课程。
  Future<void> removeCourse(String courseId) async {
    final TimetableSnapshot? snap = _snapshot;
    if (snap == null) return;
    String removedName = '';
    for (final CourseItem c in snap.courses) {
      if (c.id == courseId) removedName = c.name;
    }
    _snapshot = snap.copyWith(
      courses: snap.courses
          .where((CourseItem c) => c.id != courseId)
          .toList(growable: false),
    );
    if (removedName.isNotEmpty) {
      await _appendLog(
        title: '删除整门课程',
        detail: '已删除「$removedName」的全部周次安排',
        kind: 'edit',
      );
    }
    await _cache.put('timetable', 'snapshot', _snapshot!.toJson());
    notifyListeners();
    unawaited(pushReminderSchedule());
  }

  /// 仅删除某课程在指定教学周的某个时段（保留其余周次与其他时段）。
  Future<void> removeSlotInWeek({
    required String courseId,
    required CourseSlot targetSlot,
    required int week,
  }) async {
    final TimetableSnapshot? snap = _snapshot;
    if (snap == null) return;
    String courseName = '';
    final List<CourseItem> nextCourses = <CourseItem>[];
    for (final CourseItem c in snap.courses) {
      if (c.id != courseId) {
        nextCourses.add(c);
        continue;
      }
      courseName = c.name;
      final List<CourseSlot> nextSlots = <CourseSlot>[];
      for (final CourseSlot s in c.slots) {
        final bool matched =
            s.dayOfWeek == targetSlot.dayOfWeek &&
            s.startNode == targetSlot.startNode &&
            s.endNode == targetSlot.endNode;
        if (!matched) {
          nextSlots.add(s);
          continue;
        }
        final List<int> remainingWeeks = s.weeks
            .where((int w) => w != week)
            .toList(growable: false);
        if (remainingWeeks.isNotEmpty) {
          nextSlots.add(
            CourseSlot(
              dayOfWeek: s.dayOfWeek,
              startNode: s.startNode,
              endNode: s.endNode,
              weeks: remainingWeeks,
              teacher: s.teacher,
              room: s.room,
              remark: s.remark,
            ),
          );
        }
      }
      if (nextSlots.isNotEmpty) {
        nextCourses.add(
          CourseItem(
            id: c.id,
            name: c.name,
            code: c.code,
            credit: c.credit,
            isManual: c.isManual,
            slots: nextSlots,
          ),
        );
      }
    }
    _snapshot = snap.copyWith(courses: nextCourses, fetchedAt: DateTime.now());
    if (courseName.isNotEmpty) {
      await _appendLog(
        title: '单周删课',
        detail: '移除了第 $week 周的「$courseName」',
        kind: 'edit',
      );
    }
    await _cache.put('timetable', 'snapshot', _snapshot!.toJson());
    notifyListeners();
    unawaited(pushReminderSchedule());
  }

  /// 一键恢复所有教务官方课程与考试（清除所有本地删除、修改、手动加课与整天调课）。
  Future<bool> restoreOfficialTimetable() async {
    final TimetableSnapshot? backup = _officialBackup;
    if (backup == null) return false;
    _snapshot = backup;
    _daySwaps = <TimetableDaySwap>[];
    await _appendLog(
      title: '恢复教务课程',
      detail: '已清除所有本地修改与整天调课，恢复 ${backup.termCode} 官方课表',
      kind: 'restore',
    );
    await _cache.put('timetable', 'snapshot', backup.toJson());
    await _cache.put('timetable', 'day_swaps', const <Object>[]);
    notifyListeners();
    unawaited(pushReminderSchedule());
    return true;
  }

  /// 手动新增一条考试日程并持久化，同步更新提醒与小组件。
  Future<void> addManualExam(ExamItem exam) async {
    final TimetableSnapshot base =
        _snapshot ??
        TimetableSnapshot(
          termCode: AhpuCalendar.semesterForDate(DateTime.now()).termCode,
          courses: const <CourseItem>[],
          exams: const <ExamItem>[],
          unscheduledExams: const <UnscheduledExam>[],
          fetchedAt: DateTime.now(),
        );
    final List<ExamItem> next = <ExamItem>[...base.exams, exam]
      ..sort((ExamItem a, ExamItem b) => a.date.compareTo(b.date));
    _snapshot = base.copyWith(exams: next, fetchedAt: DateTime.now());
    await _appendLog(
      title: '手动添加考试',
      detail: '新增考试「${exam.courseName}」（${_isoDate(exam.date)} ${exam.timeRange}）',
      kind: 'edit',
    );
    await _cache.put('timetable', 'snapshot', _snapshot!.toJson());
    notifyListeners();
    unawaited(pushReminderSchedule());
  }

  /// 删除一条考试日程（支持手动考试清理）并同步更新提醒与小组件。
  Future<void> removeManualExam(String examId) async {
    final TimetableSnapshot? snap = _snapshot;
    if (snap == null) return;
    String removedName = '';
    for (final ExamItem ex in snap.exams) {
      if (ex.id == examId) {
        removedName = ex.courseName;
        break;
      }
    }
    final List<ExamItem> next = snap.exams
        .where((ExamItem e) => e.id != examId)
        .toList(growable: false);
    if (next.length == snap.exams.length) return;
    _snapshot = snap.copyWith(exams: next, fetchedAt: DateTime.now());
    if (removedName.isNotEmpty) {
      await _appendLog(
        title: '删除考试安排',
        detail: '已移除考试「$removedName」',
        kind: 'edit',
      );
    }
    await _cache.put('timetable', 'snapshot', _snapshot!.toJson());
    notifyListeners();
    unawaited(pushReminderSchedule());
  }

  /// 导出当前课表快照为 JSON 文本（便于备份或分享给同学导入）。
  String exportJsonString() {
    final TimetableSnapshot? snap = _snapshot;
    if (snap == null) return '';
    return const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
      'schema': 'ahpu_next_timetable_v1',
      'snapshot': snap.toJson(),
    });
  }

  /// 导入由本应用导出的 JSON 课表文本。
  Future<int> importJsonString(String raw) async {
    final Object? decoded = jsonDecode(raw.trim());
    if (decoded is! Map) {
      throw const FormatException('课表 JSON 格式无效');
    }
    final Map<String, dynamic> snapMap = decoded['snapshot'] is Map
        ? Map<String, dynamic>.from(decoded['snapshot'] as Map)
        : Map<String, dynamic>.from(decoded);
    final TimetableSnapshot imported = TimetableSnapshot.fromJson(snapMap);
    _snapshot = imported;
    await _appendLog(
      title: '导入课表',
      detail: '已导入 ${imported.termCode} 课表（共 ${imported.courses.length} 门课）',
      kind: 'edit',
    );
    await _cache.put('timetable', 'snapshot', imported.toJson());
    notifyListeners();
    unawaited(pushReminderSchedule());
    return imported.courses.length;
  }

  /// 纯函数构造未来 7 天的上课提醒、考前提醒与次日课表/考试提醒列表（便于单测与原生下发共用）。
  List<Map<String, dynamic>> buildReminderAlarms({DateTime? now}) {
    final DateTime clock = now ?? DateTime.now();
    final List<Map<String, dynamic>> alarms = <Map<String, dynamic>>[];
    final TimetableSnapshot? snap = _snapshot;
    if (snap == null) return alarms;

    final DateTime todayStart = DateTime(clock.year, clock.month, clock.day);

    if (_settings.classReminderEnabled) {
      final int lead = _settings.classReminderLeadMinutes;
      for (int offset = 0; offset < 7; offset++) {
        final DateTime day = todayStart.add(Duration(days: offset));
        for (final ScheduledClass sc in classesForDate(day)) {
          final int sIdx = (sc.slot.startNode - 1).clamp(
            0,
            AhpuCalendar.standardPeriods.length - 1,
          );
          final DateTime start = _parseTimeOn(
            day,
            AhpuCalendar.standardPeriods[sIdx].start,
          );
          final DateTime fireAt = start.subtract(Duration(minutes: lead));
          if (!fireAt.isAfter(clock)) continue;
          alarms.add(<String, dynamic>{
            'id': 'cls_${_isoDate(day)}_${sc.slot.startNode}_${sc.course.id.hashCode}'
                .hashCode
                .abs(),
            'triggerAtMs': fireAt.millisecondsSinceEpoch,
            'title': '上课提醒 · ${sc.course.name}',
            'body':
                '$lead 分钟后上课（第${sc.slot.startNode}-${sc.slot.endNode}节 ${AhpuCalendar.standardPeriods[sIdx].start}）'
                '${sc.slot.room.isEmpty ? '' : ' · ${sc.slot.room}'}',
          });
        }
      }

      // 未来 7 天考前提醒（至少提前 30 分钟，若用户课前提醒更早则采用更早值）
      final int examLead = lead < 30 ? 30 : lead;
      final DateTime horizonEnd = todayStart.add(const Duration(days: 8));
      for (final ExamItem ex in snap.exams) {
        final DateTime exDay = DateTime(ex.date.year, ex.date.month, ex.date.day);
        if (exDay.isBefore(todayStart) || !exDay.isBefore(horizonEnd)) continue;
        final ({DateTime? start, DateTime? end}) win = _parseExamWindow(ex);
        final DateTime start = win.start ?? DateTime(ex.date.year, ex.date.month, ex.date.day, 9, 0);
        final DateTime fireAt = start.subtract(Duration(minutes: examLead));
        if (!fireAt.isAfter(clock)) continue;
        final String place = <String>[
          if (ex.room.isNotEmpty) ex.room,
          if (ex.seat.isNotEmpty) '${ex.seat}号座',
        ].join(' · ');
        alarms.add(<String, dynamic>{
          'id': 'exam_${_isoDate(ex.date)}_${ex.id.hashCode}'.hashCode.abs(),
          'triggerAtMs': fireAt.millisecondsSinceEpoch,
          'title': '考试提醒 · ${ex.courseName}',
          'body':
              '$examLead 分钟后开考${ex.timeRange.isEmpty ? '' : '（${ex.timeRange}）'}'
              '${place.isEmpty ? '' : ' · $place'}',
        });
      }
    }

    if (_settings.nextDayReminderEnabled) {
      final int hour = _settings.nextDayReminderMinute ~/ 60;
      final int minute = _settings.nextDayReminderMinute % 60;
      for (int offset = 0; offset < 7; offset++) {
        final DateTime eve = DateTime(
          clock.year,
          clock.month,
          clock.day,
          hour,
          minute,
        ).add(Duration(days: offset));
        if (!eve.isAfter(clock)) continue;
        final DateTime nextDay = DateTime(
          eve.year,
          eve.month,
          eve.day,
        ).add(const Duration(days: 1));
        final List<ScheduledClass> nextClasses = classesForDate(nextDay);
        final List<ExamItem> nextExams = snap.exams
            .where(
              (ExamItem e) =>
                  e.date.year == nextDay.year &&
                  e.date.month == nextDay.month &&
                  e.date.day == nextDay.day,
            )
            .toList(growable: false);

        final String title = nextExams.isNotEmpty ? '明日考试与课表提醒' : '明日课表提醒';
        final String summary;
        if (nextExams.isNotEmpty) {
          final String examPart =
              '明天有 ${nextExams.length} 场考试：${nextExams.take(2).map((ExamItem e) => '${e.courseName}${e.timeRange.isEmpty ? '' : '(${e.timeRange})'}').join('、')}';
          summary = nextClasses.isEmpty
              ? '$examPart，请带好证件准时赴考'
              : '$examPart；另有 ${nextClasses.length} 节课';
        } else if (nextClasses.isEmpty) {
          summary = '明天没有课程安排，好好休息';
        } else {
          summary =
              '明天共 ${nextClasses.length} 节：${nextClasses.take(3).map((ScheduledClass e) => '第${e.slot.startNode}节 ${e.course.name}').join('、')}';
        }
        alarms.add(<String, dynamic>{
          'id': 'nextday_${_isoDate(nextDay)}'.hashCode.abs(),
          'triggerAtMs': eve.millisecondsSinceEpoch,
          'title': title,
          'body': summary,
        });
      }
    }

    return alarms;
  }

  /// 构造并下发未来 7 天的上课提醒、考前提醒与次日课表提醒计划到 Android 原生端。
  Future<void> pushReminderSchedule({DateTime? now}) async {
    final List<Map<String, dynamic>> alarms = buildReminderAlarms(now: now);
    await NativeBridge.instance.syncReminders(
      jsonEncode(<String, dynamic>{
        'enabled':
            _settings.classReminderEnabled || _settings.nextDayReminderEnabled,
        'alarms': alarms,
      }),
    );
  }

  /// 生成当前学期课表的标准 iCalendar (`.ics`) 文本，便于导入系统日历。
  String buildIcsContent() {
    final TimetableSnapshot? snap = _snapshot;
    AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(DateTime.now());
    if (snap != null && snap.termCode.isNotEmpty) {
      for (final AhpuSemesterCalendar s in AhpuCalendar.semesters) {
        if (s.termCode == snap.termCode) {
          sem = s;
          break;
        }
      }
    }
    final StringBuffer sb = StringBuffer()
      ..writeln('BEGIN:VCALENDAR')
      ..writeln('VERSION:2.0')
      ..writeln('PRODID:-//AHPU Next//Timetable//ZH')
      ..writeln('CALSCALE:GREGORIAN');
    if (snap != null) {
      int seq = 0;
      for (final CourseItem c in snap.courses) {
        for (final CourseSlot s in c.slots) {
          final int sIdx = (s.startNode - 1).clamp(
            0,
            AhpuCalendar.standardPeriods.length - 1,
          );
          final int eIdx = (s.endNode - 1).clamp(
            0,
            AhpuCalendar.standardPeriods.length - 1,
          );
          for (final int w in s.weeks) {
            if (w < 1 || w > sem.maxWeeks) continue;
            final List<DateTime> days = sem.datesOfWeek(w);
            final DateTime day = days[(s.dayOfWeek - 1).clamp(0, 6)];
            final DateTime dtStart = _parseTimeOn(
              day,
              AhpuCalendar.standardPeriods[sIdx].start,
            );
            final DateTime dtEnd = _parseTimeOn(
              day,
              AhpuCalendar.standardPeriods[eIdx].end,
            );
            seq++;
            sb
              ..writeln('BEGIN:VEVENT')
              ..writeln('UID:ahpu-next-${c.id}-$w-$seq@goesblank')
              ..writeln('DTSTART:${_icsTime(dtStart)}')
              ..writeln('DTEND:${_icsTime(dtEnd)}')
              ..writeln('SUMMARY:${_icsEscape(c.name)}')
              ..writeln('LOCATION:${_icsEscape(s.room)}')
              ..writeln(
                'DESCRIPTION:${_icsEscape(s.teacher.isEmpty ? '第$w周 第${s.startNode}-${s.endNode}节' : '教师：${s.teacher} · 第$w周')}',
              )
              ..writeln('END:VEVENT');
          }
        }
      }
      // 同步导出考试日程 VEVENT
      for (final ExamItem ex in snap.exams) {
        final ({DateTime? start, DateTime? end}) win = _parseExamWindow(ex);
        final DateTime dtStart =
            win.start ?? DateTime(ex.date.year, ex.date.month, ex.date.day, 9, 0);
        final DateTime dtEnd =
            win.end ?? dtStart.add(const Duration(hours: 2));
        final String desc = <String>[
          if (ex.seat.isNotEmpty) '座号：${ex.seat}',
          if (ex.batchName.isNotEmpty) '批次：${ex.batchName}',
          if (ex.timeRange.isNotEmpty) '时间：${ex.timeRange}',
        ].join(' · ');
        seq++;
        sb
          ..writeln('BEGIN:VEVENT')
          ..writeln('UID:ahpu-next-exam-${ex.id}-$seq@goesblank')
          ..writeln('DTSTART:${_icsTime(dtStart)}')
          ..writeln('DTEND:${_icsTime(dtEnd)}')
          ..writeln('SUMMARY:${_icsEscape('[考试] ${ex.courseName}')}')
          ..writeln('LOCATION:${_icsEscape(ex.room)}')
          ..writeln(
            'DESCRIPTION:${_icsEscape(desc.isEmpty ? '考试安排' : desc)}',
          )
          ..writeln('END:VEVENT');
      }
    }
    sb.writeln('END:VCALENDAR');
    return sb.toString();
  }

  static ({DateTime? start, DateTime? end}) _parseExamWindow(ExamItem exam) {
    final RegExpMatch? m = RegExp(
      r'(\d{1,2}):(\d{2})\s*[-~～—–]\s*(\d{1,2}):(\d{2})',
    ).firstMatch(exam.timeRange);
    if (m == null) return (start: null, end: null);
    return (
      start: DateTime(
        exam.date.year,
        exam.date.month,
        exam.date.day,
        int.parse(m.group(1)!),
        int.parse(m.group(2)!),
      ),
      end: DateTime(
        exam.date.year,
        exam.date.month,
        exam.date.day,
        int.parse(m.group(3)!),
        int.parse(m.group(4)!),
      ),
    );
  }

  Future<void> _appendLog({
    required String title,
    required String detail,
    required String kind,
  }) async {
    _changeLogs = <TimetableChangeLog>[
      TimetableChangeLog(
        timestamp: DateTime.now(),
        title: title,
        detail: detail,
        kind: kind,
      ),
      ..._changeLogs.take(49),
    ];
    await _cache.put(
      'timetable',
      'change_logs',
      _changeLogs.map((TimetableChangeLog e) => e.toJson()).toList(),
    );
  }

  Future<Response<dynamic>> _fetchCourseTableOnce({
    required String base,
    required String targetSemId,
    required String ids,
  }) {
    return _auth.execute(
      _courseContract,
      () => RequestOptions(
        path: '$base$_courseTablePath',
        method: 'POST',
        data: <String, String>{
          'ignoreHead': '1',
          'setting.kind': 'std',
          'startWeek': '',
          'semester.id': targetSemId,
          'ids': ids,
        },
        contentType: Headers.formUrlEncodedContentType,
        headers: const <String, dynamic>{'X-Requested-With': 'XMLHttpRequest'},
      ),
    );
  }

  static bool _isRateLimitedHtml(String html) {
    return html.contains('请不要过快点击') ||
        html.contains('点击过快') ||
        html.contains('操作过于频繁');
  }

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String _icsTime(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}'
      '${d.month.toString().padLeft(2, '0')}'
      '${d.day.toString().padLeft(2, '0')}T'
      '${d.hour.toString().padLeft(2, '0')}'
      '${d.minute.toString().padLeft(2, '0')}00';

  static String _icsEscape(String v) =>
      v.replaceAll(r'\', r'\\').replaceAll(',', r'\,').replaceAll('\n', r'\n');

  Future<({List<ExamItem> exams, List<UnscheduledExam> unscheduled})>
  _fetchExams(String semesterId) async {
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    final String base = 'http://${CampusHosts.jwxt}';
    Response<dynamic> entryRes = await _auth.execute(
      _examContract,
      () => RequestOptions(path: '$base$_examEntryPath', method: 'GET'),
    );
    String entryHtml = '${entryRes.data ?? ''}';
    if (_isRateLimitedHtml(entryHtml)) {
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      entryRes = await _auth.execute(
        _examContract,
        () => RequestOptions(path: '$base$_examEntryPath', method: 'GET'),
      );
      entryHtml = '${entryRes.data ?? ''}';
    }
    final EamsPageContext ctx = EamsParser.parsePageContext(entryHtml);
    final String effSemId =
        semesterId.isNotEmpty ? semesterId : ctx.currentSemesterId;

    if (ctx.examBatches.isEmpty) {
      final int ts = DateTime.now().millisecondsSinceEpoch;
      final Response<dynamic> res = await _auth.execute(
        _examContract,
        () => RequestOptions(
          path: '$base$_examTablePath?semester.id=$effSemId&_=$ts',
          method: 'GET',
          headers: const <String, dynamic>{'X-Requested-With': 'XMLHttpRequest'},
        ),
      );
      return EamsParser.parseExamTableHtml('${res.data ?? ''}');
    }

    final List<ExamItem> merged = <ExamItem>[];
    final Set<String> seenExams = <String>{};
    final Set<String> scheduledNames = <String>{};
    final List<UnscheduledExam> mergedUn = <UnscheduledExam>[];
    final Set<String> seenUn = <String>{};

    for (final batch in ctx.examBatches) {
      final int ts = DateTime.now().millisecondsSinceEpoch;
      final Response<dynamic> res = await _auth.execute(
        _examContract,
        () => RequestOptions(
          path:
              '$base$_examTablePath?examBatch.id=${Uri.encodeQueryComponent(batch.id)}&semester.id=$effSemId&_=$ts',
          method: 'GET',
          headers: const <String, dynamic>{'X-Requested-With': 'XMLHttpRequest'},
        ),
      );
      final parsed = EamsParser.parseExamTableHtml(
        '${res.data ?? ''}',
        defaultBatchName: batch.name,
      );
      for (final ExamItem e in parsed.exams) {
        final String dedupeKey =
            '${e.courseName}::${e.date.year}-${e.date.month}-${e.date.day}::${e.timeRange}';
        if (seenExams.add(dedupeKey)) {
          merged.add(e);
          scheduledNames.add(e.courseName);
        }
      }
      for (final UnscheduledExam u in parsed.unscheduled) {
        if (seenUn.add('${u.courseCode}::${u.courseName}')) mergedUn.add(u);
      }
    }
    mergedUn.removeWhere(
      (UnscheduledExam u) => scheduledNames.contains(u.courseName),
    );
    merged.sort((ExamItem a, ExamItem b) => a.date.compareTo(b.date));
    return (exams: merged, unscheduled: mergedUn);
  }

  static DateTime _parseTimeOn(DateTime date, String hhmm) {
    final List<String> parts = hhmm.split(':');
    final int h = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 8 : 8;
    final int m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return DateTime(date.year, date.month, date.day, h, m);
  }
}
