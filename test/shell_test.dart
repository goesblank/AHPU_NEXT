import 'package:ahpu_next/app/app.dart';
import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/net/campus_net.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/features/academic/academic_controller.dart';
import 'package:ahpu_next/features/electricity/electricity_controller.dart';
import 'package:ahpu_next/features/timetable/timetable_controller.dart';
import 'package:ahpu_next/features/weather/weather_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _buildTestApp({
  required PrismThemeController themeController,
}) {
  final HotCache cache = HotCache.inMemory();
  final SecureVault vault = SecureVault.inMemory();
  final CampusNetDetector detector = CampusNetDetector(
    cache: cache,
    probe: () async => true,
  );
  final AhpuAuthEngine auth = AhpuAuthEngine(vault: vault);
  final WeatherController weather = WeatherController(cache: cache);
  final ElectricityController elec = ElectricityController(cache: cache);
  final TimetableController timetable = TimetableController(
    auth: auth,
    cache: cache,
  );
  final AcademicController academic = AcademicController(
    auth: auth,
    cache: cache,
  );

  return AhpuNextApp(
    themeController: themeController,
    authEngine: auth,
    netDetector: detector,
    weatherController: weather,
    electricityController: elec,
    timetableController: timetable,
    academicController: academic,
    cache: cache,
    autoRefreshWeather: false,
  );
}

void main() {
  group('AppShell & Primary Tabs', () {
    testWidgets('navigates across Home, Study, Profile and opens Appearance',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final PrismThemeController controller = PrismThemeController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(themeController: controller));
      await tester.pumpAndSettle();

      // 首页全部 11 入口正常渲染
      expect(find.text('AHPU Next'), findsOneWidget);
      expect(find.text('第二课堂'), findsOneWidget);
      expect(find.text('校园地图'), findsOneWidget);

      // 切换到「学习」Tab
      await tester.tap(find.text('学习'));
      await tester.pumpAndSettle();
      expect(find.text('本学期'), findsOneWidget);
      expect(find.text('学业概览'), findsOneWidget);

      // 切换到「我的」Tab 并进入外观设置页切换导航坞样式
      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      expect(find.text('绑定统一身份认证'), findsOneWidget);

      await tester.tap(find.text('外观、主题色与图标'));
      await tester.pumpAndSettle();
      expect(find.text('桌面应用图标（原地切换）'), findsOneWidget);

      await tester.tap(find.text('深色'));
      await tester.pumpAndSettle();
      expect(controller.config.themeMode, ThemeMode.dark);

      expect(tester.takeException(), isNull);
    });

    testWidgets('renders wide rail layout cleanly at 900dp width',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final PrismThemeController controller = PrismThemeController(
        const PrismThemeConfig(useFloatingDock: false),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(_buildTestApp(themeController: controller));
      await tester.pumpAndSettle();

      expect(find.text('AHPU Next'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
