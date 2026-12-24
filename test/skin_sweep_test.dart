import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ahpu_next/app/pages/diagnostics_page.dart';
import 'package:ahpu_next/app/pages/info_pages.dart';
import 'package:ahpu_next/app/pages/portal_bind_page.dart';
import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/features/bulletin/bulletin_controller.dart';
import 'package:ahpu_next/features/bulletin/bulletin_page.dart';
import 'package:ahpu_next/features/calendar/calendar_page.dart';
import 'package:ahpu_next/features/campus_map/campus_map_page.dart';
import 'package:ahpu_next/features/electricity/electricity_controller.dart';
import 'package:ahpu_next/features/electricity/electricity_page.dart';
import 'package:ahpu_next/features/library/library_controller.dart';
import 'package:ahpu_next/features/library/library_page.dart';
import 'package:ahpu_next/features/timetable/timetable_controller.dart';
import 'package:ahpu_next/features/timetable/timetable_widget_studio_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 1x1 透明 PNG 最小合法字节，供测试安全渲染 `Image.file`。
final Uint8List _kTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

PrismSkinManifest _registerExternalSkinFixture(Directory rootDir) {
  final Directory assetsDir = Directory(
    '${rootDir.path}${Platform.pathSeparator}assets',
  )..createSync(recursive: true);

  for (final String name in const <String>[
    'bg.png',
    'timetable_bg.png',
    'mascot.png',
    'sticker_elec.png',
    'sticker_bulletin.png',
    'sticker_exam.png',
    'header.png',
  ]) {
    File(
      '${assetsDir.path}${Platform.pathSeparator}$name',
    ).writeAsBytesSync(_kTinyPng, flush: true);
  }

  final PrismSkinManifest manifest = PrismSkinManifest(
    schemaVersion: 2,
    id: 'sweep_demo_skin',
    name: '全覆盖回归测试皮肤',
    description: '验证 PrismPageScaffold 与桌面小组件皮肤预览的测试皮肤包',
    author: 'Test',
    customSeedArgb: 0xFF4F8FF7,
    colorStyle: PrismColorStyle.tinted,
    surfaceStyle: PrismSurfaceStyle.outlined,
    cardOpacity: 0.85,
    assets: const PrismSkinAssetSlots(
      globalBackground: 'assets/bg.png',
      timetableBackground: 'assets/timetable_bg.png',
      backgroundScrimAlpha: 0.16,
      homeHeaderArt: 'assets/header.png',
      heroCardMascot: 'assets/mascot.png',
      cardStickers: <String, String>{
        'electricity': 'assets/sticker_elec.png',
        'bulletin': 'assets/sticker_bulletin.png',
        'exam': 'assets/sticker_exam.png',
      },
    ),
    rootDirPath: rootDir.path,
  );
  PrismSkinRegistry.registerExternalSkin(manifest);
  return manifest;
}

ThemeData _buildSkinTheme(PrismThemeConfig cfg) {
  return PrismTheme.build(
    brightness: Brightness.light,
    seedPreset: cfg.seedPreset,
    colorStyle: cfg.colorStyle,
    pureBlackDark: cfg.pureBlackDark,
    surfaceStyle: cfg.surfaceStyle,
    customSeedColor: cfg.customSeedArgb != null
        ? Color(cfg.customSeedArgb!)
        : null,
    skin: PrismSkinRegistry.resolveSkin(cfg),
  );
}

