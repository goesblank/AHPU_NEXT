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

  /// 用于新成绩增量比对的稳定唯一键。
  String get stableKey => '$term|$courseCode|$courseName';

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

/// 绩点换算制式。
enum GpaScale {
  /// 安徽工程大学官方 4.0 绩点制（默认，依据校教字〔2018〕61号 11 档对照表）。
  ahpu4('安工程 4.0 制', 4.0),

  /// 出国/通用标准 4.0 分段绩点制（供留学对比参考）。
  standard4('通用 4.0 制', 4.0);

  const GpaScale(this.label, this.maxGpa);

  final String label;
  final double maxGpa;
}

/// GPA 模拟沙盒中的单门课程项（不可变，绝不反向污染官方成绩快照）。
@immutable
class SimulatedCourse {
  const SimulatedCourse({
    required this.id,
    required this.courseName,
    required this.credit,
    required this.score,
    this.originalGradePoint,
    this.included = true,
    this.isVirtual = false,
  });

  factory SimulatedCourse.fromScoreRecord(
    ScoreRecord record, {
    required String id,
  }) {
    final double parsedScore =
        record.numericScore ?? (record.passed ? 75.0 : 50.0);
    return SimulatedCourse(
      id: id,
      courseName: record.courseName,
      credit: record.numericCredit,
      score: parsedScore.clamp(0.0, 100.0),
      originalGradePoint: record.numericGpa,
      included: true,
      isVirtual: false,
    );
  }

  final String id;
  final String courseName;
  final double credit;
  final double score;
  final double? originalGradePoint;
  final bool included;
  final bool isVirtual;

  SimulatedCourse copyWith({
    String? id,
    String? courseName,
    double? credit,
    double? score,
    double? originalGradePoint,
    bool clearOriginalGradePoint = false,
    bool? included,
    bool? isVirtual,
  }) {
    final bool scoreChanged = score != null && score != this.score;
    final double? resolvedOriginalGp = clearOriginalGradePoint
        ? null
        : (originalGradePoint ??
              (scoreChanged ? null : this.originalGradePoint));
    return SimulatedCourse(
      id: id ?? this.id,
      courseName: courseName ?? this.courseName,
      credit: credit ?? this.credit,
      score: score ?? this.score,
      originalGradePoint: resolvedOriginalGp,
      included: included ?? this.included,
      isVirtual: isVirtual ?? this.isVirtual,
    );
  }
}

/// GPA 沙盒聚合计算结果。
@immutable
class GpaCalculationResult {
  const GpaCalculationResult({
    required this.gpa,
    required this.weightedAvg,
    required this.totalCredits,
    required this.includedCount,
  });

  const GpaCalculationResult.empty()
    : gpa = 0.0,
      weightedAvg = 0.0,
      totalCredits = 0.0,
      includedCount = 0;

  final double gpa;
  final double weightedAvg;
  final double totalCredits;
  final int includedCount;
}

/// 纯 Dart 绩点换算、加权计算与目标绩点反推引擎。
abstract final class GpaCalculator {
  /// 安徽工程大学官方 4.0 制 11 档分段对照表（《全日制本科学生学分制实施方案》校教字〔2018〕61号）。
  static const List<
    ({int minScore, int maxScore, double gpa, String? fiveLevel})
  >
  ahpu4Tiers = <({int minScore, int maxScore, double gpa, String? fiveLevel})>[
    (minScore: 90, maxScore: 100, gpa: 4.0, fiveLevel: '优'),
    (minScore: 85, maxScore: 89, gpa: 3.7, fiveLevel: null),
    (minScore: 81, maxScore: 84, gpa: 3.3, fiveLevel: null),
    (minScore: 78, maxScore: 80, gpa: 3.0, fiveLevel: '良'),
    (minScore: 75, maxScore: 77, gpa: 2.7, fiveLevel: null),
    (minScore: 72, maxScore: 74, gpa: 2.3, fiveLevel: null),
    (minScore: 69, maxScore: 71, gpa: 2.0, fiveLevel: '中'),
    (minScore: 66, maxScore: 68, gpa: 1.7, fiveLevel: null),
    (minScore: 63, maxScore: 65, gpa: 1.3, fiveLevel: null),
    (minScore: 60, maxScore: 62, gpa: 1.0, fiveLevel: '及格'),
    (minScore: 0, maxScore: 59, gpa: 0.0, fiveLevel: '不及格'),
  ];

