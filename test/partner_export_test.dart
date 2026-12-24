import 'dart:convert';

import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/features/timetable/partner_timetable_codec.dart';
import 'package:ahpu_next/features/timetable/partner_timetable_page.dart';
import 'package:ahpu_next/features/timetable/timetable_controller.dart';
import 'package:ahpu_next/features/timetable/timetable_export_sheet.dart';
import 'package:ahpu_next/features/timetable/timetable_models.dart';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

TimetableSnapshot _buildSampleSnapshot() {
  return TimetableSnapshot(
    termCode: '2026-2027-1',
    fetchedAt: DateTime(2026, 9, 7, 8, 0),
    courses: const <CourseItem>[
      CourseItem(
        id: 'c_math',
        name: '高等数学',
        code: 'MATH101',
        credit: 5.0,
        slots: <CourseSlot>[
          CourseSlot(
            dayOfWeek: 1,
            startNode: 1,
            endNode: 2,
            weeks: <int>[1, 2, 3, 4],
            teacher: '张保密老师',
            room: '5教101(本部)',
            remark: '学号202512340001备注',
          ),
          CourseSlot(
            dayOfWeek: 3,
            startNode: 6,
            endNode: 7,
            weeks: <int>[2],
            teacher: '张保密老师',
            room: '2教305',
          ),
        ],
      ),
      CourseItem(
        id: 'c_phys',
        name: '大学物理',
        code: 'PHYS202',
        credit: 3.5,
        slots: <CourseSlot>[
          CourseSlot(
            dayOfWeek: 6,
            startNode: 3,
            endNode: 4,
            weeks: <int>[2],
            teacher: '李老师',
            room: '6教208',
          ),
        ],
      ),
    ],
    exams: <ExamItem>[
      ExamItem(
        id: 'ex_1',
        courseName: '机密考试科目',
        date: DateTime(2026, 12, 20),
        timeRange: '09:00-11:00',
        room: '4教501',
        seat: '08',
      ),
    ],
    unscheduledExams: const <UnscheduledExam>[
      UnscheduledExam(courseName: '未排考课程'),
    ],
  );
}

