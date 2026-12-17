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
    final String t = raw.replaceAll(' ', '').trim();
    if (t.isEmpty) return null;
    if (t.contains('德') || t.contains('正') || t.contains('思想')) {
      return FiveEduCategory.de;
    }
    if (t.contains('智') ||
        t.contains('学') ||
        t.contains('学术') ||
        t.contains('创新')) {
      return FiveEduCategory.zhi;
    }
    if (t.contains('体') || t.contains('壮') || t.contains('运动')) {
      return FiveEduCategory.ti;
    }
    if (t.contains('美') || t.contains('艺') || t.contains('艺术')) {
      return FiveEduCategory.mei;
    }
    if (t.contains('劳') ||
        t.contains('勤') ||
        t.contains('实践') ||
        t.contains('志愿')) {
      return FiveEduCategory.lao;
    }
    return null;
  }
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
    isManager: json['isManage'] == 1 ||
        json['isManage'] == true ||
        json['isManager'] == true,
  );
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
    this.orgs = const <SecondClassOrg>[],
  });

  final String name;
  final String studentId;
  final String college;
  final String major;
  final String className;
  final int? enrollmentYear;
  final String gradeTerm;
  final List<SecondClassOrg> orgs;

  String get subtitle {
    final List<String> parts = <String>[
      if (major.isNotEmpty) major,
      if (className.isNotEmpty) className,
      if (major.isEmpty && className.isEmpty && college.isNotEmpty) college,
    ];
    return parts.join(' · ');
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'studentId': studentId,
    'college': college,
    'major': major,
    'className': className,
    'enrollmentYear': ?enrollmentYear,
    'gradeTerm': gradeTerm,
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
    return SecondClassProfile(
      name: _firstStr(json, const <String>['name', 'xm']),
      studentId: _firstStr(json, const <String>['studentId', 'xh']),
      college: _firstStr(json, const <String>['college', 'xy']),
      major: _firstStr(json, const <String>['major', 'zy']),
      className: _firstStr(json, const <String>['className', 'bj', 'xzb']),
      enrollmentYear: int.tryParse('${json['enrollmentYear'] ?? json['nj'] ?? ''}'),
      gradeTerm: _firstStr(json, const <String>['gradeTerm', 'xnq']),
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
    this.date = '',
    this.term = '',
    this.organizer = '',
    this.tierName = '',
  });

  final String title;
  final String categoryName;
  final double hours;
  final String date;
  final String term;
  final String organizer;
  final String tierName;

  FiveEduCategory? get category => FiveEduCategory.match(categoryName);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    'categoryName': categoryName,
    'hours': hours,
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
    final double? allXs = _parseNum(json['hours'] ?? json['allxs'] ?? json['ALLXS']);
    final double baseXs =
        _parseNum(json['score'] ?? json['SCORE'] ?? json['xs'] ?? json['xf']) ?? 0.0;
    final double devXs = _parseNum(json['fzxs'] ?? json['FZXS']) ?? 0.0;
    final double effectiveHours = (allXs != null && allXs > 0)
        ? allXs
        : (baseXs + devXs);

    return SecondClassCreditItem(
      title: _firstStr(json, const <String>['title', 'hdmc', 'HDMC', 'mc']),
      categoryName: cat,
      hours: effectiveHours,
      date: _firstStr(json, const <String>['date', 'czsj', 'CZSJ', 'cjsj', 'sj']),
      term: _firstStr(json, const <String>['term', 'xnxq', 'XNXQ', 'xq']),
      organizer: _firstStr(json, const <String>['organizer', 'jbdw', 'JBDW']),
      tierName: _firstStr(json, const <String>['tierName', 'name', 'NAME']),
    );
  }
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

