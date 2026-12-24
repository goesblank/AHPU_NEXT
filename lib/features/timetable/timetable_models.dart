import 'package:flutter/material.dart';

/// 清洗可能混入的树维 EAMS JS 表达式残留（如 `actTeacherName.join(,)`）。
String sanitizeTeacherName(String raw) {
  final String t = raw.trim();
  if (t.isEmpty) return '';
  final String lower = t.toLowerCase();
  if (lower.contains('actteachername') ||
      lower.contains('actteacherid') ||
      lower.contains('.join(') ||
      lower.contains('teachers[') ||
      t == ')' ||
      t == '(') {
    return '';
  }
  return t;
}

/// 单个上课时间段（同课程可含多个周次/教室/节次槽）。
@immutable
class CourseSlot {
  const CourseSlot({
    required this.dayOfWeek,
    required this.startNode,
    required this.endNode,
    required this.weeks,
    this.teacher = '',
    this.room = '',
    this.remark = '',
  });

  /// 星期 1..7（1 = 周一，7 = 周日）。
  final int dayOfWeek;

  /// 开始节次（1..12）。
  final int startNode;

  /// 结束节次（1..12）。
  final int endNode;

  /// 生效教学周集合（1-based，如 `[1, 2, 3, ...]`）。
  final List<int> weeks;

  final String teacher;
  final String room;
  final String remark;

  int get span => (endNode - startNode + 1).clamp(1, 12);

  bool occursInWeek(int week) => weeks.contains(week);

  /// 格式化周次范围（如 `1-16周`、`1-15单周`）。
  String get weeksLabel {
    if (weeks.isEmpty) return '';
    final List<int> sorted = List<int>.from(weeks)..sort();
    final List<String> segs = <String>[];
    int start = sorted.first;
    int prev = sorted.first;
    for (int i = 1; i < sorted.length; i++) {
      if (sorted[i] == prev + 1) {
        prev = sorted[i];
      } else {
        segs.add(start == prev ? '$start' : '$start-$prev');
        start = prev = sorted[i];
      }
    }
    segs.add(start == prev ? '$start' : '$start-$prev');
    return '${segs.join(',')}周';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'dayOfWeek': dayOfWeek,
    'startNode': startNode,
    'endNode': endNode,
    'weeks': weeks,
    'teacher': teacher,
    'room': room,
    'remark': remark,
  };

  factory CourseSlot.fromJson(Map<String, dynamic> json) => CourseSlot(
    dayOfWeek: (json['dayOfWeek'] as num).toInt(),
    startNode: (json['startNode'] as num).toInt(),
    endNode: (json['endNode'] as num).toInt(),
    weeks: <int>[
      for (final Object? w in (json['weeks'] as List<dynamic>? ?? const <dynamic>[]))
        if (w is num) w.toInt(),
    ],
    teacher: sanitizeTeacherName('${json['teacher'] ?? ''}'),
    room: '${json['room'] ?? ''}',
    remark: '${json['remark'] ?? ''}',
  );
}

/// 单门课程及其全部排课时间段。
@immutable
class CourseItem {
  const CourseItem({
    required this.id,
    required this.name,
    this.code = '',
    this.credit,
    this.isManual = false,
    required this.slots,
  });

  final String id;
  final String name;
  final String code;
  final double? credit;
  final bool isManual;
  final List<CourseSlot> slots;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'code': code,
    if (credit != null) 'credit': credit,
    'isManual': isManual,
    'slots': <Map<String, dynamic>>[
      for (final CourseSlot s in slots) s.toJson(),
    ],
  };

  factory CourseItem.fromJson(Map<String, dynamic> json) => CourseItem(
    id: '${json['id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    code: '${json['code'] ?? ''}',
    credit: (json['credit'] as num?)?.toDouble(),
    isManual: json['isManual'] as bool? ?? false,
    slots: <CourseSlot>[
      for (final Object? s in (json['slots'] as List<dynamic>? ?? const <dynamic>[]))
        if (s is Map) CourseSlot.fromJson(Map<String, dynamic>.from(s)),
    ],
  );
}

/// 单个课程在某一周次某天的展开视图项。
@immutable
class ScheduledClass {
  const ScheduledClass({
    required this.course,
    required this.slot,
  });

  final CourseItem course;
  final CourseSlot slot;
}

