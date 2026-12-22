import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/config/campus_config.dart';
import '../../core/design/prism_palette.dart';

/// 五育分类枚举（德智体美劳）。
enum FiveEduCategory {
  de('德', '德育', Color(0xFFDC2655)),
  zhi('智', '智育', Color(0xFF0082EF)),
  ti('体', '体育', Color(0xFF10B981)),
  mei('美', '美育', Color(0xFF7C3AED)),
  lao('劳', '劳育', Color(0xFFF59E0B));

  const FiveEduCategory(this.shortLabel, this.label, this.color);
  final String shortLabel;
  final String label;
  final Color color;

  /// 根据当前明暗调色板返回具备更高可读性的五育强调色。
  Color colorOn(PrismPalette p) =>
      p.isDark ? Color.lerp(color, Colors.white, 0.28)! : color;

  static FiveEduCategory? match(String raw) {
    final String t = raw.replaceAll(' ', '').trim();
    if (t.isEmpty) return null;
    // 1. 优先精确/明确五育名称与经典双字搭配，避免「团学/新媒体/集体/勤工助学」误判
    if (t == '德' || t == '正' || t.contains('德育') || t.contains('正德')) {
      return FiveEduCategory.de;
    }
    if (t == '智' || t == '学' || t.contains('智育') || t.contains('学智')) {
      return FiveEduCategory.zhi;
    }
    if (t == '体' || t == '壮' || t.contains('体育') || t.contains('壮体')) {
      return FiveEduCategory.ti;
    }
    if (t == '美' || t == '艺' || t.contains('美育') || t.contains('艺美')) {
      return FiveEduCategory.mei;
    }
    if (t == '劳' || t == '勤' || t.contains('劳育') || t.contains('勤劳')) {
      return FiveEduCategory.lao;
    }
    // 2. 语义关键词兜底（劳育优先于泛化的「学」，避免「勤工助学」误归智育）
    if (t.contains('德') || t.contains('思想')) {
      return FiveEduCategory.de;
    }
    if (t.contains('劳') ||
        t.contains('勤工') ||
        t.contains('实践') ||
        t.contains('志愿')) {
      return FiveEduCategory.lao;
    }
    if (t.contains('美') || t.contains('艺术')) {
      return FiveEduCategory.mei;
    }
    if (t.contains('运动') || t.contains('健步') || t.contains('体测')) {
      return FiveEduCategory.ti;
    }
    if (t.contains('智') || t.contains('学术') || t.contains('创新')) {
      return FiveEduCategory.zhi;
    }
    return null;
  }
}

/// 第二课堂活动状态。
enum SecondClassActivityStatus {
  enrolling('报名中'),
  upcoming('未开始'),
  ongoing('进行中'),
  ended('已结束');

  const SecondClassActivityStatus(this.label);
  final String label;
}

/// 活动广场官方频道榜单编码。
enum SecondClassChannel {
  latest('0', '最新活动'),
  eligible('3', '可报名'),
  enrolling('2', '正在报名'),
  hottest('1', '最热活动'),
  followed('5', '我的关注');

  const SecondClassChannel(this.typeCode, this.label);
  final String typeCode;
  final String label;
}

/// 格式化第二课堂学时数字（整数去 `.0`，小数保留最多 2 位）。
String formatSecondClassHours(double value) {
  if ((value - value.roundToDouble()).abs() < 0.005) {
    return '${value.round()}';
  }
  final String fixed = value.toStringAsFixed(2);
  return fixed.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

/// 活动广场官方课程内容主题。
@immutable
class SecondClassTopic {
  const SecondClassTopic({required this.value, required this.label});

  final String value;
  final String label;

  factory SecondClassTopic.fromJson(Map<String, dynamic> json) =>
      SecondClassTopic(
        value: _firstStr(json, const <String>[
          'VALUE',
          'value',
          'EVALUE',
          'evalue',
          'id',
        ]),
        label: _firstStr(json, const <String>['LABEL', 'label', 'name']),
      );
}

/// 学生加入的第二课堂社团/组织。
@immutable
class SecondClassOrg {
  const SecondClassOrg({
    required this.id,
    required this.name,
    this.category = '',
    this.isManager = false,
  });

  final String id;
  final String name;
  final String category;
  final bool isManager;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'category': category,
    'isManager': isManager,
  };

  factory SecondClassOrg.fromJson(Map<String, dynamic> json) => SecondClassOrg(
    id: _firstStr(json, const <String>['zzbh', 'id']),
    name: _firstStr(json, const <String>['zzmc', 'name']),
    category: _firstStr(json, const <String>['lb', 'category']),
    isManager:
        json['isManage'] == 1 ||
        json['isManage'] == true ||
        json['isManager'] == true,
  );
}

/// 单个五育模块的基础/发展学时拆分。
@immutable
class SecondClassCategoryBreakdown {
  const SecondClassCategoryBreakdown({
    this.baseHours = 0,
    this.developmentHours = 0,
  });

  final double baseHours;
  final double developmentHours;

  double get totalHours => baseHours + developmentHours;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'baseHours': baseHours,
    'developmentHours': developmentHours,
  };

  factory SecondClassCategoryBreakdown.fromJson(Map<String, dynamic> json) =>
      SecondClassCategoryBreakdown(
        baseHours: _parseNum(json['baseHours'] ?? json['xs']) ?? 0,
        developmentHours:
            _parseNum(json['developmentHours'] ?? json['fzxs']) ?? 0,
      );
}

/// 服务端返回的阶段预警条目（来自 `/userService/getStuYjsh` 的 `DETAIL` JSON）。
@immutable
class SecondClassStageWarning {
  const SecondClassStageWarning({
    this.startTerm,
    this.endTerm,
    required this.baseHours,
    required this.devHours,
    required this.totalHours,
    required this.targetHours,
    required this.qualified,
    this.ruleName = '',
    this.ruleType = 0,
  });

  final int? startTerm;
  final int? endTerm;
  final double baseHours;
  final double devHours;
  final double totalHours;
  final double targetHours;
  final bool qualified;
  final String ruleName;
  final int ruleType;

  /// 是否为完整的毕业总学时要求（明确跨第 1 至第 8 及以上学期）。
  bool get isGraduationRule =>
      startTerm == 1 && endTerm != null && endTerm! >= 8;

  /// 是否具备明确的学期区间（排除未携带 `ksxq`/`jsxq` 的累计实时核算条目）。
  bool get hasExplicitTermRange => startTerm != null && endTerm != null;

  /// 是否为服务端未带 `ksxq`/`jsxq` 的大一学年实时预警规则（`ruleType == 3` 或含「实时预警」）。
  bool get isFreshmanRealtimeRule =>
      !isGraduationRule &&
      !hasExplicitTermRange &&
      (ruleType == 3 || ruleName.contains('实时预警'));

  /// 用于按「毕业总要求 → 大一 → 大二 → 大三 → 大四」顺序展示的权重。
  int get displaySortOrder {
    if (isGraduationRule) return 0;
    if (isFreshmanRealtimeRule || (startTerm == 1 && endTerm == 2)) return 1;
    if (startTerm == 3 && endTerm == 4) return 2;
    if (startTerm == 5 && endTerm == 6) return 3;
    if (startTerm == 7 && endTerm == 8) return 4;
    if (hasExplicitTermRange) return 10 + (startTerm ?? 0);
    return 99;
  }

