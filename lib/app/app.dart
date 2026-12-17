import 'package:flutter/material.dart';

import '../core/config/app_meta.dart';
import '../core/design/prism.dart';

/// AHPU Next 应用根组件。
///
/// 托管全局外观配置控制器与单帧 GPU 快照换肤容器，保证明暗与种子色切换零掉帧。
class AhpuNextApp extends StatefulWidget {
  const AhpuNextApp({
    super.key,
    this.themeController,
  });

  final PrismThemeController? themeController;

  @override
  State<AhpuNextApp> createState() => _AhpuNextAppState();
}

class _AhpuNextAppState extends State<AhpuNextApp> {
  late final PrismThemeController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.themeController == null;
    _controller = widget.themeController ?? PrismThemeController();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (BuildContext context, Widget? _) {
        final PrismThemeConfig cfg = _controller.config;
        return MaterialApp(
          title: kAppName,
          debugShowCheckedModeBanner: false,
          themeMode: cfg.themeMode,
          theme: PrismTheme.build(
            brightness: Brightness.light,
            seedPreset: cfg.seedPreset,
            colorStyle: cfg.colorStyle,
          ),
          darkTheme: PrismTheme.build(
            brightness: Brightness.dark,
            seedPreset: cfg.seedPreset,
            colorStyle: cfg.colorStyle,
          ),
          builder: (BuildContext context, Widget? child) {
            final Brightness resolved = Theme.of(context).brightness;
            return PrismThemeCrossFade(
              themeKey: '${cfg.visualKey}:${resolved.name}',
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: _PrismShowcasePage(controller: _controller),
        );
      },
    );
  }
}

/// Phase 1 视觉与动效验收预览页（Phase 3 将切换为主壳与校园仪表盘）。
class _PrismShowcasePage extends StatelessWidget {
  const _PrismShowcasePage({required this.controller});

  final PrismThemeController controller;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final PrismThemeConfig cfg = controller.config;

    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: PrismPageHeader(
                title: kAppName,
                subtitle: 'Prism 视觉与物理动效基座预览',
                actions: <Widget>[
                  PrismStatusChip(
                    label: cfg.seedPreset.label,
                    dotColor: p.accent,
                  ),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                PrismSpacing.pageHorizontal,
                PrismSpacing.xs,
                PrismSpacing.pageHorizontal,
                PrismSpacing.xxl,
              ),
              sliver: SliverList.list(
                children: <Widget>[
                  PrismCard(
                    isolateRepaint: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '外观与单帧快照换肤',
                          style: PrismTypography.headline.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: PrismSpacing.sm),
                        PrismSegmentedControl<ThemeMode>(
                          selected: cfg.themeMode,
                          onChanged: controller.setThemeMode,
                          items: const <PrismSegmentItem<ThemeMode>>[
                            PrismSegmentItem<ThemeMode>(
                              value: ThemeMode.system,
                              label: '跟随系统',
                            ),
                            PrismSegmentItem<ThemeMode>(
                              value: ThemeMode.light,
                              label: '浅色',
                            ),
                            PrismSegmentItem<ThemeMode>(
                              value: ThemeMode.dark,
                              label: '深色',
                            ),
                          ],
                        ),
                        const SizedBox(height: PrismSpacing.sm),
                        PrismSegmentedControl<PrismColorStyle>(
                          selected: cfg.colorStyle,
                          onChanged: controller.setColorStyle,
                          items: PrismColorStyle.values
                              .map(
                                (PrismColorStyle s) =>
                                    PrismSegmentItem<PrismColorStyle>(
                                      value: s,
                                      label: s.label,
                                    ),
                              )
                              .toList(growable: false),
                        ),
                        const SizedBox(height: PrismSpacing.md),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: PrismSeedPreset.values
                              .map((PrismSeedPreset preset) {
                                final bool active = preset == cfg.seedPreset;
                                return PrismStatusChip(
                                  label: preset.label,
                                  dotColor: preset.seedColor,
                                  backgroundColor: active
                                      ? p.accentContainer
                                      : p.surfaceBlock,
                                  foregroundColor: active
                                      ? p.onAccentContainer
                                      : p.textSecondary,
                                  onTap: () => controller.setSeedPreset(preset),
                                );
                              })
                              .toList(growable: false),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: PrismSpacing.cardGap),
                  PrismCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            PrismIconTile(
                              icon: Icons.bolt_rounded,
                              tint: p.warning,
                              size: 40,
                              iconSize: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '仪表盘指标与波浪进度',
                                    style: PrismTypography.headline.copyWith(
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    '等宽数字 + 五育比例条 + 嵌套微染块',
                                    style: PrismTypography.footnote.copyWith(
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: PrismSpacing.md),
                        PrismBlock(
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      '3.86',
                                      style: PrismTypography.metric(
                                        28,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      '学期绩点',
                                      style: PrismTypography.caption1.copyWith(
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      '23.47 元',
                                      style: PrismTypography.metric(
                                        28,
                                        color: p.accent,
                                      ),
                                    ),
                                    Text(
                                      '宿舍电费余额',
                                      style: PrismTypography.caption1.copyWith(
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: PrismSpacing.md),
                        const PrismWavyProgress(value: 0.78),
                        const SizedBox(height: PrismSpacing.md),
                        PrismProportionBar(
                          segments: <PrismProportionSegment>[
                            PrismProportionSegment(value: 32, color: p.accent),
                            PrismProportionSegment(value: 26, color: p.success),
                            PrismProportionSegment(value: 18, color: p.warning),
                            PrismProportionSegment(value: 14, color: p.info),
                            PrismProportionSegment(value: 10, color: p.danger),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
