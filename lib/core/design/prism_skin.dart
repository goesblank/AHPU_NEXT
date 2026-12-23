import 'dart:io';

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

/// 底部导航栏选中胶囊顶边耳廓轮廓风格。
enum PrismDockEarStyle {
  none('无耳廓'),
  cat('猫耳（小八风）'),
  round('圆耳（吉伊风）'),
  bunny('兔耳（乌萨奇风）');

  const PrismDockEarStyle(this.label);
  final String label;

  static PrismDockEarStyle fromName(String? raw) {
    for (final PrismDockEarStyle v in values) {
      if (v.name == raw) return v;
    }
    return PrismDockEarStyle.none;
  }
}

/// 首页/模块卡片角标贴纸槽位标识。
enum PrismCardStickerSlot {
  weather,
  electricity,
  exam,
  bulletin,
  secondClass,
  academic,
}

/// 用户可在「外观与皮肤中心」独立开关的 6 项全覆盖视觉槽位。
@immutable
class PrismSkinSlotToggles {
  const PrismSkinSlotToggles({
    this.background = true,
    this.heroMascot = true,
    this.headerArt = true,
    this.navIcons = true,
    this.progressThumb = true,
    this.emptyArt = true,
  });

  final bool background;
  final bool heroMascot;
  final bool headerArt;
  final bool navIcons;
  final bool progressThumb;
  final bool emptyArt;

  int get enabledCount =>
      (background ? 1 : 0) +
      (heroMascot ? 1 : 0) +
      (headerArt ? 1 : 0) +
      (navIcons ? 1 : 0) +
      (progressThumb ? 1 : 0) +
      (emptyArt ? 1 : 0);

  String get keySignature =>
      '${background ? 1 : 0}${heroMascot ? 1 : 0}${headerArt ? 1 : 0}'
      '${navIcons ? 1 : 0}${progressThumb ? 1 : 0}${emptyArt ? 1 : 0}';