  /// 面向界面的清晰核算标题（区分毕业总要求与各学年要求）。
  String get displayTitle {
    if (isGraduationRule) {
      return '毕业总要求（第$startTerm-$endTerm学期）';
    }
    if (hasExplicitTermRange) {
      final String gradeTag = switch ((startTerm, endTerm)) {
        (1, 2) => '大一学年要求',
        (3, 4) => '大二学年要求',
        (5, 6) => '大三学年要求',
        (7, 8) => '大四学年要求',
        _ => '阶段要求',
      };
      return '$gradeTag（第$startTerm-$endTerm学期）';
    }
    if (isFreshmanRealtimeRule) {
      return '大一学年要求（第1-2学期）';
    }
    if (ruleName.isNotEmpty) {
      return '$ruleName · 累计学时核算';
    }
    return '累计学时核算（实时预警）';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (startTerm != null) 'ksxq': startTerm,
    if (endTerm != null) 'jsxq': endTerm,
    'sjxs': baseHours,
    'sjfzxs': devHours,
    'sjzxs': totalHours,
    'zxs': targetHours,
    'isDB': qualified ? 1 : 0,
    if (ruleName.isNotEmpty) 'ruleName': ruleName,
    if (ruleType != 0) 'ruleType': ruleType,
  };

  factory SecondClassStageWarning.fromJson(
    Map<String, dynamic> json, {
    String? parentRuleName,
    int? parentRuleType,
  }) {
    final int? start = int.tryParse('${json['ksxq'] ?? ''}');
    final int? end = int.tryParse('${json['jsxq'] ?? ''}');
    final String name = (parentRuleName ?? '${json['ruleName'] ?? ''}').trim();
    final int type =
        parentRuleType ?? int.tryParse('${json['ruleType'] ?? ''}') ?? 0;
    return SecondClassStageWarning(
      startTerm: start,
      endTerm: end,
      baseHours: _parseNum(json['sjxs']) ?? 0,
      devHours: _parseNum(json['sjfzxs']) ?? 0,
      totalHours: _parseNum(json['sjzxs']) ?? 0,
      targetHours: _parseNum(json['zxs']) ?? 0,
      qualified:
          json['isDB'] == 1 || json['isDB'] == true || '${json['isDB']}' == '1',
      ruleName: name,
      ruleType: type,
    );
  }
}

/// 第二课堂个人画像（`/userService/userDetail`）。
@immutable
class SecondClassProfile {
  const SecondClassProfile({
    this.name = '',
    this.studentId = '',
    this.college = '',
    this.major = '',
    this.className = '',
    this.enrollmentYear,
    this.gradeTerm = '',
    this.email = '',
    this.rank,
    this.baseHours,
    this.developmentHours,
    this.categoryBreakdown = const <String, SecondClassCategoryBreakdown>{},
    this.orgs = const <SecondClassOrg>[],
  });

  final String name;
  final String studentId;
  final String college;
  final String major;
  final String className;
  final int? enrollmentYear;
  final String gradeTerm;
  final String email;
  final int? rank;
  final double? baseHours;
  final double? developmentHours;
  final Map<String, SecondClassCategoryBreakdown> categoryBreakdown;
  final List<SecondClassOrg> orgs;

  String get subtitle {
    final List<String> parts = <String>[
      if (major.isNotEmpty) major,
      if (className.isNotEmpty) className,
      if (major.isEmpty && className.isEmpty && college.isNotEmpty) college,
    ];
    return parts.join(' · ');
  }

  /// 计算当前就读学期序号（1~8）及距毕业剩余学期数。
  ({int currentTermIndex, int remainingTerms, String termLabel})?
  academicProgressAt([DateTime? now]) {
    final int? nj = enrollmentYear;
    if (nj == null || nj < 2015 || nj > 2040) return null;
    final DateTime t = now ?? DateTime.now();
    final int academicYearOffset = t.month >= 8 ? t.year - nj : t.year - nj - 1;
    final bool isFirstSem = t.month >= 8 || t.month == 1;
    final int idx = (academicYearOffset * 2 + (isFirstSem ? 1 : 2)).clamp(1, 8);
    final int remain = (8 - idx).clamp(0, 8);
    const List<String> gradeNames = <String>['大一', '大二', '大三', '大四'];
    final String gradeLabel = gradeNames[((idx - 1) ~/ 2).clamp(0, 3)];
    final String semLabel = idx.isOdd ? '上学期' : '下学期';
    return (
      currentTermIndex: idx,
      remainingTerms: remain,
      termLabel: '$gradeLabel$semLabel',
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'studentId': studentId,
    'college': college,
    'major': major,
    'className': className,
    'enrollmentYear': ?enrollmentYear,
    'gradeTerm': gradeTerm,
    'email': email,
    'rank': ?rank,
    'baseHours': ?baseHours,
    'developmentHours': ?developmentHours,
    'categoryBreakdown': <String, dynamic>{
      for (final MapEntry<String, SecondClassCategoryBreakdown> e
          in categoryBreakdown.entries)
        e.key: e.value.toJson(),
    },
    'orgs': <Map<String, dynamic>>[for (final SecondClassOrg o in orgs) o.toJson()],
  };

  factory SecondClassProfile.fromJson(Map<String, dynamic> json) {
    final List<SecondClassOrg> parsedOrgs = <SecondClassOrg>[];
    final Object? rawOrgs = json['orgs'];
    if (rawOrgs is List) {
      for (final Object? item in rawOrgs) {
        if (item is Map) {
          final SecondClassOrg org = SecondClassOrg.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (org.name.isNotEmpty) parsedOrgs.add(org);
        }
      }
    }
    double? baseH = _parseNum(json['baseHours']);
    double? devH = _parseNum(json['developmentHours']);
    final Map<String, SecondClassCategoryBreakdown> breakdown =
        <String, SecondClassCategoryBreakdown>{};
    final Object? rawBd = json['categoryBreakdown'];
    if (rawBd is Map) {
      for (final MapEntry<dynamic, dynamic> e in rawBd.entries) {
        if (e.value is Map) {
          breakdown['${e.key}'] = SecondClassCategoryBreakdown.fromJson(
            Map<String, dynamic>.from(e.value as Map),
          );
        }
      }
    }
    final Object? cj = json['cj'];
    if (cj is Map) {
      baseH ??= _parseNum(cj['xs']);
      devH ??= _parseNum(cj['fzxs']);
      final Object? submk = cj['submk'];
      if (submk is Map) {
        for (final MapEntry<dynamic, dynamic> e in submk.entries) {
          if (e.value is Map) {
            final FiveEduCategory? cat = FiveEduCategory.match('${e.key}');
            if (cat != null) {
              breakdown[cat.shortLabel] = SecondClassCategoryBreakdown.fromJson(
                Map<String, dynamic>.from(e.value as Map),
              );
            }
          }
        }
      }
    }

    return SecondClassProfile(
      name: _firstStr(json, const <String>['name', 'xm']),
      studentId: _firstStr(json, const <String>['studentId', 'xh']),
      college: _firstStr(json, const <String>['college', 'xy']),
      major: _firstStr(json, const <String>['major', 'zy']),
      className: _firstStr(json, const <String>['className', 'bj', 'xzb']),
      enrollmentYear: int.tryParse(
        '${json['enrollmentYear'] ?? json['nj'] ?? ''}',
      ),
      gradeTerm: _firstStr(json, const <String>['gradeTerm', 'xnq']),
      email: _firstStr(json, const <String>['email']),
      rank: int.tryParse('${json['rank'] ?? json['zcpm'] ?? ''}'),
      baseHours: baseH,
      developmentHours: devH,
      categoryBreakdown: Map<String, SecondClassCategoryBreakdown>.unmodifiable(
        breakdown,
      ),
      orgs: List<SecondClassOrg>.unmodifiable(parsedOrgs),
    );
  }
}

/// 单条已获学时明细（对齐 `/wxController/getXf` 真实返回结构）。
@immutable
class SecondClassCreditItem {
  const SecondClassCreditItem({
    required this.title,
    required this.categoryName,
    required this.hours,
    this.developmentHours = 0,
    this.date = '',
    this.term = '',
    this.organizer = '',
    this.tierName = '',
  });

