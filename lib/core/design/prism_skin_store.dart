import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'prism_palette.dart';
import 'prism_skin.dart';

/// 皮肤包解析与安装错误。
class PrismSkinException implements Exception {
  const PrismSkinException(this.message);

  final String message;

  @override
  String toString() => 'PrismSkinException: $message';
}

/// 待安装 `.ahputheme` 皮肤包预检摘要（用于安装确认弹窗展示）。
@immutable
class PrismSkinArchivePreview {
  const PrismSkinArchivePreview({
    required this.sourcePath,
    required this.manifest,
    required this.archiveBytes,
    required this.fileCount,
    this.coverBytes,
    this.alreadyInstalled = false,
  });

  final String sourcePath;
  final PrismSkinManifest manifest;
  final int archiveBytes;
  final int fileCount;
  final Uint8List? coverBytes;
  final bool alreadyInstalled;

  int get activeSlotCount => manifest.configuredSlotCount;
}

/// 本地 `.ahputheme` 全覆盖皮肤包存储、安全校验、导入、DIY 创建与导出管理器。
class PrismSkinStore extends ChangeNotifier {
  PrismSkinStore({this.rootDirOverride});

  static final PrismSkinStore instance = PrismSkinStore();

  /// 安全硬上限：单包 25 MB，单文件 6 MB，最多 40 个文件。
  static const int maxArchiveBytes = 25 * 1024 * 1024;
  static const int maxEntryBytes = 6 * 1024 * 1024;
  static const int maxEntryCount = 40;

  static const Set<String> _allowedExtensions = <String>{
    '.json',
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
  };

  final Directory? rootDirOverride;
  bool _loaded = false;

  bool get loaded => _loaded;

