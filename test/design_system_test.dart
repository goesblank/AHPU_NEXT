import 'package:ahpu_next/app/app.dart';
import 'package:ahpu_next/app/pages/appearance_page.dart';
import 'package:ahpu_next/app/shell/app_shell.dart';
import 'package:ahpu_next/core/config/campus_config.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CampusHosts hex decoding', () {
    test('decodes core AHPU hostnames cleanly without empty fields', () {
      expect(kCampusRootDomain.split('.').length, 3);
      expect(CampusHosts.authserver.startsWith('ids.'), isTrue);
      expect(CampusHosts.jwxt.startsWith('xjwxt.'), isTrue);
      expect(CampusHosts.webvpn.startsWith('webvpn.'), isTrue);
      expect(CampusHosts.secondClass.startsWith('2ndc.'), isTrue);
      expect(kWebVpnKey.length, 16);
      expect(kWebVpnIv.length, 16);
      expect(kPasskeyVaultKey.length, 16);
      expect(kCampusCleartextHosts, isNotEmpty);
    });
  });

  group('PrismPalette 36-theme WCAG & surface ladder contract', () {
    for (final Brightness brightness in Brightness.values) {
      for (final PrismSeedPreset seed in PrismSeedPreset.values) {
        for (final PrismColorStyle style in PrismColorStyle.values) {
          test(
            '${brightness.name}/${seed.name}/${style.name} meets AA contrast',
            () {
              final PrismPalette p = PrismPalette.generate(
                brightness: brightness,
                seedPreset: seed,
                colorStyle: style,
              );

              // 正文、副文、脚注在卡片与二级嵌套块上均满足 WCAG AA >= 4.5:1
              expect(
                PrismPalette.contrastRatio(p.textPrimary, p.surfaceCard),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                PrismPalette.contrastRatio(p.textSecondary, p.surfaceBlock),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                PrismPalette.contrastRatio(p.textTertiary, p.surfaceBlock),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                PrismPalette.contrastRatio(p.onAccent, p.accent),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                PrismPalette.contrastRatio(
                  p.onAccentContainer,
                  p.accentContainer,
                ),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                PrismPalette.contrastRatio(
                  p.onSuccessContainer,
                  p.successContainer,
                ),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                PrismPalette.contrastRatio(
                  p.onWarningContainer,
                  p.warningContainer,
                ),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                PrismPalette.contrastRatio(
                  p.onDangerContainer,
                  p.dangerContainer,
                ),
                greaterThanOrEqualTo(4.5),
              );
              expect(
                PrismPalette.contrastRatio(p.onInfoContainer, p.infoContainer),
                greaterThanOrEqualTo(4.5),
              );

              // 深色模式下四级表面亮度严格逐级递增，不倒挂
              if (brightness == Brightness.dark) {
                final double lPage = p.surfacePage.computeLuminance();
                final double lCard = p.surfaceCard.computeLuminance();
                final double lBlock = p.surfaceBlock.computeLuminance();
                final double lInset = p.surfaceInset.computeLuminance();
                expect(lPage, lessThan(lCard));
                expect(lCard, lessThan(lBlock));
                expect(lBlock, lessThan(lInset));
              }
            },
          );
        }
      }
    }
  });

  group('PrismMotion & PrismThemeConfig', () {
    test('PrismSpringCurve boundary values and smoothness', () {
      expect(PrismCurves.droplet.transform(0.0), 0.0);
      expect(PrismCurves.droplet.transform(1.0), 1.0);
      expect(PrismCurves.snappy.transform(0.5), greaterThan(0.5));
      expect(PrismCurves.gentle.transform(0.5), inInclusiveRange(0.4, 1.05));
    });

    test('PrismThemeConfig serializes and restores cleanly', () {
      const PrismThemeConfig original = PrismThemeConfig(
        themeMode: ThemeMode.dark,
        seedPreset: PrismSeedPreset.amberGlow,
        colorStyle: PrismColorStyle.vivid,
        useFloatingDock: false,
      );
      final PrismThemeConfig restored = PrismThemeConfig.fromJson(
        original.toJson(),
      );
      expect(restored, original);
    });
  });

  group('Prism widget behaviors', () {
    testWidgets('AhpuNextApp renders cleanly on 320dp width and switches theme',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final PrismThemeController controller = PrismThemeController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        AhpuNextApp(
          themeController: controller,
          cache: HotCache.inMemory(),
          autoRefreshWeather: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AHPU Next'), findsOneWidget);
      expect(tester.takeException(), isNull);

      controller.setThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();
      expect(controller.config.themeMode, ThemeMode.dark);

      controller.setSeedPreset(PrismSeedPreset.amberGlow);
      await tester.pumpAndSettle();
      expect(controller.config.seedPreset, PrismSeedPreset.amberGlow);
      expect(tester.takeException(), isNull);
    });

    testWidgets('PrismCard hosts ListTile without Material ancestor errors', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.light),
          home: const Scaffold(
            body: PrismCard(
              child: ListTile(title: Text('测试列表项')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('测试列表项'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Theme v2: OLED, extreme custom seeds, skin packs & slots', () {
    void assertWcagContrast(PrismPalette p) {
      expect(
        PrismPalette.contrastRatio(p.textPrimary, p.surfaceCard),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        PrismPalette.contrastRatio(p.textSecondary, p.surfaceBlock),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        PrismPalette.contrastRatio(p.textTertiary, p.surfaceBlock),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        PrismPalette.contrastRatio(p.onAccent, p.accent),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        PrismPalette.contrastRatio(p.onAccentContainer, p.accentContainer),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        PrismPalette.contrastRatio(p.onSuccess, p.success),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        PrismPalette.contrastRatio(p.onWarning, p.warning),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        PrismPalette.contrastRatio(p.onDanger, p.danger),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        PrismPalette.contrastRatio(p.onInfo, p.info),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        PrismPalette.contrastRatio(p.onSuccessContainer, p.successContainer),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        PrismPalette.contrastRatio(p.onWarningContainer, p.warningContainer),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        PrismPalette.contrastRatio(p.onDangerContainer, p.dangerContainer),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        PrismPalette.contrastRatio(p.onInfoContainer, p.infoContainer),
        greaterThanOrEqualTo(4.5),
      );
      if (p.isDark) {
        expect(
          p.surfacePage.computeLuminance(),
          lessThan(p.surfaceCard.computeLuminance()),
        );
        expect(
          p.surfaceCard.computeLuminance(),
          lessThan(p.surfaceBlock.computeLuminance()),
        );
        expect(
          p.surfaceBlock.computeLuminance(),
          lessThan(p.surfaceInset.computeLuminance()),
        );
      }
    }

    test('all 18 OLED dark palettes pass AA contrast and true-black page', () {
      for (final PrismSeedPreset seed in PrismSeedPreset.values) {
        for (final PrismColorStyle style in PrismColorStyle.values) {
          final PrismPalette p = PrismPalette.generate(
            brightness: Brightness.dark,
            seedPreset: seed,
            colorStyle: style,
            pureBlackDark: true,
          );
          expect(p.surfacePage, const Color(0xFF000000));
          assertWcagContrast(p);
        }
      }
    });

    test('extreme custom seeds stay AA-compliant in light and dark modes', () {
      const List<Color> extremes = <Color>[
        Color(0xFFFFFFFF),
        Color(0xFF000000),
        Color(0xFFFFFF00),
        Color(0xFF00FF00),
      ];
      for (final Brightness b in Brightness.values) {
        for (final Color seed in extremes) {
          assertWcagContrast(
            PrismPalette.generate(
              brightness: b,
              seedPreset: PrismSeedPreset.oceanBlue,
              colorStyle: PrismColorStyle.vivid,
              customSeedColor: seed,
              pureBlackDark: b == Brightness.dark,
            ),
          );
        }
      }
    });

    test('all 6 built-in skin packs round-trip JSON and meet AA contrast', () {
      expect(PrismSkinRegistry.builtInManifests.length, 6);
      for (final PrismSkinManifest m in PrismSkinRegistry.builtInManifests) {
        final PrismSkinManifest decoded = PrismSkinManifest.fromJson(
          m.toJson(),
        );
        expect(decoded, m);
        for (final Brightness b in Brightness.values) {
          assertWcagContrast(
            PrismPalette.generate(
              brightness: b,
              seedPreset: m.seedPreset,
              colorStyle: m.colorStyle,
              pureBlackDark: m.pureBlackDark,
              surfaceStyle: m.surfaceStyle,
              customSeedColor: m.customSeedArgb != null
                  ? Color(m.customSeedArgb!)
                  : null,
            ),
          );
        }
      }
    });

    test('PrismThemeConfig.fromJson stays compatible with legacy JSON', () {
      final PrismThemeConfig legacy = PrismThemeConfig.fromJson(
        const <String, dynamic>{
          'themeMode': 'dark',
          'seedPreset': 'bambooTeal',
          'colorStyle': 'soft',
          'useFloatingDock': false,
        },
      );
      expect(legacy.themeMode, ThemeMode.dark);
      expect(legacy.seedPreset, PrismSeedPreset.bambooTeal);
      expect(legacy.colorStyle, PrismColorStyle.soft);
      expect(legacy.useFloatingDock, isFalse);
      expect(legacy.pureBlackDark, isFalse);
      expect(legacy.surfaceStyle, PrismSurfaceStyle.elevated);
      expect(legacy.syncWidgetTheme, isTrue);
      expect(legacy.customSeedArgb, isNull);
    });

    testWidgets('custom PrismThemeSkin overrides AppShell nav icon & card slot', (
      WidgetTester tester,
    ) async {
      final PrismThemeSkin customSkin = PrismThemeSkin(
        surfaceStyle: PrismSurfaceStyle.outlined,
        cardOpacity: 0.9,
        navIconBuilder: (
          BuildContext context,
          String tabId, {
          required bool active,
          required Color fallbackColor,
        }) {
          if (tabId == 'home') {
            return const Icon(Icons.star_rounded, key: ValueKey<String>('skin_home'));
          }
          return null;
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(
            brightness: Brightness.light,
            surfaceStyle: PrismSurfaceStyle.outlined,
            skin: customSkin,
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
                id: 'profile',
                label: '我的',
                icon: Icons.person_outline_rounded,
                activeIcon: Icons.person_rounded,
              ),
            ],
            pages: const <Widget>[
              Center(child: PrismCard(child: Text('卡片插槽'))),
              Center(child: Text('我的页')),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('skin_home')), findsOneWidget);
      expect(find.text('卡片插槽'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AppearancePage renders cleanly at 320dp + 1.2x text scale', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final PrismThemeController ctrl = PrismThemeController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 740),
            textScaler: TextScaler.linear(1.2),
          ),
          child: ListenableBuilder(
            listenable: ctrl,
            builder: (BuildContext context, _) {
              final PrismThemeConfig cfg = ctrl.config;
              return MaterialApp(
                theme: PrismTheme.build(
                  brightness: Brightness.light,
                  seedPreset: cfg.seedPreset,
                  colorStyle: cfg.colorStyle,
                  pureBlackDark: cfg.pureBlackDark,
                  surfaceStyle: cfg.surfaceStyle,
                  customSeedColor: cfg.customSeedArgb != null
                      ? Color(cfg.customSeedArgb!)
                      : null,
                  skin: PrismSkinRegistry.resolveSkin(cfg),
                ),
                home: AppearancePage(themeController: ctrl),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('精选主题包'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('纯黑深色（OLED）'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('纯黑深色（OLED）'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('桌面应用图标（原地切换）'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('桌面应用图标（原地切换）'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'PrismDisposableScope in showPrismSheet keeps TextEditingController alive during exit animation',
      (WidgetTester tester) async {
        bool disposed = false;
        TextEditingController? captured;

        await tester.pumpWidget(
          MaterialApp(
            theme: PrismTheme.build(brightness: Brightness.light),
            home: Builder(
              builder: (BuildContext context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () {
                      showPrismSheet<void>(
                        context: context,
                        title: '测试弹层',
                        builder: (BuildContext ctx) =>
                            PrismDisposableScope<TextEditingController>(
                              create: () {
                                captured = TextEditingController(text: '605');
                                return captured!;
                              },
                              onDispose: (TextEditingController c) {
                                disposed = true;
                                c.dispose();
                              },
                              builder: (
                                BuildContext ctx,
                                TextEditingController ctrl,
                              ) => Padding(
                                padding: const EdgeInsets.all(20),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    TextField(controller: ctrl),
                                    FilledButton(
                                      onPressed: () => Navigator.of(ctx).pop(),
                                      child: const Text('关闭弹层'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                      );
                    },
                    child: const Text('打开弹层'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开弹层'));
        await tester.pumpAndSettle();
        expect(find.text('测试弹层'), findsOneWidget);
        expect(captured, isNotNull);
        expect(disposed, isFalse);

        await tester.enterText(find.byType(TextField), '708');
        await tester.tap(find.text('关闭弹层'));
        // 退出动画进行中：控制器不得提前 dispose，且无异常抛出
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
        expect(disposed, isFalse);

        // 退出动画结束后：自动安全释放
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(disposed, isTrue);
      },
    );

    testWidgets(
      'PrismThemeCrossFade + AppearancePage custom seed switch causes zero tree assertions',
      (WidgetTester tester) async {
        final PrismThemeController ctrl = PrismThemeController();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          ListenableBuilder(
            listenable: ctrl,
            builder: (BuildContext context, _) {
              final PrismThemeConfig cfg = ctrl.config;
              final Color? customSeed = cfg.customSeedArgb != null
                  ? Color(cfg.customSeedArgb!)
                  : null;
              final PrismThemeSkin skin = PrismSkinRegistry.resolveSkin(cfg);
              return MaterialApp(
                themeMode: cfg.themeMode,
                theme: PrismTheme.build(
                  brightness: Brightness.light,
                  seedPreset: cfg.seedPreset,
                  colorStyle: cfg.colorStyle,
                  pureBlackDark: cfg.pureBlackDark,
                  surfaceStyle: cfg.surfaceStyle,
                  customSeedColor: customSeed,
                  skin: skin,
                ),
                darkTheme: PrismTheme.build(
                  brightness: Brightness.dark,
                  seedPreset: cfg.seedPreset,
                  colorStyle: cfg.colorStyle,
                  pureBlackDark: cfg.pureBlackDark,
                  surfaceStyle: cfg.surfaceStyle,
                  customSeedColor: customSeed,
                  skin: skin,
                ),
                builder: (BuildContext context, Widget? child) {
                  final Brightness resolved = Theme.of(context).brightness;
                  return PrismThemeCrossFade(
                    themeKey: '${cfg.visualKey}:${resolved.name}',
                    child: child ?? const SizedBox.shrink(),
                  );
                },
                home: AppearancePage(themeController: ctrl),
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        // 连续切换主题包与明暗模式
        await tester.tap(find.text('纯黑 OLED'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('徽州素笺'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 打开自定义种子色弹层，修改色值并在关闭瞬间触发换肤
        await tester.scrollUntilVisible(
          find.byIcon(Icons.colorize_rounded),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.byIcon(Icons.colorize_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.colorize_rounded));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '7C3AED');
        await tester.tap(find.text('应用自定义主题色'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(ctrl.config.customSeedArgb, const Color(0xFF7C3AED).toARGB32());
      },
    );

    testWidgets(
      'PrismSkinBackgroundLayer keeps child State mounted across bg toggles',
      (WidgetTester tester) async {
        int initCount = 0;
        final ValueNotifier<bool> hasBg = ValueNotifier<bool>(false);
        addTearDown(hasBg.dispose);

        await tester.pumpWidget(
          ValueListenableBuilder<bool>(
            valueListenable: hasBg,
            builder: (BuildContext context, bool showBg, _) {
              final PrismThemeSkin skin = PrismThemeSkin(
                pageBackgroundBuilder: showBg
                    ? (BuildContext ctx, PrismSkinPage page) =>
                        const ColoredBox(color: Color(0x11000000))
                    : null,
              );
              return MaterialApp(
                theme: PrismTheme.build(
                  brightness: Brightness.light,
                  skin: skin,
                ),
                home: PrismSkinBackgroundLayer(
                  page: PrismSkinPage.home,
                  child: _InitCounterProbe(onInit: () => initCount++),
                ),
              );
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(initCount, 1);

        hasBg.value = true;
        await tester.pumpAndSettle();
        expect(initCount, 1);

        hasBg.value = false;
        await tester.pumpAndSettle();
        expect(initCount, 1);
      },
    );
  });
}

class _InitCounterProbe extends StatefulWidget {
  const _InitCounterProbe({required this.onInit});

  final VoidCallback onInit;

  @override
  State<_InitCounterProbe> createState() => _InitCounterProbeState();
}

class _InitCounterProbeState extends State<_InitCounterProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