/// 已排定的考试安排条目。
@immutable
class ExamItem {
  const ExamItem({
    required this.id,
    required this.courseName,
    required this.date,
    required this.timeRange,
    this.room = '',
    this.seat = '',
    this.batchName = '',
    this.status = '',
  });

  final String id;
  final String courseName;
  final DateTime date;
  final String timeRange;
  final String room;
  final String seat;
  final String batchName;
  final String status;

  bool isFinishedAt(DateTime now) {
    final RegExpMatch? m = RegExp(
      r'(\d{1,2}):(\d{2})\s*[-~～—–]\s*(\d{1,2}):(\d{2})',
    ).firstMatch(timeRange);
    if (m != null) {
      final int endH = int.tryParse(m.group(3)!) ?? 23;
      final int endM = int.tryParse(m.group(4)!) ?? 59;
      if (endH >= 0 && endH <= 23 && endM >= 0 && endM <= 59) {
        return now.isAfter(DateTime(date.year, date.month, date.day, endH, endM));
      }
    }
    final DateTime endOfDay = DateTime(date.year, date.month, date.day, 23, 59);
    return now.isAfter(endOfDay);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'courseName': courseName,
    'date': date.toIso8601String(),
    'timeRange': timeRange,
    'room': room,
    'seat': seat,
    'batchName': batchName,
    'status': status,
  };

  factory ExamItem.fromJson(Map<String, dynamic> json) => ExamItem(
    id: '${json['id'] ?? ''}',
    courseName: '${json['courseName'] ?? ''}',
    date: DateTime.parse('${json['date']}'),
    timeRange: '${json['timeRange'] ?? ''}',
    room: '${json['room'] ?? ''}',
    seat: '${json['seat'] ?? ''}',
    batchName: '${json['batchName'] ?? ''}',
    status: '${json['status'] ?? ''}',
  );
}

/// 考试时间待定课程。
@immutable
class UnscheduledExam {
  const UnscheduledExam({
    required this.courseName,
    this.courseCode = '',
    this.remark = '',
  });

  final String courseName;
  final String courseCode;
  final String remark;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'courseName': courseName,
    'courseCode': courseCode,
    'remark': remark,
  };

  factory UnscheduledExam.fromJson(Map<String, dynamic> json) =>
      UnscheduledExam(
        courseName: '${json['courseName'] ?? ''}',
        courseCode: '${json['courseCode'] ?? ''}',
        remark: '${json['remark'] ?? ''}',
      );
}

/// 教务学期选项。
@immutable
class EamsTermOption {
  const EamsTermOption({
    required this.semesterId,
    required this.termCode,
    required this.displayName,
  });

  final String semesterId;
  final String termCode;
  final String displayName;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'semesterId': semesterId,
    'termCode': termCode,
    'displayName': displayName,
  };

  factory EamsTermOption.fromJson(Map<String, dynamic> json) => EamsTermOption(
    semesterId: '${json['semesterId'] ?? ''}',
    termCode: '${json['termCode'] ?? ''}',
    displayName: '${json['displayName'] ?? ''}',
  );
}

/// 完整学期课表与考试快照。
@immutable
class TimetableSnapshot {
  const TimetableSnapshot({
    required this.termCode,
    required this.courses,
    required this.exams,
    required this.unscheduledExams,
    required this.fetchedAt,
  });

  final String termCode;
  final List<CourseItem> courses;
  final List<ExamItem> exams;
  final List<UnscheduledExam> unscheduledExams;
  final DateTime fetchedAt;

  /// 获取某教学周某天（1..7）的全部排课，按起始节次升序排列。
  List<ScheduledClass> classesOn({
    required int week,
    required int dayOfWeek,
  }) {
    final List<ScheduledClass> list = <ScheduledClass>[];
    for (final CourseItem c in courses) {
      for (final CourseSlot s in c.slots) {
        if (s.dayOfWeek == dayOfWeek && s.occursInWeek(week)) {
          list.add(ScheduledClass(course: c, slot: s));
        }
      }
    }
    list.sort(
      (ScheduledClass a, ScheduledClass b) =>
          a.slot.startNode.compareTo(b.slot.startNode),
    );
    return list;
  }

