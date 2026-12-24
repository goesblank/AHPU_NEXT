import 'package:flutter/foundation.dart' show immutable;

/// 课程作业 DDL 与课堂随手记条目。
@immutable
class CourseTodoItem {
  const CourseTodoItem({
    required this.id,
    required this.courseName,
    required this.title,
    this.note = '',
    this.dueAt,
    this.done = false,
    required this.createdAt,
  });

  final String id;
  final String courseName;
  final String title;
  final String note;
  final DateTime? dueAt;
  final bool done;
  final DateTime createdAt;

  CourseTodoItem copyWith({
    String? id,
    String? courseName,
    String? title,
    String? note,
    DateTime? dueAt,
    bool clearDueAt = false,
    bool? done,
    DateTime? createdAt,
  }) {
    return CourseTodoItem(
      id: id ?? this.id,
      courseName: courseName ?? this.courseName,
      title: title ?? this.title,
      note: note ?? this.note,
      dueAt: clearDueAt ? null : (dueAt ?? this.dueAt),
      done: done ?? this.done,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  /// 距离截止日期的天数差（正数为剩余天数，`0` 为今天，负数为已逾期天数；无截止日期返回 `null`）。
  int? daysUntilDueAt(DateTime now) {
    final DateTime? due = dueAt;
    if (due == null) return null;
    final DateTime todayStart = DateTime(now.year, now.month, now.day);
    final DateTime dueDay = DateTime(due.year, due.month, due.day);
    return dueDay.difference(todayStart).inDays;
  }

  /// 在指定时间点是否已逾期（已完成或无截止日期一律视为未逾期）。
  ///
  /// 若 `dueAt` 仅包含日期（00:00:00.000），则当天 23:59:59.999 前均不视为逾期；
  /// 若包含具体时分秒，则按精确时刻比较。
  bool isOverdueAt(DateTime now) {
    final DateTime? due = dueAt;
    if (done || due == null) return false;
    final bool isDateOnly =
        due.hour == 0 &&
        due.minute == 0 &&
        due.second == 0 &&
        due.millisecond == 0 &&
        due.microsecond == 0;
    if (isDateOnly) {
      final DateTime endOfDueDay = DateTime(
        due.year,
        due.month,
        due.day,
        23,
        59,
        59,
        999,
      );
      return now.isAfter(endOfDueDay);
    }
    return now.isAfter(due);
  }

  /// 返回适合在徽章中展示的截止倒计时文案（无截止日期返回 `null`）。
  String? dueLabelAt(DateTime now) {
    final int? days = daysUntilDueAt(now);
    if (days == null) return null;
    if (days < 0) return '已逾期 ${-days} 天';
    if (days == 0) return isOverdueAt(now) ? '今日已截止' : '今天截止';
    if (days == 1) return '明天截止';
    return '还有 $days 天';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'courseName': courseName,
    'title': title,
    'note': note,
    if (dueAt != null) 'dueAt': dueAt!.toIso8601String(),
    'done': done,
    'createdAt': createdAt.toIso8601String(),
  };

  factory CourseTodoItem.fromJson(Map<String, dynamic> json) {
    final Object? rawDue = json['dueAt'];
    final DateTime? parsedDue = rawDue is String && rawDue.isNotEmpty
        ? DateTime.tryParse(rawDue)
        : null;
    final Object? rawCreated = json['createdAt'];
    final DateTime parsedCreated =
        (rawCreated is String ? DateTime.tryParse(rawCreated) : null) ??
        DateTime.fromMillisecondsSinceEpoch(0);
    return CourseTodoItem(
      id: '${json['id'] ?? ''}',
      courseName: '${json['courseName'] ?? ''}',
      title: '${json['title'] ?? ''}',
      note: '${json['note'] ?? ''}',
      dueAt: parsedDue,
      done: json['done'] as bool? ?? false,
      createdAt: parsedCreated,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CourseTodoItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          courseName == other.courseName &&
          title == other.title &&
          note == other.note &&
          dueAt == other.dueAt &&
          done == other.done &&
          createdAt == other.createdAt;

  @override
  int get hashCode =>
      Object.hash(id, courseName, title, note, dueAt, done, createdAt);
}

/// 校园重要倒计时条目（支持四六级 / 考研 / 教资 / 放假等快捷模板与自定义目标日）。
@immutable
class CampusCountdownItem {
  const CampusCountdownItem({
    required this.id,
    required this.title,
    required this.targetDate,
    this.accentHex = defaultAccentHex,
    this.isPreset = false,
  });

  /// 默认倒计时强调色（海韵蓝 ARGB）。
  static const int defaultAccentHex = 0xFF2563EB;

  /// 内置可选色板（ARGB 整数，避免业务页硬编码 Color 字面量）。
  static const List<int> paletteHexes = <int>[
    0xFF2563EB,
    0xFFDC2655,
    0xFF0D9488,
    0xFFFF8A2B,
    0xFF6D5DF6,
    0xFF0EA5E9,
  ];

  final String id;
  final String title;
  final DateTime targetDate;
  final int accentHex;
  final bool isPreset;

  CampusCountdownItem copyWith({
    String? id,
    String? title,
    DateTime? targetDate,
    int? accentHex,
    bool? isPreset,
  }) {
    return CampusCountdownItem(
      id: id ?? this.id,
      title: title ?? this.title,
      targetDate: targetDate ?? this.targetDate,
      accentHex: accentHex ?? this.accentHex,
      isPreset: isPreset ?? this.isPreset,
    );
  }

  /// 距离目标日期的天数差（正数为剩余天数，`0` 为今天，负数为已过去天数）。
  int daysLeftAt(DateTime now) {
    final DateTime todayStart = DateTime(now.year, now.month, now.day);
    final DateTime targetDay = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    return targetDay.difference(todayStart).inDays;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'targetDate': targetDate.toIso8601String(),
    'accentHex': accentHex,
    'isPreset': isPreset,
  };

  factory CampusCountdownItem.fromJson(Map<String, dynamic> json) {
    final Object? rawDate = json['targetDate'];
    final DateTime parsedDate =
        (rawDate is String ? DateTime.tryParse(rawDate) : null) ??
        DateTime(2026, 1, 1);
    return CampusCountdownItem(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      targetDate: DateTime(parsedDate.year, parsedDate.month, parsedDate.day),
      accentHex: (json['accentHex'] as num?)?.toInt() ?? defaultAccentHex,
      isPreset: json['isPreset'] as bool? ?? false,
    );
  }

  /// 基于参考日期 [now] 生成 4 个常用的校园重要倒计时快捷模板（日期均为近期未来日期，用户可自由修改）。
  static List<CampusCountdownItem> presetsFor(DateTime now) {
    final DateTime today = DateTime(now.year, now.month, now.day);
    return <CampusCountdownItem>[
      CampusCountdownItem(
        id: 'preset_cet',
        title: '英语四六级',
        targetDate: _nextFromGenerators(
          today,
          <DateTime Function(int year)>[
            (int y) => _nthWeekdayOfMonth(y, 6, DateTime.saturday, 2),
            (int y) => _nthWeekdayOfMonth(y, 12, DateTime.saturday, 2),
          ],
        ),
        accentHex: paletteHexes[0],
        isPreset: true,
      ),
      CampusCountdownItem(
        id: 'preset_kaoyan',
        title: '全国考研',
        targetDate: _nextFromGenerators(
          today,
          <DateTime Function(int year)>[
            (int y) => _saturdayOnOrAfter(y, 12, 19),
          ],
        ),
        accentHex: paletteHexes[1],
        isPreset: true,
      ),
      CampusCountdownItem(
        id: 'preset_ntce',
        title: '教资笔试',
        targetDate: _nextFromGenerators(
          today,
          <DateTime Function(int year)>[
            (int y) => _nthWeekdayOfMonth(y, 3, DateTime.saturday, 2),
            (int y) => _nthWeekdayOfMonth(y, 9, DateTime.saturday, 3),
          ],
        ),
        accentHex: paletteHexes[4],
        isPreset: true,
      ),
      CampusCountdownItem(
        id: 'preset_holiday',
        title: '放假回家',
        targetDate: _nextFromGenerators(
          today,
          <DateTime Function(int year)>[
            (int y) => DateTime(y, 1, 18),
            (int y) => DateTime(y, 7, 5),
          ],
        ),
        accentHex: paletteHexes[2],
        isPreset: true,
      ),
    ];
  }

  static DateTime _nextFromGenerators(
    DateTime today,
    List<DateTime Function(int year)> generators,
  ) {
    for (int year = today.year; year <= today.year + 1; year++) {
      final List<DateTime> candidates =
          generators.map((DateTime Function(int) fn) => fn(year)).toList()
            ..sort();
      for (final DateTime date in candidates) {
        if (!date.isBefore(today)) {
          return date;
        }
      }
    }
    return generators.first(today.year + 1);
  }

  static DateTime _nthWeekdayOfMonth(
    int year,
    int month,
    int weekday,
    int nth,
  ) {
    final DateTime first = DateTime(year, month, 1);
    final int offset = (weekday - first.weekday + 7) % 7;
    return DateTime(year, month, 1 + offset + (nth - 1) * 7);
  }

  static DateTime _saturdayOnOrAfter(int year, int month, int day) {
    final DateTime base = DateTime(year, month, day);
    final int offset = (DateTime.saturday - base.weekday + 7) % 7;
    return DateTime(year, month, day + offset);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CampusCountdownItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          targetDate == other.targetDate &&
          accentHex == other.accentHex &&
          isPreset == other.isPreset;

  @override
  int get hashCode => Object.hash(id, title, targetDate, accentHex, isPreset);
}
