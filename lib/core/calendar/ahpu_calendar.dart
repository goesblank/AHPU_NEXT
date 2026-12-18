import '../config/campus_config.dart';

/// 安徽工程大学单节作息时间（1..12 节）。
class AhpuBellPeriod {
  const AhpuBellPeriod({
    required this.node,
    required this.section,
    required this.start,
    required this.end,
  });

  final int node;
  final String section;
  final String start;
  final String end;

  String get range => '$start-$end';
}

/// 预备铃时刻。
class AhpuPrepBell {
  const AhpuPrepBell({required this.section, required this.time});

  final String section;
  final String time;
}

/// 校历特殊日期与节假日标记。
class AhpuCalendarDayMark {
  const AhpuCalendarDayMark({
    required this.year,
    required this.month,
    required this.day,
    required this.label,
    this.isStatutoryHoliday = false,
  });

  final int year;
  final int month;
  final int day;
  final String label;
  final bool isStatutoryHoliday;

  DateTime get date => DateTime(year, month, day);
}

/// 学期重要事项节点。
class AhpuCalendarMilestone {
  const AhpuCalendarMilestone({
    required this.title,
    required this.detail,
    this.start,
    this.end,
  });

  final String title;
  final String detail;
  final DateTime? start;
  final DateTime? end;

  bool containsDate(DateTime date) {
    final DateTime? s = start;
    if (s == null) return false;
    final DateTime d = DateTime(date.year, date.month, date.day);
    final DateTime e = end ?? s;
    return !d.isBefore(DateTime(s.year, s.month, s.day)) &&
        !d.isAfter(DateTime(e.year, e.month, e.day));
  }
}

/// 单个学期校历定义。
class AhpuSemesterCalendar {
  const AhpuSemesterCalendar({
    required this.year,
    required this.term,
    required this.title,
    required this.prepWeekStart,
    required this.start,
    required this.end,
    required this.maxWeeks,
    required this.vacationStart,
    required this.vacationWeeks,
    required this.milestones,
    required this.dayMarks,
  });

  final int year;
  final String term;
  final String title;
  final DateTime prepWeekStart;
  final DateTime start;
  final DateTime end;
  final int maxWeeks;
  final DateTime vacationStart;
  final int vacationWeeks;
  final List<AhpuCalendarMilestone> milestones;
  final List<AhpuCalendarDayMark> dayMarks;

  String get termCode => '$year-${year + 1}-$term';
  DateTime get calendarEnd => end.add(Duration(days: vacationWeeks * 7));

  static DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  bool isBeforeStart(DateTime date) => _dayOnly(date).isBefore(_dayOnly(start));

  bool isInPrepWeek(DateTime date) {
    final DateTime d = _dayOnly(date);
    return !d.isBefore(_dayOnly(prepWeekStart)) && d.isBefore(_dayOnly(start));
  }

  bool isEnded(DateTime date) => _dayOnly(date).isAfter(_dayOnly(end));

  bool isInVacation(DateTime date) {
    final DateTime d = _dayOnly(date);
    return !d.isBefore(_dayOnly(vacationStart)) &&
        !d.isAfter(_dayOnly(calendarEnd));
  }

  int weekOf(DateTime date) {
    final int diff = DateTime.utc(date.year, date.month, date.day)
        .difference(DateTime.utc(start.year, start.month, start.day))
        .inDays;
    return (diff / 7).floor() + 1;
  }

  double progressAt(DateTime date) {
    if (maxWeeks <= 0 || isBeforeStart(date)) return 0.0;
    if (isEnded(date)) return 1.0;
    return (weekOf(date) / maxWeeks).clamp(0.0, 1.0);
  }

  String statusLabelAt(DateTime date) {
    if (isInPrepWeek(date)) return '预备周';
    if (isBeforeStart(date)) return '未开学';
    if (isInVacation(date) || isEnded(date)) return '寒假中';
    return '第 ${weekOf(date)} 周';
  }