  TimetableSnapshot copyWith({
    List<CourseItem>? courses,
    List<ExamItem>? exams,
    List<UnscheduledExam>? unscheduledExams,
    DateTime? fetchedAt,
  }) {
    return TimetableSnapshot(
      termCode: termCode,
      courses: courses ?? this.courses,
      exams: exams ?? this.exams,
      unscheduledExams: unscheduledExams ?? this.unscheduledExams,
      fetchedAt: fetchedAt ?? this.fetchedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'termCode': termCode,
    'courses': <Map<String, dynamic>>[
      for (final CourseItem c in courses) c.toJson(),
    ],
    'exams': <Map<String, dynamic>>[
      for (final ExamItem e in exams) e.toJson(),
    ],
    'unscheduledExams': <Map<String, dynamic>>[
      for (final UnscheduledExam u in unscheduledExams) u.toJson(),
    ],
    'fetchedAt': fetchedAt.toIso8601String(),
  };

  factory TimetableSnapshot.fromJson(Map<String, dynamic> json) =>
      TimetableSnapshot(
        termCode: '${json['termCode'] ?? ''}',
        courses: <CourseItem>[
          for (final Object? c in (json['courses'] as List<dynamic>? ?? const <dynamic>[]))
            if (c is Map) CourseItem.fromJson(Map<String, dynamic>.from(c)),
        ],
        exams: <ExamItem>[
          for (final Object? e in (json['exams'] as List<dynamic>? ?? const <dynamic>[]))
            if (e is Map) ExamItem.fromJson(Map<String, dynamic>.from(e)),
        ],
        unscheduledExams: <UnscheduledExam>[
          for (final Object? u in (json['unscheduledExams'] as List<dynamic>? ?? const <dynamic>[]))
            if (u is Map)
              UnscheduledExam.fromJson(Map<String, dynamic>.from(u)),
        ],
        fetchedAt: DateTime.parse('${json['fetchedAt']}'),
      );
}

/// 课表内置 4 套精选课程配色方案。
enum TimetablePalettePreset {
  ocean('经典海韵', <Color>[
    Color(0xFF0082EF),
    Color(0xFF0D9488),
    Color(0xFFEA580C),
    Color(0xFF7C3AED),
    Color(0xFFDC2655),
    Color(0xFF2563EB),
    Color(0xFF059669),
    Color(0xFFD97706),
  ]),
  morandi('莫兰迪柔彩', <Color>[
    Color(0xFF5B8FB9),
    Color(0xFF6B9E8A),
    Color(0xFFC87D64),
    Color(0xFF8B7AA8),
    Color(0xFFB86B77),
    Color(0xFF6A8EAE),
    Color(0xFF7FA67C),
    Color(0xFFC29B61),
  ]),
  candy('活力糖果', <Color>[
    Color(0xFF0EA5E9),
    Color(0xFFEC4899),
    Color(0xFFF59E0B),
    Color(0xFF8B5CF6),
    Color(0xFF10B981),
    Color(0xFFF43F5E),
    Color(0xFF6366F1),
    Color(0xFF14B8A6),
  ]),
  forest('深邃森林', <Color>[
    Color(0xFF047857),
    Color(0xFF1D4ED8),
    Color(0xFFB45309),
    Color(0xFF6D28D9),
    Color(0xFFBE123C),
    Color(0xFF0F766E),
    Color(0xFF4338CA),
    Color(0xFF15803D),
  ]);

  const TimetablePalettePreset(this.label, this.colors);
  final String label;
  final List<Color> colors;

