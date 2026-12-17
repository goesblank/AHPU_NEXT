import 'package:flutter/foundation.dart';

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
