import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/config/campus_config.dart';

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

  static FiveEduCategory? match(String raw) {
    final String t = raw.trim();
    if (t.contains('德') || t.contains('思想')) return FiveEduCategory.de;
    if (t.contains('智') || t.contains('学术') || t.contains('创新')) {
      return FiveEduCategory.zhi;
    }
    if (t.contains('体') || t.contains('运动')) return FiveEduCategory.ti;
    if (t.contains('美') || t.contains('文体') || t.contains('艺术')) {
      return FiveEduCategory.mei;
    }
    if (t.contains('劳') || t.contains('实践') || t.contains('志愿')) {
      return FiveEduCategory.lao;
    }
    return null;
  }
}

/// 活动广场频道榜单编码。
enum SecondClassChannel {
  latest('0', '最新活动'),
  hottest('1', '最热活动'),
  enrolling('2', '正在报名'),
  eligible('3', '可报名'),
  followed('5', '我的关注');

  const SecondClassChannel(this.typeCode, this.label);
  final String typeCode;
  final String label;
}

/// 单条已获学时明细。
@immutable
class SecondClassCreditItem {
  const SecondClassCreditItem({
    required this.title,
    required this.categoryName,
    required this.hours,
    this.date = '',
    this.term = '',
  });

  final String title;
  final String categoryName;
  final double hours;
  final String date;
  final String term;

  FiveEduCategory? get category => FiveEduCategory.match(categoryName);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    'categoryName': categoryName,
    'hours': hours,
    'date': date,
    'term': term,
  };

  factory SecondClassCreditItem.fromJson(Map<String, dynamic> json) =>
      SecondClassCreditItem(
        title: '${json['title'] ?? json['hdmc'] ?? json['mc'] ?? ''}'.trim(),
        categoryName:
            '${json['categoryName'] ?? json['kclx'] ?? json['flmc'] ?? json['lx'] ?? ''}'
                .trim(),
        hours:
            double.tryParse('${json['hours'] ?? json['xs'] ?? json['xf'] ?? 0}') ??
            0.0,
        date: '${json['date'] ?? json['cjsj'] ?? json['sj'] ?? ''}'.trim(),
        term: '${json['term'] ?? json['xq'] ?? ''}'.trim(),
      );
}

/// 活动的多重学时认定档位。
@immutable
class CreditTierInfo {
  const CreditTierInfo({
    required this.categoryLabel,
    required this.hoursText,
    this.roleLabel = '',
  });

  final String categoryLabel;
  final String hoursText;
  final String roleLabel;
}

/// 第二课堂活动条目。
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
    this.statusText = '',
    this.hoursText = '',
    this.enrolledCount = 0,
    this.capacity = 0,
    this.isEnrolled = false,
    this.signType = '',
    this.description = '',
    this.creditTiers = const <CreditTierInfo>[],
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
  final String statusText;
  final String hoursText;
  final int enrolledCount;
  final int capacity;
  final bool isEnrolled;
  final String signType;
  final String description;
  final List<CreditTierInfo> creditTiers;

  FiveEduCategory? get category => FiveEduCategory.match(categoryName);

  /// 构造官方网页端详情直达地址（严格遵循 `page_hd/detail/detail?info=...` JSON 编码规范）。
  Uri get officialWebDetailUri {
    final String base = 'http://${CampusHosts.secondClass}';
    if (id.isEmpty) return Uri.parse('$base/login_ahpu.jsp');
    final String payload = jsonEncode(<String, String>{
      'acid': id,
      if (orgCode.isNotEmpty) 'sqdw': orgCode,
    }).replaceAll('%', '%25');
    return Uri.parse(
      '$base/yb/#/page_hd/detail/detail?info=${Uri.encodeComponent(payload)}',
    );
  }

  factory SecondClassActivity.fromServerJson(Map<String, dynamic> raw) {
    final List<CreditTierInfo> tiers = <CreditTierInfo>[];
    final Object? rawTiers = raw['xflist'] ?? raw['creditList'] ?? raw['rdList'];
    if (rawTiers is List) {
      for (final Object? item in rawTiers) {
        if (item is Map) {
          final String cat = '${item['kclx'] ?? item['lxmc'] ?? item['flmc'] ?? ''}'.trim();
          final String h = '${item['xs'] ?? item['xf'] ?? item['fs'] ?? ''}'.trim();
          final String role = '${item['cyjs'] ?? item['js'] ?? item['bz'] ?? ''}'.trim();
          if (cat.isNotEmpty || h.isNotEmpty) {
            tiers.add(CreditTierInfo(categoryLabel: cat, hoursText: h, roleLabel: role));
          }
        }
      }
    }
    return SecondClassActivity(
      id: '${raw['id'] ?? raw['acid'] ?? raw['hdid'] ?? ''}'.trim(),
      title: '${raw['hdmc'] ?? raw['mc'] ?? raw['title'] ?? ''}'.trim(),
      orgCode: '${raw['sqdw'] ?? raw['zzbh'] ?? ''}'.trim(),
      organizer: '${raw['zbdw'] ?? raw['sqdwmc'] ?? raw['zzmc'] ?? ''}'.trim(),
      categoryName: '${raw['kclx'] ?? raw['hdfl'] ?? raw['flmc'] ?? ''}'.trim(),
      level: '${raw['hdjb'] ?? raw['jb'] ?? ''}'.trim(),
      startTime: '${raw['hdkssj'] ?? raw['kssj'] ?? ''}'.trim(),
      endTime: '${raw['hdjssj'] ?? raw['jssj'] ?? ''}'.trim(),
      enrolStart: '${raw['bmkssj'] ?? ''}'.trim(),
      enrolEnd: '${raw['bmjssj'] ?? ''}'.trim(),
      location: '${raw['hddd'] ?? raw['dd'] ?? ''}'.trim(),
      statusText: '${raw['ztmc'] ?? raw['hdzt'] ?? ''}'.trim(),
      hoursText: '${raw['xs'] ?? raw['xf'] ?? ''}'.trim(),
      enrolledCount: int.tryParse('${raw['ybmrs'] ?? raw['bmrs'] ?? 0}') ?? 0,
      capacity: int.tryParse('${raw['zdrs'] ?? raw['xzrs'] ?? 0}') ?? 0,
      isEnrolled: '${raw['sfbm'] ?? raw['isEnrol'] ?? ''}' == '1' ||
          raw['sfbm'] == true,
      signType: '${raw['qdfs'] ?? ''}'.trim(),
      description: '${raw['hdjs'] ?? raw['hdjj'] ?? raw['nr'] ?? ''}'.trim(),
      creditTiers: List<CreditTierInfo>.unmodifiable(tiers),
    );
  }
}

