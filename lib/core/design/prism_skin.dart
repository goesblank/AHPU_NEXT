import 'package:flutter/material.dart';

import 'prism_palette.dart';
import 'prism_theme.dart';

/// 支持皮肤插槽的页面标识。
enum PrismSkinPage {
  home,
  study,
  profile,
  timetable,
  academic,
  secondClass,
  electricity,
}

/// 空状态角色插画场景标识。
enum PrismEmptyScene {
  noClassToday,
  weekendFree,
  noExam,
  noSearchResult,
  noNotice,
}

/// 底部/侧边导航栏单项双态图标插槽。
@immutable
class PrismSkinNavIconSlot {
  const PrismSkinNavIconSlot({
    this.idleAsset,
    this.activeAsset,
  });

  final String? idleAsset;
  final String? activeAsset;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (idleAsset != null) 'idleAsset': idleAsset,
    if (activeAsset != null) 'activeAsset': activeAsset,
  };

  factory PrismSkinNavIconSlot.fromJson(Map<String, dynamic> json) {
    return PrismSkinNavIconSlot(
      idleAsset: json['idleAsset'] as String?,
      activeAsset: json['activeAsset'] as String?,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PrismSkinNavIconSlot &&
        other.idleAsset == idleAsset &&
        other.activeAsset == activeAsset;
  }

  @override
  int get hashCode => Object.hash(idleAsset, activeAsset);
}

/// 全方位视觉素材路径映射（相对皮肤包根目录或内置 asset 路径；全部可空）。
@immutable
class PrismSkinAssetSlots {
  const PrismSkinAssetSlots({
    this.globalBackground,
    this.backgroundTile = false,
    this.backgroundScrimAlpha = 0.0,
    this.homeHeaderArt,
    this.studyHeaderArt,
    this.profileHeaderArt,
    this.timetableBackground,
    this.dockBackground,
    this.navIcons = const <String, PrismSkinNavIconSlot>{},
    this.emptyStateArts = const <String, String>{},
    this.progressThumbArt,
    this.cardCornerSticker,
  });

