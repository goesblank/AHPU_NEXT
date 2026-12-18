import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'prism_palette.dart';
import 'prism_tokens.dart';

/// 应用外观配置快照。
@immutable
class PrismThemeConfig {
  const PrismThemeConfig({
    this.themeMode = ThemeMode.system,
    this.seedPreset = PrismSeedPreset.oceanBlue,
    this.colorStyle = PrismColorStyle.tinted,
    this.useFloatingDock = true,
  });

  final ThemeMode themeMode;
  final PrismSeedPreset seedPreset;
  final PrismColorStyle colorStyle;
  final bool useFloatingDock;

  /// 用于触发单帧快照换肤的稳定状态键。
  String get visualKey =>
      '${themeMode.name}:${seedPreset.name}:${colorStyle.name}';

  PrismThemeConfig copyWith({
    ThemeMode? themeMode,
    PrismSeedPreset? seedPreset,
    PrismColorStyle? colorStyle,
    bool? useFloatingDock,
  }) {
    return PrismThemeConfig(
      themeMode: themeMode ?? this.themeMode,
      seedPreset: seedPreset ?? this.seedPreset,
      colorStyle: colorStyle ?? this.colorStyle,
      useFloatingDock: useFloatingDock ?? this.useFloatingDock,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'themeMode': themeMode.name,
      'seedPreset': seedPreset.name,
      'colorStyle': colorStyle.name,
      'useFloatingDock': useFloatingDock,
    };
  }

  factory PrismThemeConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PrismThemeConfig();
    final ThemeMode mode = ThemeMode.values.firstWhere(
      (ThemeMode m) => m.name == json['themeMode'],
      orElse: () => ThemeMode.system,
    );
    return PrismThemeConfig(
      themeMode: mode,
      seedPreset: PrismSeedPreset.fromName(json['seedPreset'] as String?),
      colorStyle: PrismColorStyle.fromName(json['colorStyle'] as String?),
      useFloatingDock: json['useFloatingDock'] as bool? ?? true,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PrismThemeConfig &&
        other.themeMode == themeMode &&
        other.seedPreset == seedPreset &&
        other.colorStyle == colorStyle &&
        other.useFloatingDock == useFloatingDock;
  }

  @override
  int get hashCode =>
      Object.hash(themeMode, seedPreset, colorStyle, useFloatingDock);
}

/// 外观主题状态控制器。
class PrismThemeController extends ChangeNotifier {
  PrismThemeController([PrismThemeConfig initial = const PrismThemeConfig()])
      : _config = initial;

  PrismThemeConfig _config;

  /// 当前外观配置。
  PrismThemeConfig get config => _config;

  void update(PrismThemeConfig next) {
    if (next == _config) return;
    _config = next;
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) => update(_config.copyWith(themeMode: mode));

  void setSeedPreset(PrismSeedPreset preset) =>
      update(_config.copyWith(seedPreset: preset));

  void setColorStyle(PrismColorStyle style) =>
      update(_config.copyWith(colorStyle: style));

  void setUseFloatingDock(bool value) =>
      update(_config.copyWith(useFloatingDock: value));
}