  static TimetablePalettePreset fromIndex(int index) {
    if (index < 0 || index >= values.length) return TimetablePalettePreset.ocean;
    return values[index];
  }
}

/// 课表全量个性化设置（外观 / 首页与桌面 / 小组件 / 上课与次日提醒）。
@immutable
class TimetableSettings {
  const TimetableSettings({
    this.showWeekend = true,
    this.showNonCurrentWeek = false,
    this.showPeriodTime = true,
    this.cellHeight = 58.0,
    this.cellOpacity = 0.94,
    this.fontScaleIndex = 1,
    this.paletteIndex = 0,
    this.homeMaxItems = 2,
    this.homeMaxExams = 2,
    this.showTomorrowOnHome = true,
    this.widgetDualColumn = false,
    this.widgetLayoutMode = layoutFocusTimeline,
    this.widgetCompactStyle = compactFocusTime,
    this.widgetWeekStyle = weekBentoRows,
    this.widgetThemeMode = themeSystem,
    this.widgetOpacity = 0.90,
    this.widgetSyncPalette = true,
    this.widgetShowWeather = true,
    this.widgetShowTeacher = false,
    this.widgetShowRoom = true,
    this.widgetShowNodes = true,
    this.widgetShowRemaining = true,
    this.classReminderEnabled = false,
    this.classReminderLeadMinutes = 15,
    this.nextDayReminderEnabled = false,
    this.nextDayReminderMinute = 22 * 60,
    this.liveUpdatesEnabled = false,
    this.liveUpdatesLeadMinutes = 20,
    this.liveUpdatesShowExam = true,
    this.liveElectricityEnabled = true,
    this.liveElectricityThresholdYuan = 20.0,
    this.liveChipDisplayMode = liveChipSmart,
    this.liveShowNextClassHint = true,
    this.liveElectricityQuietNight = true,
  });

  static const String layoutFocusTimeline = 'focusTimeline';
  static const String layoutDualColumn = 'dualColumn';
  static const String layoutAgendaList = 'agendaList';

  static const String compactFocusTime = 'focusTime';
  static const String compactDualStack = 'compactStack';

  static const String weekBentoRows = 'bentoRows';
  static const String weekColorGrid = 'colorGrid';

  static const String themeSystem = 'system';
  static const String themeLight = 'light';
  static const String themeDark = 'dark';

  static const String liveChipSmart = 'smart';
  static const String liveChipCountdown = 'countdown';
  static const String liveChipRoomTime = 'roomTime';

  static const List<int> leadMinuteOptions = <int>[5, 10, 15, 20, 30];
  static const List<int> liveLeadMinuteOptions = <int>[10, 15, 20, 30];
  static const List<double> liveElectricityThresholdOptions = <double>[
    10,
    20,
    30,
    50,
  ];
  static const List<int> nextDayMinuteOptions = <int>[
    20 * 60,
    20 * 60 + 30,
    21 * 60,
    21 * 60 + 30,
    22 * 60,
    22 * 60 + 30,
    23 * 60,
  ];

  // 外观
  final bool showWeekend;
  final bool showNonCurrentWeek;
  final bool showPeriodTime;
  final double cellHeight;
  final double cellOpacity;
  final int fontScaleIndex; // 0 小, 1 标准, 2 大
  final int paletteIndex;

  // 首页与桌面
  final int homeMaxItems;
  final int homeMaxExams;
  final bool showTomorrowOnHome;

  // 桌面小组件（4×2/4×4 三套布局、2×2 双风格、4×6 双风格、独立明暗、不透明度、配色与天气联动）
  final bool widgetDualColumn;
  final String widgetLayoutMode;
  final String widgetCompactStyle;
  final String widgetWeekStyle;
  final String widgetThemeMode;
  final double widgetOpacity;
  final bool widgetSyncPalette;
  final bool widgetShowWeather;
  final bool widgetShowTeacher;
  final bool widgetShowRoom;
  final bool widgetShowNodes;
  final bool widgetShowRemaining;

  // 提醒
  final bool classReminderEnabled;
  final int classReminderLeadMinutes;
  final bool nextDayReminderEnabled;
  final int nextDayReminderMinute;

  // 课表实况通知（课前/课中/考前/考试中 + 宿舍低电费）
  final bool liveUpdatesEnabled;
  final int liveUpdatesLeadMinutes;
  final bool liveUpdatesShowExam;
  final bool liveElectricityEnabled;
  final double liveElectricityThresholdYuan;
  final String liveChipDisplayMode;
  final bool liveShowNextClassHint;
  final bool liveElectricityQuietNight;

  String get liveChipDisplayModeLabel => switch (liveChipDisplayMode) {
    liveChipCountdown => '倒计时',
    liveChipRoomTime => '教室时间',
    _ => '智能',
  };

  String get liveElectricityThresholdLabel {
    final double rounded = liveElectricityThresholdYuan.roundToDouble();
    if ((liveElectricityThresholdYuan - rounded).abs() < 0.01) {
      return '${rounded.toInt()}';
    }
    return liveElectricityThresholdYuan.toStringAsFixed(1);
  }