  final String? globalBackground;
  final bool backgroundTile;
  final double backgroundScrimAlpha;
  final String? homeHeaderArt;
  final String? studyHeaderArt;
  final String? profileHeaderArt;
  final String? timetableBackground;
  final String? dockBackground;
  final Map<String, PrismSkinNavIconSlot> navIcons;
  final Map<String, String> emptyStateArts;
  final String? progressThumbArt;
  final String? cardCornerSticker;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (globalBackground != null) 'globalBackground': globalBackground,
    if (backgroundTile) 'backgroundTile': backgroundTile,
    if (backgroundScrimAlpha > 0) 'backgroundScrimAlpha': backgroundScrimAlpha,
    if (homeHeaderArt != null) 'homeHeaderArt': homeHeaderArt,
    if (studyHeaderArt != null) 'studyHeaderArt': studyHeaderArt,
    if (profileHeaderArt != null) 'profileHeaderArt': profileHeaderArt,
    if (timetableBackground != null) 'timetableBackground': timetableBackground,
    if (dockBackground != null) 'dockBackground': dockBackground,
    if (navIcons.isNotEmpty)
      'navIcons': <String, Map<String, dynamic>>{
        for (final MapEntry<String, PrismSkinNavIconSlot> e in navIcons.entries)
          e.key: e.value.toJson(),
      },
    if (emptyStateArts.isNotEmpty) 'emptyStateArts': emptyStateArts,
    if (progressThumbArt != null) 'progressThumbArt': progressThumbArt,
    if (cardCornerSticker != null) 'cardCornerSticker': cardCornerSticker,
  };

  factory PrismSkinAssetSlots.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PrismSkinAssetSlots();
    final Map<String, PrismSkinNavIconSlot> icons =
        <String, PrismSkinNavIconSlot>{};
    final Object? rawIcons = json['navIcons'];
    if (rawIcons is Map) {
      for (final MapEntry<dynamic, dynamic> e in rawIcons.entries) {
        if (e.value is Map) {
          icons['${e.key}'] = PrismSkinNavIconSlot.fromJson(
            Map<String, dynamic>.from(e.value as Map),
          );
        }
      }
    }
    final Map<String, String> emptyArts = <String, String>{};
    final Object? rawEmpty = json['emptyStateArts'];
    if (rawEmpty is Map) {
      for (final MapEntry<dynamic, dynamic> e in rawEmpty.entries) {
        if (e.value is String && (e.value as String).isNotEmpty) {
          emptyArts['${e.key}'] = e.value as String;
        }
      }
    }
    final num? scrim = json['backgroundScrimAlpha'] as num?;
    return PrismSkinAssetSlots(
      globalBackground: json['globalBackground'] as String?,
      backgroundTile: json['backgroundTile'] as bool? ?? false,
      backgroundScrimAlpha: (scrim?.toDouble() ?? 0.0).clamp(0.0, 0.9),
      homeHeaderArt: json['homeHeaderArt'] as String?,
      studyHeaderArt: json['studyHeaderArt'] as String?,
      profileHeaderArt: json['profileHeaderArt'] as String?,
      timetableBackground: json['timetableBackground'] as String?,
      dockBackground: json['dockBackground'] as String?,
      navIcons: Map<String, PrismSkinNavIconSlot>.unmodifiable(icons),
      emptyStateArts: Map<String, String>.unmodifiable(emptyArts),
      progressThumbArt: json['progressThumbArt'] as String?,
      cardCornerSticker: json['cardCornerSticker'] as String?,
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is! PrismSkinAssetSlots) return false;
    if (other.globalBackground != globalBackground ||
        other.backgroundTile != backgroundTile ||
        other.backgroundScrimAlpha != backgroundScrimAlpha ||
        other.homeHeaderArt != homeHeaderArt ||
        other.studyHeaderArt != studyHeaderArt ||
        other.profileHeaderArt != profileHeaderArt ||
        other.timetableBackground != timetableBackground ||
        other.dockBackground != dockBackground ||
        other.progressThumbArt != progressThumbArt ||
        other.cardCornerSticker != cardCornerSticker ||
        other.navIcons.length != navIcons.length ||
        other.emptyStateArts.length != emptyStateArts.length) {
      return false;
    }
    for (final MapEntry<String, PrismSkinNavIconSlot> e in navIcons.entries) {
      if (other.navIcons[e.key] != e.value) return false;
    }
    for (final MapEntry<String, String> e in emptyStateArts.entries) {
      if (other.emptyStateArts[e.key] != e.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    globalBackground,
    backgroundTile,
    backgroundScrimAlpha,
    homeHeaderArt,
    studyHeaderArt,
    profileHeaderArt,
    timetableBackground,
    dockBackground,
    progressThumbArt,
    cardCornerSticker,
    Object.hashAllUnordered(
      navIcons.entries.map(
        (MapEntry<String, PrismSkinNavIconSlot> e) => Object.hash(e.key, e.value),
      ),
    ),
    Object.hashAllUnordered(
      emptyStateArts.entries.map(
        (MapEntry<String, String> e) => Object.hash(e.key, e.value),
      ),
    ),
  );
}

/// 皮肤包清单 Schema v1（面向未来 `.ahputheme` 本地皮肤包与社区原创主题分享）。
@immutable
class PrismSkinManifest {
  const PrismSkinManifest({
    this.schemaVersion = 1,
    required this.id,
    required this.name,
    required this.description,
    this.author = 'AHPU Next',
    this.seedPreset = PrismSeedPreset.oceanBlue,
    this.customSeedArgb,
    this.colorStyle = PrismColorStyle.tinted,
    this.preferredMode,
    this.pureBlackDark = false,
    this.surfaceStyle = PrismSurfaceStyle.elevated,
    this.cardOpacity = 1.0,
    this.fontFamily,
    this.coursePaletteArgbs,
    this.suggestedAppIconKey,
    this.assets = const PrismSkinAssetSlots(),
  });

  final int schemaVersion;
  final String id;
  final String name;
  final String description;
  final String author;
  final PrismSeedPreset seedPreset;
  final int? customSeedArgb;
  final PrismColorStyle colorStyle;
  final ThemeMode? preferredMode;
  final bool pureBlackDark;
  final PrismSurfaceStyle surfaceStyle;
  final double cardOpacity;
  final String? fontFamily;
  final List<int>? coursePaletteArgbs;
  final String? suggestedAppIconKey;
  final PrismSkinAssetSlots assets;

