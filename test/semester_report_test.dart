import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ahpu_next/app/pages/semester_report_page.dart';
import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/features/academic/academic_controller.dart';
import 'package:ahpu_next/features/academic/academic_models.dart';
import 'package:ahpu_next/features/electricity/electricity_controller.dart';
import 'package:ahpu_next/features/electricity/electricity_models.dart';
import 'package:ahpu_next/features/second_class/second_class_controller.dart';
import 'package:ahpu_next/features/second_class/second_class_models.dart';
import 'package:ahpu_next/features/timetable/timetable_controller.dart';
import 'package:ahpu_next/features/timetable/timetable_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final Uint8List _kTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

TimetableSnapshot _sampleTimetable({bool includeEarlyEight = true}) {
  final List<int> fullWeeks = List<int>.generate(16, (int i) => i + 1);
  final List<int> halfWeeks = List<int>.generate(10, (int i) => i + 1);
  return TimetableSnapshot(
    termCode: '2026-2027-1',
    courses: <CourseItem>[
      CourseItem(
        id: 'c1',
        name: '高等数学 A',
        credit: 5.0,
        slots: <CourseSlot>[
          CourseSlot(
            dayOfWeek: 1,
            startNode: includeEarlyEight ? 1 : 3,
            endNode: includeEarlyEight ? 2 : 4,
            weeks: fullWeeks,
            room: '二教302',
          ),
          CourseSlot(
            dayOfWeek: 3,
            startNode: includeEarlyEight ? 1 : 3,
            endNode: includeEarlyEight ? 2 : 4,
            weeks: fullWeeks,
            room: '二教305(多媒体)',
          ),
        ],
      ),
      CourseItem(
        id: 'c2',
        name: '数据结构与算法',
        credit: 4.0,
        slots: <CourseSlot>[
          CourseSlot(
            dayOfWeek: 1,
            startNode: includeEarlyEight ? 3 : 6,
            endNode: includeEarlyEight ? 4 : 7,
            weeks: fullWeeks,
            room: '5教北201',
          ),
          CourseSlot(
            dayOfWeek: 1,
            startNode: includeEarlyEight ? 5 : 8,
            endNode: includeEarlyEight ? 5 : 8,
            weeks: halfWeeks,
            room: '实验楼A305',
          ),
        ],
      ),
      CourseItem(
        id: 'c3',
        name: '大学物理实验',
        credit: 2.0,
        slots: <CourseSlot>[
          CourseSlot(
            dayOfWeek: 4,
            startNode: 6,
            endNode: 8,
            weeks: halfWeeks,
            room: '学习中心B204',
          ),
        ],
      ),
    ],
    exams: const <ExamItem>[],
    unscheduledExams: const <UnscheduledExam>[],
    fetchedAt: DateTime(2026, 12, 20),
  );
}

AcademicSnapshot _sampleAcademic() {
  return AcademicSnapshot(
    overallGpa: '4.12',
    weightedAvg: '91.50',
    arithmeticAvg: '90.67',
    requiredCredits: '160',
    earnedCredits: '80',
    gradedCredits: '80',
    courseCount: 3,
    passedCount: 3,
    termStats: const <TermAcademicStats>[
      TermAcademicStats(
        term: '2026-2027-1',
        gpa: '4.12',
        weightedAvg: '91.50',
        arithmeticAvg: '90.67',
        courseCount: 3,
        passedCount: 3,
        credits: '11',
      ),
    ],
    scores: const <ScoreRecord>[
      ScoreRecord(
        term: '2026-2027-1',
        courseName: '高等数学 A',
        score: '96',
        credit: '5.0',
        gradePoint: '4.6',
      ),
      ScoreRecord(
        term: '2026-2027-1',
        courseName: '数据结构与算法',
        score: '92',
        credit: '4.0',
        gradePoint: '4.2',
      ),
      ScoreRecord(
        term: '2026-2027-1',
        courseName: '军事理论',
        score: '良好',
        credit: '2.0',
        gradePoint: '3.5',
      ),
    ],
    fetchedAt: DateTime(2026, 12, 20),
    hasGradeDetails: true,
  );
}

