import 'package:flutter/material.dart';

import '../../core/design/prism.dart';
import '../../core/native/native_bridge.dart';

/// 外观、主题皮肤包、纯黑 OLED、自定义种子色与 8 款应用图标原地切换设置页。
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

  static Color? _parseHexColor(String raw) {
    final String cleaned = raw.trim().replaceFirst('#', '').toUpperCase();
    if (!RegExp(r'^[0-9A-F]{6}$').hasMatch(cleaned)) return null;
    final int? rgb = int.tryParse(cleaned, radix: 16);
    if (rgb == null) return null;
    return Color(0xFF000000 | rgb);
  }

  static String _toHex6(Color c) {
    final int rgb = c.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  void _openCustomSeedSheet(PrismThemeConfig cfg) {
    final String initialHex = _toHex6(cfg.effectiveSeedColor).substring(1);
    Color? preview = cfg.effectiveSeedColor;
    String? error;
    const List<Color> quickSwatches = <Color>[
      Color(0xFF2563EB),
      Color(0xFF059669),
      Color(0xFFE11D48),
      Color(0xFF7C3AED),
      Color(0xFF0891B2),
      Color(0xFFCA8A04),
      Color(0xFF5B7C99),
      Color(0xFFEC4899),
    ];

    showPrismSheet<void>(
      context: context,
      title: '自定义主题种子色',
      builder: (BuildContext ctx) {
        return PrismDisposableScope<TextEditingController>(
          create: () => TextEditingController(text: initialHex),
          onDispose: (TextEditingController c) => c.dispose(),
          builder: (BuildContext ctx, TextEditingController ctrl) {
            return StatefulBuilder(
              builder: (BuildContext ctx, StateSetter setSheetState) {
                final PrismPalette p = PrismPalette.of(ctx);
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: quickSwatches.map((Color c) {
                          final bool active =
                              preview != null &&
                              preview!.toARGB32() == c.toARGB32();
                          return GestureDetector(
                            onTap: () {
                              final String hex = _toHex6(c).substring(1);
                              ctrl.text = hex;
                              setSheetState(() {
                                preview = c;
                                error = null;
                              });
                            },
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: c,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: active
                                      ? p.textPrimary
                                      : Colors.transparent,
                                  width: 2.2,
                                ),
                              ),
                              child: active
                                  ? Icon(
                                      Icons.check_rounded,
                                      size: 18,
                                      color:
                                          PrismPalette.contrastRatio(
                                                Colors.white,
                                                c,
                                              ) >=
                                              4.5
                                          ? Colors.white
                                          : const Color(0xFF0B0E14),
                                    )
                                  : null,
                            ),
                          );
                        }).toList(growable: false),
                      ),
                      const SizedBox(height: PrismSpacing.md),
                      Row(
                        children: <Widget>[
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: preview ?? p.accent,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: p.divider),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: ctrl,
                              maxLength: 7,
                              decoration: InputDecoration(
                                prefixText: '#',
                                labelText: '十六进制色值（如 5B7C99）',
                                counterText: '',
                                errorText: error,
                              ),
                              onChanged: (String value) {
                                final Color? parsed = _parseHexColor(value);
                                setSheetState(() {
                                  preview = parsed;
                                  error = value.trim().isEmpty || parsed != null
                                      ? null
                                      : '请输入 6 位有效十六进制色值';
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '所有衍生文本、按钮与状态色将自动按 WCAG AA ≥ 4.5:1 进行对比度校准。',
                        style: PrismTypography.caption2.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: PrismSpacing.md),
                      FilledButton(
                        onPressed: () {
                          final Color? parsed = _parseHexColor(ctrl.text);
                          if (parsed == null) {
                            setSheetState(() => error = '请输入 6 位有效十六进制色值');
                            return;
                          }
                          Navigator.of(ctx).pop();
                          widget.themeController.setCustomSeedColor(parsed);
                        },
                        child: const Text('应用自定义主题色'),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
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
          final List<PrismSkinManifest> packs = PrismSkinRegistry.allManifests;
          final bool isCustomSeed = cfg.customSeedArgb != null;

          return ListView(
            padding: const EdgeInsets.fromLTRB(
              PrismSpacing.pageHorizontal,
              PrismSpacing.xs,
              PrismSpacing.pageHorizontal,
              PrismSpacing.xxl,
            ),
            children: <Widget>[
              // 顶部实时迷你预览卡
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '实时预览',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTypography.caption1.copyWith(
                              color: p.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        PrismStatusChip(
                          label: PrismSkinRegistry.byId(cfg.activeSkinId)?.name ??
                              (isCustomSeed ? '自定义色' : cfg.seedPreset.label),
                          dotColor: p.accent,
                          backgroundColor: p.accentContainer,
                          foregroundColor: p.onAccentContainer,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    PrismBlock(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '高等数学 A · 2教305',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PrismTypography.subheadline.copyWith(
                                    color: p.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                PrismWavyProgress(
                                  value: 0.68,
                                  height: 8,
                                  color: p.accent,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          FilledButton(
                            onPressed: () {},
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 34),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                            ),
                            child: const Text('按钮'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: PrismSpacing.cardGap),

              // 6 套内置原创主题包横滑条
              Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 8),
                child: Text(
                  '精选主题包',
                  style: PrismTypography.caption1.copyWith(
                    color: p.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              PrismFadeEdgeScroll(
                child: Row(
                  children: packs.map((PrismSkinManifest pack) {
                    final bool active = cfg.activeSkinId == pack.id;
                    final Color seed = pack.effectiveSeedColor;
                    final bool isDarkPack =
                        pack.preferredMode == ThemeMode.dark ||
                        pack.pureBlackDark;
                    return Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: PrismPressSurface(
                        radius: PrismRadius.md,
                        onTap: () => widget.themeController.applySkinPack(pack),
                        child: Container(
                          width: 128,
                          padding: const EdgeInsets.all(10),
                          decoration: ShapeDecoration(
                            color: p.surfaceCard,
                            shape: PrismShape.rounded(
                              PrismRadius.md,
                              side: BorderSide(
                                color: active ? p.accent : p.divider,
                                width: active ? 2.0 : 1.0,
                              ),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Container(
                                    width: 20,
                                    height: 20,
                                    decoration: BoxDecoration(
                                      color: seed,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: pack.pureBlackDark
                                          ? const Color(0xFF000000)
                                          : (isDarkPack
                                                ? const Color(0xFF191B1F)
                                                : const Color(0xFFF2F3F7)),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(color: p.divider),
                                    ),
                                  ),
                                  const Spacer(),
                                  if (active)
                                    Icon(
                                      Icons.check_circle_rounded,
                                      size: 16,
                                      color: p.accent,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                pack.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${pack.colorStyle.label} · ${pack.surfaceStyle.label}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PrismTypography.caption2.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(growable: false),
                ),
              ),
              const SizedBox(height: PrismSpacing.cardGap),

              // 明暗模式 / 表面风格 / 色彩风格 / 种子色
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
                      '卡片表面风格',
                      style: PrismTypography.subheadline.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    PrismMorphingSegmentedControl<PrismSurfaceStyle>(
                      selected: cfg.surfaceStyle,
                      onChanged: widget.themeController.setSurfaceStyle,
                      items: PrismSurfaceStyle.values
                          .map(
                            (PrismSurfaceStyle s) =>
                                PrismSegmentItem<PrismSurfaceStyle>(
                                  value: s,
                                  label: s.label,
                                ),
                          )
                          .toList(growable: false),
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
                          isCustomSeed
                              ? _toHex6(cfg.effectiveSeedColor)
                              : cfg.seedPreset.label,
                          style: PrismTypography.caption1.copyWith(
                            color: p.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        ...PrismSeedPreset.values.map((PrismSeedPreset preset) {
                          final bool selected =
                              !isCustomSeed && preset == cfg.seedPreset;
                          return Tooltip(
                            message: preset.label,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () =>
                                  widget.themeController.setSeedPreset(preset),
                              child: AnimatedContainer(
                                duration: PrismDurations.fast,
                                width: 40,
                                height: 40,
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
                                          size: 16,
                                          color: Colors.white,
                                        )
                                      : null,
                                ),
                              ),
                            ),
                          );
                        }),
                        Tooltip(
                          message: '自定义十六进制色值',
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _openCustomSeedSheet(cfg),
                            child: AnimatedContainer(
                              duration: PrismDurations.fast,
                              width: 40,
                              height: 40,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isCustomSeed ? p.accent : p.divider,
                                  width: isCustomSeed ? 2.2 : 1.0,
                                ),
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: isCustomSeed
                                      ? cfg.effectiveSeedColor
                                      : p.surfaceBlock,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.colorize_rounded,
                                  size: 16,
                                  color: isCustomSeed
                                      ? (PrismPalette.contrastRatio(
                                                  Colors.white,
                                                  cfg.effectiveSeedColor,
                                                ) >=
                                                4.5
                                            ? Colors.white
                                            : const Color(0xFF0B0E14))
                                      : p.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: PrismSpacing.cardGap),
              PrismListGroup(
                header: '显示与联动',
                children: <Widget>[
                  PrismListTile(
                    title: '纯黑深色（OLED）',
                    subtitle: cfg.pureBlackDark
                        ? '深色模式下使用 #000000 真黑背景，更省电护眼'
                        : '深色模式下使用柔和炭灰阶梯背景',
                    leadingIcon: Icons.contrast_rounded,
                    minimalIcon: true,
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: cfg.pureBlackDark,
                      onChanged: widget.themeController.setPureBlackDark,
                    ),
                  ),
                  PrismListTile(
                    title: '同步配色到桌面小组件',
                    subtitle: cfg.syncWidgetTheme
                        ? '小组件自动同步当前主题强调色与纯黑 OLED 模式'
                        : '小组件固定使用默认海韵蓝配色',
                    leadingIcon: Icons.widgets_outlined,
                    minimalIcon: true,
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: cfg.syncWidgetTheme,
                      onChanged: widget.themeController.setSyncWidgetTheme,
                    ),
                  ),
                  PrismListTile(
                    title: '悬浮胶囊导航坞',
                    subtitle: cfg.useFloatingDock
                        ? '已开启悬浮胶囊底栏，切换更轻盈通透'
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
                        final int cols = box.maxWidth >= 520
                            ? 5
                            : (box.maxWidth < 250 ? 3 : 4);
                        final double itemW =
                            (box.maxWidth - (cols - 1) * 10) / cols;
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
              const SizedBox(height: PrismSpacing.md),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '已预留全方位皮肤包扩展接口（PrismSkinManifest v1），后续将支持导入原创与社区自定义背景、图标及挂件皮肤包。',
                  textAlign: TextAlign.center,
                  style: PrismTypography.caption2.copyWith(
                    color: p.textTertiary,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
