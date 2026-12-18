import 'package:flutter/material.dart';

import '../../core/design/prism.dart';
import '../../core/native/native_bridge.dart';

/// 外观、主题种子色、悬浮导航坞与 8 款应用图标原地切换设置页。
class AppearancePage extends StatefulWidget {
  const AppearancePage({super.key, required this.themeController});

  final PrismThemeController themeController;

  @override
  State<AppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends State<AppearancePage> {
  AppIconPreset _activeIcon = AppIconPreset.defaultIcon;
  bool _switchingIcon = false;

  @override
  void initState() {
    super.initState();
    _loadCurrentIcon();
  }

  Future<void> _loadCurrentIcon() async {
    final AppIconPreset icon = await NativeBridge.instance.getAppIcon();
    if (!mounted) return;
    setState(() => _activeIcon = icon);
  }

  Future<void> _selectIcon(AppIconPreset preset) async {
    if (_switchingIcon || preset == _activeIcon) return;
    setState(() => _switchingIcon = true);
    final bool ok = await NativeBridge.instance.setAppIcon(preset);
    if (!mounted) return;
    setState(() {
      _switchingIcon = false;
      if (ok) _activeIcon = preset;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '已原地切换桌面图标为「${preset.label}」，部分桌面需数秒刷新'
              : '当前环境不支持原生图标切换（仅 Android 实机生效）',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('外观与图标')),
      body: ListenableBuilder(
        listenable: widget.themeController,
        builder: (BuildContext context, _) {
          final PrismThemeConfig cfg = widget.themeController.config;
          return ListView(
            padding: const EdgeInsets.fromLTRB(
              PrismSpacing.pageHorizontal,
              PrismSpacing.xs,
              PrismSpacing.pageHorizontal,
              PrismSpacing.xxl,
            ),
            children: <Widget>[
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '明暗模式',
                      style: PrismTypography.subheadline.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    PrismMorphingSegmentedControl<ThemeMode>(
                      selected: cfg.themeMode,
                      onChanged: widget.themeController.setThemeMode,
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
                    const SizedBox(height: PrismSpacing.lg),
                    Text(
                      '色彩渲染风格',
                      style: PrismTypography.subheadline.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    PrismMorphingSegmentedControl<PrismColorStyle>(
                      selected: cfg.colorStyle,
                      onChanged: widget.themeController.setColorStyle,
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
                    const SizedBox(height: PrismSpacing.lg),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Text(
                          '主题种子色',
                          style: PrismTypography.subheadline.copyWith(
                            color: p.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          cfg.seedPreset.label,
                          style: PrismTypography.caption1.copyWith(
                            color: p.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    // FlClash 标杆 6 列整齐圆形色板（外环 + 间隙 + 实心圆 + 白勾）
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: PrismSeedPreset.values.map((
                        PrismSeedPreset preset,
                      ) {
                        final bool selected = preset == cfg.seedPreset;
                        return Tooltip(
                          message: preset.label,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () =>
                                widget.themeController.setSeedPreset(preset),
                            child: AnimatedContainer(
                              duration: PrismDurations.fast,
                              width: 44,
                              height: 44,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: selected
                                      ? preset.seedColor
                                      : Colors.transparent,
                                  width: 2.2,
                                ),
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: preset.seedColor,
                                  shape: BoxShape.circle,
                                ),
                                child: selected
                                    ? const Icon(
                                        Icons.check_rounded,
                                        size: 18,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        );
                      }).toList(growable: false),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: PrismSpacing.cardGap),
              PrismListGroup(
                header: '底部导航样式',
                children: <Widget>[
                  PrismListTile(
                    title: '悬浮胶囊导航坞',
                    subtitle: cfg.useFloatingDock
                        ? '已开启 FlClash 风格悬浮胶囊底栏'
                        : '当前使用经典贴底导航栏',
                    leadingIcon: Icons.dock_outlined,
                    minimalIcon: true,
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: cfg.useFloatingDock,
                      onChanged: widget.themeController.setUseFloatingDock,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: PrismSpacing.lg),
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '桌面应用图标（原地切换）',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '直接替换桌面主图标，不会额外创建重复快捷方式',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.md),
                    LayoutBuilder(
                      builder: (BuildContext context, BoxConstraints box) {
                        final int cols = box.maxWidth >= 520 ? 4 : 4;
                        final double itemW = (box.maxWidth - (cols - 1) * 10) / cols;
                        return Wrap(
                          spacing: 10,
                          runSpacing: 14,
                          children: AppIconPreset.values.map((
                            AppIconPreset preset,
                          ) {
                            final bool active = preset == _activeIcon;
                            return SizedBox(
                              width: itemW,
                              child: PrismPressSurface(
                                radius: PrismRadius.md,
                                onTap: () => _selectIcon(preset),
                                child: Column(
                                  children: <Widget>[
                                    Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: ShapeDecoration(
                                        shape: PrismShape.rounded(
                                          18,
                                          side: BorderSide(
                                            color: active
                                                ? p.accent
                                                : p.hairline,
                                            width: active ? 2.2 : 1.0,
                                          ),
                                        ),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(14),
                                        child: Image.asset(
                                          preset.assetPath,
                                          width: 54,
                                          height: 54,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Container(
                                            width: 54,
                                            height: 54,
                                            color: p.surfaceBlock,
                                            child: Icon(
                                              Icons.apps_rounded,
                                              color: p.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      preset.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: PrismTypography.caption2.copyWith(
                                        color: active
                                            ? p.accent
                                            : p.textSecondary,
                                        fontWeight: active
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(growable: false),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