  Future<Directory> _skinsRootDir() async {
    if (rootDirOverride != null) {
      if (!await rootDirOverride!.exists()) {
        await rootDirOverride!.create(recursive: true);
      }
      return rootDirOverride!;
    }
    final Directory base = await getApplicationSupportDirectory();
    final Directory dir = Directory('${base.path}${Platform.pathSeparator}skins');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 规范化皮肤 ID，确保目录名安全且不与内置皮肤冲突。
  static String sanitizeSkinId(String raw) {
    final String cleaned = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    String id = cleaned.length >= 2 ? cleaned : 'custom_skin';
    if (id.length > 48) {
      id = id.substring(0, 48);
    }
    final bool clashesBuiltIn = PrismSkinRegistry.builtInManifests.any(
      (PrismSkinManifest m) => m.id == id,
    );
    if (clashesBuiltIn) {
      id = 'ext_$id';
    }
    return id;
  }

  /// 校验 ZIP 内相对路径，彻底阻断 Zip Slip 路径穿越与非法后缀。
  static String? validateArchiveEntryPath(String rawName) {
    final String normalized = rawName.replaceAll('\\', '/').trim();
    if (normalized.isEmpty ||
        normalized.startsWith('/') ||
        normalized.startsWith('__MACOSX/') ||
        normalized.contains(':')) {
      return null;
    }
    final List<String> parts = normalized.split('/');
    for (final String seg in parts) {
      if (seg.isEmpty || seg == '.' || seg == '..') {
        return null;
      }
    }
    final String lower = normalized.toLowerCase();
    final bool allowed = _allowedExtensions.any(lower.endsWith);
    if (!allowed) {
      return null;
    }
    return parts.join('/');
  }

  /// 冷启动加载全部已安装本地皮肤包，并同步注册至 [PrismSkinRegistry]。
  Future<List<PrismSkinManifest>> loadInstalledSkins() async {
    final Directory root = await _skinsRootDir();
    final List<PrismSkinManifest> loadedList = <PrismSkinManifest>[];
    if (await root.exists()) {
      await for (final FileSystemEntity ent in root.list(followLinks: false)) {
        if (ent is! Directory) continue;
        final File manifestFile = File(
          '${ent.path}${Platform.pathSeparator}manifest.json',
        );
        if (!await manifestFile.exists()) continue;
        try {
          final String text = await manifestFile.readAsString();
          final Object? decoded = jsonDecode(text);
          if (decoded is! Map) continue;
          final PrismSkinManifest m = PrismSkinManifest.fromJson(
            Map<String, dynamic>.from(decoded),
          ).copyWithRootDir(ent.path);
          loadedList.add(m);
        } catch (_) {
          // 跳过损坏目录，避免阻塞正常启动
        }
      }
    }
    loadedList.sort((PrismSkinManifest a, PrismSkinManifest b) {
      return a.name.compareTo(b.name);
    });
    PrismSkinRegistry.replaceExternalSkins(loadedList);
    _loaded = true;
    notifyListeners();
    return loadedList;
  }

  /// 预检 `.ahputheme` / `.zip` 文件，返回清单与封面图预览字节（不写入磁盘）。
  Future<PrismSkinArchivePreview> inspectArchive(String archivePath) async {
    final File file = File(archivePath);
    if (!await file.exists()) {
      throw const PrismSkinException('未找到皮肤包文件');
    }
    final int size = await file.length();
    if (size <= 0) {
      throw const PrismSkinException('皮肤包文件为空');
    }
    if (size > maxArchiveBytes) {
      throw const PrismSkinException('皮肤包体积超过 25 MB 上限');
    }
    final Uint8List bytes = await file.readAsBytes();
    final _ParsedSkinArchive parsed = _parseAndValidateZip(bytes);
    final bool exists = PrismSkinRegistry.externalManifests.any(
      (PrismSkinManifest m) => m.id == parsed.manifest.id,
    );
    Uint8List? cover;
    final String? coverRel =
        parsed.manifest.assets.coverImage ??
        parsed.manifest.assets.heroCardMascot ??
        parsed.manifest.assets.homeHeaderArt ??
        parsed.manifest.assets.globalBackground;
    if (coverRel != null) {
      cover = parsed.files[coverRel];
    }
    return PrismSkinArchivePreview(
      sourcePath: archivePath,
      manifest: parsed.manifest,
      archiveBytes: size,
      fileCount: parsed.files.length,
      coverBytes: cover,
      alreadyInstalled: exists,
    );
  }

  /// 校验并原子安装 `.ahputheme` / `.zip` 皮肤包到本地私有目录。
  Future<PrismSkinManifest> importArchive(String archivePath) async {
    final File file = File(archivePath);
    if (!await file.exists()) {
      throw const PrismSkinException('未找到皮肤包文件');
    }
    final int size = await file.length();
    if (size <= 0 || size > maxArchiveBytes) {
      throw const PrismSkinException('皮肤包体积不合法（需小于 25 MB）');
    }
    final Uint8List bytes = await file.readAsBytes();
    final _ParsedSkinArchive parsed = _parseAndValidateZip(bytes);

    final Directory root = await _skinsRootDir();
    final String safeId = parsed.manifest.id;
    final Directory tempDir = Directory(
      '${root.path}${Platform.pathSeparator}.tmp_${safeId}_${DateTime.now().microsecondsSinceEpoch}',
    );
    final Directory targetDir = Directory(
      '${root.path}${Platform.pathSeparator}$safeId',
    );

    try {
      await tempDir.create(recursive: true);
      final String canonicalTemp = tempDir.resolveSymbolicLinksSync();
      for (final MapEntry<String, Uint8List> entry in parsed.files.entries) {
        final String rel = entry.key;
        final File outFile = File(
          '$canonicalTemp${Platform.pathSeparator}${rel.replaceAll('/', Platform.pathSeparator)}',
        );
        await outFile.parent.create(recursive: true);
        final String resolvedParent = outFile.parent.resolveSymbolicLinksSync();
        if (resolvedParent != canonicalTemp &&
            !resolvedParent.startsWith('$canonicalTemp${Platform.pathSeparator}')) {
          throw const PrismSkinException('检测到非法文件路径，已拦截安装');
        }
        await outFile.writeAsBytes(entry.value, flush: true);
      }

      // 规范写回带安全 ID 的 manifest.json
      final File outManifest = File(
        '${tempDir.path}${Platform.pathSeparator}manifest.json',
      );
      await outManifest.writeAsString(
        const JsonEncoder.withIndent('  ').convert(parsed.manifest.toJson()),
        flush: true,
      );

      if (await targetDir.exists()) {
        await targetDir.delete(recursive: true);
      }
      await tempDir.rename(targetDir.path);
    } catch (e) {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
      if (e is PrismSkinException) rethrow;
      throw PrismSkinException('安装皮肤包失败：$e');
    }

    final PrismSkinManifest installed = parsed.manifest.copyWithRootDir(
      targetDir.path,
    );
    PrismSkinRegistry.registerExternalSkin(installed);
    _loaded = true;
    notifyListeners();
    return installed;
  }

  /// 在手机端 DIY 自制（或编辑）自定义皮肤包，把用户选中的本地图片归档到私有目录。
  Future<PrismSkinManifest> createOrUpdateCustomSkin({
    String? existingId,
    required String name,
    String author = '自定义创作',
    String description = '手机端 DIY 创作的全覆盖皮肤包',
    required int seedArgb,
    ThemeMode? preferredMode,
    PrismColorStyle colorStyle = PrismColorStyle.tinted,
    PrismSurfaceStyle surfaceStyle = PrismSurfaceStyle.outlined,
    double cardOpacity = 0.84,
    double backgroundScrimAlpha = 0.12,
    PrismDockEarStyle dockEarStyle = PrismDockEarStyle.none,
    String? headerGreeting,
    String? emptyNoClassText,
    required Map<String, String> slotSourceFiles,
  }) async {
    final String trimmedName = name.trim().isEmpty ? '我的自定义皮肤' : name.trim();
    final String safeId = existingId != null && existingId.trim().isNotEmpty
        ? sanitizeSkinId(existingId)
        : sanitizeSkinId(
            'diy_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}',
          );

    final Directory root = await _skinsRootDir();
    final Directory targetDir = Directory(
      '${root.path}${Platform.pathSeparator}$safeId',
    );
    final Directory assetsDir = Directory(
      '${targetDir.path}${Platform.pathSeparator}assets',
    );
    if (!await assetsDir.exists()) {
      await assetsDir.create(recursive: true);
    }

    Future<String?> copySlot(String slotKey, String baseName) async {
      final String? srcPath = slotSourceFiles[slotKey];
      if (srcPath == null || srcPath.trim().isEmpty) return null;
      final File src = File(srcPath);
      if (!await src.exists()) return null;
      final int len = await src.length();
      if (len <= 0 || len > maxEntryBytes) {
        throw const PrismSkinException('所选图片体积过大（单张需小于 6 MB）');
      }
      final String lower = srcPath.toLowerCase();
      String ext = '.png';
      if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
        ext = '.jpg';
      } else if (lower.endsWith('.webp')) {
        ext = '.webp';
      }
      final String rel = 'assets/$baseName$ext';
      final File dst = File(
        '${targetDir.path}${Platform.pathSeparator}${rel.replaceAll('/', Platform.pathSeparator)}',
      );
      if (dst.path != src.path) {
        await src.copy(dst.path);
      }
      return rel;
    }

    final String? cover = await copySlot('cover', 'cover');
    final String? bg = await copySlot('globalBackground', 'bg_global');
    final String? heroMascot = await copySlot('heroCardMascot', 'hero_mascot');
    final String? headerArt = await copySlot('homeHeaderArt', 'header_art');
    final String? progressThumb = await copySlot(
      'progressThumbArt',
      'progress_thumb',
    );
    final String? navHome = await copySlot('navHome', 'nav_home');
    final String? navStudy = await copySlot('navStudy', 'nav_study');
    final String? navProfile = await copySlot('navProfile', 'nav_profile');
    final String? emptyNoClass = await copySlot(
      'emptyNoClass',
      'empty_no_class',
    );
    final String? weatherSticker = await copySlot(
      'stickerWeather',
      'sticker_weather',
    );
    final String? elecSticker = await copySlot(
      'stickerElectricity',
      'sticker_electricity',
    );
    final String? examSticker = await copySlot('stickerExam', 'sticker_exam');
    final String? secondClassSticker = await copySlot(
      'stickerSecondClass',
      'sticker_second_class',
    );
    final String? academicSticker = await copySlot(
      'stickerAcademic',
      'sticker_academic',
    );

    final Map<String, PrismSkinNavIconSlot> navIcons =
        <String, PrismSkinNavIconSlot>{
          if (navHome != null)
            'home': PrismSkinNavIconSlot(
              idleAsset: navHome,
              activeAsset: navHome,
            ),
          if (navStudy != null)
            'study': PrismSkinNavIconSlot(
              idleAsset: navStudy,
              activeAsset: navStudy,
            ),
          if (navProfile != null)
            'profile': PrismSkinNavIconSlot(
              idleAsset: navProfile,
              activeAsset: navProfile,
            ),
        };
    final Map<String, String> emptyArts = <String, String>{
      if (emptyNoClass != null) ...<String, String>{
        PrismEmptyScene.noClassToday.name: emptyNoClass,
        PrismEmptyScene.weekendFree.name: emptyNoClass,
      },
    };
    final Map<String, String> stickers = <String, String>{
      PrismCardStickerSlot.weather.name: ?weatherSticker,
      PrismCardStickerSlot.electricity.name: ?elecSticker,
      PrismCardStickerSlot.exam.name: ?examSticker,
      PrismCardStickerSlot.secondClass.name: ?secondClassSticker,
      PrismCardStickerSlot.academic.name: ?academicSticker,
    };

    final PrismSkinManifest manifest = PrismSkinManifest(
      schemaVersion: 2,
      id: safeId,
      name: trimmedName,
      description: description.trim().isEmpty
          ? '手机端 DIY 创作的全覆盖皮肤包'
          : description.trim(),
      author: author.trim().isEmpty ? '自定义创作' : author.trim(),
      seedPreset: PrismSeedPreset.oceanBlue,
      customSeedArgb: seedArgb,
      colorStyle: colorStyle,
      preferredMode: preferredMode,
      surfaceStyle: surfaceStyle,
      cardOpacity: cardOpacity.clamp(0.55, 1.0),
      dockEarStyle: dockEarStyle,
      headerGreeting: headerGreeting?.trim().isEmpty == true
          ? null
          : headerGreeting?.trim(),
      emptyNoClassText: emptyNoClassText?.trim().isEmpty == true
          ? null
          : emptyNoClassText?.trim(),
      assets: PrismSkinAssetSlots(
        coverImage: cover ?? heroMascot ?? headerArt ?? bg,
        globalBackground: bg,
        backgroundScrimAlpha: backgroundScrimAlpha.clamp(0.0, 0.6),
        homeHeaderArt: headerArt,
        heroCardMascot: heroMascot,
        navIcons: navIcons,
        emptyStateArts: emptyArts,
        progressThumbArt: progressThumb,
        cardStickers: stickers,
      ),
      rootDirPath: targetDir.path,
    );

    final File manifestFile = File(
      '${targetDir.path}${Platform.pathSeparator}manifest.json',
    );
    await manifestFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(manifest.toJson()),
      flush: true,
    );

