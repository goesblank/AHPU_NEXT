import 'package:flutter/foundation.dart';

import '../../core/calendar/ahpu_calendar.dart';
import 'timetable_controller.dart';
import 'timetable_models.dart';

/// 单节课程在当前时刻的实时三态枚举。
enum CourseSessionStatus {
  /// 正在上课中。
  ongoing,

  /// 当天即将开始的下一节课。
  nextUp,

  /// 当天后续待上课程。
  upcoming,

  /// 当天已结束课程。
  finished,
}

/// 带精确时间窗、倒计时与结课状态的单节课程视图模型。
@immutable
class ScheduledCourseState {
  const ScheduledCourseState({
    required this.item,
    required this.date,
    required this.startTime,
    required this.endTime,
    required this.status,
    required this.minutesUntilStart,
    required this.minutesUntilEnd,
    required this.isEndingCourse,
  });

  final ScheduledClass item;
  final DateTime date;
  final DateTime startTime;
  final DateTime endTime;
  final CourseSessionStatus status;
  final int minutesUntilStart;
  final int minutesUntilEnd;

  /// 是否为该门课程本学期最后一周的最后一节课（「结课」徽章）。
  final bool isEndingCourse;

  String get startTimeText => TimetableScheduleEngine.formatHhMm(startTime);
  String get endTimeText => TimetableScheduleEngine.formatHhMm(endTime);
  String get timeRangeText => '$startTimeText–$endTimeText';
  String get compactTimeRange => '$startTimeText-$endTimeText';
  int get startMinutes => startTime.hour * 60 + startTime.minute;
  int get endMinutes => endTime.hour * 60 + endTime.minute;

  /// 面向首页与小组件的实时状态胶囊文案。
  String? get statusBadgeText {
    return switch (status) {
      CourseSessionStatus.ongoing =>
        '上课中 · 距下课 ${minutesUntilEnd <= 0 ? 1 : minutesUntilEnd} 分钟',
      CourseSessionStatus.nextUp => _formatCountdownToStart(minutesUntilStart),
      CourseSessionStatus.upcoming || CourseSessionStatus.finished => null,
    };
  }

  static String _formatCountdownToStart(int minutes) {
    final int m = minutes <= 0 ? 1 : minutes;
    if (m < 60) return '距上课 $m 分钟';
    final int h = m ~/ 60;
    final int rem = m % 60;
    return rem == 0 ? '距上课 $h 小时' : '距上课 $h 小时 $rem 分';
  }
}

/// 当日考试的实时状态包装（用于首页今日课表置顶混排）。
@immutable
class ScheduledExamState {
  const ScheduledExamState({
    required this.exam,
    required this.startTime,
    required this.endTime,
    required this.isOngoing,
    required this.isFinished,
  });

  final ExamItem exam;
  final DateTime? startTime;
  final DateTime? endTime;
  final bool isOngoing;
  final bool isFinished;
}

/// 未来 7 天内最近一个有课日的顺延预览（适用于明日/周末无课场景）。
@immutable
class NextClassDayPreview {
  const NextClassDayPreview({
    required this.date,
    required this.daysFromToday,
    required this.weekdayLabel,
    required this.courses,
    required this.hasEarlyEight,
  });

  final DateTime date;
  final int daysFromToday;
  final String weekdayLabel;
  final List<ScheduledCourseState> courses;
  final bool hasEarlyEight;

  String get dayTitle {
    if (daysFromToday == 1) return '明天 $weekdayLabel';
    if (daysFromToday == 2) return '后天 $weekdayLabel';
    return '${date.month}月${date.day}日 $weekdayLabel';
  }
}

/// 驱动首页「今日课表」、天气课前联动与小组件同步的统一纯状态快照。
@immutable
class HomeSchedulePlan {
  const HomeSchedulePlan({
    required this.now,
    required this.todayDate,
    required this.tomorrowDate,
    required this.todayExams,
    this.tomorrowExams = const <ScheduledExamState>[],
    this.nextUpcomingExam,
    required this.todayAll,
    required this.todayActive,
    required this.todayFinished,
    required this.tomorrowClasses,
    required this.allFinishedToday,
    required this.showingTomorrow,
    required this.hasTomorrowEarlyEight,
    required this.isTomorrowWeekendNoClass,
    required this.nextClassDay,
    this.tomorrowPreviewEnabled = true,
  });