/// Prism `ThemeData` 构建器。
abstract final class PrismTheme {
  /// 构建完整 Material 3 主题，并挂载 `PrismPalette` 与 Android 预测性返回转场。
  static ThemeData build({
    required Brightness brightness,
    PrismSeedPreset seedPreset = PrismSeedPreset.oceanBlue,
    PrismColorStyle colorStyle = PrismColorStyle.tinted,
  }) {
    final PrismPalette p = PrismPalette.generate(
      brightness: brightness,
      seedPreset: seedPreset,
      colorStyle: colorStyle,
    );

    final ColorScheme scheme = ColorScheme(
      brightness: brightness,
      primary: p.accent,
      onPrimary: p.onAccent,
      primaryContainer: p.accentContainer,
      onPrimaryContainer: p.onAccentContainer,
      secondary: p.info,
      onSecondary: p.onAccent,
      secondaryContainer: p.infoContainer,
      onSecondaryContainer: p.onInfoContainer,
      tertiary: p.success,
      onTertiary: p.onAccent,
      tertiaryContainer: p.successContainer,
      onTertiaryContainer: p.onSuccessContainer,
      error: p.danger,
      onError: p.onAccent,
      errorContainer: p.dangerContainer,
      onErrorContainer: p.onDangerContainer,
      surface: p.surfacePage,
      onSurface: p.textPrimary,
      surfaceContainerLowest: p.surfacePage,
      surfaceContainerLow: p.surfaceCard,
      surfaceContainer: p.surfaceBlock,
      surfaceContainerHigh: p.surfaceInset,
      surfaceContainerHighest: p.surfaceInset,
      onSurfaceVariant: p.textSecondary,
      outline: p.divider,
      outlineVariant: p.hairline,
      shadow: p.shadowColor,
      scrim: Colors.black.withValues(alpha: 0.45),
      inverseSurface: p.textPrimary,
      onInverseSurface: p.surfaceCard,
      inversePrimary: p.accentContainer,
    );

    final TextTheme textTheme = TextTheme(
      displayLarge: PrismTypography.display.copyWith(color: p.textPrimary),
      headlineLarge: PrismTypography.largeTitle.copyWith(color: p.textPrimary),
      headlineMedium: PrismTypography.pageTitle.copyWith(color: p.textPrimary),
      titleLarge: PrismTypography.title2.copyWith(color: p.textPrimary),
      titleMedium: PrismTypography.headline.copyWith(color: p.textPrimary),
      titleSmall: PrismTypography.subheadline.copyWith(color: p.textPrimary),
      bodyLarge: PrismTypography.body.copyWith(color: p.textPrimary),
      bodyMedium: PrismTypography.subheadline.copyWith(color: p.textSecondary),
      bodySmall: PrismTypography.footnote.copyWith(color: p.textSecondary),
      labelLarge: PrismTypography.subheadline.copyWith(
        color: p.textPrimary,
        fontWeight: FontWeight.w600,
      ),
      labelMedium: PrismTypography.caption1.copyWith(color: p.textSecondary),
      labelSmall: PrismTypography.caption2.copyWith(color: p.textTertiary),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.surfacePage,
      canvasColor: p.surfacePage,
      textTheme: textTheme,
      dividerColor: p.divider,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.surfacePage,
        foregroundColor: p.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: PrismTypography.title3.copyWith(color: p.textPrimary),
        systemOverlayStyle: brightness == Brightness.dark
            ? SystemUiOverlayStyle.light.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: Colors.transparent,
              )
            : SystemUiOverlayStyle.dark.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: Colors.transparent,
              ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: p.onAccent,
          shape: PrismShape.rounded(PrismRadius.md),
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: PrismTypography.subheadline.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            height: 1.25,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          side: BorderSide(color: p.divider),
          shape: PrismShape.rounded(PrismRadius.md),
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: PrismTypography.subheadline.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            height: 1.25,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.isDark ? p.surfaceInset : p.textPrimary,
        contentTextStyle: PrismTypography.subheadline.copyWith(
          color: p.isDark ? p.textPrimary : Colors.white,
        ),
        shape: PrismShape.rounded(PrismRadius.md),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surfaceCard,
        shape: PrismShape.rounded(PrismRadius.sheet),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surfaceCard,
        surfaceTintColor: Colors.transparent,
        shape: PrismShape.sheetTop(),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surfaceCard,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: p.shadowColor,
        shape: PrismShape.rounded(22),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surfaceBlock,
        floatingLabelBehavior: FloatingLabelBehavior.auto,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        hintStyle: PrismTypography.body.copyWith(color: p.textTertiary),
        labelStyle: PrismTypography.subheadline.copyWith(
          color: p.textSecondary,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(PrismRadius.md),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(PrismRadius.md),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(PrismRadius.md),
          borderSide: BorderSide(color: p.accent, width: 1.4),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith<Color>(
          (Set<WidgetState> states) => states.contains(WidgetState.selected)
              ? Colors.white
              : (p.isDark ? const Color(0xFFB4BDCB) : Colors.white),
        ),
        trackColor: WidgetStateProperty.resolveWith<Color>(
          (Set<WidgetState> states) => states.contains(WidgetState.selected)
              ? p.accent
              : p.surfaceInset,
        ),
        trackOutlineColor: WidgetStateProperty.all<Color>(Colors.transparent),
      ),
      extensions: <ThemeExtension<dynamic>>[p],
    );
  }
}