  final String title;
  final String categoryName;
  final double hours;
  final double developmentHours;
  final String date;
  final String term;
  final String organizer;
  final String tierName;

  double get baseHours =>
      hours > developmentHours ? hours - developmentHours : 0;
  FiveEduCategory? get category => FiveEduCategory.match(categoryName);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    'categoryName': categoryName,
    'hours': hours,
    'developmentHours': developmentHours,
    'date': date,
    'term': term,
    'organizer': organizer,
    'tierName': tierName,
  };

  factory SecondClassCreditItem.fromJson(Map<String, dynamic> json) {
    final String cat = _firstStr(json, const <String>[
      'categoryName',
      'submk',
      'SUBMK',
      'ekey',
      'EKEY',
      'kclx',
      'flmc',
      'lx',
      'mk',
    ]);
    final double? allXs = _parseNum(
      json['hours'] ?? json['allxs'] ?? json['ALLXS'],
    );
    final double baseXs =
        _parseNum(json['score'] ?? json['SCORE'] ?? json['xs'] ?? json['xf']) ??
        0.0;
    final double devXs =
        _parseNum(json['developmentHours'] ?? json['fzxs'] ?? json['FZXS']) ??
        0.0;
    final double effectiveHours = (allXs != null && allXs > 0)
        ? allXs
        : (baseXs + devXs);
    final double safeHours = effectiveHours.isFinite && effectiveHours > 0
        ? effectiveHours
        : 0.0;
    final double safeDev = (devXs.isFinite && devXs > 0) ? devXs : 0.0;

    return SecondClassCreditItem(
      title: _firstStr(json, const <String>['title', 'hdmc', 'HDMC', 'mc']),
      categoryName: cat,
      hours: safeHours,
      developmentHours: safeHours <= 0 ? 0.0 : safeDev.clamp(0.0, safeHours),
      date: _firstStr(json, const <String>['date', 'czsj', 'CZSJ', 'cjsj', 'sj']),
      term: _firstStr(json, const <String>['term', 'xnxq', 'XNXQ', 'xq']),
      organizer: _firstStr(json, const <String>['organizer', 'jbdw', 'JBDW']),
      tierName: _firstStr(json, const <String>['tierName', 'name', 'NAME']),
    );
  }
}

/// 活动的多重学时认定档位（对齐 `getActivity` 的 `data.credit`：`NAME`/`XS`/`FZXS`）。
@immutable
class CreditTierInfo {
  const CreditTierInfo({
    required this.name,
    this.baseHours = 0,
    this.developmentHours = 0,
    this.categoryLabel = '',
  });

  final String name;
  final double baseHours;
  final double developmentHours;
  final String categoryLabel;

  double get totalHours => baseHours + developmentHours;

  String get hoursText => formatSecondClassHours(totalHours);
  String get roleLabel => name;

  factory CreditTierInfo.fromJson(Map<String, dynamic> m) {
    final String n = _firstStr(m, const <String>[
      'NAME',
      'name',
      'cyjs',
      'js',
      'bz',
    ], fallback: '标准认定');
    final double base =
        _parseNum(m['XS'] ?? m['xs'] ?? m['SCORE'] ?? m['score'] ?? m['xf']) ??
        0.0;
    final double dev = _parseNum(m['FZXS'] ?? m['fzxs']) ?? 0.0;
    final double? all = _parseNum(m['ALLXS'] ?? m['allxs']);
    final double effBase = (base == 0 && dev == 0 && all != null) ? all : base;
    return CreditTierInfo(
      name: n,
      baseHours: effBase,
      developmentHours: dev,
      categoryLabel: _firstStr(m, const <String>[
        'SUBMK',
        'submk',
        'EKEY',
        'ekey',
        'kclx',
        'lxmc',
      ]),
    );
  }
}

/// 第二课堂活动条目（完整对齐 `ActivityForStu`、`MyActivity` 与 `getActivity` 全部官方字段）。
@immutable
class SecondClassActivity {
  const SecondClassActivity({
    required this.id,
    required this.title,
    this.orgCode = '',
    this.organizer = '',
    this.categoryName = '',
    this.level = '',
    this.startTime = '',
    this.endTime = '',
    this.enrolStart = '',
    this.enrolEnd = '',
    this.location = '',
    this.campus = '',
    this.audience = '',
    this.statusCode,
    this.statusText = '',
    this.hoursText = '',
    this.enrolledCount = 0,
    this.capacity = 0,
    this.isEnrolled = false,
    this.enrolStatusText = '',
    this.collected = false,
    this.canEvaluate = false,
    this.signType = '',
    this.signInLimit,
    this.activityForm = '',
    this.activityFormCode,
    this.courseTypeText = '',
    this.topicLabel = '',
    this.requiredPoints = '',
    this.advisor = '',
    this.initiators = '',
    this.contact = '',
    this.contactPhone = '',
    this.description = '',
    this.expectedOutcome = '',
    this.coverUrl = '',
    this.requiresMaterial = false,
    this.canEnrollMessage = '',
    this.starRating = 0,
    this.creditTiers = const <CreditTierInfo>[],
    this.serverShowEligible,
  });

  final String id;
  final String title;
  final String orgCode;
  final String organizer;
  final String categoryName;
  final String level;
  final String startTime;
  final String endTime;
  final String enrolStart;
  final String enrolEnd;
  final String location;
  final String campus;
  final String audience;
  final int? statusCode;
  final String statusText;
  final String hoursText;
  final int enrolledCount;
  final int capacity;
  final bool isEnrolled;
  final String enrolStatusText;
  final bool collected;
  final bool canEvaluate;
  final String signType;
  final int? signInLimit;
  final String activityForm;
  final int? activityFormCode;
  final String courseTypeText;
  final String topicLabel;
  final String requiredPoints;
  final String advisor;
  final String initiators;
  final String contact;
  final String contactPhone;
  final String description;
  final String expectedOutcome;
  final String coverUrl;
  final bool requiresMaterial;
  final String canEnrollMessage;
  final double starRating;
  final List<CreditTierInfo> creditTiers;

