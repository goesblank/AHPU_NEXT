import 'dart:typed_data';

import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/config/campus_config.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/net/campus_net.dart';
import 'package:ahpu_next/core/net/http_pool.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/features/academic/academic_controller.dart';
import 'package:ahpu_next/features/academic/academic_models.dart';
import 'package:ahpu_next/features/academic/academic_page.dart';
import 'package:ahpu_next/features/academic/gpa_simulator_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);
}

ResponseBody _htmlResp(
  String body, {
  int status = 200,
  Map<String, List<String>> headers = const <String, List<String>>{},
}) => ResponseBody.fromString(
  body,
  status,
  headers: <String, List<String>>{
    'content-type': <String>['text/html; charset=utf-8'],
    ...headers,
  },
);

ThemeData _testTheme() => PrismTheme.build(
  brightness: Brightness.light,
  seedPreset: PrismSeedPreset.oceanBlue,
  colorStyle: PrismColorStyle.tinted,
);

Future<AcademicController> _buildStubbedAcademicController({
  required HotCache cache,
  required String Function() planHtmlProvider,
  required String Function() gradeHtmlProvider,
}) async {
  final CampusNetDetector detector = CampusNetDetector(
    cache: HotCache.inMemory(),
    probe: () async => true,
  );
  final _StubAdapter adapter = _StubAdapter((RequestOptions opt) async {
    final Uri uri = opt.uri;
    if (uri.path.contains('/authserver/checkNeedCaptcha.htl')) {
      return _htmlResp('false');
    }
    if (uri.path.contains('/authserver/login')) {
      if (opt.method == 'POST') {
        return _htmlResp(
          '',
          status: 302,
          headers: <String, List<String>>{
            'location': <String>[
              'http://${CampusHosts.jwxt}/ahpu/login.action?ticket=ST-PRO',
            ],
            'set-cookie': <String>['CASTGC=TGT-PRO; Path=/authserver'],
          },
        );
      }
      return _htmlResp(
        '<form id="pwdFromId"><input name="execution" value="e1"/>'
        '<input id="pwdEncryptSalt" value="1234567890abcdef"/></form>',
      );
    }
    if (uri.path.endsWith('/ahpu/login.action')) {
      return _htmlResp('<html>EAMS</html>');
    }
    if (uri.path.endsWith('/ahpu/myPlanCompl.action')) {
      return _htmlResp(planHtmlProvider());
    }
    if (uri.path.endsWith('/ahpu/teach/grade/course/person!historyCourseGrade.action')) {
      return _htmlResp(gradeHtmlProvider());
    }
    return _htmlResp('not found', status: 404);
  });

  final AhpuAuthEngine auth = AhpuAuthEngine(
    pool: HttpPool.forTesting(detector: detector, campusAdapter: adapter),
    vault: SecureVault.inMemory(),
    jwxtMinInterval: Duration.zero,
  );
  await auth.bindCredentials(
    studentId: '202512340001',
    password: 'secret',
    verifyOnline: false,
  );
  return AcademicController(
    auth: auth,
    cache: cache,
    rateLimitRetryDelay: Duration.zero,
  );
}

