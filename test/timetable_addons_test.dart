import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/features/timetable/exams_page.dart';
import 'package:ahpu_next/features/timetable/timetable_addons_models.dart';
import 'package:ahpu_next/features/timetable/timetable_addons_store.dart';
import 'package:ahpu_next/features/timetable/timetable_controller.dart';
import 'package:ahpu_next/features/timetable/timetable_models.dart';
import 'package:ahpu_next/features/timetable/timetable_sheets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CourseTodoItem 模型序列化与逾期/倒计时计算', () {
    test('JSON 往返与 copyWith（含清空 dueAt）保持字段完整', () {
      final CourseTodoItem original = CourseTodoItem(
        id: 'todo_1',
        courseName: '高等数学',
        title: '完成第 4 章习题',
        note: '周五课前交纸质版',
        dueAt: DateTime(2026, 10, 15),
        done: false,
        createdAt: DateTime(2026, 10, 10, 9, 30),
      );

      final CourseTodoItem restored = CourseTodoItem.fromJson(
        original.toJson(),
      );
      expect(restored, original);
      expect(restored.hashCode, original.hashCode);

      final CourseTodoItem noDue = original.copyWith(
        done: true,
        clearDueAt: true,
      );
      expect(noDue.done, isTrue);
      expect(noDue.dueAt, isNull);
      final CourseTodoItem restoredNoDue = CourseTodoItem.fromJson(
        noDue.toJson(),
      );
      expect(restoredNoDue.dueAt, isNull);
      expect(restoredNoDue.done, isTrue);
    });

    test('准确判定 isOverdueAt 与 daysUntilDueAt', () {
      final DateTime now = DateTime(2026, 10, 12, 14, 0);

      final CourseTodoItem yesterday = CourseTodoItem(
        id: 't1',
        courseName: '大学物理',
        title: '实验预习报告',
        dueAt: DateTime(2026, 10, 11),
        createdAt: DateTime(2026, 10, 1),
      );
      expect(yesterday.daysUntilDueAt(now), -1);
      expect(yesterday.isOverdueAt(now), isTrue);
      expect(yesterday.dueLabelAt(now), '已逾期 1 天');

      // 仅日期型截止日在当天内不视为逾期
      final CourseTodoItem todayDateOnly = CourseTodoItem(
        id: 't2',
        courseName: '大学物理',
        title: '课后作业',
        dueAt: DateTime(2026, 10, 12),
        createdAt: DateTime(2026, 10, 1),
      );
      expect(todayDateOnly.daysUntilDueAt(now), 0);
      expect(todayDateOnly.isOverdueAt(now), isFalse);
      expect(todayDateOnly.dueLabelAt(now), '今天截止');

      // 含精确时分的截止时间过点即逾期
      final CourseTodoItem todayTimed = CourseTodoItem(
        id: 't3',
        courseName: '大学物理',
        title: '线上测验',
        dueAt: DateTime(2026, 10, 12, 12, 0),
        createdAt: DateTime(2026, 10, 1),
      );
      expect(todayTimed.isOverdueAt(now), isTrue);
      expect(todayTimed.dueLabelAt(now), '今日已截止');

      // 已完成或无截止日期一律不逾期
      expect(yesterday.copyWith(done: true).isOverdueAt(now), isFalse);
      final CourseTodoItem noteOnly = CourseTodoItem(
        id: 't4',
        courseName: '大学物理',
        title: '重点公式页码 P78',
        createdAt: DateTime(2026, 10, 1),
      );
      expect(noteOnly.daysUntilDueAt(now), isNull);
      expect(noteOnly.isOverdueAt(now), isFalse);
      expect(noteOnly.dueLabelAt(now), isNull);
    });
  });

  group('CampusCountdownItem 模型与预设模板', () {
    test('JSON 往返与 daysLeftAt 计算准确', () {
      final CampusCountdownItem item = CampusCountdownItem(
        id: 'cd_1',
        title: '全国考研',
        targetDate: DateTime(2026, 12, 19),
        accentHex: CampusCountdownItem.paletteHexes[1],
        isPreset: true,
      );
      final CampusCountdownItem restored = CampusCountdownItem.fromJson(
        item.toJson(),
      );
      expect(restored, item);
      expect(item.daysLeftAt(DateTime(2026, 12, 10, 22, 0)), 9);
      expect(item.daysLeftAt(DateTime(2026, 12, 19, 8, 0)), 0);
      expect(item.daysLeftAt(DateTime(2026, 12, 22, 8, 0)), -3);
    });

    test('presetsFor 在任意参考日期均生成 4 个未过期的预设倒计时', () {
      for (final DateTime ref in <DateTime>[
        DateTime(2026, 1, 10),
        DateTime(2026, 6, 20),
        DateTime(2026, 12, 25),
      ]) {
        final List<CampusCountdownItem> presets =
            CampusCountdownItem.presetsFor(ref);
        expect(presets, hasLength(4));
        expect(
          presets.map((CampusCountdownItem e) => e.title).toList(),
          <String>['英语四六级', '全国考研', '教资笔试', '放假回家'],
        );
        for (final CampusCountdownItem preset in presets) {
          expect(preset.isPreset, isTrue);
          expect(preset.daysLeftAt(ref), greaterThanOrEqualTo(0));
        }
      }
    });
  });

  group('TimetableAddonsStore 持久化与 CRUD', () {
    test('课程待办 CRUD、紧急度排序及 HotCache 持久化还原', () async {
      final HotCache cache = HotCache.inMemory();
      final TimetableAddonsStore store = TimetableAddonsStore(cache: cache);
      int notifyCount = 0;
      store.addListener(() => notifyCount++);

      final CourseTodoItem noDue = await store.addCourseTodo(
        courseName: '高等数学',
        title: '整理错题本',
        createdAt: DateTime(2026, 10, 1, 8, 0),
      );
      final CourseTodoItem laterDue = await store.addCourseTodo(
        courseName: '高等数学',
        title: '期中复习题',
        dueAt: DateTime(2026, 10, 20),
        createdAt: DateTime(2026, 10, 1, 9, 0),
      );
      final CourseTodoItem soonerDue = await store.addCourseTodo(
        courseName: '线性代数',
        title: '矩阵作业',
        note: '第 2 章全部',
        dueAt: DateTime(2026, 10, 14),
        createdAt: DateTime(2026, 10, 1, 10, 0),
      );

      expect(notifyCount, 3);
      // 紧急度排序：最早 dueAt 优先，无 dueAt 排最后
      final List<CourseTodoItem> urgent = store.upcomingTodos(
        now: DateTime(2026, 10, 12),
        limit: 5,
      );
      expect(
        urgent.map((CourseTodoItem e) => e.id).toList(),
        <String>[soonerDue.id, laterDue.id, noDue.id],
      );
      expect(store.upcomingTodos(limit: 2), hasLength(2));

      // 按课程过滤
      expect(store.todosForCourse('高等数学'), hasLength(2));
      expect(store.todosForCourse('线性代数').single.title, '矩阵作业');

      // 勾选完成后从 upcomingTodos 移除
      await store.toggleCourseTodo(soonerDue.id);
      expect(
        store.upcomingTodos().map((CourseTodoItem e) => e.id).toList(),
        <String>[laterDue.id, noDue.id],
      );

      // 删除条目
      await store.deleteCourseTodo(noDue.id);
      expect(store.todos, hasLength(2));

      // 独立实例从同一 HotCache 懒加载还原
      final TimetableAddonsStore rehydrated = TimetableAddonsStore(
        cache: cache,
      );
      expect(rehydrated.todos, hasLength(2));
      expect(rehydrated.todosForCourse('高等数学').single.id, laterDue.id);
      expect(rehydrated.todosForCourse('线性代数').single.done, isTrue);
    });

    test('校园倒计时 CRUD、非过期排序及 HotCache 持久化还原', () async {
      final HotCache cache = HotCache.inMemory();
      final TimetableAddonsStore store = TimetableAddonsStore(cache: cache);
      final DateTime ref = DateTime(2026, 10, 12);

      final CampusCountdownItem past = await store.addCountdown(
        title: '已过去活动',
        targetDate: DateTime(2026, 10, 5),
      );
      final CampusCountdownItem far = await store.addCountdown(
        title: '全国考研',
        targetDate: DateTime(2026, 12, 19),
        accentHex: CampusCountdownItem.paletteHexes[1],
        isPreset: true,
      );
      final CampusCountdownItem near = await store.addCountdown(
        title: '英语四六级',
        targetDate: DateTime(2026, 12, 12),
        accentHex: CampusCountdownItem.paletteHexes[0],
        isPreset: true,
      );

      // upcomingCountdowns 过滤已过期并按最近日期排序
      final List<CampusCountdownItem> upcoming = store.upcomingCountdowns(
        now: ref,
      );
      expect(
        upcoming.map((CampusCountdownItem e) => e.id).toList(),
        <String>[near.id, far.id],
      );

      // 更新倒计时
      await store.updateCountdown(
        far.copyWith(title: '考研初试', targetDate: DateTime(2026, 11, 20)),
      );
      expect(store.upcomingCountdowns(now: ref).first.title, '考研初试');

      // 删除倒计时
      await store.deleteCountdown(past.id);
      expect(store.countdowns, hasLength(2));

      // 显式 hydrateSync 还原
      final TimetableAddonsStore rehydrated = TimetableAddonsStore(
        cache: cache,
      )..hydrateSync();
      expect(rehydrated.countdowns, hasLength(2));
      expect(rehydrated.upcomingCountdowns(now: ref).first.title, '考研初试');
    });
  });

  group('Widget 渲染与交互测试', () {
    testWidgets('ExamsPage 渲染校园重要倒计时墙并支持一键添加预设倒计时', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final HotCache cache = HotCache.inMemory();
      final SecureVault vault = SecureVault.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: vault);
      final TimetableSnapshot snap = TimetableSnapshot(
        termCode: '2026-2027-1',
        courses: const <CourseItem>[],
        exams: const <ExamItem>[],
        unscheduledExams: const <UnscheduledExam>[],
        fetchedAt: DateTime(2026, 10, 12),
      );
      await cache.put('timetable', 'snapshot', snap.toJson());
      final TimetableController timetable = TimetableController(
        auth: auth,
        cache: cache,
      )..hydrateSync();
      final TimetableAddonsStore addons = TimetableAddonsStore(cache: cache);

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.light),
          home: ExamsPage(controller: timetable, addonsStore: addons),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('校园重要倒计时墙'), findsOneWidget);
      expect(find.text('+ 添加倒计时'), findsOneWidget);

      await tester.tap(find.text('+ 添加倒计时'));
      await tester.pumpAndSettle();

      expect(find.text('英语四六级'), findsOneWidget);
      expect(find.text('全国考研'), findsOneWidget);
      expect(find.text('教资笔试'), findsOneWidget);
      expect(find.text('放假回家'), findsOneWidget);

      await tester.tap(find.text('英语四六级'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('保存倒计时'));
      await tester.tap(find.text('保存倒计时'));
      await tester.pumpAndSettle();

      expect(addons.countdowns, hasLength(1));
      expect(addons.countdowns.single.title, '英语四六级');
      expect(find.text('英语四六级'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('showCourseQuickDetailSheet 展示课程待办区并支持勾选与新增待办', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final HotCache cache = HotCache.inMemory();
      final TimetableAddonsStore addons = TimetableAddonsStore(cache: cache);
      final DateTime now = DateTime.now();
      final DateTime inTwoDays = DateTime(
        now.year,
        now.month,
        now.day,
      ).add(const Duration(days: 2));
      await addons.addCourseTodo(
        courseName: '高等数学',
        title: '提交微积分实验报告',
        note: '上传 PDF 到学习通',
        dueAt: inTwoDays,
      );

      const CourseSlot slot = CourseSlot(
        dayOfWeek: 1,
        startNode: 1,
        endNode: 2,
        weeks: <int>[1, 2, 3],
        teacher: '张老师',
        room: '5教101',
      );
      const ScheduledClass scheduled = ScheduledClass(
        course: CourseItem(
          id: 'c_math',
          name: '高等数学',
          slots: <CourseSlot>[slot],
        ),
        slot: slot,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.dark),
          home: PrismPageScaffold(
            skinPage: PrismSkinPage.timetable,
            body: Center(
              child: Builder(
                builder: (BuildContext ctx) {
                  return FilledButton(
                    onPressed: () => showCourseQuickDetailSheet(
                      ctx,
                      scheduled: scheduled,
                      addonsStore: addons,
                    ),
                    child: const Text('打开课程详情'),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开课程详情'));
      await tester.pumpAndSettle();

      expect(find.text('课程作业 DDL & 课堂随手记'), findsOneWidget);
      expect(find.text('提交微积分实验报告'), findsOneWidget);
      expect(find.text('上传 PDF 到学习通'), findsOneWidget);
      expect(find.text('还有 2 天'), findsOneWidget);
      expect(find.text('添加待办 / 笔记'), findsOneWidget);

      // 直接勾选待办完成
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(addons.todosForCourse('高等数学').single.done, isTrue);

      // 打开添加待办弹窗并新增一条带明天 DDL 的待办
      await tester.ensureVisible(find.text('添加待办 / 笔记'));
      await tester.tap(find.text('添加待办 / 笔记'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '复习泰勒公式');
      await tester.tap(find.text('明天'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('保存待办'));
      await tester.tap(find.text('保存待办'));
      await tester.pumpAndSettle();

      expect(addons.todosForCourse('高等数学'), hasLength(2));
      expect(find.text('复习泰勒公式'), findsOneWidget);
      expect(find.text('明天截止'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
