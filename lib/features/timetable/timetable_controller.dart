import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/auth/auth_exceptions.dart';
import '../../core/auth/campus_services.dart';
import '../../core/calendar/ahpu_calendar.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/storage/hot_cache.dart';
import 'eams_parser.dart';
import 'timetable_models.dart';

/// 12 节次轻量课表与考试控制器（SWR 首帧直出 + 树维 EAMS 多学期同步 + 手动加课）。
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
  List<EamsTermOption> _terms = <EamsTermOption>[];
  bool _loading = false;
  String? _error;

  TimetableSnapshot? get snapshot => _snapshot;
  List<EamsTermOption> get terms => List<EamsTermOption>.unmodifiable(_terms);
  bool get loading => _loading;
  String? get error => _error;

  /// 从热缓存同步预热课表与考试快照（同时自动清洗历史遗留脏教师名）。
  void hydrateSync() {
    final Object? rawSnap = _cache.getSync<Object>('timetable', 'snapshot');
    if (rawSnap is Map) {
      try {
        _snapshot = TimetableSnapshot.fromJson(
          Map<String, dynamic>.from(rawSnap),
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
  }

  /// 获取某自然日的全部排课列表。
  List<ScheduledClass> classesForDate(DateTime date) {
    final TimetableSnapshot? snap = _snapshot;
    if (snap == null) return const <ScheduledClass>[];
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(date);
    final int week = sem.weekOf(date);
    if (week < 1 || week > sem.maxWeeks) return const <ScheduledClass>[];
    return snap.classesOn(week: week, dayOfWeek: date.weekday);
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
      final DateTime start = _parseTimeOn(
        date,
        AhpuCalendar.standardPeriods[sIdx].start,
      );
      final DateTime end = _parseTimeOn(
        date,
        AhpuCalendar.standardPeriods[eIdx].end,
      );
      windows.add((start: start, end: end));
    }
    return windows;
  }

  /// 从教务系统同步指定学期（默认当前学期）的课表与考试安排，保留本地手动添加的课程。
  Future<void> sync({String? termCode}) async {
    if (_loading) return;
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final String base = 'http://${CampusHosts.jwxt}';
      final Response<dynamic> entryRes = await _auth.execute(
        _courseContract,
        () => RequestOptions(path: '$base$_courseEntryPath', method: 'GET'),
      );
      ServiceContract.requireOk(
        entryRes,
        service: _courseContract.id,
        endpoint: _courseEntryPath,
      );
      final EamsPageContext ctx = EamsParser.parsePageContext(
        '${entryRes.data ?? ''}',
      );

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

      // 拉取课表主数据
      final Response<dynamic> tableRes = await _auth.execute(
        _courseContract,
        () => RequestOptions(
          path: '$base$_courseTablePath',
          method: 'POST',
          data: <String, String>{
            'ignoreHead': '1',
            'setting.kind': 'std',
            'startWeek': '',
            'semester.id': targetSemId,
            'ids': ctx.ids,
          },
          contentType: Headers.formUrlEncodedContentType,
          headers: const <String, dynamic>{'X-Requested-With': 'XMLHttpRequest'},
        ),
      );
      ServiceContract.requireOk(
        tableRes,
        service: _courseContract.id,
        endpoint: _courseTablePath,
      );

      final List<CourseItem> remoteCourses = EamsParser.parseCourseTableHtml(
        '${tableRes.data ?? ''}',
      );
      final List<CourseItem> manualCourses = (_snapshot?.termCode == effectiveTerm)
          ? _snapshot!.courses.where((CourseItem c) => c.isManual).toList()
          : const <CourseItem>[];

      // 顺带同步考试安排（容错降级，不影响主课表）
      List<ExamItem> exams = _snapshot?.exams ?? const <ExamItem>[];
      List<UnscheduledExam> unscheduled =
          _snapshot?.unscheduledExams ?? const <UnscheduledExam>[];
      try {
        final examBundle = await _fetchExams(targetSemId);
        exams = examBundle.exams;
        unscheduled = examBundle.unscheduled;
      } catch (e) {
        _log.warning('exams.sync_degraded', error: e);
      }

      _snapshot = TimetableSnapshot(
        termCode: effectiveTerm,
        courses: List<CourseItem>.unmodifiable(<CourseItem>[
          ...remoteCourses,
          ...manualCourses,
        ]),
        exams: List<ExamItem>.unmodifiable(exams),
        unscheduledExams: List<UnscheduledExam>.unmodifiable(unscheduled),
        fetchedAt: DateTime.now(),
      );
      await _cache.put('timetable', 'snapshot', _snapshot!.toJson());
      _log.info(
        'timetable.synced',
        fields: <String, Object?>{
          'term': effectiveTerm,
          'courses': remoteCourses.length,
          'exams': exams.length,
        },
      );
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
    await _cache.put('timetable', 'snapshot', _snapshot!.toJson());
    notifyListeners();
  }

  /// 删除手动添加的课程。
  Future<void> removeCourse(String courseId) async {
    final TimetableSnapshot? snap = _snapshot;
    if (snap == null) return;
    _snapshot = snap.copyWith(
      courses: snap.courses
          .where((CourseItem c) => c.id != courseId)
          .toList(growable: false),
    );
    await _cache.put('timetable', 'snapshot', _snapshot!.toJson());
    notifyListeners();
  }

  Future<({List<ExamItem> exams, List<UnscheduledExam> unscheduled})>
  _fetchExams(String semesterId) async {
    final String base = 'http://${CampusHosts.jwxt}';
    final Response<dynamic> entryRes = await _auth.execute(
      _examContract,
      () => RequestOptions(path: '$base$_examEntryPath', method: 'GET'),
    );
    final String entryHtml = '${entryRes.data ?? ''}';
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
        if (seenExams.add(e.id)) merged.add(e);
      }
      for (final UnscheduledExam u in parsed.unscheduled) {
        if (seenUn.add('${u.courseCode}::${u.courseName}')) mergedUn.add(u);
      }
    }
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