/// 系统通知条目。
@immutable
class SecondClassNotice {
  const SecondClassNotice({
    required this.id,
    required this.title,
    this.content = '',
    this.time = '',
    this.isRead = false,
  });

  final String id;
  final String title;
  final String content;
  final String time;
  final bool isRead;

  factory SecondClassNotice.fromServerJson(Map<String, dynamic> raw) =>
      SecondClassNotice(
        id: '${raw['id'] ?? raw['xxid'] ?? ''}'.trim(),
        title: '${raw['bt'] ?? raw['title'] ?? raw['xxbt'] ?? '系统通知'}'.trim(),
        content: '${raw['nr'] ?? raw['xxnr'] ?? raw['content'] ?? ''}'.trim(),
        time: '${raw['fssj'] ?? raw['cjsj'] ?? ''}'.trim(),
        isRead: '${raw['sfyd'] ?? ''}' == '1',
      );
}

/// 待审批/已审批事项条目。
@immutable
class SecondClassApproval {
  const SecondClassApproval({
    required this.id,
    required this.title,
    required this.applicant,
    required this.statusLabel,
    this.submitTime = '',
  });

  final String id;
  final String title;
  final String applicant;
  final String statusLabel;
  final String submitTime;

  factory SecondClassApproval.fromServerJson(Map<String, dynamic> raw) =>
      SecondClassApproval(
        id: '${raw['id'] ?? raw['relativeId'] ?? ''}'.trim(),
        title: '${raw['title'] ?? raw['hdmc'] ?? raw['sqmc'] ?? '审批事项'}'.trim(),
        applicant: '${raw['sqr'] ?? raw['xm'] ?? ''}'.trim(),
        statusLabel: '${raw['spztmc'] ?? raw['zt'] ?? '待审批'}'.trim(),
        submitTime: '${raw['sqsj'] ?? raw['cjsj'] ?? ''}'.trim(),
      );
}

/// 自定义毕业与学期预警标准配置。
@immutable
class GraduationWarningConfig {
  const GraduationWarningConfig({
    this.totalTarget = 160,
    this.termTarget = 32,
    this.deTarget = 40,
    this.zhiTarget = 32,
    this.tiTarget = 24,
    this.meiTarget = 24,
    this.laoTarget = 40,
  });

  final double totalTarget;
  final double termTarget;
  final double deTarget;
  final double zhiTarget;
  final double tiTarget;
  final double meiTarget;
  final double laoTarget;

