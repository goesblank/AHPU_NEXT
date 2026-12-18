import 'package:flutter/foundation.dart';

/// 单门课程成绩明细。
@immutable
class ScoreRecord {
  const ScoreRecord({
    required this.term,
    required this.courseName,
    this.courseCode = '',
    this.score = '',
    this.credit = '',
    this.gradePoint = '',
    this.usualScore = '',
    this.finalScore = '',
    this.category = '',
    this.passed = true,
  });

  final String term;
  final String courseName;
  final String courseCode;
  final String score;
  final String credit;
  final String gradePoint;
  final String usualScore;
  final String finalScore;
  final String category;
  final bool passed;

  double? get numericScore => parseScoreNumber(score);
  double get numericCredit => double.tryParse(credit) ?? 0.0;
  double? get numericGpa => double.tryParse(gradePoint);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'term': term,
    'courseName': courseName,
    'courseCode': courseCode,
    'score': score,
    'credit': credit,
    'gradePoint': gradePoint,
    'usualScore': usualScore,
    'finalScore': finalScore,
    'category': category,
    'passed': passed,
  };

  factory ScoreRecord.fromJson(Map<String, dynamic> json) => ScoreRecord(
    term: '${json['term'] ?? ''}',
    courseName: '${json['courseName'] ?? ''}',
    courseCode: '${json['courseCode'] ?? ''}',
    score: '${json['score'] ?? ''}',
    credit: '${json['credit'] ?? ''}',
    gradePoint: '${json['gradePoint'] ?? ''}',
    usualScore: '${json['usualScore'] ?? ''}',
    finalScore: '${json['finalScore'] ?? ''}',
    category: '${json['category'] ?? ''}',
    passed: json['passed'] as bool? ?? true,
  );
}

/// 单学期学业绩点与均分统计。
@immutable
class TermAcademicStats {
  const TermAcademicStats({
    required this.term,
    required this.gpa,
    required this.weightedAvg,
    required this.arithmeticAvg,
    required this.courseCount,
    required this.passedCount,
    required this.credits,
  });

  final String term;
  final String gpa;
  final String weightedAvg;
  final String arithmeticAvg;
  final int courseCount;
  final int passedCount;
  final String credits;

  int get failedCount => (courseCount - passedCount).clamp(0, courseCount);

  String get passRateText => courseCount == 0
      ? '--'
      : '${(passedCount / courseCount * 100).toStringAsFixed(0)}%';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'term': term,
    'gpa': gpa,
    'weightedAvg': weightedAvg,
    'arithmeticAvg': arithmeticAvg,
    'courseCount': courseCount,
    'passedCount': passedCount,
    'credits': credits,
  };

  factory TermAcademicStats.fromJson(Map<String, dynamic> json) =>
      TermAcademicStats(
        term: '${json['term'] ?? ''}',
        gpa: '${json['gpa'] ?? ''}',
        weightedAvg: '${json['weightedAvg'] ?? ''}',
        arithmeticAvg: '${json['arithmeticAvg'] ?? ''}',
        courseCount: (json['courseCount'] as num?)?.toInt() ?? 0,
        passedCount: (json['passedCount'] as num?)?.toInt() ?? 0,
        credits: '${json['credits'] ?? ''}',
      );
}

/// 完整学业概览与全部学期成绩快照。
@immutable
class AcademicSnapshot {
  const AcademicSnapshot({
    required this.overallGpa,
    required this.weightedAvg,
    required this.arithmeticAvg,
    required this.requiredCredits,
    required this.earnedCredits,
    required this.gradedCredits,
    required this.courseCount,
    required this.passedCount,
    required this.termStats,
    required this.scores,
    required this.fetchedAt,
    this.gradeSyncWarning,
    this.hasGradeDetails = false,
  });