  /// 通用标准 4.0 分段对照表（供留学对比参考）。
  static const List<({int minScore, double gpa})> _standard4Tiers =
      <({int minScore, double gpa})>[
        (minScore: 90, gpa: 4.0),
        (minScore: 85, gpa: 3.7),
        (minScore: 82, gpa: 3.3),
        (minScore: 78, gpa: 3.0),
        (minScore: 75, gpa: 2.7),
        (minScore: 72, gpa: 2.3),
        (minScore: 68, gpa: 2.0),
        (minScore: 64, gpa: 1.5),
        (minScore: 60, gpa: 1.0),
        (minScore: 0, gpa: 0.0),
      ];

  /// 将百分制成绩换算为指定制式的单科绩点。
  ///
  /// - [GpaScale.ahpu4]：安工程官方 4.0 制 11 档分段：
  ///   `90–100: 4.0, 85–89: 3.7, 81–84: 3.3, 78–80: 3.0, 75–77: 2.7,
  ///    72–74: 2.3, 69–71: 2.0, 66–68: 1.7, 63–65: 1.3, 60–62: 1.0, <60: 0.0`；
  /// - [GpaScale.standard4]：`>=90: 4.0, >=85: 3.7, >=82: 3.3, >=78: 3.0, >=75: 2.7,
  ///   >=72: 2.3, >=68: 2.0, >=64: 1.5, >=60: 1.0, <60: 0.0`。
  static double gradePointForScore(
    double score, {
    GpaScale scale = GpaScale.ahpu4,
  }) {
    final double s = score.clamp(0.0, 100.0);
    switch (scale) {
      case GpaScale.ahpu4:
        for (final tier in ahpu4Tiers) {
          if (s >= tier.minScore) return tier.gpa;
        }
        return 0.0;
      case GpaScale.standard4:
        for (final tier in _standard4Tiers) {
          if (s >= tier.minScore) return tier.gpa;
        }
        return 0.0;
    }
  }

  /// 计算当前分数对应的绩点以及距离下一档绩点还需提高的分差（已满绩 4.0 时 `nextMinScore` 为空）。
  static ({
    double currentGpa,
    int? nextMinScore,
    double? nextGpa,
    double? deltaScore,
  })
  nextTierHint(double score, {GpaScale scale = GpaScale.ahpu4}) {
    final double s = score.clamp(0.0, 100.0);
    final double currentGpa = gradePointForScore(s, scale: scale);
    final List<({int minScore, double gpa})> tiers = scale == GpaScale.ahpu4
        ? <({int minScore, double gpa})>[
            for (final t in ahpu4Tiers) (minScore: t.minScore, gpa: t.gpa),
          ]
        : _standard4Tiers;

    ({int minScore, double gpa})? nextHigher;
    for (int i = tiers.length - 1; i >= 0; i--) {
      if (tiers[i].minScore > s && tiers[i].gpa > currentGpa) {
        nextHigher = tiers[i];
        break;
      }
    }
    if (nextHigher == null) {
      return (
        currentGpa: currentGpa,
        nextMinScore: null,
        nextGpa: null,
        deltaScore: null,
      );
    }
    return (
      currentGpa: currentGpa,
      nextMinScore: nextHigher.minScore,
      nextGpa: nextHigher.gpa,
      deltaScore: (nextHigher.minScore - s).clamp(0.0, 100.0),
    );
  }

  /// 将百分制或五级制原始文本换算为单科绩点。
  static double gradePointForScoreText(
    String rawScore, {
    GpaScale scale = GpaScale.ahpu4,
  }) {
    final String t = rawScore.trim();
    switch (t) {
      case '优秀' || '优':
        return 4.0;
      case '良好' || '良':
        return 3.0;
      case '中等' || '中':
        return 2.0;
      case '及格' || '合格' || '通过':
        return 1.0;
      case '不及格' || '不合格' || '未通过':
        return 0.0;
    }
    final double? numeric = parseScoreNumber(t);
    if (numeric == null) return 0.0;
    return gradePointForScore(numeric, scale: scale);
  }