  final DateTime now;
  final DateTime todayDate;
  final DateTime tomorrowDate;
  final List<ScheduledExamState> todayExams;
  final List<ScheduledExamState> tomorrowExams;
  final ExamItem? nextUpcomingExam;
  final List<ScheduledCourseState> todayAll;
  final List<ScheduledCourseState> todayActive;
  final List<ScheduledCourseState> todayFinished;
  final List<ScheduledCourseState> tomorrowClasses;
  final bool allFinishedToday;
  final bool showingTomorrow;
  final bool hasTomorrowEarlyEight;
  final bool isTomorrowWeekendNoClass;
  final NextClassDayPreview? nextClassDay;
  final bool tomorrowPreviewEnabled;

  bool get hadClassesOrExamsToday =>
      todayAll.isNotEmpty || todayExams.isNotEmpty;

  bool get hasTomorrowExam => tomorrowExams.isNotEmpty;

  List<ScheduledExamState> get activeTodayExams => todayExams
      .where((ScheduledExamState e) => !e.isFinished)
      .toList(growable: false);

  /// 当前主焦课程（进行中 > 今日下一节 > 明日首节）。
  ScheduledCourseState? get primaryCourse {
    if (todayActive.isNotEmpty) return todayActive.first;
    if (showingTomorrow && tomorrowClasses.isNotEmpty) {
      return tomorrowClasses.first;
    }
    return null;
  }

  ({DateTime start, DateTime end})? get _todayEarliestWindow {
    ({DateTime start, DateTime end})? best;
    if (todayActive.isNotEmpty) {
      final ScheduledCourseState target = todayActive.first;
      best = (start: target.startTime, end: target.endTime);
    }
    for (final ScheduledExamState ex in activeTodayExams) {
      if (ex.startTime != null && ex.endTime != null) {
        if (best == null || ex.startTime!.isBefore(best.start)) {
          best = (start: ex.startTime!, end: ex.endTime!);
        }
        break;
      }
    }
    return best;
  }

  ({DateTime start, DateTime end})? get _tomorrowEarliestWindow {
    ({DateTime start, DateTime end})? best;
    if (tomorrowClasses.isNotEmpty) {
      final ScheduledCourseState target = tomorrowClasses.first;
      best = (start: target.startTime, end: target.endTime);
    }
    for (final ScheduledExamState ex in tomorrowExams) {
      if (ex.startTime != null && ex.endTime != null) {
        if (best == null || ex.startTime!.isBefore(best.start)) {
          best = (start: ex.startTime!, end: ex.endTime!);
        }
        break;
      }
    }
    return best;
  }

  /// 供课前天气联动使用的目标课程或考试时间窗口（严格聚焦进行中/下一节/下一场考试或开启预览时的明日首场）。
  ({DateTime start, DateTime end})? get nextWeatherWindow {
    final ({DateTime start, DateTime end})? todayWin = _todayEarliestWindow;
    if (todayWin != null) return todayWin;
    if (tomorrowPreviewEnabled) {
      return _tomorrowEarliestWindow;
    }
    return null;
  }

  bool get weatherWindowIsTomorrow =>
      tomorrowPreviewEnabled &&
      _todayEarliestWindow == null &&
      _tomorrowEarliestWindow != null;
}

/// 课表统一纯逻辑状态引擎（首页、周课表、天气联动、桌面小组件四端共享单一事实来源）。
abstract final class TimetableScheduleEngine {
  static const List<String> weekdayLabels = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  static String weekdayLabel(int weekday) =>
      weekdayLabels[(weekday - 1).clamp(0, 6)];

