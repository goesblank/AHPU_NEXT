import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ahpu_next/app/pages/appearance_page.dart';
import 'package:ahpu_next/app/pages/skin_diy_page.dart';
import 'package:ahpu_next/app/shell/app_shell.dart';
import 'package:ahpu_next/app/widget_sync.dart';
import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/features/timetable/timetable_controller.dart';
import 'package:ahpu_next/features/weather/weather_controller.dart';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 1x1 透明 PNG 最小合法字节，供测试安全渲染 `Image.file`。
final Uint8List _kTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

File _writeTestSkinArchive(
  Directory dir, {
  String fileName = 'demo.ahputheme',
  Map<String, Object?>? manifestOverride,
  Map<String, List<int>> extraFiles = const <String, List<int>>{},
  bool includeManifest = true,
}) {
  final Archive archive = Archive();
  if (includeManifest) {
    final Map<String, Object?> manifest =
        manifestOverride ??
        <String, Object?>{
          'schemaVersion': 2,
          'id': 'demo_mascot',
          'name': '示范角色皮肤',
          'description': '全覆盖测试皮肤包',
          'author': 'Test',
          'customSeedArgb': 0xFF5BA8F7,
          'colorStyle': 'tinted',
          'preferredMode': 'light',
          'surfaceStyle': 'outlined',
          'cardOpacity': 0.84,
          'dockEarStyle': 'cat',
          'headerGreeting': '今天也要加油上课哦~',
          'emptyNoClassText': '今天没课啦，好好休息！',
          'assets': <String, Object?>{
            'coverImage': 'assets/cover.png',
            'globalBackground': 'assets/bg.png',
            'backgroundScrimAlpha': 0.12,
            'homeHeaderArt': 'assets/header.png',
            'heroCardMascot': 'assets/mascot.png',
            'progressThumbArt': 'assets/thumb.png',
            'navIcons': <String, Object?>{
              'home': <String, String>{
                'idleAsset': 'assets/nav_home.png',
                'activeAsset': 'assets/nav_home.png',
              },
              'study': <String, String>{
                'idleAsset': 'assets/nav_study.png',
                'activeAsset': 'assets/nav_study.png',
              },
              'profile': <String, String>{
                'idleAsset': 'assets/nav_profile.png',
                'activeAsset': 'assets/nav_profile.png',
              },
            },
            'cardStickers': <String, String>{
              'electricity': 'assets/sticker_elec.png',
              'exam': 'assets/sticker_exam.png',
            },
            'emptyStateArts': <String, String>{
              'noClassToday': 'assets/empty.png',
            },
          },
        };
    final List<int> mBytes = utf8.encode(jsonEncode(manifest));
    archive.addFile(ArchiveFile('manifest.json', mBytes.length, mBytes));
  }

  final List<String> defaultPngs = <String>[
    'assets/cover.png',
    'assets/bg.png',
    'assets/header.png',
    'assets/mascot.png',
    'assets/thumb.png',
    'assets/nav_home.png',
    'assets/nav_study.png',
    'assets/nav_profile.png',
    'assets/sticker_elec.png',
    'assets/sticker_exam.png',
    'assets/empty.png',
  ];
  for (final String p in defaultPngs) {
    archive.addFile(ArchiveFile(p, _kTinyPng.length, _kTinyPng));
  }
  for (final MapEntry<String, List<int>> e in extraFiles.entries) {
    archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
  }

  final File out = File('${dir.path}${Platform.pathSeparator}$fileName');
  out.writeAsBytesSync(ZipEncoder().encode(archive), flush: true);
  return out;
}

