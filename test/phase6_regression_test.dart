import 'dart:convert';

import 'package:ahpu_next/app/app.dart';
import 'package:ahpu_next/app/widget_sync.dart';
import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/net/campus_net.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/features/academic/academic_controller.dart';
import 'package:ahpu_next/features/bulletin/bulletin_controller.dart';
import 'package:ahpu_next/features/calendar/calendar_page.dart';
import 'package:ahpu_next/features/electricity/electricity_controller.dart';
import 'package:ahpu_next/features/library/library_controller.dart';
import 'package:ahpu_next/features/second_class/second_class_controller.dart';
import 'package:ahpu_next/features/second_class/second_class_page.dart';
import 'package:ahpu_next/features/timetable/timetable_controller.dart';
import 'package:ahpu_next/features/timetable/timetable_models.dart';
import 'package:ahpu_next/features/timetable/timetable_page.dart';
import 'package:ahpu_next/features/weather/weather_controller.dart';
import 'package:ahpu_next/features/weather/weather_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('桌面小组件同步载荷（WidgetSyncPayload）', () {
    test('生成今明双栏、本周课表与异常降水出行提示，且遵守天气总开关', () async {
      final HotCache cache = HotCache.inMemory();
      final SecureVault vault = SecureVault.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: vault);
      // 2026-09-07 为 2026-2027-1 第 2 周周一
      final DateTime monday = DateTime(2026, 9, 7, 7, 30);
      final TimetableController timetable = TimetableController(
        auth: auth,
        cache: cache,
      );
      await timetable.addManualCourse(
        const CourseItem(
          id: 'c1',
          name: '高等数学',
          isManual: true,
          slots: <CourseSlot>[
            CourseSlot(
              dayOfWeek: 1,
              startNode: 1,
              endNode: 2,
              weeks: <int>[2],
              teacher: '王老师',
              room: '5教201',
            ),
          ],
        ),
      );
      await timetable.addManualCourse(
        const CourseItem(
          id: 'c2',
          name: '大学物理',
          isManual: true,
          slots: <CourseSlot>[
            CourseSlot(
              dayOfWeek: 2,
              startNode: 3,
              endNode: 4,
              weeks: <int>[2],
              teacher: '李老师',
              room: '6教105',
            ),
          ],
        ),
      );

      final CampusWeatherSnapshot rainSnap = CampusWeatherSnapshot(
        campus: CampusZone.main,
        fetchedAt: monday,
        currentTempC: 19.4,
        apparentTempC: 18.8,
        currentWeatherCode: 61,
        currentWindSpeedKmh: 12,
        hourly: <HourlyWeather>[
          HourlyWeather(
            time: DateTime(2026, 9, 7, 8, 0),
            temperatureC: 19,
            precipitationProbability: 75,
            precipitationMm: 1.5,
            weatherCode: 61,
            windSpeedKmh: 12,
          ),
        ],
        daily: const <DailyWeather>[],
      );
      await cache.put('weather', 'snap_main', rainSnap.toJson());
      final WeatherController weather = WeatherController(cache: cache)
        ..hydrateSync();

      final String raw = encodeWidgetSyncPayload(
        timetable: timetable,
        weather: weather,
        themeConfig: const PrismThemeConfig(
          seedPreset: PrismSeedPreset.bambooTeal,
        ),
        now: monday,
      );
      final Map<String, dynamic> decoded =
          jsonDecode(raw) as Map<String, dynamic>;

      expect(decoded['week'], 2);
      expect(decoded['payloadDate'], '2026-09-07');
      expect(decoded['tomorrowDate'], '2026-09-08');
      expect(decoded['tomorrowHasEarlyEight'], isFalse);
      expect(
        decoded['accentArgb'],
        PrismSeedPreset.bambooTeal.seedColor.toARGB32(),
      );

      final List<dynamic> todayList = decoded['today'] as List<dynamic>;
      expect(todayList, hasLength(1));
      final Map<String, dynamic> firstToday =
          todayList.first as Map<String, dynamic>;
      expect(firstToday['name'], '高等数学');
      expect(firstToday['teacher'], '王老师');
      expect(firstToday['timeRange'], '08:00-09:35');
      expect(firstToday['startMinutes'], 8 * 60);
      expect(firstToday['endMinutes'], 9 * 60 + 35);
      expect(firstToday['endTime'], '09:35');

      final List<dynamic> tomorrowList = decoded['tomorrow'] as List<dynamic>;
      expect(tomorrowList, hasLength(1));
      expect((tomorrowList.first as Map<String, dynamic>)['name'], '大学物理');

      final Map<String, dynamic> weatherJson =
          decoded['weather'] as Map<String, dynamic>;
      expect(weatherJson['enabled'], isTrue);
      expect(weatherJson['tempText'], '19°');
      expect('${weatherJson['tip']}', contains('带伞'));

      // 关闭天气总开关后，小组件不再携带天气角标与出行提示
      await weather.setEnabled(false);
      final Map<String, dynamic> disabledPayload = buildWidgetSyncPayload(
        timetable: timetable,
        weather: weather,
        themeConfig: const PrismThemeConfig(),
        now: monday,
      );
      final Map<String, dynamic> disabledWeather =
          disabledPayload['weather'] as Map<String, dynamic>;
      expect(disabledWeather['enabled'], isFalse);
      expect(disabledWeather['tip'], isEmpty);
    });
  });

  group('窄屏深色大字号防溢出回归测试', () {
    testWidgets('320dp 窄屏 + 深色主题 + 1.3x 字号主壳三标签无溢出', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final HotCache cache = HotCache.inMemory();
      final SecureVault vault = SecureVault.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: vault);
      final CampusNetDetector detector = CampusNetDetector(
        cache: cache,
        probe: () async => true,
      );
      final PrismThemeController themeCtrl = PrismThemeController(
        const PrismThemeConfig(
          themeMode: ThemeMode.dark,
          colorStyle: PrismColorStyle.tinted,
        ),
      );
      addTearDown(themeCtrl.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 680),
            textScaler: TextScaler.linear(1.3),
          ),
          child: AhpuNextApp(
            cache: cache,
            themeController: themeCtrl,
            authEngine: auth,
            netDetector: detector,
            weatherController: WeatherController(cache: cache),
            electricityController: ElectricityController(cache: cache),
            timetableController: TimetableController(auth: auth, cache: cache),
            academicController: AcademicController(auth: auth, cache: cache),
            secondClassController: SecondClassController(
              auth: auth,
              cache: cache,
            ),
            bulletinController: BulletinController(cache: cache),
            libraryController: LibraryController(),
            autoRefreshWeather: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.school_outlined));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.person_outline_rounded).last);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });

    testWidgets('核心功能页（课表 / 第二课堂 / 校历）窄屏无渲染异常', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final HotCache cache = HotCache.inMemory();
      final SecureVault vault = SecureVault.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: vault);
      final TimetableController timetable = TimetableController(
        auth: auth,
        cache: cache,
      );
      final SecondClassController scCtrl = SecondClassController(
        auth: auth,
        cache: cache,
      );

      for (final Widget page in <Widget>[
        TimetablePage(controller: timetable),
        SecondClassPage(controller: scCtrl),
        const CalendarPage(),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: PrismTheme.build(brightness: Brightness.dark),
            home: page,
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);
      }
    });
  });
}