  String get liveUpdatesSummaryLabel {
    if (!liveUpdatesEnabled) {
      return '未开启 · 课前/课中、考试与低电费实况提醒';
    }
    final List<String> parts = <String>['已开启', '课前 $liveUpdatesLeadMinutes 分钟'];
    if (liveUpdatesShowExam) parts.add('考试联动');
    if (liveElectricityEnabled) {
      parts.add('电费 <$liveElectricityThresholdLabel 元');
    }
    return parts.join(' · ');
  }

  String get widgetLayoutLabel => switch (widgetLayoutMode) {
    layoutDualColumn => '今明双栏',
    layoutAgendaList => '极简清单',
    _ => '焦点时间轴',
  };

  String get widgetThemeLabel => switch (widgetThemeMode) {
    themeLight => '浅色',
    themeDark => '深色',
    _ => '跟随系统',
  };

  String get widgetSummaryLabel {
    final List<String> parts = <String>[
      widgetLayoutLabel,
      if (widgetThemeMode != themeSystem) widgetThemeLabel,
      '${(widgetOpacity * 100).round()}%',
      if (widgetShowWeather) '天气联动',
    ];
    return parts.join(' · ');
  }

  static String _normalizeLayoutMode(String? raw, {bool? legacyDualColumn}) {
    switch (raw) {
      case layoutFocusTimeline:
      case layoutDualColumn:
      case layoutAgendaList:
        return raw!;
      default:
        if (legacyDualColumn == false) return layoutAgendaList;
        return layoutFocusTimeline;
    }
  }

  static String _normalizeCompactStyle(String? raw) =>
      raw == compactDualStack ? compactDualStack : compactFocusTime;

  static String _normalizeWeekStyle(String? raw) =>
      raw == weekColorGrid ? weekColorGrid : weekBentoRows;

  static String _normalizeThemeMode(String? raw) => switch (raw) {
    themeLight => themeLight,
    themeDark => themeDark,
    _ => themeSystem,
  };

  static String _normalizeLiveChipDisplayMode(String? raw) => switch (raw) {
    liveChipCountdown => liveChipCountdown,
    liveChipRoomTime => liveChipRoomTime,
    _ => liveChipSmart,
  };

  TimetablePalettePreset get palette =>
      TimetablePalettePreset.fromIndex(paletteIndex);

  double get fontScaleFactor => switch (fontScaleIndex) {
    0 => 0.88,
    2 => 1.12,
    _ => 1.0,
  };

  String get fontScaleLabel => switch (fontScaleIndex) {
    0 => '小',
    2 => '大',
    _ => '标准',
  };

  String get nextDayTimeLabel =>
      '${(nextDayReminderMinute ~/ 60).toString().padLeft(2, '0')}:'
      '${(nextDayReminderMinute % 60).toString().padLeft(2, '0')}';