void main() {
  group('GpaCalculator AHPU 4.0 (校教字〔2018〕61号 11档) & Standard 4.0', () {
    test('gradePointForScore & five-level mapping follow official AHPU 4.0 11-tier rules', () {
      // 逐档验证安工程官方 4.0 11 档上下界
      expect(GpaCalculator.gradePointForScore(100), closeTo(4.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(90), closeTo(4.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(89), closeTo(3.7, 1e-9));
      expect(GpaCalculator.gradePointForScore(85), closeTo(3.7, 1e-9));
      expect(GpaCalculator.gradePointForScore(84), closeTo(3.3, 1e-9));
      expect(GpaCalculator.gradePointForScore(81), closeTo(3.3, 1e-9));
      expect(GpaCalculator.gradePointForScore(80), closeTo(3.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(78), closeTo(3.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(77), closeTo(2.7, 1e-9));
      expect(GpaCalculator.gradePointForScore(75), closeTo(2.7, 1e-9));
      expect(GpaCalculator.gradePointForScore(74), closeTo(2.3, 1e-9));
      expect(GpaCalculator.gradePointForScore(72), closeTo(2.3, 1e-9));
      expect(GpaCalculator.gradePointForScore(71), closeTo(2.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(69), closeTo(2.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(68), closeTo(1.7, 1e-9));
      expect(GpaCalculator.gradePointForScore(66), closeTo(1.7, 1e-9));
      expect(GpaCalculator.gradePointForScore(65), closeTo(1.3, 1e-9));
      expect(GpaCalculator.gradePointForScore(63), closeTo(1.3, 1e-9));
      expect(GpaCalculator.gradePointForScore(62), closeTo(1.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(60), closeTo(1.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(59.9), closeTo(0.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(0), closeTo(0.0, 1e-9));

      // 五级分制官方映射
      expect(GpaCalculator.gradePointForScoreText('优秀'), closeTo(4.0, 1e-9));
      expect(GpaCalculator.gradePointForScoreText('优'), closeTo(4.0, 1e-9));
      expect(GpaCalculator.gradePointForScoreText('良好'), closeTo(3.0, 1e-9));
      expect(GpaCalculator.gradePointForScoreText('良'), closeTo(3.0, 1e-9));
      expect(GpaCalculator.gradePointForScoreText('中等'), closeTo(2.0, 1e-9));
      expect(GpaCalculator.gradePointForScoreText('中'), closeTo(2.0, 1e-9));
      expect(GpaCalculator.gradePointForScoreText('及格'), closeTo(1.0, 1e-9));
      expect(GpaCalculator.gradePointForScoreText('不及格'), closeTo(0.0, 1e-9));

      // 跨档提分提示验证（80 分 -> 3.0，再提 1 分可达 81 分 3.3；92 分已满绩）
      final hint80 = GpaCalculator.nextTierHint(80);
      expect(hint80.currentGpa, closeTo(3.0, 1e-9));
      expect(hint80.nextMinScore, 81);
      expect(hint80.nextGpa, closeTo(3.3, 1e-9));
      expect(hint80.deltaScore, closeTo(1.0, 1e-9));

      final hint92 = GpaCalculator.nextTierHint(92);
      expect(hint92.currentGpa, closeTo(4.0, 1e-9));
      expect(hint92.nextMinScore, isNull);
    });

    test('gradePointForScore follows Standard 4.0 thresholds', () {
      const GpaScale s4 = GpaScale.standard4;
      expect(GpaCalculator.gradePointForScore(95, scale: s4), closeTo(4.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(90, scale: s4), closeTo(4.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(85, scale: s4), closeTo(3.7, 1e-9));
      expect(GpaCalculator.gradePointForScore(82, scale: s4), closeTo(3.3, 1e-9));
      expect(GpaCalculator.gradePointForScore(81, scale: s4), closeTo(3.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(78, scale: s4), closeTo(3.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(75, scale: s4), closeTo(2.7, 1e-9));
      expect(GpaCalculator.gradePointForScore(72, scale: s4), closeTo(2.3, 1e-9));
      expect(GpaCalculator.gradePointForScore(68, scale: s4), closeTo(2.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(64, scale: s4), closeTo(1.5, 1e-9));
      expect(GpaCalculator.gradePointForScore(60, scale: s4), closeTo(1.0, 1e-9));
      expect(GpaCalculator.gradePointForScore(59, scale: s4), closeTo(0.0, 1e-9));
    });

    test('compute aggregates included courses across AHPU 4.0 and Standard 4.0', () {
      const List<SimulatedCourse> courses = <SimulatedCourse>[
        SimulatedCourse(
          id: '1',
          courseName: '高等数学',
          credit: 4.0,
          score: 90.0,
          originalGradePoint: 4.0,
        ),
        SimulatedCourse(
          id: '2',
          courseName: '大学物理',
          credit: 2.0,
          score: 81.0,
          originalGradePoint: 3.3,
        ),
        SimulatedCourse(
          id: '3',
          courseName: '已排除课程',
          credit: 3.0,
          score: 60.0,
          originalGradePoint: 1.0,
          included: false,
        ),
      ];

      final GpaCalculationResult ahpu = GpaCalculator.compute(
        courses,
        scale: GpaScale.ahpu4,
      );
      expect(ahpu.includedCount, 2);
      expect(ahpu.totalCredits, closeTo(6.0, 1e-9));
      // (4*4.0 + 2*3.3) / 6 = 22.6 / 6
      expect(ahpu.gpa, closeTo(22.6 / 6.0, 1e-6));
      expect(ahpu.weightedAvg, closeTo((4 * 90 + 2 * 81) / 6.0, 1e-6));

      final GpaCalculationResult std4 = GpaCalculator.compute(
        courses,
        scale: GpaScale.standard4,
      );
      // 通用 4.0 中 81 分属于 78~81 -> 3.0，故 (4*4.0 + 2*3.0) / 6 = 22.0 / 6
      expect(std4.gpa, closeTo(22.0 / 6.0, 1e-6));

      expect(GpaCalculator.compute(const <SimulatedCourse>[]).gpa, 0.0);
    });

    test('requiredAvgForTargetGpa handles achievable, alreadyMet, >4.0 impossible, and zero credits', () {
      // 1) Normal achievable (AHPU 4.0): 3.20 * 80 + req * 20 = 3.30 * 100 -> req = 3.70 -> 85分
      final normal = GpaCalculator.requiredAvgForTargetGpa(
        currentGpa: 3.2,
        currentCredits: 80,
        targetGpa: 3.3,
        remainingCredits: 20,
        scale: GpaScale.ahpu4,
      );
      expect(normal.achievable, isTrue);
      expect(normal.alreadyMet, isFalse);
      expect(normal.requiredGpa, closeTo(3.7, 1e-6));
      expect(normal.requiredScore, closeTo(85.0, 1e-6));

      // 2) Boundary mapping to 81 (3.3) & 69 (2.0) & 66 (1.7) & 63 (1.3)
      final tier81 = GpaCalculator.requiredAvgForTargetGpa(
        currentGpa: 3.3,
        currentCredits: 20,
        targetGpa: 3.3,
        remainingCredits: 20,
        scale: GpaScale.ahpu4,
      );
      expect(tier81.requiredScore, closeTo(81.0, 1e-6));

      // 3) Already met even with 0 in remaining credits
      final met = GpaCalculator.requiredAvgForTargetGpa(
        currentGpa: 3.8,
        currentCredits: 100,
        targetGpa: 3.0,
        remainingCredits: 20,
        scale: GpaScale.ahpu4,
      );
      expect(met.alreadyMet, isTrue);
      expect(met.achievable, isTrue);
      expect(met.requiredGpa, closeTo(0.0, 1e-9));
      expect(met.requiredScore, isNull);

      // 4) Impossible (> 4.0 on AHPU 4.0!)
      final impossible = GpaCalculator.requiredAvgForTargetGpa(
        currentGpa: 3.0,
        currentCredits: 60,
        targetGpa: 3.4,
        remainingCredits: 20,
        scale: GpaScale.ahpu4,
      );
      expect(impossible.achievable, isFalse);
      expect(impossible.alreadyMet, isFalse);
      expect(impossible.requiredGpa, closeTo(4.6, 1e-6));
      expect(impossible.requiredScore, isNull);

      // 5) Zero remaining credits: met vs unmet
      final zeroMet = GpaCalculator.requiredAvgForTargetGpa(
        currentGpa: 3.8,
        currentCredits: 120,
        targetGpa: 3.5,
        remainingCredits: 0,
      );
      expect(zeroMet.alreadyMet, isTrue);
      expect(zeroMet.achievable, isTrue);

      final zeroUnmet = GpaCalculator.requiredAvgForTargetGpa(
        currentGpa: 3.2,
        currentCredits: 120,
        targetGpa: 3.5,
        remainingCredits: 0,
      );
      expect(zeroUnmet.alreadyMet, isFalse);
      expect(zeroUnmet.achievable, isFalse);
    });

    test('ScoreRecord.stableKey formats term|courseCode|courseName', () {
      const ScoreRecord r = ScoreRecord(
        term: '2026-2027-1',
        courseCode: 'CS101',
        courseName: '数据结构',
      );
      expect(r.stableKey, '2026-2027-1|CS101|数据结构');
    });
  });

  group('AcademicController new-score diff & gpaDelta', () {
    test('seeds silently on first sync, diffs newly published score & delta on second sync, and clears on markNewScoresSeen', () async {
      int syncRound = 1;
      String planHtml() => syncRound == 1
          ? '''
            <table>
              <tr><td>要求学分/实修学分：</td><td>165 / 40</td></tr>
              <tr><td>平均学分绩点：</td><td>3.50</td></tr>
            </table>
            '''
          : '''
            <table>
              <tr><td>要求学分/实修学分：</td><td>165 / 44</td></tr>
              <tr><td>平均学分绩点：</td><td>3.62</td></tr>
            </table>
            ''';

      String gradeHtml() => syncRound == 1
          ? '''
            <table>
              <tr><th>学年度</th><th>学期</th><th>门数</th><th>总学分</th><th>平均绩点</th></tr>
              <tr><td>2026-2027</td><td>1</td><td>1</td><td>4</td><td>3.50</td></tr>
              <tr><th>在校汇总</th><th>1</th><th>4</th><th>3.50</th></tr>
            </table>
            <table>
              <tr><th>学年学期</th><th>课程代码</th><th>课程名称</th><th>学分</th><th>最终</th><th>绩点</th></tr>
              <tr><td>2026-2027 1</td><td>M101</td><td>高等数学</td><td>4</td><td>85</td><td>3.5</td></tr>
            </table>
            '''
          : '''
            <table>
              <tr><th>学年度</th><th>学期</th><th>门数</th><th>总学分</th><th>平均绩点</th></tr>
              <tr><td>2026-2027</td><td>1</td><td>2</td><td>8</td><td>3.62</td></tr>
              <tr><th>在校汇总</th><th>2</th><th>8</th><th>3.62</th></tr>
            </table>
            <table>
              <tr><th>学年学期</th><th>课程代码</th><th>课程名称</th><th>学分</th><th>最终</th><th>绩点</th></tr>
              <tr><td>2026-2027 1</td><td>M101</td><td>高等数学</td><td>4</td><td>85</td><td>3.5</td></tr>
              <tr><td>2026-2027 1</td><td>CS202</td><td>人工智能导论</td><td>4</td><td>92</td><td>4.2</td></tr>
            </table>
            ''';

      final HotCache cache = HotCache.inMemory();
      final AcademicController controller =
          await _buildStubbedAcademicController(
            cache: cache,
            planHtmlProvider: planHtml,
            gradeHtmlProvider: gradeHtml,
          );
      addTearDown(controller.dispose);

      // 首次同步：静默种入，不将历史成绩标为 NEW
      await controller.refresh();
      expect(controller.snapshot!.scores, hasLength(1));
      expect(controller.newlyPublishedKeys, isEmpty);
      expect(controller.gpaDelta, isNull);
      expect(controller.isNewScore(controller.snapshot!.scores.first), isFalse);

      // 模拟重启后从热缓存 hydrateSync 再执行二次同步
      final AcademicController reloaded = await _buildStubbedAcademicController(
        cache: cache,
        planHtmlProvider: planHtml,
        gradeHtmlProvider: gradeHtml,
      );
      addTearDown(reloaded.dispose);
      reloaded.hydrateSync();

      syncRound = 2;
      await reloaded.refresh();

      expect(reloaded.snapshot!.scores, hasLength(2));
      expect(reloaded.newlyPublishedKeys, <String>{'2026-2027-1|CS202|人工智能导论'});
      expect(reloaded.gpaDelta, closeTo(0.12, 1e-6));
      expect(reloaded.isNewScore(reloaded.snapshot!.scores[0]), isFalse);
      expect(reloaded.isNewScore(reloaded.snapshot!.scores[1]), isTrue);

      // 标为已阅后清除 NEW 状态与 GPA 差值，且再次刷新不重复告警
      await reloaded.markNewScoresSeen();
      expect(reloaded.newlyPublishedKeys, isEmpty);
      expect(reloaded.gpaDelta, isNull);
      expect(reloaded.isNewScore(reloaded.snapshot!.scores[1]), isFalse);

      await reloaded.refresh();
      expect(reloaded.newlyPublishedKeys, isEmpty);
      expect(reloaded.gpaDelta, isNull);
    });
  });

  group('GpaSimulatorPage & AcademicPage UI interactions', () {
    testWidgets(
      'GpaSimulatorPage supports exclude toggle, AHPU 4.0 tier reference, quick target presets, add virtual course, and reset',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final HotCache cache = HotCache.inMemory();
        final AcademicSnapshot snap = AcademicSnapshot(
          overallGpa: '3.50',
          weightedAvg: '85.00',
          arithmeticAvg: '85.00',
          requiredCredits: '160',
          earnedCredits: '10',
          gradedCredits: '10',
          courseCount: 2,
          passedCount: 2,
          termStats: const <TermAcademicStats>[
            TermAcademicStats(
              term: '2026-2027-1',
              gpa: '3.50',
              weightedAvg: '85.00',
              arithmeticAvg: '85.00',
              courseCount: 2,
              passedCount: 2,
              credits: '10',
            ),
          ],
          scores: const <ScoreRecord>[
            ScoreRecord(
              term: '2026-2027-1',
              courseCode: 'A01',
              courseName: '高等数学',
              score: '90',
              credit: '5',
              gradePoint: '4.0',
            ),
            ScoreRecord(
              term: '2026-2027-1',
              courseCode: 'A02',
              courseName: '大学英语',
              score: '80',
              credit: '5',
              gradePoint: '3.0',
            ),
          ],
          fetchedAt: DateTime(2026, 12, 20),
          hasGradeDetails: true,
        );
        await cache.put('academic', 'snapshot', snap.toJson());
        final AcademicController controller = AcademicController(
          auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
          cache: cache,
        )..hydrateSync();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: _testTheme(),
            home: GpaSimulatorPage(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<PrismPageScaffold>(find.byType(PrismPageScaffold)).skinPage,
          PrismSkinPage.academic,
        );
        expect(find.text('3.50'), findsWidgets);
        expect(find.text('高等数学'), findsOneWidget);
        expect(find.text('大学英语'), findsOneWidget);

        // 1) 关闭「大学英语」开关 -> 仅剩高数(4.00)，差值 +0.50，官方快照保持 2 门不变
        await tester.scrollUntilVisible(
          find.text('大学英语'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final Finder switches = find.byType(Switch);
        expect(switches, findsNWidgets(2));
        await tester.tap(switches.last);
        await tester.pumpAndSettle();

        await tester.drag(find.byType(ListView).first, const Offset(0, 400));
        await tester.pumpAndSettle();
        expect(find.text('4.00'), findsWidgets);
        expect(find.text('+0.50'), findsOneWidget);
        expect(controller.snapshot!.scores, hasLength(2));

        // 2) 点击「重置沙盒」恢复 3.50
        await tester.tap(find.text('重置沙盒'));
        await tester.pumpAndSettle();
        expect(find.text('3.50'), findsWidgets);

        // 3) 切换「通用 4.0 制」与「安工程 4.0 制」，并展开 11 档速查卡
        await tester.tap(find.text('通用 4.0 制'));
        await tester.pumpAndSettle();
        expect(find.textContaining('满分 4.0'), findsOneWidget);

        await tester.tap(find.text('安工程 4.0 制'));
        await tester.pumpAndSettle();
        expect(find.textContaining('满分 4.0'), findsOneWidget);

        await tester.tap(find.text('安工程 4.0 绩点对照表（11 档分段）'));
        await tester.pumpAndSettle();
        expect(find.textContaining('81–84 → 3.3'), findsOneWidget);
        expect(find.textContaining('69–71 (中) → 2.0'), findsOneWidget);

        // 4) 目标绩点反推：先填入剩余 5 学分（当前 3.50*10=35 > 2.0*15=30），点击「保学位 2.0」快捷胶囊 -> 显示「已达成」
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('gpa_sim_remaining_input')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('gpa_sim_remaining_input')),
          '5',
        );
        await tester.tap(find.text('保学位 2.0'));
        await tester.pumpAndSettle();
        expect(find.text('已达成'), findsOneWidget);

        // 再输入超出 4.0 上限的目标（3.95, 剩余 10 学分需 4.40 > 4.0） -> 显示「超出上限」
        await tester.enterText(
          find.byKey(const ValueKey<String>('gpa_sim_target_input')),
          '3.95',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('gpa_sim_remaining_input')),
          '10',
        );
        await tester.pumpAndSettle();
        expect(find.text('超出上限'), findsOneWidget);

        // 5) 添加预期虚拟课程（验证跨档提分提示 + showPrismSheet + PrismDisposableScope）
        await tester.scrollUntilVisible(
          find.text('添加预期虚拟课程'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('添加预期虚拟课程'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('gpa_sim_sheet_name')),
          '机器学习实战',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('gpa_sim_sheet_score')),
          '80',
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('再提 1 分可达 3.3（81 分）'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey<String>('gpa_sim_sheet_score')),
          '90',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('gpa_sim_sheet_credit')),
          '5',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('gpa_sim_sheet_submit')),
        );
        await tester.pumpAndSettle();

        expect(find.text('机器学习实战'), findsOneWidget);
        expect(find.text('虚拟'), findsOneWidget);
        expect(controller.snapshot!.scores, hasLength(2));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AcademicPage & ScoresPage show new-score banner, NEW badge, GPA Simulator entry, and mark-seen flow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        int round = 1;
        String planHtml() => round == 1
            ? '<table><tr><td>要求学分/实修学分：</td><td>160 / 4</td></tr><tr><td>平均学分绩点：</td><td>3.50</td></tr></table>'
            : '<table><tr><td>要求学分/实修学分：</td><td>160 / 8</td></tr><tr><td>平均学分绩点：</td><td>3.62</td></tr></table>';
        String gradeHtml() => round == 1
            ? '''
              <table>
                <tr><th>学年度</th><th>学期</th><th>门数</th><th>总学分</th><th>平均绩点</th></tr>
                <tr><td>2026-2027</td><td>1</td><td>1</td><td>4</td><td>3.50</td></tr>
                <tr><th>在校汇总</th><th>1</th><th>4</th><th>3.50</th></tr>
              </table>
              <table>
                <tr><th>学年学期</th><th>课程代码</th><th>课程名称</th><th>学分</th><th>最终</th><th>绩点</th></tr>
                <tr><td>2026-2027 1</td><td>M101</td><td>高等数学</td><td>4</td><td>85</td><td>3.5</td></tr>
              </table>
              '''
            : '''
              <table>
                <tr><th>学年度</th><th>学期</th><th>门数</th><th>总学分</th><th>平均绩点</th></tr>
                <tr><td>2026-2027</td><td>1</td><td>2</td><td>8</td><td>3.62</td></tr>
                <tr><th>在校汇总</th><th>2</th><th>8</th><th>3.62</th></tr>
              </table>
              <table>
                <tr><th>学年学期</th><th>课程代码</th><th>课程名称</th><th>学分</th><th>最终</th><th>绩点</th></tr>
                <tr><td>2026-2027 1</td><td>M101</td><td>高等数学</td><td>4</td><td>85</td><td>3.5</td></tr>
                <tr><td>2026-2027 1</td><td>CS202</td><td>人工智能导论</td><td>4</td><td>92</td><td>4.2</td></tr>
              </table>
              ''';

        final HotCache cache = HotCache.inMemory();
        final AcademicController? built = await tester.runAsync(() async {
          final AcademicController ctrl = await _buildStubbedAcademicController(
            cache: cache,
            planHtmlProvider: planHtml,
            gradeHtmlProvider: gradeHtml,
          );
          await ctrl.refresh();
          round = 2;
          await ctrl.refresh();
          return ctrl;
        });
        final AcademicController controller = built!;
        addTearDown(controller.dispose);

        // AcademicPage + GoRouter：验证顶部新成绩横幅与点击「GPA 模拟沙盒」跳转 /apps/gpa-simulator
        final GoRouter router = GoRouter(
          initialLocation: '/apps/academic',
          routes: <RouteBase>[
            GoRoute(
              path: '/apps/academic',
              builder: (_, _) => AcademicPage(controller: controller),
            ),
            GoRoute(
              path: '/apps/gpa-simulator',
              builder: (_, _) => GpaSimulatorPage(controller: controller),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          MaterialApp.router(
            theme: _testTheme(),
            routerConfig: router,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('本次新出 1 门成绩 · GPA 变化 +0.12'), findsOneWidget);
        expect(find.text('GPA 模拟沙盒'), findsOneWidget);

        await tester.ensureVisible(find.text('GPA 模拟沙盒'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('GPA 模拟沙盒'));
        await tester.pumpAndSettle();
        expect(find.byType(GpaSimulatorPage), findsOneWidget);
        expect(find.text('重置沙盒'), findsOneWidget);

        // ScoresPage：应展示顶部新成绩横幅、GPA 模拟沙盒按钮、以及新课 NEW 徽章
        await tester.pumpWidget(
          MaterialApp(
            theme: _testTheme(),
            home: ScoresPage(controller: controller),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('GPA 模拟沙盒'), findsOneWidget);
        expect(find.text('本次新出 1 门成绩 · GPA 变化 +0.12'), findsOneWidget);
        expect(find.text('NEW'), findsOneWidget);

        // 点击「全部标为已阅」后横幅与 NEW 徽章消失
        await tester.ensureVisible(find.text('全部标为已阅'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('全部标为已阅'));
        await tester.pumpAndSettle();
        expect(find.text('本次新出 1 门成绩 · GPA 变化 +0.12'), findsNothing);
        expect(find.text('NEW'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