  /// 该主题包的有效种子色（自定义色优先于预设）。
  Color get effectiveSeedColor =>
      customSeedArgb != null ? Color(customSeedArgb!) : seedPreset.seedColor;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'schemaVersion': schemaVersion,
    'id': id,
    'name': name,
    'description': description,
    'author': author,
    'seedPreset': seedPreset.name,
    if (customSeedArgb != null) 'customSeedArgb': customSeedArgb,
    'colorStyle': colorStyle.name,
    if (preferredMode != null) 'preferredMode': preferredMode!.name,
    'pureBlackDark': pureBlackDark,
    'surfaceStyle': surfaceStyle.name,
    'cardOpacity': cardOpacity,
    if (fontFamily != null) 'fontFamily': fontFamily,
    if (coursePaletteArgbs != null) 'coursePaletteArgbs': coursePaletteArgbs,
    if (suggestedAppIconKey != null) 'suggestedAppIconKey': suggestedAppIconKey,
    'assets': assets.toJson(),
  };

  factory PrismSkinManifest.fromJson(Map<String, dynamic> json) {
    final String? rawMode = json['preferredMode'] as String?;
    ThemeMode? preferred;
    if (rawMode != null) {
      for (final ThemeMode m in ThemeMode.values) {
        if (m.name == rawMode) {
          preferred = m;
          break;
        }
      }
    }
    List<int>? coursePalette;
    final Object? rawPal = json['coursePaletteArgbs'];
    if (rawPal is List) {
      final List<int> parsed = <int>[
        for (final Object? v in rawPal)
          if (v is int) v,
      ];
      if (parsed.isNotEmpty) {
        coursePalette = List<int>.unmodifiable(parsed);
      }
    }
    final num? rawOpacity = json['cardOpacity'] as num?;
    return PrismSkinManifest(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      id: '${json['id'] ?? 'custom'}',
      name: '${json['name'] ?? '自定义主题'}',
      description: '${json['description'] ?? ''}',
      author: '${json['author'] ?? 'AHPU Next'}',
      seedPreset: PrismSeedPreset.fromName(json['seedPreset'] as String?),
      customSeedArgb: (json['customSeedArgb'] as num?)?.toInt(),
      colorStyle: PrismColorStyle.fromName(json['colorStyle'] as String?),
      preferredMode: preferred,
      pureBlackDark: json['pureBlackDark'] as bool? ?? false,
      surfaceStyle: PrismSurfaceStyle.fromName(json['surfaceStyle'] as String?),
      cardOpacity: (rawOpacity?.toDouble() ?? 1.0).clamp(0.55, 1.0),
      fontFamily: json['fontFamily'] as String?,
      coursePaletteArgbs: coursePalette,
      suggestedAppIconKey: json['suggestedAppIconKey'] as String?,
      assets: PrismSkinAssetSlots.fromJson(
        json['assets'] is Map
            ? Map<String, dynamic>.from(json['assets'] as Map)
            : null,
      ),
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is! PrismSkinManifest) return false;
    if (other.schemaVersion != schemaVersion ||
        other.id != id ||
        other.name != name ||
        other.description != description ||
        other.author != author ||
        other.seedPreset != seedPreset ||
        other.customSeedArgb != customSeedArgb ||
        other.colorStyle != colorStyle ||
        other.preferredMode != preferredMode ||
        other.pureBlackDark != pureBlackDark ||
        other.surfaceStyle != surfaceStyle ||
        other.cardOpacity != cardOpacity ||
        other.fontFamily != fontFamily ||
        other.suggestedAppIconKey != suggestedAppIconKey ||
        other.assets != assets) {
      return false;
    }
    final List<int>? a = coursePaletteArgbs;
    final List<int>? b = other.coursePaletteArgbs;
    if (a == null && b == null) return true;
    if (a == null || b == null || a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    schemaVersion,
    id,
    name,
    description,
    author,
    seedPreset,
    customSeedArgb,
    colorStyle,
    preferredMode,
    pureBlackDark,
    surfaceStyle,
    cardOpacity,
    fontFamily,
    suggestedAppIconKey,
    assets,
  );
}

typedef PrismSkinPageBuilder = Widget? Function(
  BuildContext context,
  PrismSkinPage page,
);
typedef PrismSkinNavIconBuilder = Widget? Function(
  BuildContext context,
  String tabId, {
  required bool active,
  required Color fallbackColor,
});
typedef PrismSkinEmptyArtBuilder = Widget? Function(
  BuildContext context,
  PrismEmptyScene scene,
);
typedef PrismSkinWidgetBuilder = Widget? Function(BuildContext context);

/// 挂载在 `ThemeData` 上的运行时全方位皮肤扩展。
///
/// 默认实现所有视觉插槽均返回 `null`，保持零额外层叠与零重绘开销；
/// 未来挂载外部原创/联名 `.ahputheme` 皮肤包时，只需提供对应 builder 即可全覆盖换皮。
@immutable
class PrismThemeSkin extends ThemeExtension<PrismThemeSkin> {
  const PrismThemeSkin({
    this.manifest,
    this.surfaceStyle = PrismSurfaceStyle.elevated,
    this.cardOpacity = 1.0,
    this.pageBackgroundBuilder,
    this.headerDecorationBuilder,
    this.navIconBuilder,
    this.emptyStateArtBuilder,
    this.progressThumbBuilder,
  });

