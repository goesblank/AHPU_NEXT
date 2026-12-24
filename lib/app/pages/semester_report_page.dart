import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../features/academic/academic_controller.dart';
import '../../features/academic/academic_models.dart';
import '../../features/electricity/electricity_controller.dart';
import '../../features/electricity/electricity_models.dart';
import '../../features/second_class/second_class_controller.dart';
import '../../features/second_class/second_class_models.dart';
import '../../features/timetable/timetable_controller.dart';
import '../../features/timetable/timetable_models.dart';

/// 教学楼出勤次数统计。
@immutable
class BuildingVisitStat {
  const BuildingVisitStat({
    required this.building,
    required this.sessions,
  });

  final String building;
  final int sessions;
}

/// 校园人格徽章语义色阶（映射到 `PrismPalette`）。
enum PersonaBadgeTone { accent, success, warning, info, danger }

/// 数据驱动生成的校园人格徽章。
@immutable
class CampusPersonaBadge {
  const CampusPersonaBadge({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tone,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final PersonaBadgeTone tone;
}

/// 本学期学业与生活报告聚合结果（纯 Dart，零副作用）。
@immutable
class SemesterReportData {
  const SemesterReportData({
    required this.termCode,
    required this.hasTimetable,
    required this.hasAcademic,
    required this.hasSecondClass,
    required this.hasElectricity,
    required this.totalCourses,
    required this.totalSessions,
    required this.totalPeriods,
    required this.totalClassHours,
    required this.earlyEightCount,
    required this.busiestWeekday,
    required this.busiestWeekdaySessions,
    required this.weekdaySessionCounts,
    required this.topBuildings,
    required this.longestConsecutivePeriods,
    required this.overallGpa,
    required this.numericGpa,
    required this.weightedAvg,
    required this.highestScoreCourse,
    required this.gradedCourseCount,
    required this.creditCompletionRatio,
    required this.earnedCredits,
    required this.requiredCredits,
    required this.secondClassTotalHours,
    required this.secondClassItemCount,
    required this.fiveEduHours,
    required this.strongestFiveEdu,
    required this.electricityBalanceYuan,
    required this.electricityRecordedAt,
    required this.buildingName,
    required this.badges,
  });

  final String termCode;
  final bool hasTimetable;
  final bool hasAcademic;
  final bool hasSecondClass;
  final bool hasElectricity;

  // 课表节律统计
  final int totalCourses;
  final int totalSessions;
  final int totalPeriods;
  final double totalClassHours;
  final int earlyEightCount;
  final int? busiestWeekday;
  final int busiestWeekdaySessions;
  final Map<int, int> weekdaySessionCounts;
  final List<BuildingVisitStat> topBuildings;
  final int longestConsecutivePeriods;

  // 学业与第二课堂统计
  final String overallGpa;
  final double? numericGpa;
  final String weightedAvg;
  final ScoreRecord? highestScoreCourse;
  final int gradedCourseCount;
  final double creditCompletionRatio;
  final String earnedCredits;
  final String requiredCredits;
  final double secondClassTotalHours;
  final int secondClassItemCount;
  final Map<FiveEduCategory, double> fiveEduHours;
  final FiveEduCategory? strongestFiveEdu;

  // 宿舍电费快照（缺失时省略展示）
  final double? electricityBalanceYuan;
  final DateTime? electricityRecordedAt;
  final String? buildingName;

  // 校园人格徽章（2–3 个数据驱动称号）
  final List<CampusPersonaBadge> badges;

  bool get isEmpty =>
      !hasTimetable && !hasAcademic && !hasSecondClass && !hasElectricity;

  String get busiestWeekdayLabel =>
      busiestWeekday == null ? '--' : weekdayName(busiestWeekday!);

  static String weekdayName(int weekday) => switch (weekday) {
    1 => '周一',
    2 => '周二',
    3 => '周三',
    4 => '周四',
    5 => '周五',
    6 => '周六',
    7 => '周日',
    _ => '--',
  };

  /// 从教室名中提取干净的教学楼简称（如 `二教302` -> `二教`，`学习中心B204` -> `学习中心`）。
  static String extractBuildingName(String rawRoom) {
    String text = rawRoom.trim();
    if (text.isEmpty) return '';
    // 去除括号内备注（如「(多媒体)」「（智慧教室）」）
    text = text
        .replaceAll(RegExp(r'[\(（][^\)）]*[\)）]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) return '';

    // 去除前置校区名（仅当后面仍有具体楼栋名时）
    final RegExpMatch? campusPrefix = RegExp(
      r'^(?:校本部|本部|国际工程师学院|国际工程师学院校区|南区|北区)[\-－—_/\s]+(.+)$',
    ).firstMatch(text);
    if (campusPrefix != null && campusPrefix.group(1)!.trim().isNotEmpty) {
      text = campusPrefix.group(1)!.trim();
    }

    // 1. 匹配「二教 / 5教 / 第4教学楼 / 6教学楼」等教学楼编号
    final RegExpMatch? jiaoMatch = RegExp(
      r'^([一二三四五六七八九十0-9]+教(?:学楼)?|第[一二三四五六七八九十0-9]+教学楼)',
    ).firstMatch(text);
    if (jiaoMatch != null) {
      return jiaoMatch.group(1)!;
    }

    // 2. 匹配带常见楼宇后缀的名称（实验楼 / 学习中心 / 体育馆 / 图书馆 / 实训中心 等）
    final RegExpMatch? venueMatch = RegExp(
      r'^([^\d\-－—_/\s]+(?:教学楼|实验楼|实训楼|实训中心|学习中心|综合楼|行政楼|图书馆|体育馆|风雨操场|田径场|音乐厅|报告厅|中心|楼|馆|场|座|栋))',
    ).firstMatch(text);
    if (venueMatch != null) {
      return venueMatch.group(1)!;
    }

    // 3. 匹配字母楼座（如 A座 / B栋）
    final RegExpMatch? blockMatch = RegExp(
      r'^([A-Za-z]\d?[座栋区])',
    ).firstMatch(text);
    if (blockMatch != null) {
      return blockMatch.group(1)!;
    }

    // 4. 兜底剥离尾部房间号（如「机房305」->「机房」）
    final String stripped = text
        .replaceFirst(RegExp(r'[\-－—_\s#/]*[A-Za-z]?\d{2,4}[A-Za-z]?$'), '')
        .trim();
    return stripped.isNotEmpty ? stripped : text;
  }

  /// 纯函数聚合全学期课表、学业成绩、第二课堂与宿舍电费数据，并生成校园人格徽章。
  factory SemesterReportData.compute({
    TimetableSnapshot? timetable,
    AcademicSnapshot? academic,
    SecondClassOverview? secondClass,
    ElecRecord? electricity,
    String? buildingName,
  }) {
    final String resolvedTerm = _resolveTermCode(
      timetable: timetable,
      academic: academic,
    );

    // 1. 课表节律统计
    final List<CourseItem> courses = timetable?.courses ?? const <CourseItem>[];
    final bool hasTimetable = courses.isNotEmpty;
    int totalSessions = 0;
    int totalPeriods = 0;
    int earlyEightCount = 0;

    final Map<int, int> weekdaySessions = <int, int>{
      for (int d = 1; d <= 7; d++) d: 0,
    };
    final Map<int, int> weekdayPeriods = <int, int>{
      for (int d = 1; d <= 7; d++) d: 0,
    };
    final Map<String, int> buildingSessions = <String, int>{};
    // key = week * 10 + dayOfWeek -> 占用的节次集合（1..12）
    final Map<int, Set<int>> occupiedNodesByDay = <int, Set<int>>{};

    for (final CourseItem course in courses) {
      for (final CourseSlot slot in course.slots) {
        final Set<int> uniqueWeeks = slot.weeks.toSet();
        if (uniqueWeeks.isEmpty) continue;
        final int occurrences = uniqueWeeks.length;
        final int span = slot.span;
        totalSessions += occurrences;
        totalPeriods += occurrences * span;

        if (slot.startNode == 1) {
          earlyEightCount += occurrences;
        }
        if (slot.dayOfWeek >= 1 && slot.dayOfWeek <= 7) {
          weekdaySessions[slot.dayOfWeek] =
              (weekdaySessions[slot.dayOfWeek] ?? 0) + occurrences;
          weekdayPeriods[slot.dayOfWeek] =
              (weekdayPeriods[slot.dayOfWeek] ?? 0) + occurrences * span;
        }

        final String bld = extractBuildingName(slot.room);
        if (bld.isNotEmpty) {
          buildingSessions[bld] = (buildingSessions[bld] ?? 0) + occurrences;
        }

        final int sNode = slot.startNode.clamp(1, 12);
        final int eNode = slot.endNode.clamp(sNode, 12);
        for (final int week in uniqueWeeks) {
          final int key = week * 10 + slot.dayOfWeek;
          final Set<int> nodes = occupiedNodesByDay.putIfAbsent(
            key,
            () => <int>{},
          );
          for (int node = sNode; node <= eNode; node++) {
            nodes.add(node);
          }
        }
      }
    }

    int? busiestWeekday;
    int busiestWeekdaySessions = 0;
    int busiestWeekdayPeriods = 0;
    for (int d = 1; d <= 7; d++) {
      final int s = weekdaySessions[d] ?? 0;
      final int pr = weekdayPeriods[d] ?? 0;
      if (s > busiestWeekdaySessions ||
          (s > 0 && s == busiestWeekdaySessions && pr > busiestWeekdayPeriods)) {
        busiestWeekday = d;
        busiestWeekdaySessions = s;
        busiestWeekdayPeriods = pr;
      }
    }

    int longestStretch = 0;
    for (final Set<int> nodes in occupiedNodesByDay.values) {
      int run = 0;
      for (int n = 1; n <= 12; n++) {
        if (nodes.contains(n)) {
          run++;
          if (run > longestStretch) longestStretch = run;
        } else {
          run = 0;
        }
      }
    }

    final List<BuildingVisitStat> sortedBuildings =
        buildingSessions.entries
            .map(
              (MapEntry<String, int> e) =>
                  BuildingVisitStat(building: e.key, sessions: e.value),
            )
            .toList()
          ..sort((BuildingVisitStat a, BuildingVisitStat b) {
            final int cmp = b.sessions.compareTo(a.sessions);
            if (cmp != 0) return cmp;
            return a.building.compareTo(b.building);
          });
    final List<BuildingVisitStat> topBuildings = sortedBuildings
        .take(3)
        .toList(growable: false);

    // 安工程每节课 45 分钟（0.75 小时）
    final double totalClassHours = totalPeriods * 0.75;

    // 2. 学业成绩统计
    final String rawGpa = academic?.overallGpa.trim() ?? '';
    final String overallGpa = rawGpa.isNotEmpty ? rawGpa : '--';
    final double? numericGpa = double.tryParse(overallGpa);
    final String rawWeighted = academic?.weightedAvg.trim() ?? '';
    final String weightedAvg = rawWeighted.isNotEmpty ? rawWeighted : '--';
    final bool hasAcademic =
        academic != null &&
        (numericGpa != null ||
            academic.scores.isNotEmpty ||
            academic.earnedCredits.trim().isNotEmpty);

    ScoreRecord? highestScoreCourse;
    double bestScoreVal = -1;
    if (academic != null) {
      for (final ScoreRecord record in academic.scores) {
        final double? scoreVal = record.numericScore;
        if (scoreVal == null) continue;
        if (scoreVal > bestScoreVal ||
            (scoreVal == bestScoreVal &&
                highestScoreCourse != null &&
                record.numericCredit > highestScoreCourse.numericCredit)) {
          bestScoreVal = scoreVal;
          highestScoreCourse = record;
        }
      }
    }

    // 3. 第二课堂与五育统计
    final Map<FiveEduCategory, double> fiveEduHours =
        secondClass?.hoursByCategory ??
        <FiveEduCategory, double>{
          for (final FiveEduCategory c in FiveEduCategory.values) c: 0.0,
        };
    final double secondClassTotalHours = secondClass?.totalHours ?? 0.0;
    final int secondClassItemCount = secondClass?.items.length ?? 0;
    final bool hasSecondClass =
        secondClass != null &&
        (secondClassTotalHours > 0 || secondClassItemCount > 0);

    FiveEduCategory? strongestFiveEdu;
    double strongestHours = 0;
    for (final FiveEduCategory c in FiveEduCategory.values) {
      final double h = fiveEduHours[c] ?? 0.0;
      if (h > strongestHours) {
        strongestHours = h;
        strongestFiveEdu = c;
      }
    }

    // 4. 宿舍电费快照
    final bool hasElectricity = electricity != null;
    final String? cleanBuilding = buildingName?.trim().isNotEmpty == true
        ? buildingName!.trim()
        : null;

    // 5. 校园人格徽章引擎（2–3 个数据驱动称号）
    final List<CampusPersonaBadge> badges = _computePersonaBadges(
      hasTimetable: hasTimetable,
      totalSessions: totalSessions,
      earlyEightCount: earlyEightCount,
      longestConsecutivePeriods: longestStretch,
      topBuildings: topBuildings,
      hasAcademic: hasAcademic,
      overallGpa: overallGpa,
      numericGpa: numericGpa,
      highestScoreCourse: highestScoreCourse,
      hasSecondClass: hasSecondClass,
      secondClassTotalHours: secondClassTotalHours,
      fiveEduHours: fiveEduHours,
      strongestFiveEdu: strongestFiveEdu,
      hasElectricity: hasElectricity,
      electricityBalanceYuan: electricity?.balanceYuan,
    );

    return SemesterReportData(
      termCode: resolvedTerm,
      hasTimetable: hasTimetable,
      hasAcademic: hasAcademic,
      hasSecondClass: hasSecondClass,
      hasElectricity: hasElectricity,
      totalCourses: courses.length,
      totalSessions: totalSessions,
      totalPeriods: totalPeriods,
      totalClassHours: totalClassHours,
      earlyEightCount: earlyEightCount,
      busiestWeekday: busiestWeekday,
      busiestWeekdaySessions: busiestWeekdaySessions,
      weekdaySessionCounts: Map<int, int>.unmodifiable(weekdaySessions),
      topBuildings: List<BuildingVisitStat>.unmodifiable(topBuildings),
      longestConsecutivePeriods: longestStretch,
      overallGpa: overallGpa,
      numericGpa: numericGpa,
      weightedAvg: weightedAvg,
      highestScoreCourse: highestScoreCourse,
      gradedCourseCount: academic?.courseCount ?? 0,
      creditCompletionRatio: academic?.creditProgress ?? 0.0,
      earnedCredits: academic?.earnedCredits ?? '',
      requiredCredits: academic?.requiredCredits ?? '',
      secondClassTotalHours: secondClassTotalHours,
      secondClassItemCount: secondClassItemCount,
      fiveEduHours: Map<FiveEduCategory, double>.unmodifiable(fiveEduHours),
      strongestFiveEdu: strongestFiveEdu,
      electricityBalanceYuan: electricity?.balanceYuan,
      electricityRecordedAt: electricity?.recordedAt,
      buildingName: cleanBuilding,
      badges: List<CampusPersonaBadge>.unmodifiable(badges),
    );
  }

  static String _resolveTermCode({
    TimetableSnapshot? timetable,
    AcademicSnapshot? academic,
  }) {
    final String ttTerm = timetable?.termCode.trim() ?? '';
    if (ttTerm.isNotEmpty) return ttTerm;
    final List<String> acTerms = academic?.availableTerms ?? const <String>[];
    if (acTerms.isNotEmpty && acTerms.first.trim().isNotEmpty) {
      return acTerms.first.trim();
    }
    return AhpuCalendar.semesterForDate(DateTime.now()).termCode;
  }

  static List<CampusPersonaBadge> _computePersonaBadges({
    required bool hasTimetable,
    required int totalSessions,
    required int earlyEightCount,
    required int longestConsecutivePeriods,
    required List<BuildingVisitStat> topBuildings,
    required bool hasAcademic,
    required String overallGpa,
    required double? numericGpa,
    required ScoreRecord? highestScoreCourse,
    required bool hasSecondClass,
    required double secondClassTotalHours,
    required Map<FiveEduCategory, double> fiveEduHours,
    required FiveEduCategory? strongestFiveEdu,
    required bool hasElectricity,
    required double? electricityBalanceYuan,
  }) {
    if (!hasTimetable && !hasAcademic && !hasSecondClass && !hasElectricity) {
      return const <CampusPersonaBadge>[];
    }

    final List<CampusPersonaBadge> candidates = <CampusPersonaBadge>[];

    // 1. 早八维度
    if (hasTimetable && earlyEightCount >= 16) {
      candidates.add(
        CampusPersonaBadge(
          id: 'early_eight_warrior',
          title: '早八战神',
          subtitle: '本学期迎战 $earlyEightCount 次 08:00 早八，清晨教学楼常客',
          icon: Icons.wb_twilight_rounded,
          tone: PersonaBadgeTone.warning,
        ),
      );
    } else if (hasTimetable && earlyEightCount == 0 && totalSessions > 0) {
      candidates.add(
        const CampusPersonaBadge(
          id: 'early_eight_immune',
          title: '早八免疫体',
          subtitle: '本学期 0 次 08:00 早八，每天从容开启校园节奏',
          icon: Icons.bedtime_rounded,
          tone: PersonaBadgeTone.info,
        ),
      );
    }

    // 2. 绩点与高分维度
    if (hasAcademic && numericGpa != null && numericGpa >= 3.8) {
      candidates.add(
        CampusPersonaBadge(
          id: 'gpa_leader',
          title: '满绩领跑者',
          subtitle: '总绩点 $overallGpa，稳居学业第一梯队',
          icon: Icons.emoji_events_rounded,
          tone: PersonaBadgeTone.accent,
        ),
      );
    } else if (hasAcademic && numericGpa != null && numericGpa >= 3.2) {
      candidates.add(
        CampusPersonaBadge(
          id: 'gpa_steady',
          title: '稳健上分王',
          subtitle: '总绩点 $overallGpa，课程节奏扎实稳定',
          icon: Icons.trending_up_rounded,
          tone: PersonaBadgeTone.accent,
        ),
      );
    } else if (hasAcademic &&
        highestScoreCourse != null &&
        (highestScoreCourse.numericScore ?? 0) >= 90) {
      candidates.add(
        CampusPersonaBadge(
          id: 'high_score_ace',
          title: '高分收割机',
          subtitle:
              '《${highestScoreCourse.courseName}》拿下 ${highestScoreCourse.score} 分亮点成绩',
          icon: Icons.workspace_premium_rounded,
          tone: PersonaBadgeTone.accent,
        ),
      );
    }

    // 3. 常驻教学楼维度
    if (topBuildings.isNotEmpty) {
      final BuildingVisitStat top = topBuildings.first;
      candidates.add(
        CampusPersonaBadge(
          id: 'building_resident',
          title: '${top.building}常驻民',
          subtitle: '累计在${top.building}上课 ${top.sessions} 次，闭着眼都能找到教室',
          icon: Icons.apartment_rounded,
          tone: PersonaBadgeTone.info,
        ),
      );
    }

    // 4. 第二课堂五育维度
    if (hasSecondClass) {
      final int coveredDimensions = FiveEduCategory.values
          .where((FiveEduCategory c) => (fiveEduHours[c] ?? 0) > 0)
          .length;
      if (coveredDimensions >= 5) {
        candidates.add(
          CampusPersonaBadge(
            id: 'five_edu_hexagon',
            title: '五育六边形战士',
            subtitle:
                '德智体美劳全线开花，累计 ${formatSecondClassHours(secondClassTotalHours)} 学时',
            icon: Icons.hexagon_rounded,
            tone: PersonaBadgeTone.success,
          ),
        );
      } else if (strongestFiveEdu != null) {
        final double strongestVal = fiveEduHours[strongestFiveEdu] ?? 0;
        candidates.add(
          CampusPersonaBadge(
            id: 'five_edu_pioneer',
            title: '${strongestFiveEdu.label}活跃先锋',
            subtitle:
                '${strongestFiveEdu.label}贡献 ${formatSecondClassHours(strongestVal)} 学时领跑五育',
            icon: Icons.stars_rounded,
            tone: PersonaBadgeTone.success,
          ),
        );
      }
    }

    // 5. 课表耐力维度
    if (hasTimetable && (totalSessions >= 120 || longestConsecutivePeriods >= 4)) {
      candidates.add(
        CampusPersonaBadge(
          id: 'timetable_marathon',
          title: '全勤课表王',
          subtitle: '全学期 $totalSessions 次课，单日最长连上 $longestConsecutivePeriods 节',
          icon: Icons.local_fire_department_rounded,
          tone: PersonaBadgeTone.danger,
        ),
      );
    }

    // 6. 宿舍电费维度
    if (hasElectricity && electricityBalanceYuan != null) {
      if (electricityBalanceYuan >= 50) {
        candidates.add(
          CampusPersonaBadge(
            id: 'dorm_power_saver',
            title: '宿舍节电达人',
            subtitle:
                '当前宿舍余额 ${electricityBalanceYuan.toStringAsFixed(2)} 元，寝室能源充沛',
            icon: Icons.bolt_rounded,
            tone: PersonaBadgeTone.success,
          ),
        );
      } else if (electricityBalanceYuan < 20) {
        candidates.add(
          CampusPersonaBadge(
            id: 'dorm_power_watcher',
            title: '电费精算师',
            subtitle:
                '当前余额 ${electricityBalanceYuan.toStringAsFixed(2)} 元，记得及时关注补电',
            icon: Icons.electric_meter_rounded,
            tone: PersonaBadgeTone.warning,
          ),
        );
      }
    }

    // 若局部数据仅命中 0~1 枚，补充温和的兜底称号以保证非空报告始终展示 2~3 枚徽章
    if (candidates.length < 2) {
      if (hasTimetable &&
          earlyEightCount > 0 &&
          !candidates.any(
            (CampusPersonaBadge b) => b.id == 'early_eight_warrior',
          )) {
        candidates.add(
          CampusPersonaBadge(
            id: 'early_eight_checkin',
            title: '晨光打卡人',
            subtitle: '本学期完成 $earlyEightCount 次早八打卡，步履稳健',
            icon: Icons.wb_sunny_outlined,
            tone: PersonaBadgeTone.warning,
          ),
        );
      }
      if (candidates.length < 2) {
        candidates.add(
          const CampusPersonaBadge(
            id: 'campus_explorer',
            title: '安工程探索者',
            subtitle: '继续同步课表、成绩与二课，解锁更多专属校园称号',
            icon: Icons.explore_rounded,
            tone: PersonaBadgeTone.accent,
          ),
        );
      }
      if (candidates.length < 2) {
        candidates.add(
          const CampusPersonaBadge(
            id: 'semester_chronicler',
            title: '学期记录官',
            subtitle: '每一节课堂与实践都在沉淀本学期成长轨迹',
            icon: Icons.auto_stories_rounded,
            tone: PersonaBadgeTone.info,
          ),
        );
      }
    }

    return candidates.take(3).toList(growable: false);
  }
}

/// 本学期学业与生活报告交互页（4 页 Story 滑动卡片 + 3× 高清长图海报一键导出）。
class SemesterReportPage extends StatefulWidget {
  const SemesterReportPage({
    super.key,
    this.timetableController,
    this.academicController,
    this.secondClassController,
    this.electricityController,
    this.initialData,
    this.onExportPoster,
  });

  final TimetableController? timetableController;
  final AcademicController? academicController;
  final SecondClassController? secondClassController;
  final ElectricityController? electricityController;

  /// 测试或预览直接注入的只读聚合报告；传入时优先使用该数据。
  final SemesterReportData? initialData;

  /// 可选自定义导出回调（便于测试拦截分享行为）。
  final Future<void> Function(SemesterReportData data)? onExportPoster;

  @override
  State<SemesterReportPage> createState() => _SemesterReportPageState();
}

class _SemesterReportPageState extends State<SemesterReportPage> {
  static final ScopedLogger _log = AppLog.logger('app.semester_report');
  static const List<String> _storyTitles = <String>[
    '学期总览',
    '课表节律',
    '学业与二课',
    '校园画像',
  ];

  late final PageController _pageController;
  final GlobalKey _posterBoundaryKey = GlobalKey();
  int _currentPage = 0;
  bool _exporting = false;

  TimetableController get _timetable =>
      widget.timetableController ?? TimetableController.instance;
  AcademicController get _academic =>
      widget.academicController ?? AcademicController.instance;
  SecondClassController get _secondClass =>
      widget.secondClassController ?? SecondClassController.instance;
  ElectricityController get _electricity =>
      widget.electricityController ?? ElectricityController.instance;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  SemesterReportData _resolveData() {
    if (widget.initialData != null) return widget.initialData!;
    return SemesterReportData.compute(
      timetable: _timetable.snapshot,
      academic: _academic.snapshot,
      secondClass: _secondClass.overview,
      electricity: _electricity.latest,
      buildingName: _electricity.room?.building.name,
    );
  }

  void _goToPage(int index) {
    final int target = index.clamp(0, _storyTitles.length - 1);
    unawaited(
      _pageController.animateToPage(
        target,
        duration: PrismDurations.medium,
        curve: PrismCurves.snappy,
      ),
    );
  }

  Future<void> _handleExportPoster(SemesterReportData data) async {
    if (_exporting) return;
    if (widget.onExportPoster != null) {
      setState(() => _exporting = true);
      try {
        await widget.onExportPoster!(data);
      } finally {
        if (mounted) setState(() => _exporting = false);
      }
      return;
    }

    setState(() => _exporting = true);
    try {
      // 等待一帧让离屏垂直海报完成布局与绘制
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      RenderObject? renderObj =
          _posterBoundaryKey.currentContext?.findRenderObject();
      if (renderObj is RenderRepaintBoundary && renderObj.debugNeedsPaint) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        renderObj = _posterBoundaryKey.currentContext?.findRenderObject();
      }
      if (renderObj is! RenderRepaintBoundary) {
        throw StateError('poster_boundary_unavailable');
      }

      final ui.Image image = await renderObj.toImage(pixelRatio: 3.0);
      final ByteData? byteData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      image.dispose();
      if (byteData == null) {
        throw StateError('poster_encode_failed');
      }

      final Uint8List pngBytes = byteData.buffer.asUint8List();
      final Directory tempDir = await getTemporaryDirectory();
      final String safeTerm = data.termCode.replaceAll(
        RegExp(r'[^0-9A-Za-z_-]'),
        '_',
      );
      final File outFile = File(
        '${tempDir.path}${Platform.pathSeparator}ahpu_next_semester_report_$safeTerm.png',
      );
      await outFile.writeAsBytes(pngBytes, flush: true);

      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(outFile.path, mimeType: 'image/png')],
          subject: 'AHPU Next ${data.termCode} 学期学业与生活报告',
          text: '我的安徽工程大学 ${data.termCode} 学期报告已生成',
        ),
      );
      _log.info(
        'report.poster_exported',
        fields: <String, Object?>{
          'term': data.termCode,
          'bytes': pngBytes.length,
        },
      );
    } catch (error, stackTrace) {
      _log.warning(
        'report.poster_export_failed',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('生成长图海报失败，请稍后重试')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final Listenable listenable = widget.initialData != null
        ? Listenable.merge(const <Listenable>[])
        : Listenable.merge(<Listenable>[
            _timetable,
            _academic,
            _secondClass,
            _electricity,
          ]);

    return ListenableBuilder(
      listenable: listenable,
      builder: (BuildContext context, _) {
        final SemesterReportData data = _resolveData();
        return PrismPageScaffold(
          skinPage: PrismSkinPage.study,
          appBar: AppBar(
            title: const Text('本学期学业与生活报告'),
            actions: <Widget>[
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: PrismStatusChip(
                  label: _exporting ? '生成中…' : '导出长图',
                  icon: _exporting
                      ? Icons.hourglass_top_rounded
                      : Icons.ios_share_rounded,
                  backgroundColor: p.accentContainer,
                  foregroundColor: p.onAccentContainer,
                  onTap: _exporting ? null : () => _handleExportPoster(data),
                ),
              ),
            ],
          ),
          body: Stack(
            children: <Widget>[
              // 仅在导出长图期间挂载离屏 390dp 垂直海报，避免常态渲染开销与测试节点干扰
              if (_exporting)
                Positioned(
                  left: -2400,
                  top: 0,
                  width: 390,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: RepaintBoundary(
                        key: _posterBoundaryKey,
                        child: _SemesterReportPoster(data: data),
                      ),
                    ),
                  ),
                ),
              Column(
                children: <Widget>[
                  Expanded(
                    child: PageView(
                      key: const ValueKey<String>('semester_report_pager'),
                      controller: _pageController,
                      onPageChanged: (int index) =>
                          setState(() => _currentPage = index),
                      children: <Widget>[
                        _OverviewCoverCard(
                          data: data,
                          onNext: () => _goToPage(1),
                        ),
                        _TimetableRhythmCard(data: data),
                        _AcademicSecondClassCard(data: data),
                        _PersonaSummaryCard(
                          data: data,
                          exporting: _exporting,
                          onExport: () => _handleExportPoster(data),
                        ),
                      ],
                    ),
                  ),
                  _StoryBottomBar(
                    currentPage: _currentPage,
                    titles: _storyTitles,
                    onSelectPage: _goToPage,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StoryBottomBar extends StatelessWidget {
  const _StoryBottomBar({
    required this.currentPage,
    required this.titles,
    required this.onSelectPage,
  });

  final int currentPage;
  final List<String> titles;
  final ValueChanged<int> onSelectPage;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final bool hasPrev = currentPage > 0;
    final bool hasNext = currentPage < titles.length - 1;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          PrismSpacing.pageHorizontal,
          PrismSpacing.xs,
          PrismSpacing.pageHorizontal,
          PrismSpacing.md,
        ),
        child: PrismCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          radius: PrismRadius.full,
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: '上一页',
                onPressed: hasPrev ? () => onSelectPage(currentPage - 1) : null,
                icon: Icon(
                  Icons.chevron_left_rounded,
                  color: hasPrev ? p.textPrimary : p.textTertiary,
                ),
                visualDensity: VisualDensity.compact,
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        for (int i = 0; i < titles.length; i++)
                          GestureDetector(
                            onTap: () => onSelectPage(i),
                            child: AnimatedContainer(
                              duration: PrismDurations.fast,
                              curve: PrismCurves.snappy,
                              width: i == currentPage ? 22 : 7,
                              height: 7,
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              decoration: ShapeDecoration(
                                color: i == currentPage ? p.accent : p.divider,
                                shape: PrismShape.pill(),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${currentPage + 1} / ${titles.length} · ${titles[currentPage]}',
                      style: PrismTypography.caption2.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '下一页',
                onPressed: hasNext ? () => onSelectPage(currentPage + 1) : null,
                icon: Icon(
                  Icons.chevron_right_rounded,
                  color: hasNext ? p.textPrimary : p.textTertiary,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverviewCoverCard extends StatelessWidget {
  const _OverviewCoverCard({
    required this.data,
    required this.onNext,
  });

  final SemesterReportData data;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final PrismThemeSkin skin = PrismThemeSkin.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        PrismSpacing.pageHorizontal,
        PrismSpacing.sm,
        PrismSpacing.pageHorizontal,
        PrismSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PrismCard(
            radius: PrismRadius.heroCard,
            cornerSticker: skin.buildCardSticker(
              context,
              PrismCardStickerSlot.academic,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    PrismStatusChip(
                      label: data.termCode,
                      icon: Icons.auto_awesome_rounded,
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                    ),
                    const Spacer(),
                    Text(
                      'AHPU Next',
                      style: PrismTypography.caption1.copyWith(
                        color: p.textTertiary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: PrismSpacing.md),
                Text(
                  '本学期学业与生活报告',
                  style: PrismTypography.pageTitle.copyWith(
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  data.isEmpty
                      ? '尚未同步到课表、成绩或二课数据，先回首页同步后即可生成你的专属学期年鉴。'
                      : '串联课堂早八、教学楼足迹、绩点学分与第二课堂，记录你的安工程校园轨迹。',
                  style: PrismTypography.footnote.copyWith(
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: PrismSpacing.lg),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _ReportMetricBlock(
                        label: '修读课程',
                        value: data.hasTimetable ? '${data.totalCourses}' : '--',
                        unit: data.hasTimetable ? '门' : '',
                        highlight: true,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ReportMetricBlock(
                        label: '累计授课',
                        value: data.hasTimetable
                            ? _formatCompactDouble(data.totalClassHours)
                            : '--',
                        unit: data.hasTimetable ? '小时' : '',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _ReportMetricBlock(
                        label: '总绩点 (GPA)',
                        value: data.hasAcademic ? data.overallGpa : '--',
                        unit: '',
                        highlight: data.hasAcademic,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ReportMetricBlock(
                        label: '第二课堂',
                        value: data.hasSecondClass
                            ? formatSecondClassHours(data.secondClassTotalHours)
                            : '--',
                        unit: data.hasSecondClass ? '学时' : '',
                      ),
                    ),
                  ],
                ),
                if (data.hasElectricity &&
                    data.electricityBalanceYuan != null) ...<Widget>[
                  const SizedBox(height: PrismSpacing.sm),
                  PrismBlock(
                    child: Row(
                      children: <Widget>[
                        PrismIconTile(
                          icon: Icons.bolt_rounded,
                          tint: data.electricityBalanceYuan! < 20
                              ? p.warning
                              : p.success,
                          size: 36,
                          iconSize: 18,
                          radius: PrismRadius.sm,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                data.buildingName != null
                                    ? '宿舍电费 · ${data.buildingName}'
                                    : '宿舍电费快照',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                              Text(
                                '当前余额 ${data.electricityBalanceYuan!.toStringAsFixed(2)} 元',
                                style: PrismTypography.headline.copyWith(
                                  color: p.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.cardGap),
          PrismCard(
            onTap: onNext,
            child: Row(
              children: <Widget>[
                PrismIconTile(
                  icon: Icons.swipe_left_rounded,
                  tint: p.accent,
                  size: 40,
                  iconSize: 20,
                  radius: PrismRadius.md,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '左滑开启下一章',
                        style: PrismTypography.headline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '查看早八次数、常驻教学楼与每周上课节律',
                        style: PrismTypography.caption1.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.arrow_forward_rounded, color: p.accent),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TimetableRhythmCard extends StatelessWidget {
  const _TimetableRhythmCard({required this.data});

  final SemesterReportData data;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final int maxWeekdaySessions = data.weekdaySessionCounts.values.fold<int>(
      0,
      math.max,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        PrismSpacing.pageHorizontal,
        PrismSpacing.sm,
        PrismSpacing.pageHorizontal,
        PrismSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PrismCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    PrismIconTile(
                      icon: Icons.calendar_view_week_rounded,
                      tint: p.accent,
                      size: 38,
                      iconSize: 20,
                      radius: PrismRadius.md,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '课表节律与早八战绩',
                            style: PrismTypography.title3.copyWith(
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            '统计范围：${data.termCode} 全学期排课',
                            style: PrismTypography.caption1.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: PrismSpacing.md),
                if (!data.hasTimetable)
                  const _EmptySectionNotice(
                    icon: Icons.event_busy_rounded,
                    title: '暂未同步到本学期课表',
                    subtitle: '同步教务课表后即可查看早八次数、最忙星期与教学楼足迹',
                  )
                else ...<Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _ReportMetricBlock(
                          label: '08:00 早八',
                          value: '${data.earlyEightCount}',
                          unit: '次',
                          highlight: data.earlyEightCount > 0,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ReportMetricBlock(
                          label: '最忙一天',
                          value: data.busiestWeekdayLabel,
                          unit: data.busiestWeekdaySessions > 0
                              ? '${data.busiestWeekdaySessions}次'
                              : '',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _ReportMetricBlock(
                          label: '全学期上课',
                          value: '${data.totalSessions}',
                          unit: '次',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ReportMetricBlock(
                          label: '最长连续节次',
                          value: '${data.longestConsecutivePeriods}',
                          unit: '节',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: PrismSpacing.md),
                  Text(
                    '周一至周日排课分布',
                    style: PrismTypography.subheadline.copyWith(
                      color: p.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: PrismSpacing.sm),
                  PrismBlock(
                    child: SizedBox(
                      height: 112,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          for (int d = 1; d <= 7; d++) ...<Widget>[
                            if (d > 1) const SizedBox(width: 6),
                            Expanded(
                              child: _WeekdayBar(
                                label: SemesterReportData.weekdayName(
                                  d,
                                ).replaceFirst('周', ''),
                                count: data.weekdaySessionCounts[d] ?? 0,
                                maxCount: maxWeekdaySessions,
                                highlight: d == data.busiestWeekday,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (data.hasTimetable) ...<Widget>[
            const SizedBox(height: PrismSpacing.cardGap),
            PrismCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '常驻教学楼 Top 3',
                    style: PrismTypography.headline.copyWith(
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: PrismSpacing.sm),
                  if (data.topBuildings.isEmpty)
                    Text(
                      '当前课表暂未标注具体教室信息',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    )
                  else
                    for (int i = 0; i < data.topBuildings.length; i++) ...<Widget>[
                      if (i > 0) const SizedBox(height: 8),
                      PrismBlock(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        child: Row(
                          children: <Widget>[
                            PrismStatusChip(
                              label: 'TOP ${i + 1}',
                              backgroundColor: i == 0
                                  ? p.accent
                                  : p.accentContainer,
                              foregroundColor: i == 0
                                  ? p.onAccent
                                  : p.onAccentContainer,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                data.topBuildings[i].building,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PrismTypography.body.copyWith(
                                  color: p.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              '${data.topBuildings[i].sessions} 次课',
                              style: PrismTypography.footnote.copyWith(
                                color: p.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _WeekdayBar extends StatelessWidget {
  const _WeekdayBar({
    required this.label,
    required this.count,
    required this.maxCount,
    required this.highlight,
  });

  final String label;
  final int count;
  final int maxCount;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final double ratio = maxCount <= 0 ? 0.0 : (count / maxCount).clamp(0.0, 1.0);
    final double barHeight = count == 0 ? 6.0 : (14.0 + ratio * 46.0);
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: <Widget>[
        Text(
          count > 0 ? '$count' : '',
          maxLines: 1,
          style: PrismTypography.caption2.copyWith(
            color: highlight ? p.accent : p.textTertiary,
            fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          height: barHeight,
          decoration: ShapeDecoration(
            color: count == 0
                ? p.surfaceInset
                : (highlight ? p.accent : p.accent.withValues(alpha: 0.35)),
            shape: PrismShape.rounded(PrismRadius.xs),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: PrismTypography.caption2.copyWith(
            color: highlight ? p.accent : p.textSecondary,
            fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _AcademicSecondClassCard extends StatelessWidget {
  const _AcademicSecondClassCard({required this.data});

  final SemesterReportData data;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final List<PrismProportionSegment> fiveEduSegments = FiveEduCategory.values
        .map(
          (FiveEduCategory c) => PrismProportionSegment(
            value: data.fiveEduHours[c] ?? 0,
            color: c.colorOn(p),
          ),
        )
        .toList(growable: false);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        PrismSpacing.pageHorizontal,
        PrismSpacing.sm,
        PrismSpacing.pageHorizontal,
        PrismSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PrismCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    PrismIconTile(
                      icon: Icons.school_rounded,
                      tint: p.accent,
                      size: 38,
                      iconSize: 20,
                      radius: PrismRadius.md,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '学业成绩与学分进度',
                            style: PrismTypography.title3.copyWith(
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            '基于教务培养方案与已同步成绩统计',
                            style: PrismTypography.caption1.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: PrismSpacing.md),
                if (!data.hasAcademic)
                  const _EmptySectionNotice(
                    icon: Icons.menu_book_outlined,
                    title: '暂未同步到学业与成绩数据',
                    subtitle: '在学习页同步教务成绩后即可展示 GPA、最高分课程与学分进度',
                  )
                else ...<Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _ReportMetricBlock(
                          label: '总绩点 (GPA)',
                          value: data.overallGpa,
                          unit: '',
                          highlight: true,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ReportMetricBlock(
                          label: '加权平均分',
                          value: data.weightedAvg,
                          unit: '',
                        ),
                      ),
                    ],
                  ),
                  if (data.highestScoreCourse != null) ...<Widget>[
                    const SizedBox(height: 10),
                    PrismBlock(
                      child: Row(
                        children: <Widget>[
                          PrismIconTile(
                            icon: Icons.emoji_events_outlined,
                            tint: p.warning,
                            size: 36,
                            iconSize: 18,
                            radius: PrismRadius.sm,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '最高分亮点课程',
                                  style: PrismTypography.caption1.copyWith(
                                    color: p.textSecondary,
                                  ),
                                ),
                                Text(
                                  data.highestScoreCourse!.courseName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PrismTypography.headline.copyWith(
                                    color: p.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          PrismStatusChip(
                            label: '${data.highestScoreCourse!.score} 分',
                            backgroundColor: p.warningContainer,
                            foregroundColor: p.onWarningContainer,
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (data.requiredCredits.isNotEmpty) ...<Widget>[
                    const SizedBox(height: PrismSpacing.md),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            '学分完成率 · ${data.earnedCredits.isEmpty ? '0' : data.earnedCredits} / ${data.requiredCredits}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTypography.caption1.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${(data.creditCompletionRatio * 100).toStringAsFixed(1)}%',
                          style: PrismTypography.caption1.copyWith(
                            color: p.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    PrismWavyProgress(value: data.creditCompletionRatio),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.cardGap),
          PrismCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    PrismIconTile(
                      icon: Icons.workspace_premium_outlined,
                      tint: p.success,
                      size: 38,
                      iconSize: 20,
                      radius: PrismRadius.md,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '第二课堂 · 五育成长',
                            style: PrismTypography.title3.copyWith(
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            data.strongestFiveEdu != null
                                ? '优势维度：${data.strongestFiveEdu!.label}'
                                : '德智体美劳综合实践分布',
                            style: PrismTypography.caption1.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (data.hasSecondClass)
                      PrismStatusChip(
                        label:
                            '${formatSecondClassHours(data.secondClassTotalHours)} 学时',
                        backgroundColor: p.successContainer,
                        foregroundColor: p.onSuccessContainer,
                      ),
                  ],
                ),
                const SizedBox(height: PrismSpacing.md),
                if (!data.hasSecondClass)
                  const _EmptySectionNotice(
                    icon: Icons.volunteer_activism_outlined,
                    title: '暂未同步到第二课堂学时',
                    subtitle: '同步二课数据后即可查看五育学时分布与最强维度',
                  )
                else ...<Widget>[
                  PrismProportionBar(segments: fiveEduSegments, height: 10),
                  const SizedBox(height: PrismSpacing.sm),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      for (final FiveEduCategory c
                          in FiveEduCategory.values)
                        PrismStatusChip(
                          label:
                              '${c.shortLabel} ${formatSecondClassHours(data.fiveEduHours[c] ?? 0)}',
                          dotColor: c.colorOn(p),
                          backgroundColor: c == data.strongestFiveEdu
                              ? p.accentContainer
                              : p.surfaceBlock,
                          foregroundColor: c == data.strongestFiveEdu
                              ? p.onAccentContainer
                              : p.textSecondary,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonaSummaryCard extends StatelessWidget {
  const _PersonaSummaryCard({
    required this.data,
    required this.exporting,
    required this.onExport,
  });

  final SemesterReportData data;
  final bool exporting;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        PrismSpacing.pageHorizontal,
        PrismSpacing.sm,
        PrismSpacing.pageHorizontal,
        PrismSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PrismCard(
            radius: PrismRadius.heroCard,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    PrismIconTile(
                      icon: Icons.verified_rounded,
                      tint: p.accent,
                      size: 42,
                      iconSize: 22,
                      radius: PrismRadius.md,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '你的校园人格徽章',
                            style: PrismTypography.title3.copyWith(
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            '${data.termCode} 专属数据称号总结',
                            style: PrismTypography.caption1.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: PrismSpacing.md),
                if (data.badges.isEmpty)
                  const _EmptySectionNotice(
                    icon: Icons.auto_awesome_outlined,
                    title: '等待解锁你的专属称号',
                    subtitle: '同步课表、成绩或第二课堂后将自动生成 2–3 枚数据驱动校园人格徽章',
                  )
                else
                  for (int i = 0; i < data.badges.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(height: 10),
                    _PersonaBadgeTile(badge: data.badges[i]),
                  ],
                const SizedBox(height: PrismSpacing.lg),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey<String>('export_semester_poster_btn'),
                    onPressed: exporting ? null : onExport,
                    icon: exporting
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: p.onAccent,
                            ),
                          )
                        : const Icon(Icons.photo_library_outlined),
                    label: Text(exporting ? '正在生成高清长图…' : '导出长图海报'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonaBadgeTile extends StatelessWidget {
  const _PersonaBadgeTile({required this.badge});

  final CampusPersonaBadge badge;

  Color _toneColor(PrismPalette p) => switch (badge.tone) {
    PersonaBadgeTone.accent => p.accent,
    PersonaBadgeTone.success => p.success,
    PersonaBadgeTone.warning => p.warning,
    PersonaBadgeTone.info => p.info,
    PersonaBadgeTone.danger => p.danger,
  };

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final Color tint = _toneColor(p);
    return PrismBlock(
      child: Row(
        children: <Widget>[
          PrismIconTile(
            icon: badge.icon,
            tint: tint,
            size: 44,
            iconSize: 22,
            radius: PrismRadius.md,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '「${badge.title}」',
                  style: PrismTypography.headline.copyWith(
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  badge.subtitle,
                  style: PrismTypography.footnote.copyWith(
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReportMetricBlock extends StatelessWidget {
  const _ReportMetricBlock({
    required this.label,
    required this.value,
    required this.unit,
    this.highlight = false,
  });

  final String label;
  final String value;
  final String unit;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismBlock(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PrismTypography.caption1.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.metric(
                    24,
                    color: highlight ? p.accent : p.textPrimary,
                  ),
                ),
              ),
              if (unit.isNotEmpty) ...<Widget>[
                const SizedBox(width: 4),
                Text(
                  unit,
                  style: PrismTypography.caption1.copyWith(
                    color: p.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptySectionNotice extends StatelessWidget {
  const _EmptySectionNotice({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismBlock(
      child: Row(
        children: <Widget>[
          PrismIconTile(
            icon: icon,
            tint: p.textSecondary,
            size: 40,
            iconSize: 20,
            radius: PrismRadius.md,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: PrismTypography.subheadline.copyWith(
                    color: p.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: PrismTypography.caption1.copyWith(
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 专供 `RepaintBoundary` 3× 渲染导出的垂直总结长图海报（全部走 `PrismPalette` 语义色）。
class _SemesterReportPoster extends StatelessWidget {
  const _SemesterReportPoster({required this.data});

  final SemesterReportData data;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Container(
      width: 390,
      color: p.surfacePage,
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(20),
            decoration: ShapeDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[p.accent, p.accent.withValues(alpha: 0.78)],
              ),
              shape: PrismShape.rounded(PrismRadius.heroCard),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'AHPU NEXT · ${data.termCode}',
                  style: PrismTypography.caption1.copyWith(
                    color: p.onAccent.withValues(alpha: 0.85),
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '本学期学业与生活报告',
                  style: PrismTypography.pageTitle.copyWith(
                    color: p.onAccent,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '尚德敏学 · 唯实惟新',
                  style: PrismTypography.footnote.copyWith(
                    color: p.onAccent.withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          PrismCard(
            elevated: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '核心数据一览',
                  style: PrismTypography.headline.copyWith(
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _ReportMetricBlock(
                        label: '课程门数',
                        value: data.hasTimetable ? '${data.totalCourses}' : '--',
                        unit: data.hasTimetable ? '门' : '',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ReportMetricBlock(
                        label: '08:00 早八',
                        value: data.hasTimetable
                            ? '${data.earlyEightCount}'
                            : '--',
                        unit: data.hasTimetable ? '次' : '',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _ReportMetricBlock(
                        label: '总绩点',
                        value: data.hasAcademic ? data.overallGpa : '--',
                        unit: '',
                        highlight: true,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _ReportMetricBlock(
                        label: '二课学时',
                        value: data.hasSecondClass
                            ? formatSecondClassHours(data.secondClassTotalHours)
                            : '--',
                        unit: data.hasSecondClass ? '学时' : '',
                      ),
                    ),
                  ],
                ),
                if (data.topBuildings.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    '常驻教学楼：${data.topBuildings.map((BuildingVisitStat b) => '${b.building}(${b.sessions}次)').join(' · ')}',
                    style: PrismTypography.caption1.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                ],
                if (data.hasElectricity &&
                    data.electricityBalanceYuan != null) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    '宿舍电费${data.buildingName != null ? '（${data.buildingName}）' : ''}：${data.electricityBalanceYuan!.toStringAsFixed(2)} 元',
                    style: PrismTypography.caption1.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (data.badges.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            PrismCard(
              elevated: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '本学期校园人格徽章',
                    style: PrismTypography.headline.copyWith(
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (int i = 0; i < data.badges.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(height: 8),
                    _PersonaBadgeTile(badge: data.badges[i]),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Center(
            child: Text(
              '由 AHPU Next 本地离线生成 · 零第三方服务器上传',
              style: PrismTypography.caption2.copyWith(color: p.textTertiary),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatCompactDouble(double value) {
  if ((value - value.roundToDouble()).abs() < 0.05) {
    return '${value.round()}';
  }
  return value.toStringAsFixed(1);
}