/// 第二课堂活动条目（同时兼容 `ActivityForStu`、`MyActivity` 与 `getActivity` 详情）。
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
    this.statusText = '',
    this.hoursText = '',
    this.enrolledCount = 0,
    this.capacity = 0,
    this.isEnrolled = false,
    this.enrolStatusText = '',
    this.collected = false,
    this.canEvaluate = false,
    this.signType = '',
    this.advisor = '',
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
  final String campus;
  final String audience;
  final String statusText;
  final String hoursText;
  final int enrolledCount;
  final int capacity;
  final bool isEnrolled;
  final String enrolStatusText;
  final bool collected;
  final bool canEvaluate;
  final String signType;
  final String advisor;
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

  SecondClassActivity copyWith({
    bool? isEnrolled,
    String? enrolStatusText,
    bool? collected,
    bool? canEvaluate,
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
      statusText: statusText,
      hoursText: hoursText,
      enrolledCount: enrolledCount,
      capacity: capacity,
      isEnrolled: isEnrolled ?? this.isEnrolled,
      enrolStatusText: enrolStatusText ?? this.enrolStatusText,
      collected: collected ?? this.collected,
      canEvaluate: canEvaluate ?? this.canEvaluate,
      signType: signType,
      advisor: advisor,
      description: description,
      creditTiers: creditTiers,
    );
  }

  factory SecondClassActivity.fromServerJson(Map<String, dynamic> raw) {
    final List<CreditTierInfo> tiers = <CreditTierInfo>[];
    final Object? rawTiers =
        raw['target'] ?? raw['xflist'] ?? raw['creditList'] ?? raw['rdList'];
    if (rawTiers is List) {
      for (final Object? item in rawTiers) {
        if (item is Map) {
          final Map<String, dynamic> m = Map<String, dynamic>.from(item);
          final String cat = _firstStr(m, const <String>[
            'SUBMK',
            'submk',
            'EKEY',
            'ekey',
            'kclx',
            'lxmc',
            'flmc',
          ]);
          final String h = _firstStr(m, const <String>[
            'ALLXS',
            'allxs',
            'XS',
            'xs',
            'SCORE',
            'score',
            'xf',
          ]);
          final String role = _firstStr(m, const <String>[
            'NAME',
            'name',
            'cyjs',
            'js',
            'bz',
          ]);
          if (cat.isNotEmpty || h.isNotEmpty || role.isNotEmpty) {
            tiers.add(
              CreditTierInfo(categoryLabel: cat, hoursText: h, roleLabel: role),
            );
          }
        }
      }
    }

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
        4 || 6 => '已结束',
        _ => '未开始',
      };
    }

    String advisorText = '';
    final Object? zdls = raw['zdls'] ?? raw['ZDLS'];
    if (zdls is List) {
      advisorText = zdls
          .whereType<Map<dynamic, dynamic>>()
          .map<String>((Map<dynamic, dynamic> e) => '${e['XM'] ?? e['xm'] ?? ''}'.trim())
          .where((String s) => s.isNotEmpty)
          .join('、');
    } else if (zdls is String) {
      advisorText = zdls.trim();
    }

    final String rawHours = _firstStr(raw, const <String>[
      'hdxs',
      'HDXS',
      'xs',
      'XS',
      'xf',
    ]);
    final String hoursLabel =
        rawHours.isEmpty || rawHours == '0' ? '' : rawHours;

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
        'zbdw',
        'ZBDW',
        'sqdwmc',
      ]),
      categoryName: _firstStr(raw, const <String>[
        'submk',
        'SUBMK',
        'ekey',
        'EKEY',
        'kclx',
        'KCLX',
        'hdfl',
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
        'dd',
      ]),
      campus: _firstStr(raw, const <String>['xq', 'XQ']),
      audience: _firstStr(raw, const <String>['mxdx', 'MXDX']),
      statusText: status,
      hoursText: hoursLabel,
      enrolledCount:
          int.tryParse(
            '${raw['bmcount'] ?? raw['BMCOUNT'] ?? raw['ybmrs'] ?? 0}',
          ) ??
          0,
      capacity:
          int.tryParse(
            '${raw['bmrs'] ?? raw['BMRS'] ?? raw['zdrs'] ?? raw['xzrs'] ?? 0}',
          ) ??
          0,
      isEnrolled: raw['enrolled'] == true ||
          '${raw['sfbm'] ?? raw['isEnrol'] ?? ''}' == '1' ||
          raw['sfbm'] == true,
      enrolStatusText: _firstStr(raw, const <String>[
        'enrolStatusText',
        'spztmc',
        'SPZTMC',
      ]),
      collected: '${raw['SUBSCRIBE'] ?? raw['subscribe'] ?? ''}' == '1' ||
          raw['collected'] == true,
      canEvaluate: raw['canEvaluate'] == true,
      signType: _firstStr(raw, const <String>['qdfs', 'QDFS', 'signInMode']),
      advisor: advisorText,
      description: _firstStr(raw, const <String>[
        'body',
        'BODY',
        'hdjs',
        'HDJS',
        'hdjj',
        'nr',
      ]),
      creditTiers: List<CreditTierInfo>.unmodifiable(tiers),
    );
  }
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
        isRead: '${raw['sfyd'] ?? raw['SFYD'] ?? ''}' == '1' ||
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
      apType: int.tryParse('${raw['APTYPE'] ?? raw['apType'] ?? raw['TYPE'] ?? 0}') ?? 0,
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
  });

  final String title;
  final String subtitle;
  final String badge;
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
    final Map<FiveEduCategory, double> map = <FiveEduCategory, double>{
      ...const SecondClassWarningConfig().categoryTargets,
    };
    final Object? rawCats = json['categoryTargets'];
    if (rawCats is Map) {
      for (final FiveEduCategory c in FiveEduCategory.values) {
        final Object? v = rawCats[c.name];
        if (v is num) map[c] = v.toDouble();
      }
    }
    return SecondClassWarningConfig(
      totalTarget: (json['totalTarget'] as num?)?.toDouble() ?? 160.0,
      termTarget: (json['termTarget'] as num?)?.toDouble() ?? 32.0,
      categoryTargets: map,
    );
  }
}