  double targetFor(FiveEduCategory c) => switch (c) {
    FiveEduCategory.de => deTarget,
    FiveEduCategory.zhi => zhiTarget,
    FiveEduCategory.ti => tiTarget,
    FiveEduCategory.mei => meiTarget,
    FiveEduCategory.lao => laoTarget,
  };

  Map<String, dynamic> toJson() => <String, dynamic>{
    'totalTarget': totalTarget,
    'termTarget': termTarget,
    'deTarget': deTarget,
    'zhiTarget': zhiTarget,
    'tiTarget': tiTarget,
    'meiTarget': meiTarget,
    'laoTarget': laoTarget,
  };

  factory GraduationWarningConfig.fromJson(Map<String, dynamic> json) =>
      GraduationWarningConfig(
        totalTarget: (json['totalTarget'] as num?)?.toDouble() ?? 160,
        termTarget: (json['termTarget'] as num?)?.toDouble() ?? 32,
        deTarget: (json['deTarget'] as num?)?.toDouble() ?? 40,
        zhiTarget: (json['zhiTarget'] as num?)?.toDouble() ?? 32,
        tiTarget: (json['tiTarget'] as num?)?.toDouble() ?? 24,
        meiTarget: (json['meiTarget'] as num?)?.toDouble() ?? 24,
        laoTarget: (json['laoTarget'] as num?)?.toDouble() ?? 40,
      );
}

/// 第二课堂学分总览快照。
@immutable
class SecondClassOverview {
  const SecondClassOverview({
    required this.majorLabel,
    required this.orgCount,
    required this.totalHours,
    required this.byCategory,
    required this.items,
    required this.notices,
    required this.pendingApprovals,
    required this.fetchedAt,
  });

  final String majorLabel;
  final int orgCount;
  final double totalHours;
  final Map<FiveEduCategory, double> byCategory;
  final List<SecondClassCreditItem> items;
  final List<SecondClassNotice> notices;
  final int pendingApprovals;
  final DateTime fetchedAt;

  /// 计算当前五育与总学时预警缺口报告。
  ({
    bool hasWarning,
    String headline,
    Map<FiveEduCategory, double> gaps,
    double totalGap,
  })
  evaluateWarning(GraduationWarningConfig cfg) {
    final Map<FiveEduCategory, double> gaps = <FiveEduCategory, double>{};
    for (final FiveEduCategory c in FiveEduCategory.values) {
      final double earned = byCategory[c] ?? 0;
      final double target = cfg.targetFor(c);
      if (earned < target) {
        gaps[c] = target - earned;
      }
    }
    final double totalGap = (cfg.totalTarget - totalHours).clamp(0.0, 999.0);
    final bool hasWarning = totalGap > 0 || gaps.isNotEmpty;
    final String headline = !hasWarning
        ? '总学时与五育分项均已达标'
        : totalGap == 0
        ? '总学时已满，但五育分项存在缺口'
        : '距毕业标准还差 ${totalGap.toStringAsFixed(0)} 学时';
    return (
      hasWarning: hasWarning,
      headline: headline,
      gaps: gaps,
      totalGap: totalGap,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'majorLabel': majorLabel,
    'orgCount': orgCount,
    'totalHours': totalHours,
    'byCategory': <String, double>{
      for (final MapEntry<FiveEduCategory, double> e in byCategory.entries)
        e.key.name: e.value,
    },
    'items': <Map<String, dynamic>>[
      for (final SecondClassCreditItem i in items) i.toJson(),
    ],
    'pendingApprovals': pendingApprovals,
    'fetchedAt': fetchedAt.toIso8601String(),
  };

  factory SecondClassOverview.fromJson(Map<String, dynamic> json) {
    final Map<FiveEduCategory, double> cats = <FiveEduCategory, double>{};
    final Object? rawCats = json['byCategory'];
    if (rawCats is Map) {
      for (final FiveEduCategory c in FiveEduCategory.values) {
        cats[c] = (rawCats[c.name] as num?)?.toDouble() ?? 0.0;
      }
    }
    return SecondClassOverview(
      majorLabel: '${json['majorLabel'] ?? ''}',
      orgCount: (json['orgCount'] as num?)?.toInt() ?? 0,
      totalHours: (json['totalHours'] as num?)?.toDouble() ?? 0.0,
      byCategory: cats,
      items: <SecondClassCreditItem>[
        for (final Object? i in (json['items'] as List<dynamic>? ?? const <dynamic>[]))
          if (i is Map)
            SecondClassCreditItem.fromJson(Map<String, dynamic>.from(i)),
      ],
      notices: const <SecondClassNotice>[],
      pendingApprovals: (json['pendingApprovals'] as num?)?.toInt() ?? 0,
      fetchedAt: DateTime.parse('${json['fetchedAt']}'),
    );
  }
}