  /// 服务端 `ActivityForStu` 返回的按当前学生身份预判资格标志（`show == 1` 为符合报名条件）。
  final bool? serverShowEligible;

  FiveEduCategory? get category => FiveEduCategory.match(categoryName);

  /// 当前账号是否符合该活动的报名要求且名额/时间未截止。
  bool isEligibleAt([DateTime? now]) {
    final DateTime clock = now ?? DateTime.now();
    if (isEnrolled) return false;
    if (statusAt(clock) == SecondClassActivityStatus.ended) return false;
    if (capacity > 0 && enrolledCount >= capacity) return false;
    if (canEnrollMessage.isNotEmpty) return false;
    final DateTime? ee = enrolEndDateTime;
    if (ee != null && clock.isAfter(ee)) return false;
    if (serverShowEligible != null) return serverShowEligible!;
    final String aud = audience.trim();
    return aud.isEmpty || aud.contains('全体') || aud.contains('全校');
  }

  bool get showGradePublicity =>
      activityFormCode == null || activityFormCode != 0;

  DateTime? get startDateTime => _parseDateTime(startTime);
  DateTime? get endDateTime => _parseDateTime(endTime);
  DateTime? get enrolStartDateTime => _parseDateTime(enrolStart);
  DateTime? get enrolEndDateTime => _parseDateTime(enrolEnd);

  /// 活动持续天数（跨度 > 3 天视为长期活动，加入课表时不占正课格仅在表头提示）。
  int? get durationDays {
    final DateTime? s = startDateTime;
    final DateTime? e = endDateTime;
    if (s == null || e == null || !e.isAfter(s)) return null;
    return e.difference(s).inDays + 1;
  }

  bool get isLongTerm => (durationDays ?? 0) > 3;

  String? get longTermBadgeLabel {
    final int? d = durationDays;
    if (d == null || d <= 3) return null;
    return '长期 · 共 $d 天';
  }

  /// 活动广场关键词本地匹配（覆盖活动名、主办班级/社团、地点、面向组织、分类与简介）。
  bool matchesKeyword(String rawQuery) {
    final String q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    return title.toLowerCase().contains(q) ||
        organizer.toLowerCase().contains(q) ||
        location.toLowerCase().contains(q) ||
        audience.toLowerCase().contains(q) ||
        level.toLowerCase().contains(q) ||
        categoryName.toLowerCase().contains(q) ||
        topicLabel.toLowerCase().contains(q) ||
        initiators.toLowerCase().contains(q) ||
        advisor.toLowerCase().contains(q) ||
        campus.toLowerCase().contains(q) ||
        description.toLowerCase().contains(q);
  }

  /// 是否已被服务端明确拒绝或退回报名。
  bool get isEnrollmentRejected =>
      enrolStatusText.contains('被拒') ||
      enrolStatusText.contains('退回') ||
      enrolStatusText.contains('拒绝');

  /// 计算当前时间的活动状态。
  SecondClassActivityStatus statusAt([DateTime? now]) {
    final DateTime t = now ?? DateTime.now();
    if (statusText.contains('结束') || statusCode == 4 || statusCode == 6 || statusCode == 8) {
      return SecondClassActivityStatus.ended;
    }
    final DateTime? end = endDateTime;
    if (end != null && t.isAfter(end)) return SecondClassActivityStatus.ended;
    final DateTime? start = startDateTime;
    if (start != null && !t.isBefore(start)) {
      return SecondClassActivityStatus.ongoing;
    }
    final DateTime? es = enrolStartDateTime;
    final DateTime? ee = enrolEndDateTime;
    if (es != null && ee != null && !t.isBefore(es) && !t.isAfter(ee)) {
      return SecondClassActivityStatus.enrolling;
    }
    if (ee != null && t.isAfter(ee)) {
      return SecondClassActivityStatus.upcoming;
    }
    if (statusText.contains('进行中') || statusCode == 3) {
      return SecondClassActivityStatus.ongoing;
    }
    if (statusText.contains('报名') || statusCode == 1 || statusCode == 2 || statusCode == 5) {
      return SecondClassActivityStatus.enrolling;
    }
    return SecondClassActivityStatus.upcoming;
  }

  /// 顶部标签使用的学时认定摘要（例如 `8 档认定 · 最高 8 学时`）。
  String get creditSummaryBadge {
    if (creditTiers.length > 1) {
      double maxH = 0;
      for (final CreditTierInfo t in creditTiers) {
        if (t.totalHours > maxH) maxH = t.totalHours;
      }
      return maxH > 0
          ? '${creditTiers.length} 档认定 · 最高 ${formatSecondClassHours(maxH)} 学时'
          : '${creditTiers.length} 档认定';
    }
    if (creditTiers.length == 1) {
      final CreditTierInfo t = creditTiers.first;
      if (t.baseHours > 0 && t.developmentHours > 0) {
        return '基础 ${formatSecondClassHours(t.baseHours)} + 发展 ${formatSecondClassHours(t.developmentHours)} 学时';
      }
      if (t.totalHours > 0) {
        return '${formatSecondClassHours(t.totalHours)} 学时';
      }
    }
    if (hoursText.isNotEmpty) return '$hoursText 学时';
    return '';
  }

  /// 不可报名原因文案（为空表示可报名）。
  String get enrolBlockReason {
    if (statusAt() == SecondClassActivityStatus.ended) return '活动已结束';
    if (canEnrollMessage.isNotEmpty &&
        !canEnrollMessage.contains('通过') &&
        !canEnrollMessage.contains('审核') &&
        !canEnrollMessage.contains('已报名')) {
      return canEnrollMessage;
    }
    final DateTime now = DateTime.now();
    final DateTime? ee = enrolEndDateTime;
    if (ee != null && now.isAfter(ee)) return '报名已截止';
    final DateTime? es = enrolStartDateTime;
    if (es != null && now.isBefore(es)) return '报名尚未开始';
    if (capacity > 0 && enrolledCount >= capacity) return '报名人数已满';
    return '';
  }

  /// 官方网页端 SPA hash 路由（先通过 `/login_ahpu.jsp` 自动登录后再跳转此 hash）。
  String get officialWebHashRoute {
    if (id.isEmpty) return '';
    final String payload = jsonEncode(<String, String>{
      'acid': id,
      if (orgCode.isNotEmpty) 'sqdw': orgCode,
    }).replaceAll('%', '%25');
    return '/page_hd/detail/detail?info=${Uri.encodeComponent(payload)}';
  }

  /// 构造官方网页端登录落地地址。
  Uri get officialWebEntryUri =>
      Uri.parse('http://${CampusHosts.secondClass}/login_ahpu.jsp');

  /// 兼容旧直接详情链接。
  Uri get officialWebDetailUri {
    final String base = 'http://${CampusHosts.secondClass}';
    if (id.isEmpty) return Uri.parse('$base/login_ahpu.jsp');
    return Uri.parse('$base/yb/#$officialWebHashRoute');
  }