  TimetableSettings copyWith({
    bool? showWeekend,
    bool? showNonCurrentWeek,
    bool? showPeriodTime,
    double? cellHeight,
    double? cellOpacity,
    int? fontScaleIndex,
    int? paletteIndex,
    int? homeMaxItems,
    int? homeMaxExams,
    bool? showTomorrowOnHome,
    bool? widgetDualColumn,
    String? widgetLayoutMode,
    String? widgetCompactStyle,
    String? widgetWeekStyle,
    String? widgetThemeMode,
    double? widgetOpacity,
    bool? widgetSyncPalette,
    bool? widgetShowWeather,
    bool? widgetShowTeacher,
    bool? widgetShowRoom,
    bool? widgetShowNodes,
    bool? widgetShowRemaining,
    bool? classReminderEnabled,
    int? classReminderLeadMinutes,
    bool? nextDayReminderEnabled,
    int? nextDayReminderMinute,
    bool? liveUpdatesEnabled,
    int? liveUpdatesLeadMinutes,
    bool? liveUpdatesShowExam,
    bool? liveElectricityEnabled,
    double? liveElectricityThresholdYuan,
    String? liveChipDisplayMode,
    bool? liveShowNextClassHint,
    bool? liveElectricityQuietNight,
  }) {
    final String resolvedLayout = widgetLayoutMode != null
        ? _normalizeLayoutMode(widgetLayoutMode)
        : (widgetDualColumn != null
              ? (widgetDualColumn ? layoutDualColumn : layoutFocusTimeline)
              : this.widgetLayoutMode);
    return TimetableSettings(
      showWeekend: showWeekend ?? this.showWeekend,
      showNonCurrentWeek: showNonCurrentWeek ?? this.showNonCurrentWeek,
      showPeriodTime: showPeriodTime ?? this.showPeriodTime,
      cellHeight: (cellHeight ?? this.cellHeight).clamp(46.0, 76.0),
      cellOpacity: (cellOpacity ?? this.cellOpacity).clamp(0.60, 1.0),
      fontScaleIndex: (fontScaleIndex ?? this.fontScaleIndex).clamp(0, 2),
      paletteIndex: (paletteIndex ?? this.paletteIndex).clamp(
        0,
        TimetablePalettePreset.values.length - 1,
      ),
      homeMaxItems: (homeMaxItems ?? this.homeMaxItems).clamp(1, 99),
      homeMaxExams: (homeMaxExams ?? this.homeMaxExams).clamp(1, 99),
      showTomorrowOnHome: showTomorrowOnHome ?? this.showTomorrowOnHome,
      widgetDualColumn: resolvedLayout == layoutDualColumn,
      widgetLayoutMode: resolvedLayout,
      widgetCompactStyle: widgetCompactStyle != null
          ? _normalizeCompactStyle(widgetCompactStyle)
          : this.widgetCompactStyle,
      widgetWeekStyle: widgetWeekStyle != null
          ? _normalizeWeekStyle(widgetWeekStyle)
          : this.widgetWeekStyle,
      widgetThemeMode: widgetThemeMode != null
          ? _normalizeThemeMode(widgetThemeMode)
          : this.widgetThemeMode,
      widgetOpacity: (widgetOpacity ?? this.widgetOpacity).clamp(0.40, 1.0),
      widgetSyncPalette: widgetSyncPalette ?? this.widgetSyncPalette,
      widgetShowWeather: widgetShowWeather ?? this.widgetShowWeather,
      widgetShowTeacher: widgetShowTeacher ?? this.widgetShowTeacher,
      widgetShowRoom: widgetShowRoom ?? this.widgetShowRoom,
      widgetShowNodes: widgetShowNodes ?? this.widgetShowNodes,
      widgetShowRemaining: widgetShowRemaining ?? this.widgetShowRemaining,
      classReminderEnabled: classReminderEnabled ?? this.classReminderEnabled,
      classReminderLeadMinutes:
          classReminderLeadMinutes ?? this.classReminderLeadMinutes,
      nextDayReminderEnabled:
          nextDayReminderEnabled ?? this.nextDayReminderEnabled,
      nextDayReminderMinute:
          nextDayReminderMinute ?? this.nextDayReminderMinute,
      liveUpdatesEnabled: liveUpdatesEnabled ?? this.liveUpdatesEnabled,
      liveUpdatesLeadMinutes:
          (liveUpdatesLeadMinutes ?? this.liveUpdatesLeadMinutes).clamp(5, 60),
      liveUpdatesShowExam: liveUpdatesShowExam ?? this.liveUpdatesShowExam,
      liveElectricityEnabled:
          liveElectricityEnabled ?? this.liveElectricityEnabled,
      liveElectricityThresholdYuan:
          (liveElectricityThresholdYuan ?? this.liveElectricityThresholdYuan)
              .clamp(1.0, 500.0),
      liveChipDisplayMode: liveChipDisplayMode != null
          ? _normalizeLiveChipDisplayMode(liveChipDisplayMode)
          : this.liveChipDisplayMode,
      liveShowNextClassHint:
          liveShowNextClassHint ?? this.liveShowNextClassHint,
      liveElectricityQuietNight:
          liveElectricityQuietNight ?? this.liveElectricityQuietNight,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'showWeekend': showWeekend,
    'showNonCurrentWeek': showNonCurrentWeek,
    'showPeriodTime': showPeriodTime,
    'cellHeight': cellHeight,
    'cellOpacity': cellOpacity,
    'fontScaleIndex': fontScaleIndex,
    'paletteIndex': paletteIndex,
    'homeMaxItems': homeMaxItems,
    'homeMaxExams': homeMaxExams,
    'showTomorrowOnHome': showTomorrowOnHome,
    'widgetDualColumn': widgetLayoutMode == layoutDualColumn,
    'widgetLayoutMode': widgetLayoutMode,
    'widgetCompactStyle': widgetCompactStyle,
    'widgetWeekStyle': widgetWeekStyle,
    'widgetThemeMode': widgetThemeMode,
    'widgetOpacity': widgetOpacity,
    'widgetSyncPalette': widgetSyncPalette,
    'widgetShowWeather': widgetShowWeather,
    'widgetShowTeacher': widgetShowTeacher,
    'widgetShowRoom': widgetShowRoom,
    'widgetShowNodes': widgetShowNodes,
    'widgetShowRemaining': widgetShowRemaining,
    'classReminderEnabled': classReminderEnabled,
    'classReminderLeadMinutes': classReminderLeadMinutes,
    'nextDayReminderEnabled': nextDayReminderEnabled,
    'nextDayReminderMinute': nextDayReminderMinute,
    'liveUpdatesEnabled': liveUpdatesEnabled,
    'liveUpdatesLeadMinutes': liveUpdatesLeadMinutes,
    'liveUpdatesShowExam': liveUpdatesShowExam,
    'liveElectricityEnabled': liveElectricityEnabled,
    'liveElectricityThresholdYuan': liveElectricityThresholdYuan,
    'liveChipDisplayMode': liveChipDisplayMode,
    'liveShowNextClassHint': liveShowNextClassHint,
    'liveElectricityQuietNight': liveElectricityQuietNight,
  };

  factory TimetableSettings.fromJson(Map<String, dynamic> json) {
    final String layout = _normalizeLayoutMode(
      json['widgetLayoutMode'] as String?,
      legacyDualColumn: json['widgetDualColumn'] as bool?,
    );
    return TimetableSettings(
      showWeekend: json['showWeekend'] as bool? ?? true,
      showNonCurrentWeek: json['showNonCurrentWeek'] as bool? ?? false,
      showPeriodTime: json['showPeriodTime'] as bool? ?? true,
      cellHeight: (json['cellHeight'] as num?)?.toDouble() ?? 58.0,
      cellOpacity: (json['cellOpacity'] as num?)?.toDouble() ?? 0.94,
      fontScaleIndex: (json['fontScaleIndex'] as num?)?.toInt() ?? 1,
      paletteIndex: (json['paletteIndex'] as num?)?.toInt() ?? 0,
      homeMaxItems: (json['homeMaxItems'] as num?)?.toInt() ?? 2,
      homeMaxExams: (json['homeMaxExams'] as num?)?.toInt() ?? 2,
      showTomorrowOnHome: json['showTomorrowOnHome'] as bool? ?? true,
      widgetDualColumn: layout == layoutDualColumn,
      widgetLayoutMode: layout,
      widgetCompactStyle: _normalizeCompactStyle(
        json['widgetCompactStyle'] as String?,
      ),
      widgetWeekStyle: _normalizeWeekStyle(json['widgetWeekStyle'] as String?),
      widgetThemeMode: _normalizeThemeMode(json['widgetThemeMode'] as String?),
      widgetOpacity: ((json['widgetOpacity'] as num?)?.toDouble() ?? 0.90)
          .clamp(0.40, 1.0),
      widgetSyncPalette: json['widgetSyncPalette'] as bool? ?? true,
      widgetShowWeather: json['widgetShowWeather'] as bool? ?? true,
      widgetShowTeacher: json['widgetShowTeacher'] as bool? ?? false,
      widgetShowRoom: json['widgetShowRoom'] as bool? ?? true,
      widgetShowNodes: json['widgetShowNodes'] as bool? ?? true,
      widgetShowRemaining: json['widgetShowRemaining'] as bool? ?? true,
      classReminderEnabled: json['classReminderEnabled'] as bool? ?? false,
      classReminderLeadMinutes:
          (json['classReminderLeadMinutes'] as num?)?.toInt() ?? 15,
      nextDayReminderEnabled:
          json['nextDayReminderEnabled'] as bool? ?? false,
      nextDayReminderMinute:
          (json['nextDayReminderMinute'] as num?)?.toInt() ?? 22 * 60,
      liveUpdatesEnabled: json['liveUpdatesEnabled'] as bool? ?? false,
      liveUpdatesLeadMinutes:
          ((json['liveUpdatesLeadMinutes'] as num?)?.toInt() ?? 20).clamp(
            5,
            60,
          ),
      liveUpdatesShowExam: json['liveUpdatesShowExam'] as bool? ?? true,
      liveElectricityEnabled: json['liveElectricityEnabled'] as bool? ?? true,
      liveElectricityThresholdYuan:
          ((json['liveElectricityThresholdYuan'] as num?)?.toDouble() ?? 20.0)
              .clamp(1.0, 500.0),
      liveChipDisplayMode: _normalizeLiveChipDisplayMode(
        json['liveChipDisplayMode'] as String?,
      ),
      liveShowNextClassHint: json['liveShowNextClassHint'] as bool? ?? true,
      liveElectricityQuietNight:
          json['liveElectricityQuietNight'] as bool? ?? true,
    );
  }
}

/// 整天调课规则（例如放假调休：将 `fromDateIso` 当天全部课程调至 `toDateIso`）。
@immutable
class TimetableDaySwap {
  const TimetableDaySwap({
    required this.id,
    required this.fromDateIso,
    required this.toDateIso,
    this.note = '',
  });