    PrismSkinRegistry.registerExternalSkin(manifest);
    _loaded = true;
    notifyListeners();
    return manifest;
  }

  /// 将已安装的本地皮肤包重新打包为标准 `.ahputheme` 文件，便于分享到 QQ 群。
  Future<File> exportSkinArchive(
    String skinId, {
    Directory? outputDirOverride,
  }) async {
    final PrismSkinManifest? manifest = PrismSkinRegistry.byId(skinId);
    final String? rootPath = manifest?.rootDirPath;
    if (manifest == null || rootPath == null || rootPath.isEmpty) {
      throw const PrismSkinException('仅支持导出已安装的自定义皮肤包');
    }
    final Directory srcDir = Directory(rootPath);
    if (!await srcDir.exists()) {
      throw const PrismSkinException('皮肤包目录不存在');
    }

    final Archive archive = Archive();
    final String manifestJson = const JsonEncoder.withIndent('  ').convert(
      manifest.toJson(),
    );
    final List<int> manifestBytes = utf8.encode(manifestJson);
    archive.addFile(
      ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
    );

    final Set<String> addedPaths = <String>{'manifest.json'};
    for (final String rel in manifest.assets.allRelativePaths) {
      final String? clean = validateArchiveEntryPath(rel);
      if (clean == null || addedPaths.contains(clean)) continue;
      final File assetFile = File(
        '$rootPath${Platform.pathSeparator}${clean.replaceAll('/', Platform.pathSeparator)}',
      );
      if (!await assetFile.exists()) continue;
      final Uint8List data = await assetFile.readAsBytes();
      archive.addFile(ArchiveFile(clean, data.length, data));
      addedPaths.add(clean);
    }

    final List<int> encoded = ZipEncoder().encode(archive);

    final Directory outDir =
        outputDirOverride ?? await getApplicationCacheDirectory();
    if (!await outDir.exists()) {
      await outDir.create(recursive: true);
    }
    final File outFile = File(
      '${outDir.path}${Platform.pathSeparator}${manifest.id}.ahputheme',
    );
    await outFile.writeAsBytes(encoded, flush: true);
    return outFile;
  }

  /// 卸载并清理本地皮肤包。
  Future<void> deleteSkin(String skinId) async {
    final PrismSkinManifest? manifest = PrismSkinRegistry.byId(skinId);
    if (manifest == null || !manifest.isExternal) return;
    final String? rootPath = manifest.rootDirPath;
    if (rootPath != null && rootPath.isNotEmpty) {
      final Directory dir = Directory(rootPath);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    }
    PrismSkinRegistry.unregisterExternalSkin(skinId);
    notifyListeners();
  }

  _ParsedSkinArchive _parseAndValidateZip(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const PrismSkinException('无法解析皮肤包：文件不是有效的 .ahputheme / ZIP 压缩包');
    }

    final List<ArchiveFile> realFiles = archive.files
        .where((ArchiveFile f) => f.isFile)
        .toList(growable: false);
    if (realFiles.isEmpty) {
      throw const PrismSkinException('皮肤包内没有有效文件');
    }
    if (realFiles.length > maxEntryCount) {
      throw const PrismSkinException('皮肤包内文件数量超过 40 个上限');
    }

    // 兼容“外层多套一层同名文件夹”的 ZIP 打包习惯
    String commonPrefix = '';
    final List<String> rawNames = realFiles
        .map((ArchiveFile f) => f.name.replaceAll('\\', '/'))
        .where((String n) => !n.startsWith('__MACOSX/'))
        .toList(growable: false);
    if (rawNames.isNotEmpty &&
        !rawNames.contains('manifest.json') &&
        rawNames.every((String n) => n.contains('/'))) {
      final String firstSeg = rawNames.first.split('/').first;
      final String candidate = '$firstSeg/';
      if (rawNames.every((String n) => n.startsWith(candidate))) {
        commonPrefix = candidate;
      }
    }

    final Map<String, Uint8List> files = <String, Uint8List>{};
    int totalDecoded = 0;

    for (final ArchiveFile entry in realFiles) {
      String raw = entry.name.replaceAll('\\', '/');
      if (raw.startsWith('__MACOSX/') || raw.endsWith('/.DS_Store')) continue;
      if (commonPrefix.isNotEmpty && raw.startsWith(commonPrefix)) {
        raw = raw.substring(commonPrefix.length);
      }
      final String? safeRel = validateArchiveEntryPath(raw);
      if (safeRel == null) {
        throw PrismSkinException('皮肤包含不安全路径或不支持的文件类型：$raw');
      }
      if (entry.size > maxEntryBytes) {
        throw PrismSkinException('素材文件过大（单文件需 ≤ 6 MB）：$safeRel');
      }
      final Uint8List content = Uint8List.fromList(entry.content as List<int>);
      if (content.length > maxEntryBytes) {
        throw PrismSkinException('素材文件过大（单文件需 ≤ 6 MB）：$safeRel');
      }
      totalDecoded += content.length;
      if (totalDecoded > maxArchiveBytes) {
        throw const PrismSkinException('皮肤包解压后总大小超过 25 MB 上限');
      }
      files[safeRel] = content;
    }

    final Uint8List? manifestBytes = files['manifest.json'];
    if (manifestBytes == null) {
      throw const PrismSkinException('皮肤包缺少 manifest.json 配置文件');
    }

    final PrismSkinManifest rawManifest;
    try {
      final Object? decoded = jsonDecode(utf8.decode(manifestBytes));
      if (decoded is! Map) {
        throw const FormatException('manifest root is not object');
      }
      rawManifest = PrismSkinManifest.fromJson(
        Map<String, dynamic>.from(decoded),
      );
    } catch (_) {
      throw const PrismSkinException('manifest.json 格式无效，请检查字段规范');
    }

    final String safeId = sanitizeSkinId(rawManifest.id);
    final PrismSkinManifest sanitized = rawManifest.copyWithId(safeId);
    return _ParsedSkinArchive(manifest: sanitized, files: files);
  }
}

class _ParsedSkinArchive {
  const _ParsedSkinArchive({required this.manifest, required this.files});

  final PrismSkinManifest manifest;
  final Map<String, Uint8List> files;
}
