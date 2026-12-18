import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'prism_tokens.dart';

/// 6 款内置主题种子色预设。
enum PrismSeedPreset {
  oceanBlue('海韵蓝', Color(0xFF0082EF)),
  amberGlow('琥珀暖橙', Color(0xFFFF8A2B)),
  bambooTeal('翠竹青绿', Color(0xFF0D9488)),
  crimsonInk('徽墨绯红', Color(0xFFDC2655)),
  starryViolet('星夜紫罗兰', Color(0xFF6D5DF6)),
  graphiteMinimal('极简石墨', Color(0xFF475569));

  const PrismSeedPreset(this.label, this.seedColor);

  /// 中文展示名。
  final String label;

  /// 主题种子色。
  final Color seedColor;

  /// 按名称还原预设，未知值回退海韵蓝。
  static PrismSeedPreset fromName(String? name) {
    for (final PrismSeedPreset value in values) {
      if (value.name == name) return value;
    }
    return PrismSeedPreset.oceanBlue;
  }
}

/// 3 种色彩渲染风格。
enum PrismColorStyle {
  /// 鲜明高饱和，强调交互主色。
  vivid('鲜明'),

  /// 表面带明显主色微染，整体更统一柔和。
  tinted('微染'),

  /// 低饱和克制风，适合长时间阅读。
  soft('柔和');

  const PrismColorStyle(this.label);

  /// 中文展示名。
  final String label;

  /// 按名称还原风格，未知值回退微染。
  static PrismColorStyle fromName(String? name) {
    for (final PrismColorStyle value in values) {
      if (value.name == name) return value;
    }
    return PrismColorStyle.tinted;
  }
}

/// Prism 全局语义调色板。
///
/// 通过 `ThemeExtension` 挂在 `ThemeData` 上，所有界面统一经由 `PrismPalette.of(context)` 取色，
/// 自动适配明暗模式、6 种子色与 3 种色彩风格，并保证全部文字与容器对比度满足 WCAG AA（>= 4.5:1）。
@immutable
class PrismPalette extends ThemeExtension<PrismPalette> {
  const PrismPalette({
    required this.brightness,
    required this.seedPreset,
    required this.colorStyle,
    required this.accent,
    required this.onAccent,
    required this.accentContainer,
    required this.onAccentContainer,
    required this.surfacePage,
    required this.surfaceCard,
    required this.surfaceBlock,
    required this.surfaceInset,
    required this.floatingDock,
    required this.dockIndicator,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.hairline,
    required this.divider,
    required this.shadowColor,
    required this.success,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.danger,
    required this.dangerContainer,
    required this.onDangerContainer,
    required this.info,
    required this.infoContainer,
    required this.onInfoContainer,
  });

  final Brightness brightness;
  final PrismSeedPreset seedPreset;
  final PrismColorStyle colorStyle;

  final Color accent;
  final Color onAccent;
  final Color accentContainer;
  final Color onAccentContainer;

  final Color surfacePage;
  final Color surfaceCard;
  final Color surfaceBlock;
  final Color surfaceInset;
  final Color floatingDock;
  final Color dockIndicator;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;

  final Color hairline;
  final Color divider;
  final Color shadowColor;

  final Color success;
  final Color successContainer;
  final Color onSuccessContainer;

  final Color warning;
  final Color warningContainer;
  final Color onWarningContainer;

  final Color danger;
  final Color dangerContainer;
  final Color onDangerContainer;

  final Color info;
  final Color infoContainer;
  final Color onInfoContainer;

  /// 是否处于深色模式。
  bool get isDark => brightness == Brightness.dark;

  /// 按表面层级返回对应背景色。
  Color surfaceFor(PrismSurfaceLevel level) {
    return switch (level) {
      PrismSurfaceLevel.page => surfacePage,
      PrismSurfaceLevel.card => surfaceCard,
      PrismSurfaceLevel.block => surfaceBlock,
      PrismSurfaceLevel.inset => surfaceInset,
    };
  }

  /// 从当前上下文获取调色板；未挂载时自动退回默认海韵蓝配置。
  static PrismPalette of(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return theme.extension<PrismPalette>() ??
        PrismPalette.generate(
          brightness: theme.brightness,
          seedPreset: PrismSeedPreset.oceanBlue,
          colorStyle: PrismColorStyle.tinted,
        );
  }