  PrismSkinSlotToggles copyWith({
    bool? background,
    bool? heroMascot,
    bool? headerArt,
    bool? navIcons,
    bool? progressThumb,
    bool? emptyArt,
  }) {
    return PrismSkinSlotToggles(
      background: background ?? this.background,
      heroMascot: heroMascot ?? this.heroMascot,
      headerArt: headerArt ?? this.headerArt,
      navIcons: navIcons ?? this.navIcons,
      progressThumb: progressThumb ?? this.progressThumb,
      emptyArt: emptyArt ?? this.emptyArt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'background': background,
    'heroMascot': heroMascot,
    'headerArt': headerArt,
    'navIcons': navIcons,
    'progressThumb': progressThumb,
    'emptyArt': emptyArt,
  };

  factory PrismSkinSlotToggles.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PrismSkinSlotToggles();
    return PrismSkinSlotToggles(
      background: json['background'] as bool? ?? true,
      heroMascot: json['heroMascot'] as bool? ?? true,
      headerArt: json['headerArt'] as bool? ?? true,
      navIcons: json['navIcons'] as bool? ?? true,
      progressThumb: json['progressThumb'] as bool? ?? true,
      emptyArt: json['emptyArt'] as bool? ?? true,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PrismSkinSlotToggles &&
        other.background == background &&
        other.heroMascot == heroMascot &&
        other.headerArt == headerArt &&
        other.navIcons == navIcons &&
        other.progressThumb == progressThumb &&
        other.emptyArt == emptyArt;
  }

  @override
  int get hashCode => Object.hash(
    background,
    heroMascot,
    headerArt,
    navIcons,
    progressThumb,
    emptyArt,
  );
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
    this.coverImage,
    this.globalBackground,
    this.backgroundTile = false,
    this.backgroundScrimAlpha = 0.0,
    this.homeHeaderArt,
    this.studyHeaderArt,
    this.profileHeaderArt,
    this.heroCardMascot,
    this.timetableBackground,
    this.dockBackground,
    this.navIcons = const <String, PrismSkinNavIconSlot>{},
    this.emptyStateArts = const <String, String>{},
    this.progressThumbArt,
    this.cardCornerSticker,
    this.cardStickers = const <String, String>{},
  });

  final String? coverImage;
  final String? globalBackground;
  final bool backgroundTile;
  final double backgroundScrimAlpha;
  final String? homeHeaderArt;
  final String? studyHeaderArt;
  final String? profileHeaderArt;
  final String? heroCardMascot;
  final String? timetableBackground;
  final String? dockBackground;
  final Map<String, PrismSkinNavIconSlot> navIcons;
  final Map<String, String> emptyStateArts;
  final String? progressThumbArt;
  final String? cardCornerSticker;
  final Map<String, String> cardStickers;

  /// 返回该皮肤包引用的全部素材相对路径（供打包导出与校验使用）。
  List<String> get allRelativePaths {
    final List<String> out = <String>[];
    void addIf(String? s) {
      if (s != null && s.trim().isNotEmpty) out.add(s.trim());
    }

    addIf(coverImage);
    addIf(globalBackground);
    addIf(homeHeaderArt);
    addIf(studyHeaderArt);
    addIf(profileHeaderArt);
    addIf(heroCardMascot);
    addIf(timetableBackground);
    addIf(dockBackground);
    addIf(progressThumbArt);
    addIf(cardCornerSticker);
    for (final PrismSkinNavIconSlot slot in navIcons.values) {
      addIf(slot.idleAsset);
      addIf(slot.activeAsset);
    }
    for (final String v in emptyStateArts.values) {
      addIf(v);
    }
    for (final String v in cardStickers.values) {
      addIf(v);
    }
    return out;
  }

  /// 是否配置了至少一项可视化图片插槽。
  bool get hasAnyVisualAsset => allRelativePaths.isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    if (coverImage != null) 'coverImage': coverImage,
    if (globalBackground != null) 'globalBackground': globalBackground,
    if (backgroundTile) 'backgroundTile': backgroundTile,
    if (backgroundScrimAlpha > 0) 'backgroundScrimAlpha': backgroundScrimAlpha,
    if (homeHeaderArt != null) 'homeHeaderArt': homeHeaderArt,
    if (studyHeaderArt != null) 'studyHeaderArt': studyHeaderArt,
    if (profileHeaderArt != null) 'profileHeaderArt': profileHeaderArt,
    if (heroCardMascot != null) 'heroCardMascot': heroCardMascot,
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
    if (cardStickers.isNotEmpty) 'cardStickers': cardStickers,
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
    final Map<String, String> stickers = <String, String>{};
    final Object? rawStickers = json['cardStickers'];
    if (rawStickers is Map) {
      for (final MapEntry<dynamic, dynamic> e in rawStickers.entries) {
        if (e.value is String && (e.value as String).isNotEmpty) {
          stickers['${e.key}'] = e.value as String;
        }
      }
    }
    final num? scrim = json['backgroundScrimAlpha'] as num?;
    return PrismSkinAssetSlots(
      coverImage: json['coverImage'] as String?,
      globalBackground: json['globalBackground'] as String?,
      backgroundTile: json['backgroundTile'] as bool? ?? false,
      backgroundScrimAlpha: (scrim?.toDouble() ?? 0.0).clamp(0.0, 0.9),
      homeHeaderArt: json['homeHeaderArt'] as String?,
      studyHeaderArt: json['studyHeaderArt'] as String?,
      profileHeaderArt: json['profileHeaderArt'] as String?,
      heroCardMascot: json['heroCardMascot'] as String?,
      timetableBackground: json['timetableBackground'] as String?,
      dockBackground: json['dockBackground'] as String?,
      navIcons: Map<String, PrismSkinNavIconSlot>.unmodifiable(icons),
      emptyStateArts: Map<String, String>.unmodifiable(emptyArts),
      progressThumbArt: json['progressThumbArt'] as String?,
      cardCornerSticker: json['cardCornerSticker'] as String?,
      cardStickers: Map<String, String>.unmodifiable(stickers),
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is! PrismSkinAssetSlots) return false;
    if (other.coverImage != coverImage ||
        other.globalBackground != globalBackground ||
        other.backgroundTile != backgroundTile ||
        other.backgroundScrimAlpha != backgroundScrimAlpha ||
        other.homeHeaderArt != homeHeaderArt ||
        other.studyHeaderArt != studyHeaderArt ||
        other.profileHeaderArt != profileHeaderArt ||
        other.heroCardMascot != heroCardMascot ||
        other.timetableBackground != timetableBackground ||
        other.dockBackground != dockBackground ||
        other.progressThumbArt != progressThumbArt ||
        other.cardCornerSticker != cardCornerSticker ||
        other.navIcons.length != navIcons.length ||
        other.emptyStateArts.length != emptyStateArts.length ||
        other.cardStickers.length != cardStickers.length) {
      return false;
    }
    for (final MapEntry<String, PrismSkinNavIconSlot> e in navIcons.entries) {
      if (other.navIcons[e.key] != e.value) return false;
    }
    for (final MapEntry<String, String> e in emptyStateArts.entries) {
      if (other.emptyStateArts[e.key] != e.value) return false;
    }
    for (final MapEntry<String, String> e in cardStickers.entries) {
      if (other.cardStickers[e.key] != e.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    coverImage,
    globalBackground,
    backgroundTile,
    backgroundScrimAlpha,
    homeHeaderArt,
    studyHeaderArt,
    profileHeaderArt,
    heroCardMascot,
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
    Object.hashAllUnordered(
      cardStickers.entries.map(
        (MapEntry<String, String> e) => Object.hash(e.key, e.value),
      ),
    ),
  );
}