void main() {
  tearDown(() {
    PrismSkinRegistry.clearExternalSkins();
  });

  group('PrismSkinStore archive lifecycle & security', () {
    test(
      'inspect -> import -> reload -> resolveSkin -> export -> delete works end-to-end',
      () async {
        final Directory tmp = await Directory.systemTemp.createTemp(
          'ahpu_skin_store_',
        );
        addTearDown(() => tmp.delete(recursive: true));

        final Directory storeRoot = Directory(
          '${tmp.path}${Platform.pathSeparator}installed',
        );
        final PrismSkinStore store = PrismSkinStore(rootDirOverride: storeRoot);
        final File zipFile = _writeTestSkinArchive(tmp);

        final PrismSkinArchivePreview preview = await store.inspectArchive(
          zipFile.path,
        );
        expect(preview.manifest.id, 'demo_mascot');
        expect(preview.manifest.name, '示范角色皮肤');
        expect(preview.manifest.dockEarStyle, PrismDockEarStyle.cat);
        expect(preview.activeSlotCount, 7);
        expect(preview.coverBytes, isNotNull);
        expect(preview.alreadyInstalled, isFalse);

        final PrismSkinManifest installed = await store.importArchive(
          zipFile.path,
        );
        expect(installed.isExternal, isTrue);
        expect(PrismSkinRegistry.byId('demo_mascot'), isNotNull);

        // 模拟冷启动清空内存注册表后重新从磁盘加载
        PrismSkinRegistry.clearExternalSkins();
        final List<PrismSkinManifest> reloaded = await store
            .loadInstalledSkins();
        expect(reloaded.length, 1);
        expect(reloaded.first.id, 'demo_mascot');

        final PrismThemeConfig cfg = const PrismThemeConfig().copyWith(
          activeSkinId: 'demo_mascot',
        );
        final PrismThemeSkin resolved = PrismSkinRegistry.resolveSkin(cfg);
        expect(resolved.dockEarStyle, PrismDockEarStyle.cat);
        expect(resolved.headerGreeting, '今天也要加油上课哦~');
        expect(resolved.emptyNoClassText, '今天没课啦，好好休息！');
        expect(resolved.pageBackgroundBuilder, isNotNull);
        expect(resolved.headerDecorationBuilder, isNotNull);
        expect(resolved.heroCardMascotBuilder, isNotNull);
        expect(resolved.cardStickerBuilder, isNotNull);
        expect(resolved.navIconBuilder, isNotNull);
        expect(resolved.progressThumbBuilder, isNotNull);
        expect(resolved.emptyStateArtBuilder, isNotNull);

        // 导出打包可再次通过预检
        final File exported = await store.exportSkinArchive(
          'demo_mascot',
          outputDirOverride: tmp,
        );
        expect(await exported.exists(), isTrue);
        final PrismSkinArchivePreview rePreview = await store.inspectArchive(
          exported.path,
        );
        expect(rePreview.alreadyInstalled, isTrue);
        expect(rePreview.manifest.id, 'demo_mascot');

        // 卸载清理磁盘与注册表
        await store.deleteSkin('demo_mascot');
        expect(PrismSkinRegistry.byId('demo_mascot'), isNull);
        expect(
          await Directory(
            '${storeRoot.path}${Platform.pathSeparator}demo_mascot',
          ).exists(),
          isFalse,
        );
      },
    );

    test('blocks Zip Slip traversal, disallowed extensions, and missing manifest', () async {
      final Directory tmp = await Directory.systemTemp.createTemp(
        'ahpu_skin_sec_',
      );
      addTearDown(() => tmp.delete(recursive: true));
      final PrismSkinStore store = PrismSkinStore(
        rootDirOverride: Directory('${tmp.path}${Platform.pathSeparator}skins'),
      );

      final File slipZip = _writeTestSkinArchive(
        tmp,
        fileName: 'slip.ahputheme',
        extraFiles: <String, List<int>>{'../escape.png': _kTinyPng},
      );
      await expectLater(
        store.inspectArchive(slipZip.path),
        throwsA(isA<PrismSkinException>()),
      );

      final File badExtZip = _writeTestSkinArchive(
        tmp,
        fileName: 'bad_ext.ahputheme',
        extraFiles: <String, List<int>>{'assets/evil.sh': utf8.encode('echo 1')},
      );
      await expectLater(
        store.inspectArchive(badExtZip.path),
        throwsA(isA<PrismSkinException>()),
      );

      final File noManifestZip = _writeTestSkinArchive(
        tmp,
        fileName: 'no_manifest.ahputheme',
        includeManifest: false,
      );
      await expectLater(
        store.inspectArchive(noManifestZip.path),
        throwsA(isA<PrismSkinException>()),
      );
    });

    test('PrismThemeConfig v2 slot toggles & opacity round-trip JSON cleanly', () {
      const PrismThemeConfig cfg = PrismThemeConfig(
        activeSkinId: 'demo_mascot',
        skinSlotToggles: PrismSkinSlotToggles(
          background: false,
          heroMascot: true,
          headerArt: false,
          navIcons: true,
          progressThumb: true,
          emptyArt: false,
        ),
        cardOpacityOverride: 0.78,
        backgroundScrimOverride: 0.25,
      );
      final PrismThemeConfig decoded = PrismThemeConfig.fromJson(cfg.toJson());
      expect(decoded, cfg);
      expect(decoded.skinSlotToggles.enabledCount, 3);
    });
  });

  group('Full-coverage skin UI rendering & AppearancePage controls', () {
    testWidgets(
      'AppShell ear dock, PrismCard topMascot/sticker, PrismWavyProgress & AppearancePage render cleanly',
      (WidgetTester tester) async {
        final Directory tmp = Directory.systemTemp.createTempSync(
          'ahpu_skin_ui_',
        );
        addTearDown(() {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        });
        final PrismSkinStore store = PrismSkinStore(
          rootDirOverride: Directory('${tmp.path}${Platform.pathSeparator}s'),
        );
        final File zip = _writeTestSkinArchive(tmp);
        final PrismSkinManifest? installed = await tester.runAsync(
          () => store.importArchive(zip.path),
        );
        expect(installed, isNotNull);

        final PrismThemeController ctrl = PrismThemeController();
        addTearDown(ctrl.dispose);
        ctrl.applySkinPack(installed!);

        await tester.pumpWidget(
          ListenableBuilder(
            listenable: ctrl,
            builder: (BuildContext context, _) {
              final PrismThemeConfig cfg = ctrl.config;
              return MaterialApp(
                theme: PrismTheme.build(
                  brightness: Brightness.light,
                  seedPreset: cfg.seedPreset,
                  colorStyle: cfg.colorStyle,
                  surfaceStyle: cfg.surfaceStyle,
                  customSeedColor: cfg.customSeedArgb != null
                      ? Color(cfg.customSeedArgb!)
                      : null,
                  skin: PrismSkinRegistry.resolveSkin(cfg),
                ),
                home: AppShell(
                  useFloatingDock: true,
                  destinations: const <ShellTabDestination>[
                    ShellTabDestination(
                      id: 'home',
                      label: '首页',
                      icon: Icons.home_outlined,
                      activeIcon: Icons.home_rounded,
                    ),
                    ShellTabDestination(
                      id: 'study',
                      label: '学习',
                      icon: Icons.school_outlined,
                      activeIcon: Icons.school_rounded,
                    ),
                    ShellTabDestination(
                      id: 'profile',
                      label: '我的',
                      icon: Icons.person_outline_rounded,
                      activeIcon: Icons.person_rounded,
                    ),
                  ],
                  pages: <Widget>[
                    Builder(
                      builder: (BuildContext ctx) {
                        final PrismThemeSkin sk = PrismThemeSkin.of(ctx);
                        return ListView(
                          children: <Widget>[
                            const PrismPageHeader(
                              title: 'AHPU Next',
                              skinPage: PrismSkinPage.home,
                            ),
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: PrismCard(
                                topMascot: sk.buildHeroCardMascot(ctx),
                                cornerSticker: sk.buildCardSticker(
                                  ctx,
                                  PrismCardStickerSlot.electricity,
                                ),
                                child: const Column(
                                  children: <Widget>[
                                    Text('今日课表'),
                                    SizedBox(height: 8),
                                    PrismWavyProgress(value: 0.65),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const Center(child: Text('学习')),
                    AppearancePage(themeController: ctrl, skinStore: store),
                  ],
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('今天也要加油上课哦~'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 切到外观与皮肤中心验证 6 槽位开关与滑块均正常渲染
        await tester.tap(find.text('我的'));
        await tester.pumpAndSettle();
        expect(find.text('当前装扮 · 示范角色皮肤'), findsOneWidget);
        expect(find.text('导入本地皮肤包'), findsOneWidget);
        expect(find.text('DIY 自制主题皮肤'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PrismPageScaffold transparently exposes skin background & SkinDiyPage supports clone + live preview',
      (WidgetTester tester) async {
        final Directory tmp = Directory.systemTemp.createTempSync(
          'ahpu_skin_diy_ui_',
        );
        addTearDown(() {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        });
        final PrismSkinStore store = PrismSkinStore(
          rootDirOverride: Directory('${tmp.path}${Platform.pathSeparator}s'),
        );
        final File zip = _writeTestSkinArchive(tmp);
        final PrismSkinManifest? installed = await tester.runAsync(
          () => store.importArchive(zip.path),
        );
        expect(installed, isNotNull);

        final PrismThemeController ctrl = PrismThemeController();
        addTearDown(ctrl.dispose);
        ctrl.applySkinPack(installed!);

        // 验证小组件同步载荷携带皮肤壁纸、贴纸与实况头像路径
        final HotCache cache = HotCache.inMemory();
        final AhpuAuthEngine auth = AhpuAuthEngine(
          vault: SecureVault.inMemory(),
        );
        final TimetableController ttCtrl = TimetableController(
          auth: auth,
          cache: cache,
        );
        final WeatherController weatherCtrl = WeatherController(cache: cache);
        final Map<String, dynamic> syncPayload = buildWidgetSyncPayload(
          timetable: ttCtrl,
          weather: weatherCtrl,
          themeConfig: ctrl.config,
        );
        final Map<String, dynamic> skinMap =
            syncPayload['skin'] as Map<String, dynamic>;
        expect(skinMap['skinId'], installed.id);
        expect((skinMap['backgroundPath'] as String).isNotEmpty, isTrue);
        expect((skinMap['stickerPath'] as String).isNotEmpty, isTrue);
        expect((skinMap['liveAvatarPath'] as String).isNotEmpty, isTrue);

        // 验证 PrismPageScaffold 在有皮肤背景时将内层 Scaffold 背景置为透明
        await tester.pumpWidget(
          MaterialApp(
            theme: PrismTheme.build(
              brightness: Brightness.light,
              seedPreset: ctrl.config.seedPreset,
              colorStyle: ctrl.config.colorStyle,
              surfaceStyle: ctrl.config.surfaceStyle,
              skin: PrismSkinRegistry.resolveSkin(ctrl.config),
            ),
            home: SkinDiyPage(
              themeController: ctrl,
              cloneFrom: installed,
              store: store,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Scaffold innerScaffold = tester.widget<Scaffold>(
          find.byType(Scaffold).first,
        );
        expect(innerScaffold.backgroundColor, Colors.transparent);
        expect(find.text('基于模板 DIY 皮肤'), findsOneWidget);
        expect(find.text('实时效果预览'), findsOneWidget);
        expect(find.text('浅色预览'), findsOneWidget);

        // 切换深色预览无异常
        await tester.tap(find.text('浅色预览'));
        await tester.pumpAndSettle();
        expect(find.text('深色预览'), findsOneWidget);

        // 向下滚动确认「从背景取色」按钮可见
        await tester.scrollUntilVisible(
          find.text('从背景取色'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('从背景取色'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    test('extractAccentFromImageBytes extracts blue accent from opaque PNG and skips transparent PNG', () async {
      final Uint8List opaqueBluePng = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAYAAADED76LAAAAFklEQVR4nGOMXvH9PwMewIRPcvgoAAARsQMJoEwXzwAAAABJRU5ErkJggg==',
      );
      final Color? extracted = await SkinDiyPage.extractAccentFromImageBytes(
        opaqueBluePng,
      );
      expect(extracted, isNotNull);
      expect(extracted!.b, greaterThan(extracted.r));
      expect(
        await SkinDiyPage.extractAccentFromImageBytes(_kTinyPng),
        isNull,
      );
    });
  });
}