  List<DateTime> datesOfWeek(int week) {
    final DateTime monday = DateTime(
      start.year,
      start.month,
      start.day + (week - 1) * 7,
    );
    return List<DateTime>.unmodifiable(<DateTime>[
      for (int i = 0; i < 7; i++)
        DateTime(monday.year, monday.month, monday.day + i),
    ]);
  }

  AhpuCalendarDayMark? markOn(DateTime date) {
    for (final AhpuCalendarDayMark mark in dayMarks) {
      if (mark.year == date.year &&
          mark.month == date.month &&
          mark.day == date.day) {
        return mark;
      }
    }
    return null;
  }

  List<AhpuCalendarMilestone> milestonesOn(DateTime date) =>
      milestones.where((AhpuCalendarMilestone m) => m.containsDate(date)).toList();
}

/// 安徽工程大学官方校历与 12 节作息单一事实来源。
abstract final class AhpuCalendar {
  static Uri get officialCalendarListUri =>
      Uri.https(CampusHosts.jwc, '/593/list.htm');

  static const String motto = '尚德敏学 · 唯实惟新';
  static const String spirit = '雨耕勤作 · 赤铸精工';

  static const List<AhpuPrepBell> prepBells = <AhpuPrepBell>[
    AhpuPrepBell(section: '上午', time: '07:50'),
    AhpuPrepBell(section: '下午', time: '14:20'),
    AhpuPrepBell(section: '晚上', time: '18:50'),
  ];

  static const List<AhpuBellPeriod> standardPeriods = <AhpuBellPeriod>[
    AhpuBellPeriod(node: 1, section: '上午', start: '08:00', end: '08:45'),
    AhpuBellPeriod(node: 2, section: '上午', start: '08:50', end: '09:35'),
    AhpuBellPeriod(node: 3, section: '上午', start: '09:55', end: '10:40'),
    AhpuBellPeriod(node: 4, section: '上午', start: '10:45', end: '11:30'),
    AhpuBellPeriod(node: 5, section: '上午', start: '11:35', end: '12:20'),
    AhpuBellPeriod(node: 6, section: '下午', start: '14:30', end: '15:15'),
    AhpuBellPeriod(node: 7, section: '下午', start: '15:20', end: '16:05'),
    AhpuBellPeriod(node: 8, section: '下午', start: '16:15', end: '17:00'),
    AhpuBellPeriod(node: 9, section: '下午', start: '17:05', end: '17:50'),
    AhpuBellPeriod(node: 10, section: '晚上', start: '19:00', end: '19:45'),
    AhpuBellPeriod(node: 11, section: '晚上', start: '19:50', end: '20:35'),
    AhpuBellPeriod(node: 12, section: '晚上', start: '20:40', end: '21:25'),
  ];

  static const List<String> campusVenueNotes = <String>[
    '本部大一、大二年级主要在 5 教、6 教上课，大三及以上年级主要在 4 教上课；研究生主要在 2 教上课。国际工程师学院主要在学习中心上课。',
    '其他教学场所参照执行。',
  ];