  /// 计算两种颜色的 WCAG 2.1 对比度（1.0 ~ 21.0）。
  static double contrastRatio(Color a, Color b) {
    final double l1 = a.computeLuminance();
    final double l2 = b.computeLuminance();
    final double hi = math.max(l1, l2);
    final double lo = math.min(l1, l2);
    return (hi + 0.05) / (lo + 0.05);
  }

  /// 为给定背景色挑出满足最小对比度的前景色。
  static Color _ensureContrast({
    required Color foreground,
    required Color background,
    double minRatio = 4.5,
  }) {
    if (contrastRatio(foreground, background) >= minRatio) {
      return foreground;
    }
    final bool bgIsDark = background.computeLuminance() < 0.35;
    final Color target = bgIsDark ? Colors.white : const Color(0xFF0B0E14);
    for (int step = 1; step <= 20; step++) {
      final Color candidate = Color.lerp(foreground, target, step / 20.0)!;
      if (contrastRatio(candidate, background) >= minRatio) {
        return candidate;
      }
    }
    return target;
  }

  /// 按色相与微染强度生成调色板。
  factory PrismPalette.generate({
    required Brightness brightness,
    required PrismSeedPreset seedPreset,
    required PrismColorStyle colorStyle,
  }) {
    final bool dark = brightness == Brightness.dark;
    final HSLColor seedHsl = HSLColor.fromColor(seedPreset.seedColor);

    // 风格系数：控制主色饱和度与中性表面微染强度
    final double accentSatScale = switch (colorStyle) {
      PrismColorStyle.vivid => 1.0,
      PrismColorStyle.tinted => 0.90,
      PrismColorStyle.soft => 0.72,
    };
    final double tintStrength = switch (colorStyle) {
      PrismColorStyle.vivid => 0.016,
      PrismColorStyle.tinted => 0.042,
      PrismColorStyle.soft => 0.022,
    };
    final double darkTintStrength = tintStrength * 0.42;

    final double accentSat = (seedHsl.saturation * accentSatScale).clamp(
      0.16,
      0.96,
    );

    // 四级表面色阶（对齐 FlClash 无边框阶梯：浅色冷灰画布→纯白主卡→微灰子卡；深色炭黑严格递增）
    final Color pageBase =
        dark ? const Color(0xFF0E1013) : const Color(0xFFF2F3F7);
    final Color cardBase =
        dark ? const Color(0xFF191B1F) : const Color(0xFFFFFFFF);
    final Color blockBase =
        dark ? const Color(0xFF24262B) : const Color(0xFFF3F4F8);
    final Color insetBase =
        dark ? const Color(0xFF2E323A) : const Color(0xFFEAECEF);

    final Color tintColor = HSLColor.fromAHSL(
      1,
      seedHsl.hue,
      math.min(0.65, seedHsl.saturation),
      dark ? 0.56 : 0.46,
    ).toColor();

    final Color surfacePage = Color.lerp(
      pageBase,
      tintColor,
      dark ? darkTintStrength * 0.5 : tintStrength,
    )!;
    final Color surfaceCard = Color.lerp(
      cardBase,
      tintColor,
      dark ? darkTintStrength * 0.7 : tintStrength * 0.08,
    )!;
    final Color surfaceBlock = Color.lerp(
      blockBase,
      tintColor,
      dark ? darkTintStrength * 0.85 : tintStrength * 0.75,
    )!;
    final Color surfaceInset = Color.lerp(
      insetBase,
      tintColor,
      dark ? darkTintStrength : tintStrength * 0.95,
    )!;
    final Color floatingDock = Color.lerp(
      dark ? const Color(0xFF1E2025) : const Color(0xFFFFFFFF),
      tintColor,
      dark ? darkTintStrength * 0.6 : tintStrength * 0.12,
    )!;
    final Color dockIndicator = Color.lerp(
      dark ? const Color(0xFF2E323A) : const Color(0xFFEEF0F4),
      tintColor,
      dark ? darkTintStrength * 0.9 : tintStrength * 0.55,
    )!;

    // 主强调色：自动调光以确保作为文字或实心按钮底色时均清晰可读
    final Color rawAccent = HSLColor.fromAHSL(
      1,
      seedHsl.hue,
      accentSat,
      dark ? 0.62 : 0.43,
    ).toColor();

    final Color accent = _ensureContrast(
      foreground: rawAccent,
      background: surfaceCard,
      minRatio: dark ? 4.5 : 4.5,
    );

    final Color onAccent = contrastRatio(Colors.white, accent) >= 4.5
        ? Colors.white
        : _ensureContrast(
            foreground: const Color(0xFF0B0E14),
            background: accent,
            minRatio: 4.5,
          );

    final Color accentContainer = Color.lerp(
      surfaceCard,
      accent,
      dark ? 0.24 : 0.13,
    )!;
    final Color onAccentContainer = _ensureContrast(
      foreground: dark
          ? HSLColor.fromAHSL(1, seedHsl.hue, accentSat, 0.86).toColor()
          : HSLColor.fromAHSL(1, seedHsl.hue, accentSat, 0.30).toColor(),
      background: accentContainer,
      minRatio: 4.6,
    );

    // 文字色阶（确保正文、副文、脚注在卡片和嵌套块上均达到 AA 4.5:1）
    final Color textPrimary =
        dark ? const Color(0xFFF4F6FA) : const Color(0xFF11141C);
    final Color textSecondary = _ensureContrast(
      foreground: dark ? const Color(0xFFB4BDCB) : const Color(0xFF4A5365),
      background: surfaceBlock,
      minRatio: 4.6,
    );
    final Color textTertiary = _ensureContrast(
      foreground: dark ? const Color(0xFF939EB0) : const Color(0xFF5D6678),
      background: surfaceBlock,
      minRatio: 4.5,
    );

    // 语义状态色构造器
    (Color, Color, Color) statusTriple(double hue, double sat) {
      final Color raw = HSLColor.fromAHSL(
        1,
        hue,
        sat,
        dark ? 0.62 : 0.36,
      ).toColor();
      final Color fg = _ensureContrast(
        foreground: raw,
        background: surfaceCard,
        minRatio: 4.5,
      );
      final Color container = Color.lerp(
        surfaceCard,
        raw,
        dark ? 0.22 : 0.12,
      )!;
      final Color onContainer = _ensureContrast(
        foreground: dark
            ? HSLColor.fromAHSL(1, hue, sat * 0.9, 0.84).toColor()
            : HSLColor.fromAHSL(1, hue, sat, 0.28).toColor(),
        background: container,
        minRatio: 4.6,
      );
      return (fg, container, onContainer);
    }

    final (Color success, Color successContainer, Color onSuccessContainer) =
        statusTriple(148, 0.62);
    final (Color warning, Color warningContainer, Color onWarningContainer) =
        statusTriple(34, 0.82);
    final (Color danger, Color dangerContainer, Color onDangerContainer) =
        statusTriple(354, 0.76);
    final (Color info, Color infoContainer, Color onInfoContainer) =
        statusTriple(208, 0.78);

    return PrismPalette(
      brightness: brightness,
      seedPreset: seedPreset,
      colorStyle: colorStyle,
      accent: accent,
      onAccent: onAccent,
      accentContainer: accentContainer,
      onAccentContainer: onAccentContainer,
      surfacePage: surfacePage,
      surfaceCard: surfaceCard,
      surfaceBlock: surfaceBlock,
      surfaceInset: surfaceInset,
      floatingDock: floatingDock,
      dockIndicator: dockIndicator,
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textTertiary: textTertiary,
      hairline: dark
          ? Colors.white.withValues(alpha: 0.06)
          : Colors.black.withValues(alpha: 0.05),
      divider: dark
          ? Colors.white.withValues(alpha: 0.07)
          : Colors.black.withValues(alpha: 0.06),
      shadowColor: dark
          ? Colors.black.withValues(alpha: 0.42)
          : const Color(0xFF0E172A).withValues(alpha: 0.08),
      success: success,
      successContainer: successContainer,
      onSuccessContainer: onSuccessContainer,
      warning: warning,
      warningContainer: warningContainer,
      onWarningContainer: onWarningContainer,
      danger: danger,
      dangerContainer: dangerContainer,
      onDangerContainer: onDangerContainer,
      info: info,
      infoContainer: infoContainer,
      onInfoContainer: onInfoContainer,
    );
  }