/// 皮肤包清单 Schema v2（向下兼容 v1，支持 `.ahputheme` 本地皮肤包导入与分享）。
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
    this.dockEarStyle = PrismDockEarStyle.none,
    this.headerGreeting,
    this.emptyNoClassText,
    this.assets = const PrismSkinAssetSlots(),
    this.rootDirPath,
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
  final PrismDockEarStyle dockEarStyle;
  final String? headerGreeting;
  final String? emptyNoClassText;
  final PrismSkinAssetSlots assets;

  /// 本地已安装皮肤包的磁盘根目录（不序列化至 JSON）。
  final String? rootDirPath;

  /// 是否为外部导入 / 手机 DIY 创建的本地皮肤包。
  bool get isExternal => rootDirPath != null && rootDirPath!.isNotEmpty;

  /// 统计该皮肤包已配置的全覆盖视觉槽位数量（0 ~ 7）。
  int get configuredSlotCount {
    int n = 0;
    if (assets.globalBackground != null || assets.timetableBackground != null) {
      n++;
    }
    if (assets.heroCardMascot != null) n++;
    if (assets.homeHeaderArt != null ||
        (headerGreeting != null && headerGreeting!.isNotEmpty)) {
      n++;
    }
    if (assets.navIcons.isNotEmpty || dockEarStyle != PrismDockEarStyle.none) {
      n++;
    }
    if (assets.progressThumbArt != null) n++;
    if (assets.emptyStateArts.isNotEmpty) n++;
    if (assets.cardStickers.isNotEmpty || assets.cardCornerSticker != null) {
      n++;
    }
    return n;
  }

  /// 该主题包的有效种子色（自定义色优先于预设）。
  Color get effectiveSeedColor =>
      customSeedArgb != null ? Color(customSeedArgb!) : seedPreset.seedColor;

  /// 将皮肤包内相对素材路径解析为本地绝对文件路径。
  String? resolveAssetFilePath(String? relativePath) {
    if (relativePath == null || relativePath.trim().isEmpty) return null;
    final String? root = rootDirPath;
    if (root == null || root.isEmpty) return null;
    final String clean = relativePath.trim().replaceAll('\\', '/');
    if (clean.startsWith('/') || clean.contains('..')) return null;
    return '$root${Platform.pathSeparator}${clean.replaceAll('/', Platform.pathSeparator)}';
  }

  PrismSkinManifest copyWithRootDir(String? dirPath) {
    return PrismSkinManifest(
      schemaVersion: schemaVersion,
      id: id,
      name: name,
      description: description,
      author: author,
      seedPreset: seedPreset,
      customSeedArgb: customSeedArgb,
      colorStyle: colorStyle,
      preferredMode: preferredMode,
      pureBlackDark: pureBlackDark,
      surfaceStyle: surfaceStyle,
      cardOpacity: cardOpacity,
      fontFamily: fontFamily,
      coursePaletteArgbs: coursePaletteArgbs,
      suggestedAppIconKey: suggestedAppIconKey,
      dockEarStyle: dockEarStyle,
      headerGreeting: headerGreeting,
      emptyNoClassText: emptyNoClassText,
      assets: assets,
      rootDirPath: dirPath,
    );
  }

  PrismSkinManifest copyWithId(String nextId) {
    return PrismSkinManifest(
      schemaVersion: schemaVersion,
      id: nextId,
      name: name,
      description: description,
      author: author,
      seedPreset: seedPreset,
      customSeedArgb: customSeedArgb,
      colorStyle: colorStyle,
      preferredMode: preferredMode,
      pureBlackDark: pureBlackDark,
      surfaceStyle: surfaceStyle,
      cardOpacity: cardOpacity,
      fontFamily: fontFamily,
      coursePaletteArgbs: coursePaletteArgbs,
      suggestedAppIconKey: suggestedAppIconKey,
      dockEarStyle: dockEarStyle,
      headerGreeting: headerGreeting,
      emptyNoClassText: emptyNoClassText,
      assets: assets,
      rootDirPath: rootDirPath,
    );
  }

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
    if (dockEarStyle != PrismDockEarStyle.none)
      'dockEarStyle': dockEarStyle.name,
    if (headerGreeting != null) 'headerGreeting': headerGreeting,
    if (emptyNoClassText != null) 'emptyNoClassText': emptyNoClassText,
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
      dockEarStyle: PrismDockEarStyle.fromName(json['dockEarStyle'] as String?),
      headerGreeting: json['headerGreeting'] as String?,
      emptyNoClassText: json['emptyNoClassText'] as String?,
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
        other.dockEarStyle != dockEarStyle ||
        other.headerGreeting != headerGreeting ||
        other.emptyNoClassText != emptyNoClassText ||
        other.rootDirPath != rootDirPath ||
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
    dockEarStyle,
    headerGreeting,
    emptyNoClassText,
    rootDirPath,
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
typedef PrismSkinStickerBuilder = Widget? Function(
  BuildContext context,
  PrismCardStickerSlot slot,
);
typedef PrismSkinWidgetBuilder = Widget? Function(BuildContext context);