  /// 计算沙盒课程清单的加权平均绩点与加权平均分。
  static GpaCalculationResult compute(
    List<SimulatedCourse> courses, {
    GpaScale scale = GpaScale.ahpu4,
  }) {
    double weightedGpSum = 0.0;
    double weightedScoreSum = 0.0;
    double totalCredits = 0.0;
    int includedCount = 0;

    for (final SimulatedCourse c in courses) {
      if (!c.included || c.credit <= 0) continue;
      final double clampedScore = c.score.clamp(0.0, 100.0);
      final double gp =
          (scale == GpaScale.ahpu4 &&
              !c.isVirtual &&
              c.originalGradePoint != null)
          ? c.originalGradePoint!
          : gradePointForScore(clampedScore, scale: scale);
      weightedGpSum += gp * c.credit;
      weightedScoreSum += clampedScore * c.credit;
      totalCredits += c.credit;
      includedCount++;
    }

    if (totalCredits <= 0) {
      return const GpaCalculationResult.empty();
    }
    return GpaCalculationResult(
      gpa: weightedGpSum / totalCredits,
      weightedAvg: weightedScoreSum / totalCredits,
      totalCredits: totalCredits,
      includedCount: includedCount,
    );
  }

  /// 目标绩点反推：计算剩余待修学分所需达到的平均绩点与对应百分制均分。
  static ({
    double requiredGpa,
    double? requiredScore,
    bool achievable,
    bool alreadyMet,
  })
  requiredAvgForTargetGpa({
    required double currentGpa,
    required double currentCredits,
    required double targetGpa,
    required double remainingCredits,
    GpaScale scale = GpaScale.ahpu4,
  }) {
    const double eps = 1e-9;
    final double maxGpa = scale.maxGpa;

    if (remainingCredits <= 0) {
      if (currentGpa >= targetGpa - eps) {
        return (
          requiredGpa: 0.0,
          requiredScore: null,
          achievable: true,
          alreadyMet: true,
        );
      }
      return (
        requiredGpa: double.infinity,
        requiredScore: null,
        achievable: false,
        alreadyMet: false,
      );
    }

    final double safeCurrentCredits = currentCredits < 0 ? 0.0 : currentCredits;
    final double totalCredits = safeCurrentCredits + remainingCredits;
    final double reqGpa =
        (targetGpa * totalCredits - currentGpa * safeCurrentCredits) /
        remainingCredits;

    if (reqGpa <= eps) {
      return (
        requiredGpa: 0.0,
        requiredScore: null,
        achievable: true,
        alreadyMet: true,
      );
    }

    if (reqGpa > maxGpa + eps) {
      return (
        requiredGpa: reqGpa,
        requiredScore: null,
        achievable: false,
        alreadyMet: false,
      );
    }

    final double clampedGpa = reqGpa.clamp(0.0, maxGpa);
    final double score = _scoreForRequiredGpa(clampedGpa, scale: scale);
    return (
      requiredGpa: clampedGpa,
      requiredScore: score,
      achievable: true,
      alreadyMet: false,
    );
  }

  static double _scoreForRequiredGpa(
    double requiredGpa, {
    required GpaScale scale,
  }) {
    switch (scale) {
      case GpaScale.ahpu4:
        if (requiredGpa <= 1.0) return 60.0;
        if (requiredGpa <= 1.3) return 63.0;
        if (requiredGpa <= 1.7) return 66.0;
        if (requiredGpa <= 2.0) return 69.0;
        if (requiredGpa <= 2.3) return 72.0;
        if (requiredGpa <= 2.7) return 75.0;
        if (requiredGpa <= 3.0) return 78.0;
        if (requiredGpa <= 3.3) return 81.0;
        if (requiredGpa <= 3.7) return 85.0;
        return 90.0;
      case GpaScale.standard4:
        if (requiredGpa <= 1.0) return 60.0;
        if (requiredGpa <= 1.5) return 64.0;
        if (requiredGpa <= 2.0) return 68.0;
        if (requiredGpa <= 2.3) return 72.0;
        if (requiredGpa <= 2.7) return 75.0;
        if (requiredGpa <= 3.0) return 78.0;
        if (requiredGpa <= 3.3) return 82.0;
        if (requiredGpa <= 3.7) return 85.0;
        return 90.0;
    }
  }
}