  final String id;
  final String fromDateIso; // yyyy-MM-dd
  final String toDateIso; // yyyy-MM-dd
  final String note;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'fromDateIso': fromDateIso,
    'toDateIso': toDateIso,
    'note': note,
  };

  factory TimetableDaySwap.fromJson(Map<String, dynamic> json) =>
      TimetableDaySwap(
        id: '${json['id'] ?? ''}',
        fromDateIso: '${json['fromDateIso'] ?? ''}',
        toDateIso: '${json['toDateIso'] ?? ''}',
        note: '${json['note'] ?? ''}',
      );
}

/// 课表变动历史记录（记录教务同步差异、手动改课、整天调课与恢复）。
@immutable
class TimetableChangeLog {
  const TimetableChangeLog({
    required this.timestamp,
    required this.title,
    required this.detail,
    this.kind = 'edit',
  });

  final DateTime timestamp;
  final String title;
  final String detail;
  final String kind; // sync / edit / swap / restore

  Map<String, dynamic> toJson() => <String, dynamic>{
    'timestamp': timestamp.toIso8601String(),
    'title': title,
    'detail': detail,
    'kind': kind,
  };

  factory TimetableChangeLog.fromJson(Map<String, dynamic> json) =>
      TimetableChangeLog(
        timestamp:
            DateTime.tryParse('${json['timestamp'] ?? ''}') ?? DateTime.now(),
        title: '${json['title'] ?? ''}',
        detail: '${json['detail'] ?? ''}',
        kind: '${json['kind'] ?? 'edit'}',
      );
}

/// 从缓存中读取的轻量二课钉选日程（解耦跨 feature 依赖）。
@immutable
class TimetablePinnedEvent {
  const TimetablePinnedEvent({
    required this.id,
    required this.title,
    required this.startTime,
    required this.endTime,
    this.location = '',
    this.category = '',
    this.isLongTerm = false,
  });