  @override
  PrismPalette copyWith({
    Brightness? brightness,
    PrismSeedPreset? seedPreset,
    PrismColorStyle? colorStyle,
    Color? accent,
    Color? onAccent,
    Color? accentContainer,
    Color? onAccentContainer,
    Color? surfacePage,
    Color? surfaceCard,
    Color? surfaceBlock,
    Color? surfaceInset,
    Color? floatingDock,
    Color? dockIndicator,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? hairline,
    Color? divider,
    Color? shadowColor,
    Color? success,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? danger,
    Color? dangerContainer,
    Color? onDangerContainer,
    Color? info,
    Color? infoContainer,
    Color? onInfoContainer,
  }) {
    return PrismPalette(
      brightness: brightness ?? this.brightness,
      seedPreset: seedPreset ?? this.seedPreset,
      colorStyle: colorStyle ?? this.colorStyle,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      accentContainer: accentContainer ?? this.accentContainer,
      onAccentContainer: onAccentContainer ?? this.onAccentContainer,
      surfacePage: surfacePage ?? this.surfacePage,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceBlock: surfaceBlock ?? this.surfaceBlock,
      surfaceInset: surfaceInset ?? this.surfaceInset,
      floatingDock: floatingDock ?? this.floatingDock,
      dockIndicator: dockIndicator ?? this.dockIndicator,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      hairline: hairline ?? this.hairline,
      divider: divider ?? this.divider,
      shadowColor: shadowColor ?? this.shadowColor,
      success: success ?? this.success,
      successContainer: successContainer ?? this.successContainer,
      onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      danger: danger ?? this.danger,
      dangerContainer: dangerContainer ?? this.dangerContainer,
      onDangerContainer: onDangerContainer ?? this.onDangerContainer,
      info: info ?? this.info,
      infoContainer: infoContainer ?? this.infoContainer,
      onInfoContainer: onInfoContainer ?? this.onInfoContainer,
    );
  }

