import 'package:ahpu_next/app/widget_sync.dart';
import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/native/native_bridge.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/features/timetable/timetable_controller.dart';
import 'package:ahpu_next/features/timetable/timetable_live_update_page.dart';
import 'package:ahpu_next/features/timetable/timetable_models.dart';
import 'package:ahpu_next/features/weather/weather_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel nativeChannel = MethodChannel(
    'com.goesblank.ahpu_next/native',
  );

  group('TimetableSettings 实况胶囊 v2 字段与向后兼容', () {
    test('默认值、三模式序列化与非法值归一化', () {
      const TimetableSettings defaults = TimetableSettings();
      expect(defaults.liveChipDisplayMode, TimetableSettings.liveChipSmart);
      expect(defaults.liveChipDisplayModeLabel, '智能');
      expect(defaults.liveShowNextClassHint, isTrue);
      expect(defaults.liveElectricityQuietNight, isTrue);

      final TimetableSettings updated = defaults.copyWith(
        liveUpdatesEnabled: true,
        liveChipDisplayMode: TimetableSettings.liveChipRoomTime,
        liveShowNextClassHint: false,
        liveElectricityQuietNight: false,
      );
      expect(updated.liveChipDisplayModeLabel, '教室时间');

      final TimetableSettings restored = TimetableSettings.fromJson(
        updated.toJson(),
      );
      expect(restored.liveChipDisplayMode, TimetableSettings.liveChipRoomTime);
      expect(restored.liveShowNextClassHint, isFalse);
      expect(restored.liveElectricityQuietNight, isFalse);

      final TimetableSettings countdown = defaults.copyWith(
        liveChipDisplayMode: TimetableSettings.liveChipCountdown,
      );
      expect(countdown.liveChipDisplayModeLabel, '倒计时');

      // 历史 JSON 缺失新增字段时平滑回落默认值；非法模式回落 smart
      final TimetableSettings fromLegacy = TimetableSettings.fromJson(
        const <String, dynamic>{
          'liveUpdatesEnabled': true,
          'liveUpdatesLeadMinutes': 15,
        },
      );
      expect(fromLegacy.liveUpdatesEnabled, isTrue);
      expect(fromLegacy.liveChipDisplayMode, TimetableSettings.liveChipSmart);
      expect(fromLegacy.liveShowNextClassHint, isTrue);
      expect(fromLegacy.liveElectricityQuietNight, isTrue);

      final TimetableSettings fromUnknownMode = TimetableSettings.fromJson(
        const <String, dynamic>{'liveChipDisplayMode': 'unknown_mode'},
      );
      expect(
        fromUnknownMode.liveChipDisplayMode,
        TimetableSettings.liveChipSmart,
      );
    });
  });

  group('buildWidgetSyncPayload 7 天离线窗口与节假日调课映射', () {
    test('生成未来 7 天 upcomingDays（含整天调课与考试）及 weekDays.isoDate，并转发 3 项实况配置', () async {
      final HotCache cache = HotCache.inMemory();
      // 2026-09-07 为 2026-2027-1 第 2 周周一
      final TimetableSnapshot snapshot = TimetableSnapshot(
        termCode: '2026-2027-1',
        courses: const <CourseItem>[
          CourseItem(
            id: 'c_mon',
            name: '高等数学 A',
            slots: <CourseSlot>[
              CourseSlot(
                dayOfWeek: 1,
                startNode: 1,
                endNode: 2,
                weeks: <int>[2],
                teacher: '张老师',
                room: '2教305',
              ),
            ],
          ),
          CourseItem(
            id: 'c_wed',
            name: '数据结构与算法',
            slots: <CourseSlot>[
              CourseSlot(
                dayOfWeek: 3,
                startNode: 3,
                endNode: 4,
                weeks: <int>[2],
                teacher: '李老师',
                room: 'C座204',
              ),
            ],
          ),
        ],
        exams: <ExamItem>[
          ExamItem(
            id: 'ex_fri',
            courseName: '离散数学',
            date: DateTime(2026, 9, 11),
            timeRange: '09:00-11:00',
            room: '5教201',
            seat: '12',
          ),
        ],
        unscheduledExams: const <UnscheduledExam>[],
        fetchedAt: DateTime(2026, 9, 7, 7, 30),
      );
      await cache.put('timetable', 'snapshot', snapshot.toJson());

      final TimetableController tt = TimetableController(
        auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
        cache: cache,
      )..hydrateSync();
      // 模拟放假调休：将周三 (2026-09-09) 全部课程调至周六 (2026-09-12)
      await tt.addDaySwap(
        fromDate: DateTime(2026, 9, 9),
        toDate: DateTime(2026, 9, 12),
        note: '调休演练',
      );
      await tt.updateSettings(
        tt.settings.copyWith(
          liveUpdatesEnabled: true,
          liveChipDisplayMode: TimetableSettings.liveChipCountdown,
          liveShowNextClassHint: false,
          liveElectricityQuietNight: false,
        ),
      );

      final WeatherController weather = WeatherController(cache: cache);
      final Map<String, dynamic> payload = buildWidgetSyncPayload(
        timetable: tt,
        weather: weather,
        themeConfig: const PrismThemeConfig(),
        now: DateTime(2026, 9, 7, 10, 0),
      );

      // 校验 weekDays 均携带精确 isoDate
      final List<dynamic> weekDays = payload['weekDays'] as List<dynamic>;
      expect(weekDays, hasLength(7));
      expect((weekDays.first as Map<String, dynamic>)['isoDate'], '2026-09-07');
      expect((weekDays.last as Map<String, dynamic>)['isoDate'], '2026-09-13');

      // 校验 7 天离线窗口 upcomingDays
      final List<dynamic> upcoming = payload['upcomingDays'] as List<dynamic>;
      expect(upcoming, hasLength(7));

      final Map<String, dynamic> day0 = upcoming[0] as Map<String, dynamic>;
      expect(day0['isoDate'], '2026-09-07');
      expect(day0['isToday'], isTrue);
      expect(day0['dayOfWeek'], 1);
      expect((day0['courses'] as List<dynamic>), hasLength(1));
      expect(
        ((day0['courses'] as List<dynamic>).first
            as Map<String, dynamic>)['name'],
        '高等数学 A',
      );

      // 周三被调走，当天应为 0 节课
      final Map<String, dynamic> day2 = upcoming[2] as Map<String, dynamic>;
      expect(day2['isoDate'], '2026-09-09');
      expect(day2['isToday'], isFalse);
      expect((day2['courses'] as List<dynamic>), isEmpty);

      // 周五携带考试
      final Map<String, dynamic> day4 = upcoming[4] as Map<String, dynamic>;
      expect(day4['isoDate'], '2026-09-11');
      expect((day4['exams'] as List<dynamic>), hasLength(1));
      expect(
        ((day4['exams'] as List<dynamic>).first
            as Map<String, dynamic>)['courseName'],
        '离散数学',
      );

      // 周六承接周三调休课程
      final Map<String, dynamic> day5 = upcoming[5] as Map<String, dynamic>;
      expect(day5['isoDate'], '2026-09-12');
      expect((day5['courses'] as List<dynamic>), hasLength(1));
      expect(
        ((day5['courses'] as List<dynamic>).first
            as Map<String, dynamic>)['name'],
        '数据结构与算法',
      );

      // 校验 3 项新增 prefs 字段透传
      final Map<String, dynamic> prefs =
          payload['prefs'] as Map<String, dynamic>;
      expect(prefs['liveChipDisplayMode'], TimetableSettings.liveChipCountdown);
      expect(prefs['liveShowNextClassHint'], isFalse);
      expect(prefs['liveElectricityQuietNight'], isFalse);
    });
  });

  group('LiveUpdateStatus 与 NativeBridge 契约', () {
    test('LiveUpdateStatus.fromMap 完整解析与无平台通道优雅降级', () async {
      final LiveUpdateStatus parsed = LiveUpdateStatus.fromMap(
        const <Object?, Object?>{
          'status': 'dismissed',
          'enabled': true,
          'activeKind': 'class_ongoing',
          'activeTitle': '上课中 · 高等数学 A',
          'activeChip': '剩18分',
          'dismissed': true,
          'previewActive': false,
          'nextTickEpochMs': 1790000000000,
          'nextTriggerText': '今日 13:40 · 数据结构',
          'hasPayload': true,
          'sdkInt': 36,
          'notificationsEnabled': true,
          'supportsPromoted': true,
          'canPostPromoted': false,
          'canScheduleExactAlarms': false,
        },
      );
      expect(parsed.status, 'dismissed');
      expect(parsed.enabled, isTrue);
      expect(parsed.activeKind, 'class_ongoing');
      expect(parsed.activeTitle, '上课中 · 高等数学 A');
      expect(parsed.dismissed, isTrue);
      expect(parsed.nextTickEpochMs, 1790000000000);
      expect(parsed.nextTriggerText, '今日 13:40 · 数据结构');
      expect(parsed.sdkInt, 36);
      expect(parsed.supportsPromoted, isTrue);
      expect(parsed.canPostPromoted, isFalse);
      expect(parsed.canScheduleExactAlarms, isFalse);

      // 无平台通道时优雅降级
      final LiveUpdateStatus fallbackStatus = await NativeBridge.instance
          .getLiveUpdateStatus();
      expect(fallbackStatus.status, 'idle');
      expect(await NativeBridge.instance.openExactAlarmSettings(), isFalse);
      expect(
        await NativeBridge.instance.previewLiveUpdate(useRealSchedule: true),
        isFalse,
      );
    });

    test('NativeBridge 准确调用新增加的原生方法通道与参数', () async {
      final List<MethodCall> calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, (MethodCall call) async {
            calls.add(call);
            switch (call.method) {
              case 'getLiveUpdateStatus':
                return <String, Object?>{
                  'status': 'active',
                  'enabled': true,
                  'activeTitle': '上课中 · 高等数学 A',
                  'nextTriggerText': '下次自动刷新 09:30',
                  'notificationsEnabled': true,
                  'supportsPromoted': true,
                  'canPostPromoted': true,
                  'canScheduleExactAlarms': true,
                };
              case 'restoreLiveUpdate':
                return <String, Object?>{
                  'status': 'active',
                  'enabled': true,
                  'dismissed': false,
                };
              case 'openExactAlarmSettings':
                return true;
              case 'previewLiveUpdate':
                return true;
              default:
                return null;
            }
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(nativeChannel, null);
      });

      final LiveUpdateStatus st = await NativeBridge.instance
          .getLiveUpdateStatus();
      expect(st.status, 'active');
      expect(st.nextTriggerText, '下次自动刷新 09:30');

      final LiveUpdateStatus restored = await NativeBridge.instance
          .restoreLiveUpdate();
      expect(restored.dismissed, isFalse);

      expect(await NativeBridge.instance.openExactAlarmSettings(), isTrue);
      expect(
        await NativeBridge.instance.previewLiveUpdate(
          scenario: 'class_upcoming',
          useRealSchedule: true,
        ),
        isTrue,
      );

      final MethodCall previewCall = calls.firstWhere(
        (MethodCall c) => c.method == 'previewLiveUpdate',
      );
      final Map<Object?, Object?> args =
          previewCall.arguments as Map<Object?, Object?>;
      expect(args['scenario'], 'class_upcoming');
      expect(args['useRealSchedule'], isTrue);
    });
  });

  group('TimetableLiveUpdateSettingsPage 控制中心与皮肤头像预览', () {
    testWidgets('展示运行态状态卡、三项权限胶囊、3 项新增开关、真实下节课试发与皮肤圆形头像', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final List<MethodCall> recordedCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(nativeChannel, (MethodCall call) async {
            recordedCalls.add(call);
            switch (call.method) {
              case 'getLiveUpdateCapability':
                return <String, Object?>{
                  'sdkInt': 36,
                  'supportsPromoted': true,
                  'canPostPromoted': true,
                  'notificationsEnabled': true,
                  'canScheduleExactAlarms': false,
                };
              case 'getLiveUpdateStatus':
                return <String, Object?>{
                  'status': 'dismissed',
                  'enabled': true,
                  'activeKind': 'class_ongoing',
                  'activeTitle': '上课中 · 大学物理',
                  'dismissed': true,
                  'nextTriggerText': '今日 14:10 · 线性代数',
                  'notificationsEnabled': true,
                  'supportsPromoted': true,
                  'canPostPromoted': true,
                  'canScheduleExactAlarms': false,
                };
              case 'restoreLiveUpdate':
                return <String, Object?>{
                  'status': 'active',
                  'enabled': true,
                  'activeTitle': '上课中 · 大学物理',
                  'dismissed': false,
                  'nextTriggerText': '下次自动刷新 09:30',
                };
              case 'requestNotificationPermission':
              case 'openExactAlarmSettings':
              case 'previewLiveUpdate':
                return true;
              default:
                return null;
            }
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(nativeChannel, null);
      });

      final TimetableController tt = TimetableController(
        auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
        cache: HotCache.inMemory(),
      );
      await tt.updateSettings(tt.settings.copyWith(liveUpdatesEnabled: true));

      final PrismThemeSkin mockSkin = PrismThemeSkin(
        progressThumbBuilder: (BuildContext ctx) =>
            const Icon(Icons.pets_rounded, size: 20),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.light, skin: mockSkin),
          home: TimetableLiveUpdateSettingsPage(
            controller: tt,
            electricityBalanceYuan: 12.5,
            electricityBuildingName: '梦溪7-1栋',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 顶部运行态状态卡与三项标准权限健康胶囊
      expect(find.text('已手动收起'), findsOneWidget);
      expect(find.text('恢复实况 / 立即同步'), findsOneWidget);
      expect(find.text('通知权限'), findsOneWidget);
      expect(find.text('Android 16 实况权限'), findsOneWidget);
      expect(find.text('准时闹钟权限'), findsOneWidget);

      // 点击「准时闹钟权限」跳转系统闹钟设置
      await tester.tap(find.text('准时闹钟权限'));
      await tester.pumpAndSettle();
      expect(
        recordedCalls.any((MethodCall c) => c.method == 'openExactAlarmSettings'),
        isTrue,
      );

      // 点击「恢复实况 / 立即同步」恢复运行态
      await tester.tap(find.text('恢复实况 / 立即同步'));
      await tester.pumpAndSettle();
      expect(
        recordedCalls.any((MethodCall c) => c.method == 'restoreLiveUpdate'),
        isTrue,
      );
      expect(find.text('运行中'), findsOneWidget);
      // 等待提示条退场，避免遮挡下方试发按钮
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 2. 预览卡呈现外置皮肤圆形头像、语义 subText、下节预告与真实下节课试发按钮
      expect(find.byKey(const Key('live_preview_skin_avatar')), findsOneWidget);
      expect(find.text('下课倒计时 · 24:00'), findsOneWidget);
      expect(
        find.text('第 1-2 节 · 08:00-09:40 · 2教305 · 下节 10:00 3教201'),
        findsOneWidget,
      );
      expect(find.text('用我的真实下节课试发 30 秒'), findsOneWidget);

      await tester.ensureVisible(find.text('用我的真实下节课试发 30 秒'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('用我的真实下节课试发 30 秒'));
      await tester.pumpAndSettle();
      expect(
        recordedCalls.any(
          (MethodCall c) =>
              c.method == 'previewLiveUpdate' &&
              (c.arguments as Map<Object?, Object?>)['useRealSchedule'] == true,
        ),
        isTrue,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 3. 滚动验证 3 项新增配置开关（胶囊短文案模式 / 课中下节预告 / 低电费夜间免打扰）
      await tester.scrollUntilVisible(
        find.text('教室时间'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('智能'), findsOneWidget);
      expect(find.text('倒计时'), findsOneWidget);
      expect(find.text('教室时间'), findsOneWidget);

      await tester.tap(find.text('教室时间'));
      await tester.pumpAndSettle();
      expect(
        tt.settings.liveChipDisplayMode,
        TimetableSettings.liveChipRoomTime,
      );

      await tester.scrollUntilVisible(
        find.text('课中显示下节预告'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('课中显示下节预告'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text('课中显示下节预告'),
            matching: find.byType(Row),
          ),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();
      expect(tt.settings.liveShowNextClassHint, isFalse);

      await tester.scrollUntilVisible(
        find.text('低电费夜间免打扰 (22:30–07:30)'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('低电费夜间免打扰 (22:30–07:30)'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text('低电费夜间免打扰 (22:30–07:30)'),
            matching: find.byType(Row),
          ),
          matching: find.byType(Switch),
        ),
      );
      await tester.pumpAndSettle();
      expect(tt.settings.liveElectricityQuietNight, isFalse);

      expect(tester.takeException(), isNull);
    });
  });
}