/// 挂载在 `ThemeData` 上的运行时全方位皮肤扩展。
///
/// 默认实现所有视觉插槽均返回 `null`，保持零额外层叠与零重绘开销；
/// 挂载本地 `.ahputheme` 皮肤包时，自动把各槽位图片接入全应用。
@immutable
class PrismThemeSkin extends ThemeExtension<PrismThemeSkin> {
  const PrismThemeSkin({
    this.manifest,
    this.surfaceStyle = PrismSurfaceStyle.elevated,
    this.cardOpacity = 1.0,
    this.dockEarStyle = PrismDockEarStyle.none,
    this.headerGreeting,
    this.emptyNoClassText,
    this.pageBackgroundBuilder,
    this.headerDecorationBuilder,
    this.heroCardMascotBuilder,
    this.cardStickerBuilder,
    this.navIconBuilder,
    this.emptyStateArtBuilder,
    this.progressThumbBuilder,
  });

  const PrismThemeSkin.standard({
    this.surfaceStyle = PrismSurfaceStyle.elevated,
    this.cardOpacity = 1.0,
  }) : manifest = null,
       dockEarStyle = PrismDockEarStyle.none,
       headerGreeting = null,
       emptyNoClassText = null,
       pageBackgroundBuilder = null,
       headerDecorationBuilder = null,
       heroCardMascotBuilder = null,
       cardStickerBuilder = null,
       navIconBuilder = null,
       emptyStateArtBuilder = null,
       progressThumbBuilder = null;