  static final AhpuSemesterCalendar semester2026Fall = AhpuSemesterCalendar(
    year: 2026,
    term: '1',
    title: '2026-2027学年第一学期',
    prepWeekStart: DateTime(2026, 8, 24),
    start: DateTime(2026, 8, 31),
    end: DateTime(2027, 1, 17),
    maxWeeks: 20,
    vacationStart: DateTime(2027, 1, 16),
    vacationWeeks: 4,
    milestones: <AhpuCalendarMilestone>[
      AhpuCalendarMilestone(
        title: '报到注册',
        detail: '老生 2026 年 8 月 29 日报到注册（8 月 31 日上课），新生 9 月 12、13 日报到。',
        start: DateTime(2026, 8, 29),
        end: DateTime(2026, 9, 13),
      ),
      const AhpuCalendarMilestone(
        title: '法定节假日',
        detail: '2026 年 9 月 25 日中秋放假、10 月 1 日国庆放假，2027 年 1 月 1 日元旦放假。',
      ),
      AhpuCalendarMilestone(
        title: '期中教学检查',
        detail: '2026 年 10 月 26 日—11 月 8 日（第 9–10 周）。',
        start: DateTime(2026, 10, 26),
        end: DateTime(2026, 11, 8),
      ),
      AhpuCalendarMilestone(
        title: '考试及实践周',
        detail: '2027 年 1 月 4 日—1 月 15 日（第 19–20 周）。',
        start: DateTime(2027, 1, 4),
        end: DateTime(2027, 1, 15),
      ),
      AhpuCalendarMilestone(
        title: '寒假',
        detail: '2027 年 1 月 16 日开始（2 月 5 日除夕、2 月 6 日春节、2 月 20 日元宵节）。',
        start: DateTime(2027, 1, 16),
        end: DateTime(2027, 2, 14),
      ),
    ],
    dayMarks: const <AhpuCalendarDayMark>[
      AhpuCalendarDayMark(year: 2026, month: 8, day: 29, label: '老生报到'),
      AhpuCalendarDayMark(year: 2026, month: 8, day: 31, label: '开学'),
      AhpuCalendarDayMark(year: 2026, month: 9, day: 7, label: '白露'),
      AhpuCalendarDayMark(year: 2026, month: 9, day: 10, label: '教师节'),
      AhpuCalendarDayMark(year: 2026, month: 9, day: 12, label: '新生报到'),
      AhpuCalendarDayMark(year: 2026, month: 9, day: 13, label: '新生报到'),
      AhpuCalendarDayMark(year: 2026, month: 9, day: 23, label: '秋分'),
      AhpuCalendarDayMark(
        year: 2026,
        month: 9,
        day: 25,
        label: '中秋节',
        isStatutoryHoliday: true,
      ),
      AhpuCalendarDayMark(
        year: 2026,
        month: 10,
        day: 1,
        label: '国庆节',
        isStatutoryHoliday: true,
      ),
      AhpuCalendarDayMark(year: 2026, month: 10, day: 8, label: '寒露'),
      AhpuCalendarDayMark(year: 2026, month: 10, day: 23, label: '霜降'),
      AhpuCalendarDayMark(year: 2026, month: 11, day: 7, label: '立冬'),
      AhpuCalendarDayMark(year: 2026, month: 11, day: 22, label: '小雪'),
      AhpuCalendarDayMark(year: 2026, month: 12, day: 7, label: '大雪'),
      AhpuCalendarDayMark(year: 2026, month: 12, day: 22, label: '冬至'),
      AhpuCalendarDayMark(
        year: 2027,
        month: 1,
        day: 1,
        label: '元旦',
        isStatutoryHoliday: true,
      ),
      AhpuCalendarDayMark(year: 2027, month: 1, day: 4, label: '考试周'),
      AhpuCalendarDayMark(year: 2027, month: 1, day: 5, label: '小寒'),
      AhpuCalendarDayMark(year: 2027, month: 1, day: 15, label: '腊八'),
      AhpuCalendarDayMark(year: 2027, month: 1, day: 16, label: '寒假始'),
      AhpuCalendarDayMark(year: 2027, month: 1, day: 20, label: '大寒'),
      AhpuCalendarDayMark(year: 2027, month: 2, day: 4, label: '立春'),
      AhpuCalendarDayMark(year: 2027, month: 2, day: 5, label: '除夕'),
      AhpuCalendarDayMark(
        year: 2027,
        month: 2,
        day: 6,
        label: '春节',
        isStatutoryHoliday: true,
      ),
    ],
  );

  static final List<AhpuSemesterCalendar> semesters =
      List<AhpuSemesterCalendar>.unmodifiable(<AhpuSemesterCalendar>[
        semester2026Fall,
      ]);

  static const Map<String, String> builtinTermStartDates = <String, String>{
    '2026-2027-1': '2026-08-31',
  };

  static AhpuSemesterCalendar semesterForDate(DateTime date) {
    final DateTime day = DateTime(date.year, date.month, date.day);
    for (final AhpuSemesterCalendar s in semesters) {
      if (!day.isBefore(s.prepWeekStart) && !day.isAfter(s.calendarEnd)) {
        return s;
      }
    }
    return semesters.first;
  }
}