  final String id;
  final String title;
  final String startTime;
  final String endTime;
  final String location;
  final String category;
  final bool isLongTerm;

  DateTime? get startDateTime =>
      DateTime.tryParse(startTime.replaceAll('/', '-').replaceFirst(' ', 'T'));
  DateTime? get endDateTime =>
      DateTime.tryParse(endTime.replaceAll('/', '-').replaceFirst(' ', 'T'));

  bool coversDate(DateTime date) {
    final DateTime? s = startDateTime;
    if (s == null) return false;
    final DateTime d0 = DateTime(date.year, date.month, date.day);
    final DateTime s0 = DateTime(s.year, s.month, s.day);
    final DateTime? e = endDateTime;
    final DateTime e0 = e == null ? s0 : DateTime(e.year, e.month, e.day);
    return !d0.isBefore(s0) && !d0.isAfter(e0);
  }

  factory TimetablePinnedEvent.fromJson(Map<String, dynamic> json) =>
      TimetablePinnedEvent(
        id: '${json['id'] ?? ''}',
        title: '${json['title'] ?? ''}',
        startTime: '${json['startTime'] ?? ''}',
        endTime: '${json['endTime'] ?? ''}',
        location: '${json['location'] ?? ''}',
        category: '${json['category'] ?? ''}',
        isLongTerm: json['isLongTerm'] == true,
      );
}