  final PrismSkinManifest? manifest;
  final PrismSurfaceStyle surfaceStyle;
  final double cardOpacity;
  final PrismDockEarStyle dockEarStyle;
  final String? headerGreeting;
  final String? emptyNoClassText;
  final PrismSkinPageBuilder? pageBackgroundBuilder;
  final PrismSkinPageBuilder? headerDecorationBuilder;
  final PrismSkinWidgetBuilder? heroCardMascotBuilder;
  final PrismSkinStickerBuilder? cardStickerBuilder;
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

  /// 当前页面是否处于皮肤背景全覆盖激活态（供 `PrismPageScaffold` 自动透明化脚手架底色）。
  bool hasActiveBackground(BuildContext context, PrismSkinPage page) =>
      pageBackgroundBuilder != null;

  Widget? buildHeaderDecoration(BuildContext context, PrismSkinPage page) =>
      headerDecorationBuilder?.call(context, page);

  Widget? buildHeroCardMascot(BuildContext context) =>
      heroCardMascotBuilder?.call(context);

  Widget? buildCardSticker(BuildContext context, PrismCardStickerSlot slot) =>
      cardStickerBuilder?.call(context, slot);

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
    PrismDockEarStyle? dockEarStyle,
    String? headerGreeting,
    String? emptyNoClassText,
    PrismSkinPageBuilder? pageBackgroundBuilder,
    PrismSkinPageBuilder? headerDecorationBuilder,
    PrismSkinWidgetBuilder? heroCardMascotBuilder,
    PrismSkinStickerBuilder? cardStickerBuilder,
    PrismSkinNavIconBuilder? navIconBuilder,
    PrismSkinEmptyArtBuilder? emptyStateArtBuilder,
    PrismSkinWidgetBuilder? progressThumbBuilder,
  }) {
    return PrismThemeSkin(
      manifest: manifest ?? this.manifest,
      surfaceStyle: surfaceStyle ?? this.surfaceStyle,
      cardOpacity: cardOpacity ?? this.cardOpacity,
      dockEarStyle: dockEarStyle ?? this.dockEarStyle,
      headerGreeting: headerGreeting ?? this.headerGreeting,
      emptyNoClassText: emptyNoClassText ?? this.emptyNoClassText,
      pageBackgroundBuilder:
          pageBackgroundBuilder ?? this.pageBackgroundBuilder,
      headerDecorationBuilder:
          headerDecorationBuilder ?? this.headerDecorationBuilder,
      heroCardMascotBuilder:
          heroCardMascotBuilder ?? this.heroCardMascotBuilder,
      cardStickerBuilder: cardStickerBuilder ?? this.cardStickerBuilder,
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
      dockEarStyle: t < 0.5 ? dockEarStyle : other.dockEarStyle,
      headerGreeting: t < 0.5 ? headerGreeting : other.headerGreeting,
      emptyNoClassText: t < 0.5 ? emptyNoClassText : other.emptyNoClassText,
      pageBackgroundBuilder:
          t < 0.5 ? pageBackgroundBuilder : other.pageBackgroundBuilder,
      headerDecorationBuilder:
          t < 0.5 ? headerDecorationBuilder : other.headerDecorationBuilder,
      heroCardMascotBuilder:
          t < 0.5 ? heroCardMascotBuilder : other.heroCardMascotBuilder,
      cardStickerBuilder:
          t < 0.5 ? cardStickerBuilder : other.cardStickerBuilder,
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

  /// 全部外部已安装本地皮肤包。
  static List<PrismSkinManifest> get externalManifests =>
      List<PrismSkinManifest>.unmodifiable(_externalManifests);

  /// 全部可用主题包（已安装自定义皮肤置前 + 内置 6 套原装皮肤）。
  static List<PrismSkinManifest> get allManifests =>
      List<PrismSkinManifest>.unmodifiable(<PrismSkinManifest>[
        ..._externalManifests,
        ...builtInManifests,
      ]);

  /// 整体替换外部皮肤包清单（冷启动扫描磁盘后调用）。
  static void replaceExternalSkins(List<PrismSkinManifest> list) {
    _externalManifests
      ..clear()
      ..addAll(list);
  }

  /// 注册外部皮肤包清单（供 `.ahputheme` 本地导入器与 DIY 工坊调用）。
  static void registerExternalSkin(PrismSkinManifest manifest) {
    _externalManifests.removeWhere(
      (PrismSkinManifest m) => m.id == manifest.id,
    );
    _externalManifests.insert(0, manifest);
  }

  /// 注销指定外部皮肤包（卸载皮肤后调用）。
  static void unregisterExternalSkin(String id) {
    _externalManifests.removeWhere((PrismSkinManifest m) => m.id == id);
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

  /// 按当前外观配置解析运行时 `PrismThemeSkin` 扩展，自动挂载本地 `.ahputheme` 素材插槽。
  static PrismThemeSkin resolveSkin(PrismThemeConfig config) {
    final PrismSkinManifest? manifest = byId(config.activeSkinId);
    if (manifest == null) {
      return PrismThemeSkin(
        surfaceStyle: config.surfaceStyle,
        cardOpacity: 1.0,
      );
    }

    final PrismSkinSlotToggles toggles = config.skinSlotToggles;
    final double effectiveCardOpacity = (config.cardOpacityOverride ??
            manifest.cardOpacity)
        .clamp(0.55, 1.0);
    final double effectiveScrim = (config.backgroundScrimOverride ??
            manifest.assets.backgroundScrimAlpha)
        .clamp(0.0, 0.75);

    if (!manifest.isExternal || !manifest.assets.hasAnyVisualAsset) {
      return PrismThemeSkin(
        manifest: manifest,
        surfaceStyle: config.surfaceStyle,
        cardOpacity: effectiveCardOpacity,
        dockEarStyle: toggles.navIcons
            ? manifest.dockEarStyle
            : PrismDockEarStyle.none,
        headerGreeting: toggles.headerArt ? manifest.headerGreeting : null,
        emptyNoClassText: toggles.emptyArt ? manifest.emptyNoClassText : null,
      );
    }

    File? existingFile(String? relativePath) {
      final String? abs = manifest.resolveAssetFilePath(relativePath);
      if (abs == null) return null;
      final File f = File(abs);
      return f.existsSync() ? f : null;
    }

    final File? globalBgFile = existingFile(manifest.assets.globalBackground);
    final File? timetableBgFile = existingFile(
      manifest.assets.timetableBackground,
    );
    final File? homeHeaderFile = existingFile(manifest.assets.homeHeaderArt);
    final File? studyHeaderFile = existingFile(manifest.assets.studyHeaderArt);
    final File? profileHeaderFile = existingFile(
      manifest.assets.profileHeaderArt,
    );
    final File? heroMascotFile = existingFile(manifest.assets.heroCardMascot);
    final File? progressThumbFile = existingFile(
      manifest.assets.progressThumbArt,
    );
    final Map<String, ({File? idle, File? active})> navFiles =
        <String, ({File? idle, File? active})>{
          for (final MapEntry<String, PrismSkinNavIconSlot> e
              in manifest.assets.navIcons.entries)
            e.key: (
              idle: existingFile(e.value.idleAsset ?? e.value.activeAsset),
              active: existingFile(e.value.activeAsset ?? e.value.idleAsset),
            ),
        };
    final Map<String, File> emptyFiles = <String, File>{
      for (final MapEntry<String, String> e
          in manifest.assets.emptyStateArts.entries)
        if (existingFile(e.value) case final File f) e.key: f,
    };
    final Map<String, File> stickerFiles = <String, File>{
      for (final MapEntry<String, String> e
          in manifest.assets.cardStickers.entries)
        if (existingFile(e.value) case final File f) e.key: f,
    };
    final File? fallbackSticker = existingFile(
      manifest.assets.cardCornerSticker,
    );

    return PrismThemeSkin(
      manifest: manifest,
      surfaceStyle: config.surfaceStyle,
      cardOpacity: effectiveCardOpacity,
      dockEarStyle: toggles.navIcons
          ? manifest.dockEarStyle
          : PrismDockEarStyle.none,
      headerGreeting: toggles.headerArt ? manifest.headerGreeting : null,
      emptyNoClassText: toggles.emptyArt ? manifest.emptyNoClassText : null,
      pageBackgroundBuilder: toggles.background &&
              (globalBgFile != null || timetableBgFile != null)
          ? (BuildContext context, PrismSkinPage page) {
              final File? target =
                  (page == PrismSkinPage.timetable && timetableBgFile != null)
                      ? timetableBgFile
                      : globalBgFile;
              if (target == null) return null;
              final PrismPalette p = PrismPalette.of(context);
              final double scrimAlpha = p.isDark
                  ? (effectiveScrim + 0.42).clamp(0.35, 0.82)
                  : effectiveScrim;
              return Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Image.file(
                    target,
                    fit: manifest.assets.backgroundTile
                        ? BoxFit.none
                        : BoxFit.cover,
                    repeat: manifest.assets.backgroundTile
                        ? ImageRepeat.repeat
                        : ImageRepeat.noRepeat,
                    cacheWidth: 1080,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                  if (scrimAlpha > 0.005)
                    ColoredBox(
                      color: p.surfacePage.withValues(alpha: scrimAlpha),
                    ),
                ],
              );
            }
          : null,
      headerDecorationBuilder: toggles.headerArt &&
              (homeHeaderFile != null ||
                  studyHeaderFile != null ||
                  profileHeaderFile != null)
          ? (BuildContext context, PrismSkinPage page) {
              final File? file = switch (page) {
                PrismSkinPage.home => homeHeaderFile,
                PrismSkinPage.study => studyHeaderFile,
                PrismSkinPage.profile => profileHeaderFile,
                _ => null,
              };
              if (file == null) return null;
              return Image.file(
                file,
                height: 54,
                fit: BoxFit.contain,
                cacheHeight: 162,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              );
            }
          : null,
      heroCardMascotBuilder: toggles.heroMascot && heroMascotFile != null
          ? (BuildContext context) {
              return Image.file(
                heroMascotFile,
                height: 56,
                fit: BoxFit.contain,
                cacheHeight: 168,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              );
            }
          : null,
      cardStickerBuilder: toggles.heroMascot &&
              (stickerFiles.isNotEmpty || fallbackSticker != null)
          ? (BuildContext context, PrismCardStickerSlot slot) {
              final File? f = stickerFiles[slot.name] ?? fallbackSticker;
              if (f == null) return null;
              return Image.file(
                f,
                width: 44,
                height: 44,
                fit: BoxFit.contain,
                cacheWidth: 132,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              );
            }
          : null,
      navIconBuilder: toggles.navIcons && navFiles.isNotEmpty
          ? (
              BuildContext context,
              String tabId, {
              required bool active,
              required Color fallbackColor,
            }) {
              final ({File? idle, File? active})? pair = navFiles[tabId];
              final File? f = active ? pair?.active : pair?.idle;
              if (f == null) return null;
              return Opacity(
                opacity: active ? 1.0 : 0.72,
                child: Image.file(
                  f,
                  width: 26,
                  height: 26,
                  fit: BoxFit.contain,
                  cacheWidth: 96,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              );
            }
          : null,
      progressThumbBuilder: toggles.progressThumb && progressThumbFile != null
          ? (BuildContext context) {
              final PrismPalette p = PrismPalette.of(context);
              return Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: p.surfaceCard,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.accent, width: 1.4),
                ),
                child: ClipOval(
                  child: Image.file(
                    progressThumbFile,
                    width: 20,
                    height: 20,
                    fit: BoxFit.cover,
                    cacheWidth: 80,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              );
            }
          : null,
      emptyStateArtBuilder: toggles.emptyArt && emptyFiles.isNotEmpty
          ? (BuildContext context, PrismEmptyScene scene) {
              final File f =
                  emptyFiles[scene.name] ??
                  emptyFiles[PrismEmptyScene.noClassToday.name] ??
                  emptyFiles.values.first;
              return Image.file(
                f,
                height: 92,
                fit: BoxFit.contain,
                cacheHeight: 276,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              );
            }
          : null,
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