/// 毕业与学期预警评估结果。
@immutable
class SecondClassWarningReport {
  const SecondClassWarningReport({
    required this.totalHours,
    required this.totalTarget,
    required this.currentTermHours,
    required this.termTarget,
    required this.currentTermLabel,
    required this.categoryGaps,
    required this.isWarning,
    required this.headline,
  });

  final double totalHours;
  final double totalTarget;
  final double currentTermHours;
  final double termTarget;
  final String currentTermLabel;
  final Map<FiveEduCategory, double> categoryGaps;
  final bool isWarning;
  final String headline;
}

/// 第二课堂学分总览快照。
@immutable
class SecondClassOverview {
  const SecondClassOverview({
    this.profile = const SecondClassProfile(),
    required this.items,
    required this.notices,
    required this.pendingApprovals,
    this.serverWarnings = const <String>[],
    required this.fetchedAt,
  });

  final SecondClassProfile profile;
  final List<SecondClassCreditItem> items;
  final List<SecondClassNotice> notices;
  final int pendingApprovals;
  final List<String> serverWarnings;
  final DateTime fetchedAt;

  double get totalHours =>
      items.fold<double>(0.0, (double s, SecondClassCreditItem e) => s + e.hours);

  Map<FiveEduCategory, double> get byCategory {
    final Map<FiveEduCategory, double> map = <FiveEduCategory, double>{
      for (final FiveEduCategory c in FiveEduCategory.values) c: 0.0,
    };
    for (final SecondClassCreditItem item in items) {
      final FiveEduCategory? cat = item.category;
      if (cat != null) {
        map[cat] = (map[cat] ?? 0.0) + item.hours;
      }
    }
    return map;
  }

  /// 按学期分组汇总（最新学期在前），供二课成绩单展示。
  Map<String, List<SecondClassCreditItem>> get itemsByTerm {
    final Map<String, List<SecondClassCreditItem>> grouped =
        <String, List<SecondClassCreditItem>>{};
    for (final SecondClassCreditItem item in items) {
      final String key = item.term.isEmpty ? '其他学期' : item.term;
      grouped.putIfAbsent(key, () => <SecondClassCreditItem>[]).add(item);
    }
    final List<String> keys = grouped.keys.toList()
      ..sort((String a, String b) => b.compareTo(a));
    return <String, List<SecondClassCreditItem>>{
      for (final String k in keys) k: grouped[k]!,
    };
  }