  SecondClassActivity copyWith({
    bool? isEnrolled,
    String? enrolStatusText,
    bool? collected,
    bool? canEvaluate,
    int? enrolledCount,
  }) {
    return SecondClassActivity(
      id: id,
      title: title,
      orgCode: orgCode,
      organizer: organizer,
      categoryName: categoryName,
      level: level,
      startTime: startTime,
      endTime: endTime,
      enrolStart: enrolStart,
      enrolEnd: enrolEnd,
      location: location,
      campus: campus,
      audience: audience,
      statusCode: statusCode,
      statusText: statusText,
      hoursText: hoursText,
      enrolledCount: enrolledCount ?? this.enrolledCount,
      capacity: capacity,
      isEnrolled: isEnrolled ?? this.isEnrolled,
      enrolStatusText: enrolStatusText ?? this.enrolStatusText,
      collected: collected ?? this.collected,
      canEvaluate: canEvaluate ?? this.canEvaluate,
      signType: signType,
      signInLimit: signInLimit,
      activityForm: activityForm,
      activityFormCode: activityFormCode,
      courseTypeText: courseTypeText,
      topicLabel: topicLabel,
      requiredPoints: requiredPoints,
      advisor: advisor,
      initiators: initiators,
      contact: contact,
      contactPhone: contactPhone,
      description: description,
      expectedOutcome: expectedOutcome,
      coverUrl: coverUrl,
      requiresMaterial: requiresMaterial,
      canEnrollMessage: canEnrollMessage,
      starRating: starRating,
      creditTiers: creditTiers,
      serverShowEligible: serverShowEligible,
    );
  }