  final String overallGpa;
  final String weightedAvg;
  final String arithmeticAvg;
  final String requiredCredits;
  final String earnedCredits;
  final String gradedCredits;
  final int courseCount;
  final int passedCount;
  final List<TermAcademicStats> termStats;
  final List<ScoreRecord> scores;
  final DateTime fetchedAt;

  /// 非空表示培养方案虽已获取，但成绩明细同步受限或未解析到记录。
  final String? gradeSyncWarning;

  /// 是否已成功获取到课程成绩明细（用于区分“真无成绩”与“明细同步失败”）。
  final bool hasGradeDetails;

  bool get isGradeSyncIncomplete =>
      gradeSyncWarning != null && gradeSyncWarning!.isNotEmpty;

  bool get showsPendingCourses => !hasGradeDetails && isGradeSyncIncomplete;

  AcademicSnapshot copyWith({
    String? overallGpa,
    String? weightedAvg,
    String? arithmeticAvg,
    String? requiredCredits,
    String? earnedCredits,
    String? gradedCredits,
    int? courseCount,
    int? passedCount,
    List<TermAcademicStats>? termStats,
    List<ScoreRecord>? scores,
    DateTime? fetchedAt,
    String? gradeSyncWarning,
    bool clearGradeSyncWarning = false,
    bool? hasGradeDetails,
  }) => AcademicSnapshot(
    overallGpa: overallGpa ?? this.overallGpa,
    weightedAvg: weightedAvg ?? this.weightedAvg,
    arithmeticAvg: arithmeticAvg ?? this.arithmeticAvg,
    requiredCredits: requiredCredits ?? this.requiredCredits,
    earnedCredits: earnedCredits ?? this.earnedCredits,
    gradedCredits: gradedCredits ?? this.gradedCredits,
    courseCount: courseCount ?? this.courseCount,
    passedCount: passedCount ?? this.passedCount,
    termStats: termStats ?? this.termStats,
    scores: scores ?? this.scores,
    fetchedAt: fetchedAt ?? this.fetchedAt,
    gradeSyncWarning: clearGradeSyncWarning
        ? null
        : (gradeSyncWarning ?? this.gradeSyncWarning),
    hasGradeDetails: hasGradeDetails ?? this.hasGradeDetails,
  );

  double get creditProgress {
    final double req = double.tryParse(requiredCredits) ?? 0;
    final double earned = double.tryParse(earnedCredits) ?? 0;
    if (req <= 0) return 0;
    return (earned / req).clamp(0.0, 1.0);
  }

  String get remainingCreditsText {
    final double req = double.tryParse(requiredCredits) ?? 0;
    final double earned = double.tryParse(earnedCredits) ?? 0;
    if (req <= 0) return '--';
    final double diff = (req - earned).clamp(0.0, 999.0);
    return diff == diff.roundToDouble()
        ? diff.toStringAsFixed(0)
        : diff.toStringAsFixed(1);
  }

  String get passRateText => courseCount == 0
      ? '--'
      : '${(passedCount / courseCount * 100).toStringAsFixed(0)}%';

  List<String> get availableTerms {
    final Set<String> terms = <String>{
      for (final TermAcademicStats t in termStats) t.term,
      for (final ScoreRecord s in scores)
        if (s.term.isNotEmpty) s.term,
    };
    final List<String> list = terms.toList()
      ..sort((String a, String b) => b.compareTo(a));
    return list;
  }

  TermAcademicStats? statsForTerm(String term) {
    for (final TermAcademicStats t in termStats) {
      if (t.term == term) return t;
    }
    return null;
  }