void main() {
  tearDown(() {
    PrismSkinRegistry.clearExternalSkins();
  });

  group('Stage 1.1 PrismPageScaffold full-sweep regression', () {
    testWidgets(
      'migrated feature pages render inside PrismPageScaffold with transparent background and card stickers',
      (WidgetTester tester) async {
        final Directory tmp = Directory.systemTemp.createTempSync(
          'ahpu_skin_sweep_feat_',
        );
        addTearDown(() {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        });
        final PrismSkinManifest skin = _registerExternalSkinFixture(tmp);
        final PrismThemeConfig cfg = const PrismThemeConfig().copyWith(
          activeSkinId: skin.id,
        );
        final ThemeData theme = _buildSkinTheme(cfg);

        // 1. ElectricityPage -> PrismSkinPage.electricity + electricity corner sticker
        final ElectricityController elecCtrl = ElectricityController(
          cache: HotCache.inMemory(),
        );
        addTearDown(elecCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: ElectricityPage(controller: elecCtrl),
          ),
        );
        await tester.pumpAndSettle();

        final PrismPageScaffold elecScaffold = tester.widget<PrismPageScaffold>(
          find.byType(PrismPageScaffold),
        );
        expect(elecScaffold.skinPage, PrismSkinPage.electricity);
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
          Colors.transparent,
        );
        final PrismCard balanceCard = tester.widget<PrismCard>(
          find.byType(PrismCard).first,
        );
        expect(balanceCard.cornerSticker, isNotNull);
        expect(tester.takeException(), isNull);

        // 2. BulletinPage -> PrismSkinPage.home + bulletin corner sticker
        final HotCache bulletinCache = HotCache.inMemory();
        await bulletinCache.put('bulletin', 'items', <Map<String, dynamic>>[
          const BulletinItem(
            title: '关于开展本学期教学安排通知',
            url: 'https://example.org/notice/1',
            source: BulletinSource.jwc,
            date: '2026-12-20',
          ).toJson(),
        ]);
        final BulletinController bulletinCtrl = BulletinController(
          cache: bulletinCache,
        )..hydrateSync();
        addTearDown(bulletinCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: BulletinPage(controller: bulletinCtrl),
          ),
        );
        await tester.pumpAndSettle();

        final PrismPageScaffold bulletinScaffold = tester
            .widget<PrismPageScaffold>(find.byType(PrismPageScaffold));
        expect(bulletinScaffold.skinPage, PrismSkinPage.home);
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
          Colors.transparent,
        );
        final PrismCard firstBulletinCard = tester.widget<PrismCard>(
          find.byType(PrismCard).first,
        );
        expect(firstBulletinCard.cornerSticker, isNotNull);
        expect(tester.takeException(), isNull);

        // 3. CalendarPage -> PrismSkinPage.timetable
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: CalendarPage(
              nowProvider: () => DateTime(2026, 10, 12, 10, 0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<PrismPageScaffold>(find.byType(PrismPageScaffold)).skinPage,
          PrismSkinPage.timetable,
        );
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
          Colors.transparent,
        );
        expect(tester.takeException(), isNull);

        // 4. CampusMapPage -> PrismSkinPage.home
        await tester.pumpWidget(
          MaterialApp(theme: theme, home: const CampusMapPage()),
        );
        await tester.pump();

        expect(
          tester.widget<PrismPageScaffold>(find.byType(PrismPageScaffold)).skinPage,
          PrismSkinPage.home,
        );
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
          Colors.transparent,
        );
        expect(tester.takeException(), isNull);

        // 5. LibraryPage -> PrismSkinPage.study
        final LibraryController libCtrl = LibraryController();
        addTearDown(libCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: LibraryPage(controller: libCtrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<PrismPageScaffold>(find.byType(PrismPageScaffold)).skinPage,
          PrismSkinPage.study,
        );
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
          Colors.transparent,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'migrated app profile pages render inside PrismPageScaffold with active skin',
      (WidgetTester tester) async {
        final Directory tmp = Directory.systemTemp.createTempSync(
          'ahpu_skin_sweep_app_',
        );
        addTearDown(() {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        });
        final PrismSkinManifest skin = _registerExternalSkinFixture(tmp);
        final PrismThemeConfig cfg = const PrismThemeConfig().copyWith(
          activeSkinId: skin.id,
        );
        final ThemeData theme = _buildSkinTheme(cfg);

        // 1. DiagnosticsPage -> PrismSkinPage.profile
        await tester.pumpWidget(
          MaterialApp(theme: theme, home: const DiagnosticsPage()),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<PrismPageScaffold>(find.byType(PrismPageScaffold)).skinPage,
          PrismSkinPage.profile,
        );
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
          Colors.transparent,
        );
        expect(tester.takeException(), isNull);

        // 2. AboutPage -> PrismSkinPage.profile
        await tester.pumpWidget(
          MaterialApp(theme: theme, home: const AboutPage()),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<PrismPageScaffold>(find.byType(PrismPageScaffold)).skinPage,
          PrismSkinPage.profile,
        );
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
          Colors.transparent,
        );
        expect(tester.takeException(), isNull);

        // 3. PortalBindPage -> PrismSkinPage.profile
        final AhpuAuthEngine auth = AhpuAuthEngine(
          vault: SecureVault.inMemory(),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: PortalBindPage(authEngine: auth),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<PrismPageScaffold>(find.byType(PrismPageScaffold)).skinPage,
          PrismSkinPage.profile,
        );
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
          Colors.transparent,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Stage 1.2 TimetableWidgetSettingsPage skin preview overlay', () {
    testWidgets(
      'overlays active external skin wallpaper, scrim and mascot across 4 sizes and respects syncWidgetTheme toggle',
      (WidgetTester tester) async {
        final Directory tmp = Directory.systemTemp.createTempSync(
          'ahpu_skin_sweep_widget_',
        );
        addTearDown(() {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        });
        final PrismSkinManifest skin = _registerExternalSkinFixture(tmp);
        final PrismThemeController themeCtrl = PrismThemeController();
        addTearDown(themeCtrl.dispose);
        themeCtrl.applySkinPack(skin);

        final HotCache cache = HotCache.inMemory();
        final AhpuAuthEngine auth = AhpuAuthEngine(
          vault: SecureVault.inMemory(),
        );
        final TimetableController ttCtrl = TimetableController(
          auth: auth,
          cache: cache,
        );
        addTearDown(ttCtrl.dispose);

        await tester.pumpWidget(
          ListenableBuilder(
            listenable: themeCtrl,
            builder: (BuildContext context, _) {
              return MaterialApp(
                theme: _buildSkinTheme(themeCtrl.config),
                home: TimetableWidgetSettingsPage(
                  controller: ttCtrl,
                  themeController: themeCtrl,
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<PrismPageScaffold>(find.byType(PrismPageScaffold)).skinPage,
          PrismSkinPage.timetable,
        );
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
          Colors.transparent,
        );

        // 4 种尺寸下均应叠加外部皮肤壁纸、蒙层与右下角贴纸且无异常
        for (final String sizeLabel in const <String>[
          '2×2',
          '4×2',
          '4×4',
          '4×6',
        ]) {
          await tester.tap(find.text(sizeLabel));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey<String>('widget_preview_skin_bg')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('widget_preview_skin_scrim')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('widget_preview_skin_sticker')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }

        // 关闭小组件主题同步后，外部皮肤叠加层应平滑移除
        themeCtrl.setSyncWidgetTheme(false);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('widget_preview_skin_bg')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('widget_preview_skin_scrim')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('widget_preview_skin_sticker')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