  /// 根据预警配置评估总学时、本学期进度与五育分项缺口。
  SecondClassWarningReport evaluateWarning(SecondClassWarningConfig cfg) {
    final Map<FiveEduCategory, double> earned = byCategory;
    final Map<FiveEduCategory, double> gaps = <FiveEduCategory, double>{};
    for (final FiveEduCategory c in FiveEduCategory.values) {
      final double target = cfg.categoryTargets[c] ?? 0;
      final double diff = target - (earned[c] ?? 0);
      if (diff > 0.01) gaps[c] = diff;
    }

    final Map<String, List<SecondClassCreditItem>> termMap = itemsByTerm;
    final String latestTerm = termMap.isEmpty ? '本学期' : termMap.keys.first;
    final double termHours = termMap.isEmpty
        ? 0.0
        : termMap[latestTerm]!.fold<double>(
            0.0,
            (double s, SecondClassCreditItem e) => s + e.hours,
          );

    final double total = totalHours;
    final bool totalMissing = total < cfg.totalTarget;
    final bool hasGaps = gaps.isNotEmpty;
    final bool termLow = termHours < cfg.termTarget;
    final bool warning = totalMissing || hasGaps || termLow;

    final String headline;
    if (!totalMissing && !hasGaps) {
      headline = '总学时与五育分项均已达标';
    } else if (!totalMissing && hasGaps) {
      headline = '总学时已满，但五育分项存在缺口';
    } else {
      headline =
          '距毕业标准还差 ${(cfg.totalTarget - total).toStringAsFixed(0)} 学时';
    }

    return SecondClassWarningReport(
      totalHours: total,
      totalTarget: cfg.totalTarget,
      currentTermHours: termHours,
      termTarget: cfg.termTarget,
      currentTermLabel: latestTerm,
      categoryGaps: gaps,
      isWarning: warning,
      headline: headline,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'profile': profile.toJson(),
    'items': <Map<String, dynamic>>[
      for (final SecondClassCreditItem i in items) i.toJson(),
    ],
    'notices': <Map<String, dynamic>>[
      for (final SecondClassNotice n in notices) n.toJson(),
    ],
    'pendingApprovals': pendingApprovals,
    'serverWarnings': serverWarnings,
    'fetchedAt': fetchedAt.toIso8601String(),
  };

  factory SecondClassOverview.fromJson(Map<String, dynamic> json) =>
      SecondClassOverview(
        profile: json['profile'] is Map
            ? SecondClassProfile.fromJson(
                Map<String, dynamic>.from(json['profile'] as Map),
              )
            : const SecondClassProfile(),
        items: <SecondClassCreditItem>[
          for (final Object? i
              in (json['items'] as List<dynamic>? ?? const <dynamic>[]))
            if (i is Map)
              SecondClassCreditItem.fromJson(Map<String, dynamic>.from(i)),
        ],
        notices: <SecondClassNotice>[
          for (final Object? n
              in (json['notices'] as List<dynamic>? ?? const <dynamic>[]))
            if (n is Map)
              SecondClassNotice.fromServerJson(Map<String, dynamic>.from(n)),
        ],
        pendingApprovals: (json['pendingApprovals'] as num?)?.toInt() ?? 0,
        serverWarnings: <String>[
          for (final Object? w
              in (json['serverWarnings'] as List<dynamic>? ?? const <dynamic>[]))
            '$w',
        ],
        fetchedAt: DateTime.parse('${json['fetchedAt']}'),
      );
}

String _firstStr(
  Map<String, dynamic> json,
  List<String> keys, {
  String fallback = '',
}) {
  for (final String k in keys) {
    final Object? v = json[k];
    if (v == null) continue;
    final String s = '$v'.trim();
    if (s.isNotEmpty && s != 'null') return s;
  }
  return fallback;
}

double? _parseNum(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}