  const PrismThemeSkin.standard({
    this.surfaceStyle = PrismSurfaceStyle.elevated,
    this.cardOpacity = 1.0,
  }) : manifest = null,
       pageBackgroundBuilder = null,
       headerDecorationBuilder = null,
       navIconBuilder = null,
       emptyStateArtBuilder = null,
       progressThumbBuilder = null;

  final PrismSkinManifest? manifest;
  final PrismSurfaceStyle surfaceStyle;
  final double cardOpacity;
  final PrismSkinPageBuilder? pageBackgroundBuilder;
  final PrismSkinPageBuilder? headerDecorationBuilder;
  final PrismSkinNavIconBuilder? navIconBuilder;
  final PrismSkinEmptyArtBuilder? emptyStateArtBuilder;
  final PrismSkinWidgetBuilder? progressThumbBuilder;

  /// 获取当前上下文挂载的皮肤扩展。
  static PrismThemeSkin of(BuildContext context) {
    return Theme.of(context).extension<PrismThemeSkin>() ??
        const PrismThemeSkin.standard();
  }

  Widget? buildPageBackground(BuildContext context, PrismSkinPage page) =>
      pageBackgroundBuilder?.call(context, page);

  Widget? buildHeaderDecoration(BuildContext context, PrismSkinPage page) =>
      headerDecorationBuilder?.call(context, page);

  Widget? buildNavIcon(
    BuildContext context,
    String tabId, {
    required bool active,
    required Color fallbackColor,
  }) => navIconBuilder?.call(
    context,
    tabId,
    active: active,
    fallbackColor: fallbackColor,
  );

  Widget? buildEmptyStateArt(BuildContext context, PrismEmptyScene scene) =>
      emptyStateArtBuilder?.call(context, scene);

  Widget? buildProgressThumb(BuildContext context) =>
      progressThumbBuilder?.call(context);

  @override
  PrismThemeSkin copyWith({
    PrismSkinManifest? manifest,
    PrismSurfaceStyle? surfaceStyle,
    double? cardOpacity,
    PrismSkinPageBuilder? pageBackgroundBuilder,
    PrismSkinPageBuilder? headerDecorationBuilder,
    PrismSkinNavIconBuilder? navIconBuilder,
    PrismSkinEmptyArtBuilder? emptyStateArtBuilder,
    PrismSkinWidgetBuilder? progressThumbBuilder,
  }) {
    return PrismThemeSkin(
      manifest: manifest ?? this.manifest,
      surfaceStyle: surfaceStyle ?? this.surfaceStyle,
      cardOpacity: cardOpacity ?? this.cardOpacity,
      pageBackgroundBuilder:
          pageBackgroundBuilder ?? this.pageBackgroundBuilder,
      headerDecorationBuilder:
          headerDecorationBuilder ?? this.headerDecorationBuilder,
      navIconBuilder: navIconBuilder ?? this.navIconBuilder,
      emptyStateArtBuilder: emptyStateArtBuilder ?? this.emptyStateArtBuilder,
      progressThumbBuilder: progressThumbBuilder ?? this.progressThumbBuilder,
    );
  }

  @override
  PrismThemeSkin lerp(ThemeExtension<PrismThemeSkin>? other, double t) {
    if (other is! PrismThemeSkin) return this;
    return PrismThemeSkin(
      manifest: t < 0.5 ? manifest : other.manifest,
      surfaceStyle: t < 0.5 ? surfaceStyle : other.surfaceStyle,
      cardOpacity: cardOpacity + (other.cardOpacity - cardOpacity) * t,
      pageBackgroundBuilder:
          t < 0.5 ? pageBackgroundBuilder : other.pageBackgroundBuilder,
      headerDecorationBuilder:
          t < 0.5 ? headerDecorationBuilder : other.headerDecorationBuilder,
      navIconBuilder: t < 0.5 ? navIconBuilder : other.navIconBuilder,
      emptyStateArtBuilder:
          t < 0.5 ? emptyStateArtBuilder : other.emptyStateArtBuilder,
      progressThumbBuilder:
          t < 0.5 ? progressThumbBuilder : other.progressThumbBuilder,
    );
  }
}