  @override
  PrismPalette lerp(ThemeExtension<PrismPalette>? other, double t) {
    if (other is! PrismPalette) return this;
    return PrismPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      seedPreset: t < 0.5 ? seedPreset : other.seedPreset,
      colorStyle: t < 0.5 ? colorStyle : other.colorStyle,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentContainer: Color.lerp(accentContainer, other.accentContainer, t)!,
      onAccentContainer: Color.lerp(
        onAccentContainer,
        other.onAccentContainer,
        t,
      )!,
      surfacePage: Color.lerp(surfacePage, other.surfacePage, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceBlock: Color.lerp(surfaceBlock, other.surfaceBlock, t)!,
      surfaceInset: Color.lerp(surfaceInset, other.surfaceInset, t)!,
      floatingDock: Color.lerp(floatingDock, other.floatingDock, t)!,
      dockIndicator: Color.lerp(dockIndicator, other.dockIndicator, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      shadowColor: Color.lerp(shadowColor, other.shadowColor, t)!,
      success: Color.lerp(success, other.success, t)!,
      successContainer: Color.lerp(
        successContainer,
        other.successContainer,
        t,
      )!,
      onSuccessContainer: Color.lerp(
        onSuccessContainer,
        other.onSuccessContainer,
        t,
      )!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(
        warningContainer,
        other.warningContainer,
        t,
      )!,
      onWarningContainer: Color.lerp(
        onWarningContainer,
        other.onWarningContainer,
        t,
      )!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerContainer: Color.lerp(dangerContainer, other.dangerContainer, t)!,
      onDangerContainer: Color.lerp(
        onDangerContainer,
        other.onDangerContainer,
        t,
      )!,
      info: Color.lerp(info, other.info, t)!,
      infoContainer: Color.lerp(infoContainer, other.infoContainer, t)!,
      onInfoContainer: Color.lerp(onInfoContainer, other.onInfoContainer, t)!,
    );
  }
}
