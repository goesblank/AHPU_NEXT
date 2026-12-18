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

  int get startMinutes => _parseHm(start);
  int get endMinutes => _parseHm(end);
  int get durationMinutes => endMinutes - startMinutes;

  static int _parseHm(String hm) {
    final List<String> parts = hm.split(':');
    if (parts.length != 2) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }
}

/// 预备铃时刻。
class AhpuPrepBell {
  const AhpuPrepBell({required this.section, required this.time});

  final String section;
  final String time;

  int get minutes => AhpuBellPeriod._parseHm(time);
}

/// 当日作息表实时所处阶段枚举。
enum AhpuBellPhase { beforeDay, prepBell, inClass, inBreak, afterDay }

/// 当日作息表按系统时钟推算的实时状态快照。
class AhpuScheduleLiveStatus {
  const AhpuScheduleLiveStatus({
    required this.now,
    required this.phase,
    required this.title,
    required this.subtitle,
    required this.dayProgress,
    this.segmentProgress,
    this.currentPeriod,
    this.nextPeriod,
    this.afterPeriodNode,
    this.activePrepSection,
  });

  final DateTime now;
  final AhpuBellPhase phase;
  final String title;
  final String subtitle;
  final double dayProgress;
  final double? segmentProgress;
  final AhpuBellPeriod? currentPeriod;
  final AhpuBellPeriod? nextPeriod;

  /// 若当前处于课间/午休，记录刚刚结束的节次号（1..11），用于在作息表中插入实时时间线。
  final int? afterPeriodNode;
  final String? activePrepSection;

  String get clockText =>
      '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

  static String formatRemainingMinutes(int minutes) {
    final int m = minutes < 0 ? 0 : minutes;
    if (m >= 60) {
      final int h = m ~/ 60;
      final int rem = m % 60;
      return rem == 0 ? '$h 小时' : '$h 小时 $rem 分钟';
    }
    return '$m 分钟';
  }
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

  /// 按当前系统时钟解析 12 节作息表所处的实时阶段（上课中 / 预备铃 / 课间 / 午休 / 已结束）。
  static AhpuScheduleLiveStatus liveScheduleStatusAt(DateTime now) {
    final int curMin = now.hour * 60 + now.minute;
    final int dayStart = prepBells.first.minutes; // 07:50
    final int dayEnd = standardPeriods.last.endMinutes; // 21:25
    final double dayProgress = ((curMin - dayStart) / (dayEnd - dayStart))
        .clamp(0.0, 1.0);

    // 1) 早间预备铃之前
    if (curMin < dayStart) {
      final int toPrep = dayStart - curMin;
      return AhpuScheduleLiveStatus(
        now: now,
        phase: AhpuBellPhase.beforeDay,
        title: '早间准备中',
        subtitle:
            '距上午预备铃 (${prepBells.first.time}) 还有 ${AhpuScheduleLiveStatus.formatRemainingMinutes(toPrep)}',
        dayProgress: 0.0,
        nextPeriod: standardPeriods.first,
        activePrepSection: '上午',
      );
    }

    // 2) 今日全部作息已结束
    if (curMin >= dayEnd) {
      return AhpuScheduleLiveStatus(
        now: now,
        phase: AhpuBellPhase.afterDay,
        title: '今日作息已结束',
        subtitle: '明日 07:50 上午预备铃 · 08:00 第 1 节开课',
        dayProgress: 1.0,
      );
    }

    // 3) 正在某一节上课中
    for (int i = 0; i < standardPeriods.length; i++) {
      final AhpuBellPeriod period = standardPeriods[i];
      if (curMin >= period.startMinutes && curMin < period.endMinutes) {
        final int elapsed = curMin - period.startMinutes;
        final int remain = period.endMinutes - curMin;
        final AhpuBellPeriod? next = i + 1 < standardPeriods.length
            ? standardPeriods[i + 1]
            : null;
        return AhpuScheduleLiveStatus(
          now: now,
          phase: AhpuBellPhase.inClass,
          title: '正在第 ${period.node} 节 (${period.section})',
          subtitle:
              '已进行 $elapsed 分钟 · 距下课 (${period.end}) 还有 ${AhpuScheduleLiveStatus.formatRemainingMinutes(remain)}',
          dayProgress: dayProgress,
          segmentProgress: (elapsed / period.durationMinutes).clamp(0.0, 1.0),
          currentPeriod: period,
          nextPeriod: next,
        );
      }
    }

    // 4) 预备铃时段（07:50-08:00 / 14:20-14:30 / 18:50-19:00）
    const Map<String, int> prepTargetNode = <String, int>{
      '上午': 1,
      '下午': 6,
      '晚上': 10,
    };
    for (final AhpuPrepBell bell in prepBells) {
      final int targetNode = prepTargetNode[bell.section] ?? 1;
      final AhpuBellPeriod targetPeriod = standardPeriods[targetNode - 1];
      if (curMin >= bell.minutes && curMin < targetPeriod.startMinutes) {
        final int remain = targetPeriod.startMinutes - curMin;
        final int total = targetPeriod.startMinutes - bell.minutes;
        return AhpuScheduleLiveStatus(
          now: now,
          phase: AhpuBellPhase.prepBell,
          title: '${bell.section}预备铃已响',
          subtitle:
              '距第 ${targetPeriod.node} 节 (${targetPeriod.start}) 还有 ${AhpuScheduleLiveStatus.formatRemainingMinutes(remain)}',
          dayProgress: dayProgress,
          segmentProgress: total > 0
              ? ((curMin - bell.minutes) / total).clamp(0.0, 1.0)
              : 0.0,
          nextPeriod: targetPeriod,
          afterPeriodNode: targetNode > 1 ? targetNode - 1 : null,
          activePrepSection: bell.section,
        );
      }
    }

    // 5) 课间 / 大课间 / 午休 / 傍晚休息
    for (int i = 0; i < standardPeriods.length - 1; i++) {
      final AhpuBellPeriod prev = standardPeriods[i];
      final AhpuBellPeriod next = standardPeriods[i + 1];
      if (curMin >= prev.endMinutes && curMin < next.startMinutes) {
        final int totalBreak = next.startMinutes - prev.endMinutes;
        final int elapsed = curMin - prev.endMinutes;
        final int remain = next.startMinutes - curMin;
        final String label = switch (prev.node) {
          5 => '午休时间',
          9 => '傍晚休息',
          2 => '上午大课间',
          _ => '课间休息',
        };
        final String? upcomingPrep = prev.node == 5
            ? '下午'
            : (prev.node == 9 ? '晚上' : null);
        return AhpuScheduleLiveStatus(
          now: now,
          phase: AhpuBellPhase.inBreak,
          title: label,
          subtitle:
              '距第 ${next.node} 节 (${next.start}) 还有 ${AhpuScheduleLiveStatus.formatRemainingMinutes(remain)}',
          dayProgress: dayProgress,
          segmentProgress: totalBreak > 0
              ? (elapsed / totalBreak).clamp(0.0, 1.0)
              : 0.0,
          nextPeriod: next,
          afterPeriodNode: prev.node,
          activePrepSection: upcomingPrep,
        );
      }
    }

    return AhpuScheduleLiveStatus(
      now: now,
      phase: AhpuBellPhase.afterDay,
      title: '今日作息已结束',
      subtitle: '明日 07:50 上午预备铃 · 08:00 第 1 节开课',
      dayProgress: 1.0,
    );
  }
}