  factory SecondClassActivity.fromServerJson(Map<String, dynamic> raw) {
    // 关键修复：官方 getActivity 多档学时认定字段为 data.credit（NAME / XS / FZXS）
    final List<CreditTierInfo> tiers = <CreditTierInfo>[];
    final Object? rawTiers =
        raw['credit'] ?? raw['creditTiers'] ?? raw['xflist'] ?? raw['rdList'];
    if (rawTiers is List) {
      for (final Object? item in rawTiers) {
        if (item is Map) {
          tiers.add(CreditTierInfo.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    // 面向组织：优先 data.target 字符串列表，再回退 mxdx
    String audienceText = '';
    final Object? targetRaw = raw['target'];
    if (targetRaw is List) {
      final List<String> parts = <String>[
        for (final Object? t in targetRaw)
          if (t != null && '$t'.trim().isNotEmpty && '$t'.trim() != 'null')
            '$t'.trim(),
      ];
      audienceText = parts.join('、');
    }
    if (audienceText.isEmpty) {
      audienceText = _firstStr(raw, const <String>['mxdx', 'MXDX', 'audience']);
    }

    final Object? bmclinfo = raw['bmclinfo'];
    final bool needsMat =
        raw['requiresMaterial'] == true ||
        (bmclinfo is List &&
            bmclinfo.any(
              (Object? e) => e is Map && '${e['clly'] ?? ''}' == '0',
            ));

    final int? statusCode = int.tryParse(
      '${raw['acstatus'] ?? raw['ACSTATUS'] ?? ''}',
    );
    String status = _firstStr(raw, const <String>[
      'ztmc',
      'ZTMC',
      'hdzt',
      'HDZT',
    ]);
    if (status.isEmpty && statusCode != null) {
      status = switch (statusCode) {
        1 || 2 || 5 => '报名中',
        3 => '进行中',
        4 || 6 || 8 => '已结束',
        _ => '未开始',
      };
    }

    String parsePeople(Object? val) {
      if (val is List) {
        return val
            .map<String>((Object? e) {
              if (e is Map) {
                return _firstStr(Map<String, dynamic>.from(e), const <String>[
                  'NAME',
                  'name',
                  'XM',
                  'xm',
                ]);
              }
              final String s = '$e'.trim();
              return s == 'null' ? '' : s;
            })
            .where((String s) => s.isNotEmpty)
            .toSet()
            .join('、');
      }
      if (val is String && val.trim() != 'null') return val.trim();
      return '';
    }

    final String canEnrollRaw = _firstStr(raw, const <String>[
      'canEnrollMessage',
      'canEnroll',
    ]);
    final String canEnrollNorm =
        const <String>{
          '报名参加',
          '立即报名',
          '可以报名',
          '可报名',
          '允许报名',
          'true',
          '1',
        }.contains(canEnrollRaw.toLowerCase())
        ? ''
        : canEnrollRaw;
    final String rawEnrolState = _firstStr(raw, const <String>[
      'enrolStatusText',
      'spztmc',
      'SPZTMC',
      'bmzt',
      'BMZT',
    ]);
    final String rawSpzt = _firstStr(raw, const <String>['spzt', 'SPZT']);
    final String spztMapped = switch (rawSpzt) {
      '1' => '报名已通过',
      '0' => '审核中',
      '2' => '已退回',
      _ => '',
    };
    final String effEnrolState = rawEnrolState.isNotEmpty
        ? rawEnrolState
        : (canEnrollNorm.contains('通过') ||
              canEnrollNorm.contains('审核') ||
              canEnrollNorm.contains('已报名'))
        ? canEnrollNorm
        : spztMapped;

    final bool enrolled =
        raw['enrolled'] == true ||
        raw['isbm'] == true ||
        raw['isbm'] == 1 ||
        '${raw['sfbm'] ?? raw['isEnrol'] ?? ''}' == '1' ||
        raw['sfbm'] == true ||
        _firstStr(raw, const <String>['hdbmbh', 'HDBMBH']).isNotEmpty ||
        effEnrolState.contains('通过') ||
        effEnrolState.contains('审核') ||
        effEnrolState.contains('已报名');

    final String rawHours = _firstStr(raw, const <String>[
      'XFXS',
      'xfxs',
      'allxs',
      'ALLXS',
      'xs',
      'XS',
      'xf',
      'XF',
    ]);
    final double? parsedHours = _parseNum(rawHours);
    final String hoursLabel =
        (parsedHours == null || parsedHours <= 0)
        ? ''
        : formatSecondClassHours(parsedHours);

    final String rawCover = _firstStr(raw, const <String>[
      'HB',
      'hb',
      'LOGO',
      'logo',
      'coverUrl',
    ]);
    final String coverUrl = rawCover.isEmpty
        ? ''
        : (rawCover.startsWith('http')
              ? rawCover
              : 'http://${CampusHosts.secondClass}${rawCover.startsWith('/') ? '' : '/'}$rawCover');

    return SecondClassActivity(
      id: _firstStr(raw, const <String>[
        'ACIDS',
        'acids',
        'acid',
        'ACID',
        'id',
        'ID',
        'hdid',
        'hdbh',
      ]),
      title: _firstStr(raw, const <String>[
        'name',
        'NAME',
        'hdmc',
        'HDMC',
        'mc',
        'title',
      ]),
      orgCode: _firstStr(raw, const <String>['sqdw', 'SQDW', 'zzbh', 'ZZBH']),
      organizer: _firstStr(raw, const <String>[
        'zzmc',
        'ZZMC',
        'jbdw',
        'JBDW',
        'zbdw',
        'ZBDW',
        'sqdwmc',
      ]),
      categoryName: _firstStr(raw, const <String>[
        'SUBHDLXMC',
        'subhdlxmc',
        'submk',
        'SUBMK',
        'ekey',
        'EKEY',
        'HDLXMC',
        'hdlxmc',
        'HDLX',
        'hdlx',
        'kclx',
        'KCLX',
        'flmc',
      ]),
      level: _firstStr(raw, const <String>[
        'hdjbmc',
        'HDJBMC',
        'hdjb',
        'HDJB',
        'jb',
      ]),
      startTime: _firstStr(raw, const <String>[
        'startdatetime',
        'STARTDATETIME',
        'hdkssj',
        'kssj',
      ]),
      endTime: _firstStr(raw, const <String>[
        'enddatetime',
        'ENDDATETIME',
        'hdjssj',
        'jssj',
      ]),
      enrolStart: _firstStr(raw, const <String>[
        'enrolstartdatetime',
        'ENROLSTARTDATETIME',
        'bmkssj',
      ]),
      enrolEnd: _firstStr(raw, const <String>[
        'enrolenddatetime',
        'ENROLENDDATETIME',
        'bmjssj',
      ]),
      location: _firstStr(raw, const <String>[
        'location',
        'LOCATION',
        'hddd',
        'HDDD',
        'hddz',
        'dd',
      ]),
      campus: _firstStr(raw, const <String>['xq', 'XQ']),
      audience: audienceText,
      statusCode: statusCode,
      statusText: status,
      hoursText: hoursLabel,
      enrolledCount:
          _parseNum(
            raw['bmcount'] ?? raw['BMCOUNT'] ?? raw['ybmrs'] ?? 0,
          )?.round() ??
          0,
      capacity:
          _parseNum(
            raw['RS'] ?? raw['rs'] ?? raw['bmrs'] ?? raw['BMRS'] ?? raw['zdrs'] ?? raw['xzrs'] ?? 0,
          )?.round() ??
          0,
      isEnrolled: enrolled,
      enrolStatusText: effEnrolState,
      collected:
          '${raw['SUBSCRIBE'] ?? raw['subscribe'] ?? ''}' == '1' ||
          raw['SUBSCRIBE'] == true ||
          raw['collected'] == true,
      canEvaluate: raw['canEvaluate'] == true,
      signType: _firstStr(raw, const <String>[
        'MARKGPS',
        'markgps',
        'qdfs',
        'QDFS',
        'signInMode',
      ]),
      signInLimit: int.tryParse('${raw['QDNUM'] ?? raw['qdnum'] ?? ''}'),
      activityForm: _firstStr(raw, const <String>['HDXSMC', 'hdxsmc']),
      activityFormCode: int.tryParse('${raw['HDXS'] ?? raw['hdxs'] ?? ''}'),
      courseTypeText: _firstStr(raw, const <String>['HDLX', 'hdlx']),
      topicLabel: _firstStr(raw, const <String>['HDBQ', 'hdbq']),
      requiredPoints: _firstStr(raw, const <String>['JFXZ', 'jfxz']),
      advisor: parsePeople(raw['zdls'] ?? raw['ZDLS']),
      initiators: parsePeople(raw['fqr'] ?? raw['FQR']),
      contact: _firstStr(raw, const <String>['FZR', 'fzr', 'lxr', 'LXR']),
      contactPhone: _firstStr(raw, const <String>['LXDH', 'lxdh']),
      description: _firstStr(raw, const <String>[
        'body',
        'BODY',
        'hdjs',
        'HDJS',
        'hdjj',
        'HDJJ',
        'nr',
      ]),
      expectedOutcome: _firstStr(raw, const <String>['YJCG', 'yjcg']),
      coverUrl: coverUrl,
      requiresMaterial: needsMat,
      canEnrollMessage: canEnrollNorm,
      starRating: _parseNum(raw['star'] ?? raw['starRating']) ?? 0.0,
      creditTiers: List<CreditTierInfo>.unmodifiable(tiers),
      serverShowEligible: _parseNullableBool(raw['show'] ?? raw['SHOW']),
    );
  }
}

/// 钉选至课表的二课日程轻对象（跨模块持久化共享）。
@immutable
class SecondClassSchedulePin {
  const SecondClassSchedulePin({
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

  DateTime? get startDateTime => _parseDateTime(startTime);
  DateTime? get endDateTime => _parseDateTime(endTime);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'startTime': startTime,
    'endTime': endTime,
    'location': location,
    'category': category,
    'isLongTerm': isLongTerm,
  };

  factory SecondClassSchedulePin.fromJson(Map<String, dynamic> json) =>
      SecondClassSchedulePin(
        id: '${json['id'] ?? ''}',
        title: '${json['title'] ?? ''}',
        startTime: '${json['startTime'] ?? ''}',
        endTime: '${json['endTime'] ?? ''}',
        location: '${json['location'] ?? ''}',
        category: '${json['category'] ?? ''}',
        isLongTerm: json['isLongTerm'] == true,
      );
}

/// 系统通知条目（兼容官方大写键名 `ID`/`TITLE`/`NEWSDATE`/`ZZMC`）。
@immutable
class SecondClassNotice {
  const SecondClassNotice({
    required this.id,
    required this.title,
    this.sender = '',
    this.content = '',
    this.time = '',
    this.isRead = false,
  });

  final String id;
  final String title;
  final String sender;
  final String content;
  final String time;
  final bool isRead;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'sender': sender,
    'content': content,
    'time': time,
    'isRead': isRead,
  };

  factory SecondClassNotice.fromServerJson(Map<String, dynamic> raw) =>
      SecondClassNotice(
        id: _firstStr(raw, const <String>['ID', 'id', 'xxid']),
        title: _firstStr(
          raw,
          const <String>['TITLE', 'title', 'bt', 'xxbt'],
          fallback: '系统通知',
        ),
        sender: _firstStr(raw, const <String>['ZZMC', 'zzmc', 'sender']),
        content: _firstStr(raw, const <String>[
          'CONTENT',
          'content',
          'NR',
          'nr',
          'xxnr',
        ]),
        time: _firstStr(raw, const <String>[
          'NEWSDATE',
          'newsdate',
          'fssj',
          'cjsj',
          'time',
        ]),
        isRead:
            '${raw['sfyd'] ?? raw['SFYD'] ?? ''}' == '1' ||
            raw['isRead'] == true,
      );
}

/// 待审批 / 已通过 / 未通过事项条目。
@immutable
class SecondClassApproval {
  const SecondClassApproval({
    required this.id,
    required this.relativeId,
    required this.nodeId,
    required this.apType,
    required this.title,
    required this.applicant,
    required this.statusLabel,
    this.statusCode = 0,
    this.submitTime = '',
    this.typeLabel = '',
  });

  final String id;
  final String relativeId;
  final String nodeId;
  final int apType;
  final String title;
  final String applicant;
  final String statusLabel;
  final int statusCode;
  final String submitTime;
  final String typeLabel;

  factory SecondClassApproval.fromServerJson(
    Map<String, dynamic> raw, {
    int fallbackStatus = 0,
  }) {
    final int code =
        int.tryParse('${raw['SPZT'] ?? raw['spzt'] ?? ''}') ?? fallbackStatus;
    final String label = _firstStr(raw, const <String>[
      'SPZTMC',
      'spztmc',
      'zt',
    ]);
    return SecondClassApproval(
      id: _firstStr(raw, const <String>['ID', 'id', 'NODEID', 'nodeId']),
      relativeId: _firstStr(raw, const <String>[
        'RELATIVEID',
        'relativeId',
        'RID',
        'rid',
        'HDBH',
      ]),
      nodeId: _firstStr(raw, const <String>['NODEID', 'nodeId', 'ID', 'id']),
      apType:
          int.tryParse('${raw['APTYPE'] ?? raw['apType'] ?? raw['TYPE'] ?? 0}') ??
          0,
      title: _firstStr(
        raw,
        const <String>['TITLE', 'title', 'HDMC', 'hdmc', 'SQMC', 'sqmc', 'NAME'],
        fallback: '审批事项',
      ),
      applicant: _firstStr(raw, const <String>[
        'SQR',
        'sqr',
        'XM',
        'xm',
        'ZZMC',
        'zzmc',
      ]),
      statusCode: code,
      statusLabel: label.isNotEmpty
          ? label
          : switch (code) {
              1 => '已通过',
              2 => '未通过',
              _ => '待审批',
            },
      submitTime: _firstStr(raw, const <String>[
        'SQSJ',
        'sqsj',
        'CJSJ',
        'cjsj',
        'TIME',
      ]),
      typeLabel: _firstStr(raw, const <String>['TYPENAME', 'typeName', 'LXMC']),
    );
  }
}

/// 评价标签与单条评价。
@immutable
class SecondClassEvalTag {
  const SecondClassEvalTag({required this.key, required this.label});

  final String key;
  final String label;

  factory SecondClassEvalTag.fromJson(Map<String, dynamic> raw) =>
      SecondClassEvalTag(
        key: _firstStr(raw, const <String>['EKEY', 'ekey', 'VALUE', 'value', 'id']),
        label: _firstStr(raw, const <String>['EVALUE', 'evalue', 'LABEL', 'label', 'name']),
      );
}

@immutable
class SecondClassEvaluation {
  const SecondClassEvaluation({
    required this.content,
    required this.star,
    this.author = '',
    this.time = '',
  });

  final String content;
  final int star;
  final String author;
  final String time;

  factory SecondClassEvaluation.fromJson(Map<String, dynamic> raw) =>
      SecondClassEvaluation(
        content: _firstStr(raw, const <String>['EVALUATE', 'evaluate', 'content', 'NR']),
        star: int.tryParse('${raw['STAR'] ?? raw['star'] ?? 10}') ?? 10,
        author: _firstStr(raw, const <String>['XM', 'xm', 'name']),
        time: _firstStr(raw, const <String>['PJSJ', 'pjsj', 'CJSJ', 'time']),
      );
}

/// 活动课程记录（报名、签到、成绩公示统一条目）。
@immutable
class SecondClassActivityRecord {
  const SecondClassActivityRecord({
    required this.title,
    required this.subtitle,
    this.badge = '',
    this.studentIdMasked = '',
    this.rawStudentId = '',
    this.extraMeta = '',
  });

  final String title;
  final String subtitle;
  final String badge;
  final String studentIdMasked;

  /// 原始学号仅驻留内存用于前端模糊搜索匹配，不展示、不落日志。
  final String rawStudentId;
  final String extraMeta;

  /// 不区分大小写的本地关键词匹配（姓名 / 学号 / 备注 / 状态）。
  bool matchesQuery(String rawQuery) {
    final String q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    return title.toLowerCase().contains(q) ||
        subtitle.toLowerCase().contains(q) ||
        studentIdMasked.toLowerCase().contains(q) ||
        rawStudentId.toLowerCase().contains(q) ||
        extraMeta.toLowerCase().contains(q) ||
        badge.toLowerCase().contains(q);
  }
}

/// 活动课程记录分页结果（含本人累计签到次数与是否还有下一页）。
@immutable
class SecondClassRecordsPage {
  const SecondClassRecordsPage({
    this.records = const <SecondClassActivityRecord>[],
    this.hasMore = false,
    this.mySignInCount,
  });

  final List<SecondClassActivityRecord> records;
  final bool hasMore;
  final int? mySignInCount;
}

/// 自定义毕业与学期预警标准配置。
@immutable
class SecondClassWarningConfig {
  const SecondClassWarningConfig({
    this.totalTarget = 160.0,
    this.termTarget = 32.0,
    this.categoryTargets = const <FiveEduCategory, double>{
      FiveEduCategory.de: 40.0,
      FiveEduCategory.zhi: 40.0,
      FiveEduCategory.ti: 30.0,
      FiveEduCategory.mei: 25.0,
      FiveEduCategory.lao: 25.0,
    },
  });

  final double totalTarget;
  final double termTarget;
  final Map<FiveEduCategory, double> categoryTargets;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'totalTarget': totalTarget,
    'termTarget': termTarget,
    'categoryTargets': <String, double>{
      for (final MapEntry<FiveEduCategory, double> e in categoryTargets.entries)
        e.key.name: e.value,
    },
  };

  factory SecondClassWarningConfig.fromJson(Map<String, dynamic> json) {
    double sanitize(Object? raw, double fallback) {
      if (raw is num) {
        final double d = raw.toDouble();
        if (d.isFinite && d >= 0) return d;
      }
      return fallback;
    }

    final Map<FiveEduCategory, double> defaults =
        const SecondClassWarningConfig().categoryTargets;
    final Map<FiveEduCategory, double> map = <FiveEduCategory, double>{
      ...defaults,
    };
    final Object? rawCats = json['categoryTargets'];
    if (rawCats is Map) {
      for (final FiveEduCategory c in FiveEduCategory.values) {
        map[c] = sanitize(rawCats[c.name], defaults[c] ?? 0.0);
      }
    }
    return SecondClassWarningConfig(
      totalTarget: sanitize(json['totalTarget'], 160.0),
      termTarget: sanitize(json['termTarget'], 32.0),
      categoryTargets: map,
    );
  }
}

/// 第二课堂学分总览快照（含个人画像、五育分布、学期/毕业双预警、系统通知与待办审批数）。
@immutable
class SecondClassOverview {
  const SecondClassOverview({
    this.profile = const SecondClassProfile(),
    required this.items,
    this.notices = const <SecondClassNotice>[],
    this.pendingApprovals = 0,
    this.serverWarnings = const <String>[],
    this.stageWarnings = const <SecondClassStageWarning>[],
    required this.fetchedAt,
  });

  final SecondClassProfile profile;
  final List<SecondClassCreditItem> items;
  final List<SecondClassNotice> notices;
  final int pendingApprovals;
  final List<String> serverWarnings;
  final List<SecondClassStageWarning> stageWarnings;
  final DateTime fetchedAt;

  double get totalHours =>
      items.fold<double>(0.0, (double s, SecondClassCreditItem e) => s + e.hours);

  double get totalBaseHours =>
      profile.baseHours ??
      items.fold<double>(
        0.0,
        (double s, SecondClassCreditItem e) => s + e.baseHours,
      );

  double get totalDevelopmentHours =>
      profile.developmentHours ??
      items.fold<double>(
        0.0,
        (double s, SecondClassCreditItem e) => s + e.developmentHours,
      );

  List<String> get terms {
    final Set<String> set = <String>{};
    for (final SecondClassCreditItem e in items) {
      if (e.term.isNotEmpty) set.add(e.term);
    }
    final List<String> list = set.toList()..sort((String a, String b) => b.compareTo(a));
    return list;
  }

  /// 按「毕业总要求 → 大一 → 大二 → 大三 → 大四」顺序排列的阶段预警列表。
  List<SecondClassStageWarning> get sortedStageWarnings {
    final List<SecondClassStageWarning> list = List<SecondClassStageWarning>.from(
      stageWarnings,
    );
    list.sort(
      (SecondClassStageWarning a, SecondClassStageWarning b) =>
          a.displaySortOrder.compareTo(b.displaySortOrder),
    );
    return List<SecondClassStageWarning>.unmodifiable(list);
  }

  /// 当前学年预警阶段条目（优先取服务端最新明确学期的非毕业阶段项，兜底大一实时预警）。
  SecondClassStageWarning? get currentYearStageWarning {
    SecondClassStageWarning? best;
    for (final SecondClassStageWarning w in stageWarnings) {
      if (w.isGraduationRule || !w.hasExplicitTermRange) continue;
      if (best == null || (w.endTerm ?? 0) > (best.endTerm ?? 0)) {
        best = w;
      }
    }
    if (best != null) return best;
    for (final SecondClassStageWarning w in stageWarnings) {
      if (w.isFreshmanRealtimeRule) return w;
    }
    return null;
  }

  /// 按五育归类汇总已获学时。
  Map<FiveEduCategory, double> get hoursByCategory {
    final Map<FiveEduCategory, double> map = <FiveEduCategory, double>{
      for (final FiveEduCategory c in FiveEduCategory.values) c: 0.0,
    };
    for (final SecondClassCreditItem e in items) {
      final FiveEduCategory? cat = e.category;
      if (cat != null) {
        map[cat] = (map[cat] ?? 0.0) + e.hours;
      }
    }
    return map;
  }

  /// 按自定义或默认标准计算各五育缺口（仅返回 >0 的缺口项）。
  Map<FiveEduCategory, double> gapsFor(SecondClassWarningConfig cfg) {
    final Map<FiveEduCategory, double> cur = hoursByCategory;
    final Map<FiveEduCategory, double> gaps = <FiveEduCategory, double>{};
    for (final FiveEduCategory c in FiveEduCategory.values) {
      final double target = cfg.categoryTargets[c] ?? 0;
      final double earned = cur[c] ?? 0;
      if (target > earned) {
        gaps[c] = target - earned;
      }
    }
    return gaps;
  }

  double progressFor(SecondClassWarningConfig cfg) =>
      cfg.totalTarget <= 0 ? 1.0 : (totalHours / cfg.totalTarget).clamp(0.0, 1.0);

  double remainingFor(SecondClassWarningConfig cfg) =>
      (cfg.totalTarget - totalHours).clamp(0.0, cfg.totalTarget);

  double get graduationProgress =>
      progressFor(const SecondClassWarningConfig());
  double get remainingToGraduate =>
      remainingFor(const SecondClassWarningConfig());

  bool hasWarning(SecondClassWarningConfig cfg) =>
      remainingFor(cfg) > 0 ||
      gapsFor(cfg).isNotEmpty ||
      (currentYearStageWarning != null && !currentYearStageWarning!.qualified);

  /// 兼容旧调用的五育学时映射别名。
  Map<FiveEduCategory, double> get byCategory => hoursByCategory;

  /// 汇总返回总学时、五育缺口、预警状态与展示摘要文案。
  ({
    bool isWarning,
    double totalHours,
    double totalGap,
    Map<FiveEduCategory, double> categoryGaps,
    String headline,
  })
  evaluateWarning(SecondClassWarningConfig cfg) {
    final Map<FiveEduCategory, double> gaps = gapsFor(cfg);
    final double totalGap = remainingFor(cfg);
    final String headline = totalGap > 0
        ? '距离毕业标准还差 ${formatSecondClassHours(totalGap)} 学时'
        : (gaps.isNotEmpty
              ? '总学时已满，但五育分项存在缺口（${gaps.keys.map((FiveEduCategory c) => c.label).join('、')}）'
              : '总学时与五育分项均已达到毕业标准');
    return (
      isWarning: hasWarning(cfg),
      totalHours: totalHours,
      totalGap: totalGap,
      categoryGaps: gaps,
      headline: headline,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'profile': profile.toJson(),
    'items': items.map((SecondClassCreditItem e) => e.toJson()).toList(),
    'notices': notices.map((SecondClassNotice e) => e.toJson()).toList(),
    'pendingApprovals': pendingApprovals,
    'serverWarnings': serverWarnings,
    'stageWarnings': stageWarnings
        .map((SecondClassStageWarning e) => e.toJson())
        .toList(),
    'fetchedAt': fetchedAt.toIso8601String(),
  };

  factory SecondClassOverview.fromJson(Map<String, dynamic> json) {
    return SecondClassOverview(
      profile: json['profile'] is Map
          ? SecondClassProfile.fromJson(
              Map<String, dynamic>.from(json['profile'] as Map),
            )
          : const SecondClassProfile(),
      items: <SecondClassCreditItem>[
        for (final Object? item in (json['items'] as List? ?? const <Object>[]))
          if (item is Map)
            SecondClassCreditItem.fromJson(Map<String, dynamic>.from(item)),
      ],
      notices: <SecondClassNotice>[
        for (final Object? n in (json['notices'] as List? ?? const <Object>[]))
          if (n is Map)
            SecondClassNotice.fromServerJson(Map<String, dynamic>.from(n)),
      ],
      pendingApprovals: (json['pendingApprovals'] as num?)?.toInt() ?? 0,
      serverWarnings: <String>[
        for (final Object? s
            in (json['serverWarnings'] as List? ?? const <Object>[]))
          if (s is String && s.isNotEmpty) s,
      ],
      stageWarnings: <SecondClassStageWarning>[
        for (final Object? w
            in (json['stageWarnings'] as List? ?? const <Object>[]))
          if (w is Map)
            SecondClassStageWarning.fromJson(Map<String, dynamic>.from(w)),
      ],
      fetchedAt:
          DateTime.tryParse('${json['fetchedAt'] ?? ''}') ?? DateTime.now(),
    );
  }
}

String _firstStr(
  Map<String, dynamic> raw,
  List<String> keys, {
  String fallback = '',
}) {
  for (final String k in keys) {
    final Object? v = raw[k];
    if (v == null) continue;
    final String s = '$v'.trim();
    if (s.isNotEmpty && s != 'null') return s;
  }
  return fallback;
}

double? _parseNum(Object? raw) {
  if (raw == null) return null;
  if (raw is num) return raw.toDouble();
  return double.tryParse('$raw'.trim());
}

bool? _parseNullableBool(Object? raw) {
  if (raw == null) return null;
  if (raw is bool) return raw;
  final String t = '$raw'.trim().toLowerCase();
  if (t.isEmpty || t == 'null') return null;
  if (t == '1' || t == 'true') return true;
  if (t == '0' || t == 'false') return false;
  return null;
}

DateTime? _parseDateTime(String raw) {
  final String t = raw.trim();
  if (t.isEmpty) return null;
  return DateTime.tryParse(t.replaceAll('/', '-').replaceFirst(' ', 'T'));
}