void main() {
  group('PartnerTimetableCodec 脱敏编解码与安全护栏', () {
    test('往返编解码保留课程/教室/节次/周次，并彻底剥离教师、考试、学号与备注等隐私', () {
      final TimetableSnapshot snap = _buildSampleSnapshot();
      final String token = PartnerTimetableCodec.encode(
        snap,
        label: '小明',
        sharedAt: DateTime.utc(2026, 9, 7, 10, 0),
      );

      expect(token, startsWith(PartnerTimetableCodec.prefix));

      // 解压原始 JSON 校验不含任何隐私字段
      final String body = token.substring(PartnerTimetableCodec.prefix.length);
      final List<int> rawJsonBytes = GZipDecoder().decodeBytes(
        base64Url.decode(base64Url.normalize(body)),
      );
      final String rawJson = utf8.decode(rawJsonBytes);
      expect(rawJson, isNot(contains('张保密老师')));
      expect(rawJson, isNot(contains('机密考试科目')));
      expect(rawJson, isNot(contains('未排考课程')));
      expect(rawJson, isNot(contains('202512340001')));
      expect(rawJson, isNot(contains('MATH101')));

      final PartnerTimetable parsed = PartnerTimetableCodec.decode(token);
      expect(parsed.label, '小明');
      expect(parsed.termCode, '2026-2027-1');
      expect(parsed.slots, hasLength(3));
      expect(parsed.slots.first.name, '高等数学');
      expect(parsed.slots.first.room, '5教101(本部)');
      expect(parsed.slots.first.dayOfWeek, 1);
      expect(parsed.slots.first.startNode, 1);
      expect(parsed.slots.first.endNode, 2);
      expect(parsed.slots.first.weeks, <int>[1, 2, 3, 4]);
    });

    test('可从夹杂表情与聊天文案的 QQ/微信消息中精准提取并解码 AHPU-TT1 口令', () {
      final TimetableSnapshot snap = _buildSampleSnapshot();
      final String token = PartnerTimetableCodec.encode(snap, label: '对象');
      final String noisyChat =
          '宝贝这是我这学期课表呀～\n快打开 AHPU Next 导入看看我们什么时候一起吃饭！\n'
          '【口令】$token。复制整条就行！';

      final String? extracted = PartnerTimetableCodec.extractTokenFromText(
        noisyChat,
      );
      expect(extracted, token);

      final PartnerTimetable parsed = PartnerTimetableCodec.decode(
        noisyChat,
        overrideLabel: '室友',
      );
      expect(parsed.label, '室友');
      expect(parsed.slots, hasLength(3));
    });

    test('拒绝空串、错误前缀、损坏 Base64/GZip、超 40 KB 文本及 >128 KB 压缩炸弹', () {
      expect(
        () => PartnerTimetableCodec.decode('   '),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => PartnerTimetableCodec.decode('WRONG-PREFIX:abcdefg'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => PartnerTimetableCodec.decode('AHPU-TT1:a'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => PartnerTimetableCodec.decode('AHPU-TT1:AAAAAAAAAAAA'),
        throwsA(isA<FormatException>()),
      );

      // 超出 40 KB 编码体积上限
      final String oversizedEncoded =
          'AHPU-TT1:${'A' * (PartnerTimetableCodec.maxEncodedLength + 64)}';
      expect(
        () => PartnerTimetableCodec.decode(oversizedEncoded),
        throwsA(
          isA<FormatException>().having(
            (FormatException e) => e.message,
            'message',
            contains('40 KB'),
          ),
        ),
      );

      // 构造高压缩比 zip-bomb（160 KB 重复字符压缩后仅数百字节，必须被 >128 KB 守卫拦截）
      final String bombJson = '{"v":1,"l":"x","t":"2026","s":[],"pad":"'
          '${'A' * (160 * 1024)}"}';
      final List<int> bombCompressed = GZipEncoder().encode(
        utf8.encode(bombJson),
      );
      final String bombToken =
          '${PartnerTimetableCodec.prefix}${base64Url.encode(bombCompressed)}';
      expect(bombToken.length, lessThan(PartnerTimetableCodec.maxEncodedLength));
      expect(
        () => PartnerTimetableCodec.decode(bombToken),
        throwsA(
          isA<FormatException>().having(
            (FormatException e) => e.message,
            'message',
            contains('128 KB'),
          ),
        ),
      );
    });
  });

  group('computeMutualFreeSlots 与 resolvePartnerLiveStatus 排课计算', () {
    test('按早/午/晚正确归并双人共同空闲块并生成贴心建议', () {
      const CourseItem myCourse = CourseItem(
        id: 'm1',
        name: '数据结构',
        slots: <CourseSlot>[
          CourseSlot(dayOfWeek: 1, startNode: 1, endNode: 2, weeks: <int>[2]),
        ],
      );
      const PartnerCourseSlot partnerAfternoon = PartnerCourseSlot(
        name: '操作系统',
        room: '2教305',
        dayOfWeek: 1,
        startNode: 6,
        endNode: 7,
        weeks: <int>[2],
      );

      final List<MutualFreeSlot> free = computeMutualFreeSlots(
        myDay: <ScheduledClass>[
          ScheduledClass(course: myCourse, slot: myCourse.slots.first),
        ],
        partnerDay: const <PartnerCourseSlot>[partnerAfternoon],
      );

      expect(free, hasLength(3));
      expect(free[0].section, '上午');
      expect(free[0].startNode, 3);
      expect(free[0].endNode, 5);
      expect(free[0].timeRange, '09:55-12:20');
      expect(free[0].suggestion, contains('午饭'));

      expect(free[1].section, '下午');
      expect(free[1].startNode, 8);
      expect(free[1].endNode, 9);
      expect(free[1].timeRange, '16:15-17:50');

      expect(free[2].section, '晚上');
      expect(free[2].startNode, 10);
      expect(free[2].endNode, 12);
      expect(free[2].timeRange, '19:00-21:25');
    });

    test('双方全天满课时返回空列表；全天无课时返回早午晚三段共同空闲', () {
      const CourseItem fullDay = CourseItem(
        id: 'full',
        name: '实训',
        slots: <CourseSlot>[
          CourseSlot(dayOfWeek: 2, startNode: 1, endNode: 12, weeks: <int>[2]),
        ],
      );
      expect(
        computeMutualFreeSlots(
          myDay: <ScheduledClass>[
            ScheduledClass(course: fullDay, slot: fullDay.slots.first),
          ],
          partnerDay: const <PartnerCourseSlot>[],
        ),
        isEmpty,
      );

      final List<MutualFreeSlot> allFree = computeMutualFreeSlots(
        myDay: const <ScheduledClass>[],
        partnerDay: const <PartnerCourseSlot>[],
      );
      expect(allFree, hasLength(3));
      expect(allFree.map((MutualFreeSlot s) => s.section).toList(), <String>[
        '上午',
        '下午',
        '晚上',
      ]);
    });

    test('resolvePartnerLiveStatus 准确区分上课中、下节预告与此刻空闲三态', () {
      // 2026-09-07 为 2026-2027-1 第 2 周周一
      final PartnerTimetable partner = PartnerTimetable(
        id: 'p_1',
        label: '对象',
        termCode: '2026-2027-1',
        sharedAt: DateTime(2026, 9, 1),
        slots: const <PartnerCourseSlot>[
          PartnerCourseSlot(
            name: '大学英语',
            room: '2教305',
            dayOfWeek: 1,
            startNode: 3,
            endNode: 4,
            weeks: <int>[2],
          ),
        ],
      );

      // 09:00 -> 下节 09:55 · 大学英语
      final PartnerLiveStatus upcoming = resolvePartnerLiveStatus(
        partner,
        DateTime(2026, 9, 7, 9, 0),
      );
      expect(upcoming.phase, PartnerLiveStatusPhase.upcoming);
      expect(upcoming.summary, contains('下节 09:55'));
      expect(upcoming.summary, contains('大学英语'));

      // 10:15 -> 上课中 · 大学英语 @ 2教305
      final PartnerLiveStatus inClass = resolvePartnerLiveStatus(
        partner,
        DateTime(2026, 9, 7, 10, 15),
      );
      expect(inClass.phase, PartnerLiveStatusPhase.inClass);
      expect(inClass.summary, '上课中 · 大学英语 @ 2教305');

      // 13:00 -> 此刻空闲
      final PartnerLiveStatus free = resolvePartnerLiveStatus(
        partner,
        DateTime(2026, 9, 7, 13, 0),
      );
      expect(free.phase, PartnerLiveStatusPhase.free);
      expect(free.summary, '此刻空闲');
    });
  });

  group('PartnerTimetableStore 多搭子持久化仓库', () {
    test('支持新增、切换、重命名、删除并跨实例通过 HotCache 还原', () async {
      final HotCache cache = HotCache.inMemory();
      final PartnerTimetableStore store = PartnerTimetableStore(cache: cache);
      addTearDown(store.dispose);

      final PartnerTimetable p1 = PartnerTimetable(
        id: 'p1',
        label: '对象',
        termCode: '2026-2027-1',
        sharedAt: DateTime(2026, 9, 7),
        slots: const <PartnerCourseSlot>[
          PartnerCourseSlot(
            name: '线性代数',
            room: '5教201',
            dayOfWeek: 1,
            startNode: 1,
            endNode: 2,
            weeks: <int>[2],
          ),
        ],
      );
      final PartnerTimetable p2 = PartnerTimetable(
        id: 'p2',
        label: '室友',
        termCode: '2026-2027-1',
        sharedAt: DateTime(2026, 9, 7),
        slots: const <PartnerCourseSlot>[],
      );

      await store.addOrUpdatePartner(p1);
      await store.addOrUpdatePartner(p2);
      expect(store.partners, hasLength(2));
      expect(store.activePartner?.id, 'p2');

      await store.selectPartner('p1');
      await store.renamePartner('p1', '自习搭子');
      expect(store.activePartner?.label, '自习搭子');

      // 新建仓库共享同一 HotCache，校验持久化键 timetable/partners 完整恢复
      final PartnerTimetableStore restored = PartnerTimetableStore(
        cache: cache,
      )..hydrateSync();
      addTearDown(restored.dispose);
      expect(restored.partners, hasLength(2));
      expect(restored.activePartner?.id, 'p1');
      expect(restored.activePartner?.label, '自习搭子');

      await restored.removePartner('p1');
      expect(restored.partners, hasLength(1));
      expect(restored.activePartner?.id, 'p2');
    });
  });

  group('Widget 渲染验证：PartnerTimetablePage 与 showTimetableExportSheet', () {
    testWidgets('PartnerTimetablePage 正确使用 PrismPageScaffold、展示实时状态与剪贴板一键导入', (
      WidgetTester tester,
    ) async {
      final HotCache cache = HotCache.inMemory();
      final TimetableSnapshot snap = _buildSampleSnapshot();
      await cache.put('timetable', 'snapshot', snap.toJson());

      final TimetableController ctrl = TimetableController(
        auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
        cache: cache,
      )..hydrateSync();
      addTearDown(ctrl.dispose);

      final PartnerTimetableStore store = PartnerTimetableStore(cache: cache);
      addTearDown(store.dispose);

      final String clipboardToken = PartnerTimetableCodec.encode(
        snap,
        label: '室友小陈',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (
            MethodCall call,
          ) async {
            if (call.method == 'Clipboard.getData') {
              return <String, dynamic>{
                'text': '快导入我的课表：$clipboardToken',
              };
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.light),
          home: PartnerTimetablePage(
            controller: ctrl,
            store: store,
            initialWeek: 2,
            nowOverride: DateTime(2026, 9, 7, 8, 20),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 校验 PrismPageScaffold 防覆盖规范
      final PrismPageScaffold pageScaffold = tester.widget<PrismPageScaffold>(
        find.byType(PrismPageScaffold),
      );
      expect(pageScaffold.skinPage, PrismSkinPage.timetable);
      expect(find.text('双人空课表'), findsOneWidget);
      expect(find.text('和 TA 对照一周共同空闲'), findsOneWidget);

      // 打开分享弹窗并校验二维码渲染
      await tester.tap(find.byTooltip('分享我的课表'));
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsOneWidget);
      final Finder copyTokenBtn = find.text('复制 AHPU-TT1 口令发给 QQ/微信好友');
      expect(copyTokenBtn, findsOneWidget);
      await tester.ensureVisible(copyTokenBtn);
      await tester.tap(copyTokenBtn);
      await tester.pumpAndSettle();

      // 打开导入弹窗，校验剪贴板自动检测横幅并一键导入
      await tester.tap(find.byTooltip('导入 TA 的课表'));
      await tester.pumpAndSettle();
      expect(find.text('检测到剪贴板口令 · 立即导入'), findsOneWidget);
      final Finder quickImportBtn = find.text('一键导入');
      await tester.ensureVisible(quickImportBtn);
      await tester.tap(quickImportBtn);
      await tester.pumpAndSettle();

      // 导入后展示实时状态横幅与共同空闲高亮网格
      expect(store.activePartner?.label, '室友小陈');
      expect(find.textContaining('TA 此刻状态：上课中 · 高等数学'), findsOneWidget);
      expect(find.text('共同空闲'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('showTimetableExportSheet 渲染 RepaintBoundary 海报并响应 4 项开关', (
      WidgetTester tester,
    ) async {
      final HotCache cache = HotCache.inMemory();
      final TimetableSnapshot snap = _buildSampleSnapshot();
      await cache.put('timetable', 'snapshot', snap.toJson());

      final TimetableController ctrl = TimetableController(
        auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
        cache: cache,
      )..hydrateSync();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.light),
          home: PrismPageScaffold(
            skinPage: PrismSkinPage.timetable,
            body: Center(
              child: Builder(
                builder: (BuildContext ctx) => FilledButton(
                  onPressed: () => showTimetableExportSheet(
                    ctx,
                    controller: ctrl,
                    week: 2,
                  ),
                  child: const Text('打开导出'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开导出'));
      await tester.pumpAndSettle();

      expect(find.text('导出高清课表长图'), findsOneWidget);
      expect(find.byType(TimetableExportPosterCard), findsOneWidget);
      expect(find.byType(RepaintBoundary), findsWidgets);
      expect(find.text('第 2 周课表'), findsOneWidget);
      expect(find.text('AHPU Next'), findsOneWidget);
      expect(find.text('导出高清长图并分享'), findsOneWidget);

      // 默认显示任课教师与周末
      expect(find.text('张保密老师'), findsWidgets);
      expect(find.text('六'), findsOneWidget);

      // 切换「显示任课教师」关闭后教师名隐藏
      await tester.tap(find.text('显示任课教师'));
      await tester.pumpAndSettle();
      expect(find.text('张保密老师'), findsNothing);

      // 切换「显示周末」关闭后周六/周日列隐藏
      await tester.tap(find.text('显示周末'));
      await tester.pumpAndSettle();
      expect(find.text('六'), findsNothing);

      // 切换「叠加当前皮肤壁纸」与「紧凑模式」均无异常
      await tester.tap(find.text('叠加当前皮肤壁纸'));
      await tester.tap(find.text('紧凑模式'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });
}
