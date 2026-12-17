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
  bool _showWeekend = true;
  bool _showNonCurrentWeek = false;
  bool _loading = false;
  String? _error;

  TimetableSnapshot? get snapshot => _snapshot;
  List<EamsTermOption> get terms => List<EamsTermOption>.unmodifiable(_terms);
  bool get showWeekend => _showWeekend;
  bool get showNonCurrentWeek => _showNonCurrentWeek;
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
    final bool? savedWeekend = _cache.getSync<bool>('timetable', 'show_weekend');
    if (savedWeekend != null) _showWeekend = savedWeekend;
    final bool? savedNonCur = _cache.getSync<bool>(
      'timetable',
      'show_non_current',
    );
    if (savedNonCur != null) _showNonCurrentWeek = savedNonCur;
  }

  Future<void> setShowWeekend(bool value) async {
    if (_showWeekend == value) return;
    _showWeekend = value;
    notifyListeners();
    await _cache.put('timetable', 'show_weekend', value);
  }

  Future<void> setShowNonCurrentWeek(bool value) async {
    if (_showNonCurrentWeek == value) return;
    _showNonCurrentWeek = value;
    notifyListeners();
    await _cache.put('timetable', 'show_non_current', value);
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
        // 树维 EAMS 约 1 秒点击频率保护，退避后自动重试一次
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

      // 拉取课表主数据（遇到 EAMS 限流或偶发 500 自动退避重试一次）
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

  /// 编辑已有课程并持久化。
  Future<void> updateCourse(CourseItem updated) async {
    final TimetableSnapshot? snap = _snapshot;
    if (snap == null) return;
    _snapshot = snap.copyWith(
      courses: snap.courses
          .map((CourseItem c) => c.id == updated.id ? updated : c)
          .toList(growable: false),
      fetchedAt: DateTime.now(),
    );
    await _cache.put('timetable', 'snapshot', _snapshot!.toJson());
    notifyListeners();
  }

  /// 删除课程。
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

  /// 手动新增一条考试日程并持久化。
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
    await _cache.put('timetable', 'snapshot', _snapshot!.toJson());
    notifyListeners();
  }

  /// 生成当前学期课表的标准 iCalendar (`.ics`) 文本，便于导入系统日历。
  String buildIcsContent() {
    final TimetableSnapshot? snap = _snapshot;
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(
      DateTime.now(),
    );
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
    }
    sb.writeln('END:VCALENDAR');
    return sb.toString();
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
    // 避开树维 EAMS 约 1 秒的连续点击限流窗口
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
