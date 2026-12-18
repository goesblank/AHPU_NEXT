import 'package:ahpu_next/app/app.dart';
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
}