/// 皮肤注册中心：内置 6 套原创合规主题包，并预留外部皮肤包注册入口。
abstract final class PrismSkinRegistry {
  static const List<PrismSkinManifest> builtInManifests = <PrismSkinManifest>[
    PrismSkinManifest(
      id: 'classic_ocean',
      name: '经典海韵',
      description: '清透学院蓝与柔和微染卡片，默认日常主题。',
      seedPreset: PrismSeedPreset.oceanBlue,
      colorStyle: PrismColorStyle.tinted,
      surfaceStyle: PrismSurfaceStyle.elevated,
    ),
    PrismSkinManifest(
      id: 'huizhou_paper',
      name: '徽州素笺',
      description: '绯红朱印配轻描边宣纸感，适合日间阅读。',
      seedPreset: PrismSeedPreset.crimsonInk,
      colorStyle: PrismColorStyle.soft,
      preferredMode: ThemeMode.light,
      surfaceStyle: PrismSurfaceStyle.outlined,
    ),
    PrismSkinManifest(
      id: 'mengxi_bamboo',
      name: '梦溪竹韵',
      description: '青竹雅绿与均衡层次，灵感源自梦溪校区。',
      seedPreset: PrismSeedPreset.bambooTeal,
      colorStyle: PrismColorStyle.tinted,
      surfaceStyle: PrismSurfaceStyle.elevated,
    ),
    PrismSkinManifest(
      id: 'pure_oled',
      name: '纯黑 OLED',
      description: '真黑像素关断配极简描边，夜间护眼更省电。',
      seedPreset: PrismSeedPreset.graphiteMinimal,
      colorStyle: PrismColorStyle.vivid,
      preferredMode: ThemeMode.dark,
      pureBlackDark: true,
      surfaceStyle: PrismSurfaceStyle.outlined,
    ),
    PrismSkinManifest(
      id: 'starry_aurora',
      name: '星夜极光',
      description: '深邃星夜紫与鲜明强调色，灵动层次感。',
      seedPreset: PrismSeedPreset.starryViolet,
      colorStyle: PrismColorStyle.vivid,
      preferredMode: ThemeMode.dark,
      surfaceStyle: PrismSurfaceStyle.elevated,
    ),
    PrismSkinManifest(
      id: 'morandi_mist',
      name: '莫兰迪雾蓝',
      description: '低饱和灰蓝与克制线条，长时间浏览不疲劳。',
      seedPreset: PrismSeedPreset.oceanBlue,
      customSeedArgb: 0xFF5B7C99,
      colorStyle: PrismColorStyle.soft,
      surfaceStyle: PrismSurfaceStyle.outlined,
    ),
  ];

  static final List<PrismSkinManifest> _externalManifests =
      <PrismSkinManifest>[];

  /// 全部可用主题包（内置 + 后续注册的外部皮肤包）。
  static List<PrismSkinManifest> get allManifests =>
      List<PrismSkinManifest>.unmodifiable(<PrismSkinManifest>[
        ...builtInManifests,
        ..._externalManifests,
      ]);

  /// 注册外部皮肤包清单（供后续 `.ahputheme` 本地导入器调用）。
  static void registerExternalSkin(PrismSkinManifest manifest) {
    _externalManifests.removeWhere(
      (PrismSkinManifest m) => m.id == manifest.id,
    );
    _externalManifests.add(manifest);
  }

  /// 清空测试期注册的外部皮肤包。
  @visibleForTesting
  static void clearExternalSkins() => _externalManifests.clear();

  /// 按 ID 查找主题包清单。
  static PrismSkinManifest? byId(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final PrismSkinManifest m in allManifests) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// 按当前外观配置解析运行时 `PrismThemeSkin` 扩展。
  static PrismThemeSkin resolveSkin(PrismThemeConfig config) {
    final PrismSkinManifest? manifest = byId(config.activeSkinId);
    return PrismThemeSkin(
      manifest: manifest,
      surfaceStyle: config.surfaceStyle,
      cardOpacity: manifest?.cardOpacity ?? 1.0,
    );
  }
}

/// 页面背景皮肤插槽容器：始终保持固定 Stack 槽位，切换有/无背景皮肤时不卸载页面子树。
class PrismSkinBackgroundLayer extends StatelessWidget {
  const PrismSkinBackgroundLayer({
    super.key,
    required this.page,
    required this.child,
  });

  final PrismSkinPage page;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final Widget? bg = PrismThemeSkin.of(context).buildPageBackground(
      context,
      page,
    );
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Positioned.fill(
          child: bg == null ? const SizedBox.shrink() : IgnorePointer(child: bg),
        ),
        child,
      ],
    );
  }
}