  static String formatHhMm(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  static String formatIsoDate(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';

  /// 计算指定自然日与课程时间槽的准确起止时刻。
  static ({DateTime start, DateTime end}) classWindowFor(
    DateTime date,
    CourseSlot slot,
  ) {
    final int sIdx = (slot.startNode - 1).clamp(
      0,
      AhpuCalendar.standardPeriods.length - 1,
    );
    final int eIdx = (slot.endNode - 1).clamp(
      0,
      AhpuCalendar.standardPeriods.length - 1,
    );
    return (
      start: _parseTimeOn(date, AhpuCalendar.standardPeriods[sIdx].start),
      end: _parseTimeOn(date, AhpuCalendar.standardPeriods[eIdx].end),
    );
  }

  /// 解析考试条目的具体起止时刻（兼容 `15:00-17:00`、`09:00~11:00`）。
  static ({DateTime? start, DateTime? end}) examWindowFor(ExamItem exam) {
    final RegExpMatch? m = RegExp(
      r'(\d{1,2}):(\d{2})\s*[-~～—–]\s*(\d{1,2}):(\d{2})',
    ).firstMatch(exam.timeRange);
    if (m == null) return (start: null, end: null);
    final DateTime start = DateTime(
      exam.date.year,
      exam.date.month,
      exam.date.day,
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
    );
    final DateTime end = DateTime(
      exam.date.year,
      exam.date.month,
      exam.date.day,
      int.parse(m.group(3)!),
      int.parse(m.group(4)!),
    );
    return (start: start, end: end);
  }

  /// 判断某课程在 `currentWeek` 的 `slot` 是否为该课程全学期最后一节课（「结课」）。
  static bool isLastSessionOfCourse({
    required CourseItem course,
    required CourseSlot slot,
    required int currentWeek,
  }) {
    if (currentWeek <= 0 || !slot.weeks.contains(currentWeek)) return false;
    int maxWeek = 0;
    for (final CourseSlot s in course.slots) {
      for (final int w in s.weeks) {
        if (w > maxWeek) maxWeek = w;
      }
    }
    if (maxWeek <= 0 || currentWeek != maxWeek) return false;

    int latestDay = -1;
    int latestEndNode = -1;
    int latestStartNode = -1;
    for (final CourseSlot s in course.slots) {
      if (!s.weeks.contains(maxWeek)) continue;
      if (s.dayOfWeek > latestDay ||
          (s.dayOfWeek == latestDay && s.endNode > latestEndNode) ||
          (s.dayOfWeek == latestDay &&
              s.endNode == latestEndNode &&
              s.startNode > latestStartNode)) {
        latestDay = s.dayOfWeek;
        latestEndNode = s.endNode;
        latestStartNode = s.startNode;
      }
    }
    return slot.dayOfWeek == latestDay &&
        slot.endNode == latestEndNode &&
        slot.startNode == latestStartNode;
  }

  /// 基于 [TimetableController] 计算当前时刻的完整首页日程计划。
  static HomeSchedulePlan buildHomePlan({
    required TimetableController controller,
    DateTime? now,
  }) {
    final DateTime clock = now ?? DateTime.now();
    final DateTime today = DateTime(clock.year, clock.month, clock.day);
    final List<ExamItem> allExams =
        controller.snapshot?.exams ?? const <ExamItem>[];
    return buildPlanFromLookup(
      now: clock,
      classesForDate: controller.classesForDate,
      exams: allExams,
      showTomorrowWhenDone: controller.settings.showTomorrowOnHome,
      weekOfDate: (DateTime d) {
        final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(d);
        return sem.weekOf(d);
      },
      todayOverride: today,
    );
  }

  /// 纯函数版本（便于单测直接构造场景，不依赖 Controller 或缓存）。
  static HomeSchedulePlan buildPlanFromLookup({
    required DateTime now,
    required List<ScheduledClass> Function(DateTime date) classesForDate,
    List<ExamItem> exams = const <ExamItem>[],
    bool showTomorrowWhenDone = true,
    int Function(DateTime date)? weekOfDate,
    DateTime? todayOverride,
  }) {
    final DateTime today =
        todayOverride ?? DateTime(now.year, now.month, now.day);
    final DateTime tomorrow = today.add(const Duration(days: 1));
    int resolveWeek(DateTime d) =>
        weekOfDate != null ? weekOfDate(d) : AhpuCalendar.semesterForDate(d).weekOf(d);

    final int todayWeek = resolveWeek(today);
    final int tomorrowWeek = resolveWeek(tomorrow);

    // 1) 当天考试状态
    final List<ScheduledExamState> todayExams = <ScheduledExamState>[];
    for (final ExamItem exam in exams) {
      if (exam.date.year != today.year ||
          exam.date.month != today.month ||
          exam.date.day != today.day) {
        continue;
      }
      final ({DateTime? start, DateTime? end}) win = examWindowFor(exam);
      final bool finished = win.end != null
          ? !win.end!.isAfter(now)
          : exam.isFinishedAt(now);
      final bool ongoing =
          win.start != null &&
          win.end != null &&
          !now.isBefore(win.start!) &&
          now.isBefore(win.end!);
      todayExams.add(
        ScheduledExamState(
          exam: exam,
          startTime: win.start,
          endTime: win.end,
          isOngoing: ongoing,
          isFinished: finished,
        ),
      );
    }
    todayExams.sort((ScheduledExamState a, ScheduledExamState b) {
      if (a.isFinished != b.isFinished) return a.isFinished ? 1 : -1;
      final DateTime? as = a.startTime;
      final DateTime? bs = b.startTime;
      if (as != null && bs != null) return as.compareTo(bs);
      return a.exam.timeRange.compareTo(b.exam.timeRange);
    });

    // 1.5) 明日考试与未来最近一场未结束考试
    final List<ScheduledExamState> tomorrowExams = <ScheduledExamState>[];
    final List<ExamItem> futureExams = <ExamItem>[];
    for (final ExamItem exam in exams) {
      if (!exam.isFinishedAt(now)) {
        futureExams.add(exam);
      }
      if (exam.date.year == tomorrow.year &&
          exam.date.month == tomorrow.month &&
          exam.date.day == tomorrow.day) {
        final ({DateTime? start, DateTime? end}) win = examWindowFor(exam);
        tomorrowExams.add(
          ScheduledExamState(
            exam: exam,
            startTime: win.start,
            endTime: win.end,
            isOngoing: false,
            isFinished: false,
          ),
        );
      }
    }
    tomorrowExams.sort((ScheduledExamState a, ScheduledExamState b) {
      final DateTime? as = a.startTime;
      final DateTime? bs = b.startTime;
      if (as != null && bs != null) return as.compareTo(bs);
      return a.exam.timeRange.compareTo(b.exam.timeRange);
    });
    futureExams.sort((ExamItem a, ExamItem b) {
      final int dayCmp = DateTime(
        a.date.year,
        a.date.month,
        a.date.day,
      ).compareTo(DateTime(b.date.year, b.date.month, b.date.day));
      if (dayCmp != 0) return dayCmp;
      return a.timeRange.compareTo(b.timeRange);
    });
    final ExamItem? nextUpcomingExam =
        futureExams.isNotEmpty ? futureExams.first : null;

    // 2) 今日课程实时三态
    final List<ScheduledClass> rawToday = List<ScheduledClass>.from(
      classesForDate(today),
    )..sort((ScheduledClass a, ScheduledClass b) =>
        a.slot.startNode.compareTo(b.slot.startNode));

    final List<ScheduledCourseState> todayAll = <ScheduledCourseState>[];
    final List<ScheduledCourseState> todayActive = <ScheduledCourseState>[];
    final List<ScheduledCourseState> todayFinished = <ScheduledCourseState>[];

    bool assignedNextUp = false;
    for (final ScheduledClass sc in rawToday) {
      final ({DateTime start, DateTime end}) win = classWindowFor(
        today,
        sc.slot,
      );
      final bool ending = isLastSessionOfCourse(
        course: sc.course,
        slot: sc.slot,
        currentWeek: todayWeek,
      );

      final CourseSessionStatus status;
      int untilStart = 0;
      int untilEnd = 0;

      if (!win.end.isAfter(now)) {
        status = CourseSessionStatus.finished;
      } else if (!now.isBefore(win.start)) {
        status = CourseSessionStatus.ongoing;
        untilEnd = _ceilMinutes(win.end.difference(now));
      } else if (!assignedNextUp) {
        status = CourseSessionStatus.nextUp;
        assignedNextUp = true;
        untilStart = _ceilMinutes(win.start.difference(now));
      } else {
        status = CourseSessionStatus.upcoming;
        untilStart = _ceilMinutes(win.start.difference(now));
      }

      final ScheduledCourseState state = ScheduledCourseState(
        item: sc,
        date: today,
        startTime: win.start,
        endTime: win.end,
        status: status,
        minutesUntilStart: untilStart,
        minutesUntilEnd: untilEnd,
        isEndingCourse: ending,
      );
      todayAll.add(state);
      if (status == CourseSessionStatus.finished) {
        todayFinished.add(state);
      } else {
        todayActive.add(state);
      }
    }

    // 3) 明日课程状态
    final List<ScheduledCourseState> tomorrowClasses = _buildFutureDayCourses(
      date: tomorrow,
      classes: classesForDate(tomorrow),
      week: tomorrowWeek,
      now: now,
    );
    final bool hasTomorrowEarlyEight =
        showTomorrowWhenDone &&
        tomorrowClasses.any(
          (ScheduledCourseState c) => c.item.slot.startNode == 1,
        );

    final bool hasActiveExamToday = todayExams.any(
      (ScheduledExamState e) => !e.isFinished,
    );
    final bool allFinishedToday = todayActive.isEmpty && !hasActiveExamToday;
    final bool showingTomorrow =
        showTomorrowWhenDone &&
        allFinishedToday &&
        (tomorrowClasses.isNotEmpty || tomorrowExams.isNotEmpty);
    final bool isTomorrowWeekendNoClass =
        showTomorrowWhenDone &&
        tomorrowClasses.isEmpty &&
        tomorrowExams.isEmpty &&
        (tomorrow.weekday == DateTime.saturday ||
            tomorrow.weekday == DateTime.sunday);

    // 4) 开启明日预览且明日无课时，向后扫描未来 7 天找到最近一个有课日
    NextClassDayPreview? nextClassDay;
    if (showTomorrowWhenDone) {
      if (tomorrowClasses.isNotEmpty) {
        nextClassDay = NextClassDayPreview(
          date: tomorrow,
          daysFromToday: 1,
          weekdayLabel: weekdayLabel(tomorrow.weekday),
          courses: tomorrowClasses,
          hasEarlyEight: hasTomorrowEarlyEight,
        );
      } else {
        for (int offset = 2; offset <= 7; offset++) {
          final DateTime targetDate = today.add(Duration(days: offset));
          final List<ScheduledClass> dayRaw = classesForDate(targetDate);
          if (dayRaw.isEmpty) continue;
          final List<ScheduledCourseState> built = _buildFutureDayCourses(
            date: targetDate,
            classes: dayRaw,
            week: resolveWeek(targetDate),
            now: now,
          );
          nextClassDay = NextClassDayPreview(
            date: targetDate,
            daysFromToday: offset,
            weekdayLabel: weekdayLabel(targetDate.weekday),
            courses: built,
            hasEarlyEight: built.any(
              (ScheduledCourseState c) => c.item.slot.startNode == 1,
            ),
          );
          break;
        }
      }
    }

    return HomeSchedulePlan(
      now: now,
      todayDate: today,
      tomorrowDate: tomorrow,
      todayExams: List<ScheduledExamState>.unmodifiable(todayExams),
      tomorrowExams: List<ScheduledExamState>.unmodifiable(tomorrowExams),
      nextUpcomingExam: nextUpcomingExam,
      todayAll: List<ScheduledCourseState>.unmodifiable(todayAll),
      todayActive: List<ScheduledCourseState>.unmodifiable(todayActive),
      todayFinished: List<ScheduledCourseState>.unmodifiable(todayFinished),
      tomorrowClasses: List<ScheduledCourseState>.unmodifiable(tomorrowClasses),
      allFinishedToday: allFinishedToday,
      showingTomorrow: showingTomorrow,
      hasTomorrowEarlyEight: hasTomorrowEarlyEight,
      isTomorrowWeekendNoClass: isTomorrowWeekendNoClass,
      nextClassDay: nextClassDay,
      tomorrowPreviewEnabled: showTomorrowWhenDone,
    );
  }

  static List<ScheduledCourseState> _buildFutureDayCourses({
    required DateTime date,
    required List<ScheduledClass> classes,
    required int week,
    required DateTime now,
  }) {
    final List<ScheduledClass> sorted = List<ScheduledClass>.from(classes)
      ..sort(
        (ScheduledClass a, ScheduledClass b) =>
            a.slot.startNode.compareTo(b.slot.startNode),
      );
    return sorted
        .map((ScheduledClass sc) {
          final ({DateTime start, DateTime end}) win = classWindowFor(
            date,
            sc.slot,
          );
          return ScheduledCourseState(
            item: sc,
            date: date,
            startTime: win.start,
            endTime: win.end,
            status: CourseSessionStatus.upcoming,
            minutesUntilStart: _ceilMinutes(win.start.difference(now)),
            minutesUntilEnd: 0,
            isEndingCourse: isLastSessionOfCourse(
              course: sc.course,
              slot: sc.slot,
              currentWeek: week,
            ),
          );
        })
        .toList(growable: false);
  }

  static int _ceilMinutes(Duration d) {
    if (d.inSeconds <= 0) return 0;
    return (d.inSeconds + 59) ~/ 60;
  }

  static DateTime _parseTimeOn(DateTime date, String hhmm) {
    final List<String> parts = hhmm.split(':');
    final int h = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 8 : 8;
    final int m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return DateTime(date.year, date.month, date.day, h, m);
  }
}