SecondClassOverview _sampleSecondClass({bool allFiveDimensions = true}) {
  return SecondClassOverview(
    profile: const SecondClassProfile(
      name: '测试同学',
      studentId: '202512340001',
    ),
    items: <SecondClassCreditItem>[
      const SecondClassCreditItem(
        title: '青年大学习主题团课',
        categoryName: '德育',
        hours: 12,
      ),
      const SecondClassCreditItem(
        title: '蓝桥杯算法竞赛',
        categoryName: '智育',
        hours: 24,
      ),
      if (allFiveDimensions) ...const <SecondClassCreditItem>[
        SecondClassCreditItem(
          title: '校园迷你马拉松',
          categoryName: '体育',
          hours: 10,
        ),
        SecondClassCreditItem(
          title: '徽派建筑摄影展',
          categoryName: '美育',
          hours: 8,
        ),
        SecondClassCreditItem(
          title: '图书馆志愿服务',
          categoryName: '劳育',
          hours: 14,
        ),
      ],
    ],
    fetchedAt: DateTime(2026, 12, 20),
  );
}

void main() {
  tearDown(() {
    PrismSkinRegistry.clearExternalSkins();
  });

  group('SemesterReportData.extractBuildingName', () {
    test('extracts canonical building names from campus room labels', () {
      expect(SemesterReportData.extractBuildingName('二教302'), '二教');
      expect(SemesterReportData.extractBuildingName('5教北201'), '5教');
      expect(SemesterReportData.extractBuildingName('6教-104'), '6教');
      expect(SemesterReportData.extractBuildingName('4教208(智慧教室)'), '4教');
      expect(SemesterReportData.extractBuildingName('学习中心B204'), '学习中心');
      expect(SemesterReportData.extractBuildingName('实验楼A305'), '实验楼');
      expect(SemesterReportData.extractBuildingName('校本部-体育馆东区'), '体育馆');
      expect(SemesterReportData.extractBuildingName('   '), '');
    });
  });

  group('SemesterReportData.compute', () {
    test('handles empty dataset gracefully', () {
      final SemesterReportData report = SemesterReportData.compute();

      expect(report.isEmpty, isTrue);
      expect(report.hasTimetable, isFalse);
      expect(report.hasAcademic, isFalse);
      expect(report.hasSecondClass, isFalse);
      expect(report.hasElectricity, isFalse);
      expect(report.totalCourses, 0);
      expect(report.totalSessions, 0);
      expect(report.totalClassHours, 0.0);
      expect(report.earlyEightCount, 0);
      expect(report.busiestWeekday, isNull);
      expect(report.busiestWeekdayLabel, '--');
      expect(report.topBuildings, isEmpty);
      expect(report.longestConsecutivePeriods, 0);
      expect(report.overallGpa, '--');
      expect(report.highestScoreCourse, isNull);
      expect(report.creditCompletionRatio, 0.0);
      expect(report.secondClassTotalHours, 0.0);
      expect(report.strongestFiveEdu, isNull);
      expect(report.electricityBalanceYuan, isNull);
      expect(report.badges, isEmpty);
    });

    test('computes accurate timetable metrics and badges on partial dataset', () {
      final SemesterReportData report = SemesterReportData.compute(
        timetable: _sampleTimetable(includeEarlyEight: true),
      );

      expect(report.isEmpty, isFalse);
      expect(report.hasTimetable, isTrue);
      expect(report.hasAcademic, isFalse);
      expect(report.hasSecondClass, isFalse);
      expect(report.hasElectricity, isFalse);

      expect(report.termCode, '2026-2027-1');
      expect(report.totalCourses, 3);
      // 16 + 16 + 16 + 10 + 10 = 68 sessions
      expect(report.totalSessions, 68);
      // (16*2 + 16*2 + 16*2 + 10*1 + 10*3) = 136 periods -> 136 * 0.75 = 102.0 h
      expect(report.totalPeriods, 136);
      expect(report.totalClassHours, closeTo(102.0, 0.001));
      // Mon 1-2 (16w) + Wed 1-2 (16w) = 32 early-eight sessions
      expect(report.earlyEightCount, 32);
      // Mon has 16 + 16 + 10 = 42 sessions
      expect(report.busiestWeekday, 1);
      expect(report.busiestWeekdayLabel, '周一');
      expect(report.busiestWeekdaySessions, 42);
      // Mon weeks 1..10 have nodes 1-2, 3-4, 5 -> 5 consecutive periods
      expect(report.longestConsecutivePeriods, 5);

      // Top 3 buildings: 二教(32), 5教(16), 学习中心/实验楼(10)
      expect(report.topBuildings.length, 3);
      expect(report.topBuildings.first.building, '二教');
      expect(report.topBuildings.first.sessions, 32);
      expect(report.topBuildings[1].building, '5教');
      expect(report.topBuildings[1].sessions, 16);

      expect(report.badges.length, inInclusiveRange(2, 3));
      expect(
        report.badges.map((CampusPersonaBadge b) => b.title),
        containsAll(<String>['早八战神', '二教常驻民']),
      );
    });

    test('computes academic, second class, electricity and persona badges on full dataset', () {
      final SemesterReportData report = SemesterReportData.compute(
        timetable: _sampleTimetable(includeEarlyEight: true),
        academic: _sampleAcademic(),
        secondClass: _sampleSecondClass(allFiveDimensions: true),
        electricity: ElecRecord(
          balanceYuan: 86.5,
          recordedAt: DateTime(2026, 12, 20, 12, 0),
        ),
        buildingName: '男25#楼',
      );

      expect(report.hasTimetable, isTrue);
      expect(report.hasAcademic, isTrue);
      expect(report.hasSecondClass, isTrue);
      expect(report.hasElectricity, isTrue);

      expect(report.overallGpa, '4.12');
      expect(report.numericGpa, closeTo(4.12, 0.001));
      expect(report.highestScoreCourse?.courseName, '高等数学 A');
      expect(report.highestScoreCourse?.score, '96');
      expect(report.creditCompletionRatio, closeTo(0.5, 0.001));
      expect(report.secondClassTotalHours, closeTo(68.0, 0.001));
      expect(report.strongestFiveEdu, FiveEduCategory.zhi);
      expect(report.electricityBalanceYuan, closeTo(86.5, 0.001));
      expect(report.buildingName, '男25#楼');

      expect(report.badges.length, 3);
      expect(
        report.badges.map((CampusPersonaBadge b) => b.title),
        containsAll(<String>['早八战神', '满绩领跑者', '二教常驻民']),
      );
    });

    test('assigns early-eight-immune, five-edu-hexagon and dorm-power-saver badges appropriately', () {
      final SemesterReportData noEarlyReport = SemesterReportData.compute(
        timetable: _sampleTimetable(includeEarlyEight: false),
      );
      expect(noEarlyReport.earlyEightCount, 0);
      expect(
        noEarlyReport.badges.map((CampusPersonaBadge b) => b.title),
        contains('早八免疫体'),
      );

      final SemesterReportData lifeReport = SemesterReportData.compute(
        secondClass: _sampleSecondClass(allFiveDimensions: true),
        electricity: ElecRecord(
          balanceYuan: 66.0,
          recordedAt: DateTime(2026, 12, 20),
        ),
        buildingName: '梦溪7-1栋',
      );
      expect(
        lifeReport.badges.map((CampusPersonaBadge b) => b.title),
        containsAll(<String>['五育六边形战士', '宿舍节电达人']),
      );
    });
  });

  group('SemesterReportPage widget tests', () {
    testWidgets('swipes across all 4 story cards with full data and triggers poster export', (
      WidgetTester tester,
    ) async {
      final SemesterReportData fullData = SemesterReportData.compute(
        timetable: _sampleTimetable(includeEarlyEight: true),
        academic: _sampleAcademic(),
        secondClass: _sampleSecondClass(allFiveDimensions: true),
        electricity: ElecRecord(
          balanceYuan: 72.4,
          recordedAt: DateTime(2026, 12, 20),
        ),
        buildingName: '男25#楼',
      );
      SemesterReportData? exported;

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.light),
          home: SemesterReportPage(
            initialData: fullData,
            onExportPoster: (SemesterReportData d) async {
              exported = d;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Page 1: Overview Cover
      final PrismPageScaffold scaffold = tester.widget<PrismPageScaffold>(
        find.byType(PrismPageScaffold),
      );
      expect(scaffold.skinPage, PrismSkinPage.study);
      expect(find.text('1 / 4 · 学期总览'), findsOneWidget);
      expect(find.text('2026-2027-1'), findsOneWidget);
      expect(find.text('宿舍电费 · 男25#楼'), findsOneWidget);
      expect(find.text('当前余额 72.40 元'), findsOneWidget);

      final Finder pager = find.byKey(
        const ValueKey<String>('semester_report_pager'),
      );

      // Swipe -> Page 2: Timetable Rhythm
      await tester.drag(pager, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 / 4 · 课表节律'), findsOneWidget);
      expect(find.text('课表节律与早八战绩'), findsOneWidget);
      expect(find.text('常驻教学楼 Top 3'), findsOneWidget);
      expect(find.text('二教'), findsOneWidget);

      // Swipe -> Page 3: Academic & Second Class
      await tester.drag(pager, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('3 / 4 · 学业与二课'), findsOneWidget);
      expect(find.text('学业成绩与学分进度'), findsOneWidget);
      expect(find.text('高等数学 A'), findsOneWidget);
      expect(find.text('第二课堂 · 五育成长'), findsOneWidget);
      expect(find.text('优势维度：智育'), findsOneWidget);

      // Swipe -> Page 4: Persona Summary
      await tester.drag(pager, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('4 / 4 · 校园画像'), findsOneWidget);
      expect(find.text('你的校园人格徽章'), findsOneWidget);
      expect(find.text('「早八战神」'), findsOneWidget);
      expect(find.text('「满绩领跑者」'), findsOneWidget);

      final Finder exportBtn = find.byKey(
        const ValueKey<String>('export_semester_poster_btn'),
      );
      expect(exportBtn, findsOneWidget);
      await tester.ensureVisible(exportBtn);
      await tester.tap(exportBtn);
      await tester.pumpAndSettle();

      expect(exported, isNotNull);
      expect(exported!.termCode, '2026-2027-1');
      expect(tester.takeException(), isNull);
    });

    testWidgets('swipes smoothly across all 4 story cards with empty controllers and omits electricity', (
      WidgetTester tester,
    ) async {
      final HotCache cache = HotCache.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: SecureVault.inMemory());
      final TimetableController ttCtrl = TimetableController(
        auth: auth,
        cache: cache,
      );
      final AcademicController acCtrl = AcademicController(
        auth: auth,
        cache: cache,
      );
      final SecondClassController scCtrl = SecondClassController(
        auth: auth,
        cache: cache,
      );
      final ElectricityController elecCtrl = ElectricityController(
        cache: cache,
      );
      addTearDown(() {
        ttCtrl.dispose();
        acCtrl.dispose();
        scCtrl.dispose();
        elecCtrl.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.dark),
          home: SemesterReportPage(
            timetableController: ttCtrl,
            academicController: acCtrl,
            secondClassController: scCtrl,
            electricityController: elecCtrl,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 / 4 · 学期总览'), findsOneWidget);
      expect(find.textContaining('宿舍电费'), findsNothing);

      final Finder pager = find.byKey(
        const ValueKey<String>('semester_report_pager'),
      );

      await tester.drag(pager, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 / 4 · 课表节律'), findsOneWidget);
      expect(find.text('暂未同步到本学期课表'), findsOneWidget);

      await tester.drag(pager, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('3 / 4 · 学业与二课'), findsOneWidget);
      expect(find.text('暂未同步到学业与成绩数据'), findsOneWidget);
      expect(find.text('暂未同步到第二课堂学时'), findsOneWidget);

      await tester.drag(pager, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('4 / 4 · 校园画像'), findsOneWidget);
      expect(find.text('等待解锁你的专属称号'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('respects active external skin with transparent Scaffold background', (
      WidgetTester tester,
    ) async {
      final Directory tmp = Directory.systemTemp.createTempSync(
        'ahpu_semester_report_skin_',
      );
      addTearDown(() {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      final Directory assetsDir = Directory(
        '${tmp.path}${Platform.pathSeparator}assets',
      )..createSync(recursive: true);
      File(
        '${assetsDir.path}${Platform.pathSeparator}bg.png',
      ).writeAsBytesSync(_kTinyPng, flush: true);

      final PrismSkinManifest skin = PrismSkinManifest(
        schemaVersion: 2,
        id: 'report_skin_test',
        name: '报告页皮肤回归',
        description: '验证 SemesterReportPage 透明脚手架穿透',
        author: 'Test',
        customSeedArgb: 0xFF0082EF,
        assets: const PrismSkinAssetSlots(globalBackground: 'assets/bg.png'),
        rootDirPath: tmp.path,
      );
      PrismSkinRegistry.registerExternalSkin(skin);
      final PrismThemeConfig cfg = const PrismThemeConfig().copyWith(
        activeSkinId: skin.id,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(
            brightness: Brightness.light,
            seedPreset: cfg.seedPreset,
            colorStyle: cfg.colorStyle,
            skin: PrismSkinRegistry.resolveSkin(cfg),
          ),
          home: SemesterReportPage(
            initialData: SemesterReportData.compute(
              timetable: _sampleTimetable(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
        Colors.transparent,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