  List<ScoreRecord> scoresForTerm(String term) =>
      scores.where((ScoreRecord s) => s.term == term).toList(growable: false);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'overallGpa': overallGpa,
    'weightedAvg': weightedAvg,
    'arithmeticAvg': arithmeticAvg,
    'requiredCredits': requiredCredits,
    'earnedCredits': earnedCredits,
    'gradedCredits': gradedCredits,
    'courseCount': courseCount,
    'passedCount': passedCount,
    'termStats': <Map<String, dynamic>>[
      for (final TermAcademicStats t in termStats) t.toJson(),
    ],
    'scores': <Map<String, dynamic>>[
      for (final ScoreRecord s in scores) s.toJson(),
    ],
    'fetchedAt': fetchedAt.toIso8601String(),
    if (gradeSyncWarning != null && gradeSyncWarning!.isNotEmpty)
      'gradeSyncWarning': gradeSyncWarning,
    'hasGradeDetails': hasGradeDetails,
  };

  factory AcademicSnapshot.fromJson(Map<String, dynamic> json) {
    final List<ScoreRecord> parsedScores = <ScoreRecord>[
      for (final Object? item
          in (json['scores'] as List<dynamic>? ?? const <dynamic>[]))
        if (item is Map) ScoreRecord.fromJson(Map<String, dynamic>.from(item)),
    ];
    final String? rawWarning = json['gradeSyncWarning']?.toString().trim();
    return AcademicSnapshot(
      overallGpa: '${json['overallGpa'] ?? ''}',
      weightedAvg: '${json['weightedAvg'] ?? ''}',
      arithmeticAvg: '${json['arithmeticAvg'] ?? ''}',
      requiredCredits: '${json['requiredCredits'] ?? ''}',
      earnedCredits: '${json['earnedCredits'] ?? ''}',
      gradedCredits: '${json['gradedCredits'] ?? ''}',
      courseCount: (json['courseCount'] as num?)?.toInt() ?? 0,
      passedCount: (json['passedCount'] as num?)?.toInt() ?? 0,
      termStats: <TermAcademicStats>[
        for (final Object? item
            in (json['termStats'] as List<dynamic>? ?? const <dynamic>[]))
          if (item is Map)
            TermAcademicStats.fromJson(Map<String, dynamic>.from(item)),
      ],
      scores: parsedScores,
      fetchedAt: DateTime.parse('${json['fetchedAt']}'),
      gradeSyncWarning: (rawWarning == null || rawWarning.isEmpty)
          ? null
          : rawWarning,
      hasGradeDetails:
          (json['hasGradeDetails'] as bool?) ?? parsedScores.isNotEmpty,
    );
  }
}

/// 将百分制或五级制成绩换算为数值用于均分统计。
double? parseScoreNumber(String raw) {
  final String t = raw.trim();
  if (t.isEmpty || t == '--') return null;
  final double? direct = double.tryParse(t);
  if (direct != null) return direct;
  return switch (t) {
    '优秀' || '优' => 95.0,
    '良好' || '良' => 85.0,
    '中等' || '中' => 75.0,
    '及格' || '合格' || '通过' => 65.0,
    '不及格' || '不合格' || '未通过' => 50.0,
    _ => null,
  };
}

/// 判定单门课程是否通过。
bool isScorePassed({
  required String scoreText,
  double? numericScore,
  double? gradePoint,
}) {
  final String t = scoreText.trim();
  if (t.contains('不及格') || t.contains('不合格') || t.contains('未通过') || t == '否') {
    return false;
  }
  if (t.contains('通过') ||
      t.contains('合格') ||
      t.contains('及格') ||
      t.contains('优秀') ||
      t.contains('良好') ||
      t.contains('中等') ||
      t == '是') {
    return true;
  }
  if (numericScore != null) return numericScore >= 60.0;
  if (gradePoint != null) return gradePoint > 0;
  return true;
}

/// 规范化树维学年学期文本（如 `"2025-2026 1"` / `"2026-2027学年 第1学期"` -> `"2026-2027-1"`）。
String normalizeEamsTerm(String raw) {
  final String trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final RegExpMatch? m = RegExp(
    r'(\d{4}-\d{4})\s*(?:[-/]|学年|第|\s|\()+\s*(\d+)',
  ).firstMatch(trimmed);
  if (m != null) return '${m.group(1)}-${m.group(2)}';
  return trimmed;
}
