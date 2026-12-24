import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pointycastle/digests/sha256.dart';

import '../config/app_meta.dart';
import '../logging/app_log.dart';
import '../native/native_bridge.dart';
import '../net/http_pool.dart';
import '../storage/hot_cache.dart';
import 'prism_palette.dart';
import 'prism_skin.dart';
import 'prism_skin_store.dart';

/// 在线皮肤广场拉取、下载或完整性校验异常。
class PrismSkinCatalogException extends PrismSkinException {
  const PrismSkinCatalogException(super.message);

  @override
  String toString() => 'PrismSkinCatalogException: $message';
}

/// 在线皮肤广场单条社区皮肤元数据（不可变模型）。
@immutable
class PrismSkinCatalogEntry {
  const PrismSkinCatalogEntry({
    required this.id,
    required this.name,
    this.author = '社区创作者',
    this.description = '',
    this.seedArgb = 0xFF2563EB,
    this.previewUrl,
    required this.downloadUrl,
    required this.sha256,
    this.sizeBytes = 0,
    this.tags = const <String>[],
    this.dockEarStyle = PrismDockEarStyle.none,
    this.schemaVersion = 2,
  });

  final String id;
  final String name;
  final String author;
  final String description;
  final int seedArgb;
  final String? previewUrl;
  final String downloadUrl;
  final String sha256;
  final int sizeBytes;
  final List<String> tags;
  final PrismDockEarStyle dockEarStyle;
  final int schemaVersion;

  static final RegExp _sha256Re = RegExp(r'^[0-9a-fA-F]{64}$');

  /// 皮肤主种子色。
  Color get seedColor => Color(seedArgb);

  /// 是否携带合法的 64 位十六进制 SHA-256 校验值。
  bool get hasValidSha256 => _sha256Re.hasMatch(sha256.trim());

  /// 规范化后的小写 64 位 SHA-256 字符串。
  String get normalizedSha256 => sha256.trim().toLowerCase();

  /// 与本地 `PrismSkinStore` 安装目录一致的安全皮肤 ID。
  String get sanitizedId => PrismSkinStore.sanitizeSkinId(id);

  /// 格式化后的皮肤包体积标签（如 `420 KB` / `2.4 MB`）。
  String get formattedSize {
    if (sizeBytes <= 0) return '';
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'author': author,
    'description': description,
    'seedArgb': seedArgb,
    if (previewUrl != null && previewUrl!.trim().isNotEmpty)
      'previewUrl': previewUrl!.trim(),
    'downloadUrl': downloadUrl,
    'sha256': normalizedSha256,
    'sizeBytes': sizeBytes,
    'tags': tags,
    'dockEarStyle': dockEarStyle.name,
    'schemaVersion': schemaVersion,
  };

  factory PrismSkinCatalogEntry.fromJson(Map<String, dynamic> json) {
    final String rawId = '${json['id'] ?? ''}'.trim();
    final String rawName = '${json['name'] ?? ''}'.trim();
    final String rawAuthor = '${json['author'] ?? ''}'.trim();
    final String rawDesc = '${json['description'] ?? ''}'.trim();
    final String rawPreview = '${json['previewUrl'] ?? ''}'.trim();
    final String rawDownload = '${json['downloadUrl'] ?? ''}'.trim();
    final String rawSha = '${json['sha256'] ?? ''}'.trim().toLowerCase();

    final List<String> parsedTags = <String>[];
    final Object? rawTags = json['tags'];
    if (rawTags is List) {
      for (final Object? item in rawTags) {
        if (item == null) continue;
        final String tag = '$item'.trim();
        if (tag.isNotEmpty) {
          parsedTags.add(tag);
        }
      }
    }

    final int parsedSize =
        (json['sizeBytes'] as num?)?.toInt() ??
        int.tryParse('${json['sizeBytes'] ?? 0}') ??
        0;
    final int parsedSchema =
        (json['schemaVersion'] as num?)?.toInt() ??
        int.tryParse('${json['schemaVersion'] ?? ''}') ??
        2;

    return PrismSkinCatalogEntry(
      id: rawId,
      name: rawName,
      author: rawAuthor.isEmpty ? '社区创作者' : rawAuthor,
      description: rawDesc,
      seedArgb: _parseSeedArgb(json['seedArgb']),
      previewUrl: rawPreview.isEmpty ? null : rawPreview,
      downloadUrl: rawDownload,
      sha256: rawSha,
      sizeBytes: parsedSize < 0 ? 0 : parsedSize,
      tags: List<String>.unmodifiable(parsedTags),
      dockEarStyle: PrismDockEarStyle.fromName(
        json['dockEarStyle']?.toString(),
      ),
      schemaVersion: parsedSchema <= 0 ? 2 : parsedSchema,
    );
  }

  static int _parseSeedArgb(Object? raw) {
    final int fallback = PrismSeedPreset.oceanBlue.seedColor.toARGB32();
    if (raw is int) {
      return raw >= 0 && raw <= 0xFFFFFF ? (0xFF000000 | raw) : raw;
    }
    if (raw is num) {
      final int v = raw.toInt();
      return v >= 0 && v <= 0xFFFFFF ? (0xFF000000 | v) : v;
    }
    if (raw is String) {
      final String cleaned = raw
          .trim()
          .replaceFirst('#', '')
          .replaceFirst(RegExp(r'^0[xX]'), '');
      if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(cleaned)) {
        final int? rgb = int.tryParse(cleaned, radix: 16);
        if (rgb != null) return 0xFF000000 | rgb;
      } else if (RegExp(r'^[0-9a-fA-F]{8}$').hasMatch(cleaned)) {
        final int? argb = int.tryParse(cleaned, radix: 16);
        if (argb != null) return argb;
      }
    }
    return fallback;
  }

  @override
  bool operator ==(Object other) {
    if (other is! PrismSkinCatalogEntry) return false;
    if (other.id != id ||
        other.name != name ||
        other.author != author ||
        other.description != description ||
        other.seedArgb != seedArgb ||
        other.previewUrl != previewUrl ||
        other.downloadUrl != downloadUrl ||
        other.sha256 != sha256 ||
        other.sizeBytes != sizeBytes ||
        other.dockEarStyle != dockEarStyle ||
        other.schemaVersion != schemaVersion ||
        other.tags.length != tags.length) {
      return false;
    }
    for (int i = 0; i < tags.length; i++) {
      if (other.tags[i] != tags[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    author,
    description,
    seedArgb,
    previewUrl,
    downloadUrl,
    sha256,
    sizeBytes,
    dockEarStyle,
    schemaVersion,
    Object.hashAll(tags),
  );
}

/// 在线皮肤广场目录拉取结果。
@immutable
class PrismSkinCatalogResult {
  const PrismSkinCatalogResult({
    required this.entries,
    required this.sourceUrl,
    this.isCustomSource = false,
    this.mirrors = const <String>[],
  });

  final List<PrismSkinCatalogEntry> entries;
  final String sourceUrl;
  final bool isCustomSource;
  final List<String> mirrors;
}

/// 可注入的文本 GET 抓取回调（供单元测试替换网络层）。
typedef SkinCatalogHttpGetFn = Future<String?> Function(String url);

/// 可注入的文件下载回调（供单元测试替换下载层）。
typedef SkinCatalogDownloadFn =
    Future<void> Function(
      String url,
      String savePath,
      void Function(int received, int total)? onProgress,
    );

/// Android 原生 GET 回调签名（与 `NativeBridge.nativeHttpGet` 对齐）。
typedef SkinCatalogNativeGetFn =
    Future<NativeHttpResponse?> Function(
      String url, {
      Map<String, String> headers,
      Duration timeout,
    });

/// Android 原生流式下载回调签名（与 `NativeBridge.nativeDownloadFile` 对齐）。
typedef SkinCatalogNativeDownloadFn =
    Future<NativeDownloadResult?> Function(
      String url,
      String savePath, {
      Map<String, String> headers,
      Duration timeout,
    });

/// 在线社区皮肤广场目录拉取、自定义源管理与强 SHA-256 校验下载服务。
class PrismSkinCatalogService {
  PrismSkinCatalogService({
    Dio? dio,
    HotCache? cache,
    Future<Directory> Function()? tempDirProvider,
    Duration? requestTimeout,
    SkinCatalogHttpGetFn? httpGet,
    SkinCatalogDownloadFn? downloadFile,
    SkinCatalogNativeGetFn? nativeHttpGet,
    SkinCatalogNativeDownloadFn? nativeDownloadFile,
  }) : _dio = dio ?? HttpPool.instance.publicDio,
       _usesDefaultPool = dio == null,
       _cache = cache ?? HotCache.instance,
       _tempDirProvider = tempDirProvider ?? getTemporaryDirectory,
       _requestTimeout = requestTimeout ?? const Duration(seconds: 8),
       _httpGetOverride = httpGet,
       _downloadFileOverride = downloadFile,
       _nativeHttpGet = nativeHttpGet ?? NativeBridge.instance.nativeHttpGet,
       _nativeDownloadFile =
           nativeDownloadFile ?? NativeBridge.instance.nativeDownloadFile;

  static final PrismSkinCatalogService instance = PrismSkinCatalogService();
  static final ScopedLogger _log = AppLog.logger('core.design.skin_catalog');

  /// 默认官方社区皮肤目录索引地址（托管于仓库 `skin-catalog` 分支）。
  static const String defaultCatalogUrl =
      'https://raw.githubusercontent.com/$kRepoOwner/$kRepoName/skin-catalog/catalog.json';

  /// 默认国内加速镜像前缀列表（优先加速 GitHub Raw 与 Releases 资产）。
  static const List<String> defaultMirrorPrefixes = <String>[
    'https://gh-proxy.org/',
    'https://ghproxy.net/',
  ];

  /// 自定义皮肤目录 URL 在 `HotCache` 中的分区与键名（`settings/skin_catalog_custom_url`）。
  static const String cachePartition = 'settings';
  static const String customUrlCacheKey = 'skin_catalog_custom_url';

  final Dio _dio;
  final bool _usesDefaultPool;
  final HotCache _cache;
  final Future<Directory> Function() _tempDirProvider;
  final Duration _requestTimeout;
  final SkinCatalogHttpGetFn? _httpGetOverride;
  final SkinCatalogDownloadFn? _downloadFileOverride;
  final SkinCatalogNativeGetFn _nativeHttpGet;
  final SkinCatalogNativeDownloadFn _nativeDownloadFile;

  List<String> _catalogMirrors = const <String>[];

  /// 校验并返回合法的 HTTPS URI；拒绝非 HTTPS、缺少主机名或包含空白的畸形链接。
  static Uri? parseValidHttpsUrl(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty || RegExp(r'\s').hasMatch(trimmed)) {
      return null;
    }
    final Uri? uri = Uri.tryParse(trimmed);
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        !uri.hasAuthority) {
      return null;
    }
    final String host = uri.host.trim();
    if (host.isEmpty || !host.contains('.') || host.startsWith('.') || host.endsWith('.')) {
      return null;
    }
    return uri;
  }

  /// 是否为合法 HTTPS 链接。
  static bool isValidHttpsUrl(String raw) => parseValidHttpsUrl(raw) != null;

  /// 判断主机是否属于 GitHub / GitHub Raw 域（可安全拼接 GHProxy 加速镜像）。
  static bool isGitHubHost(String host) {
    final String h = host.toLowerCase();
    return h == 'github.com' ||
        h == 'raw.githubusercontent.com' ||
        h.endsWith('.githubusercontent.com');
  }

  /// 构造多源镜像候选链：
  /// - 对 GitHub / GitHub Raw HTTPS 链接依次拼接 GHProxy、GHProxyNet 与直连回退；
  /// - 对非 GitHub 自定义 HTTPS 源仅返回直连 URL；
  /// - 畸形或非 HTTPS URL 返回空列表。
  static List<String> buildMirrorUrls(
    String rawUrl, {
    List<String> mirrorPrefixes = defaultMirrorPrefixes,
  }) {
    final Uri? parsed = parseValidHttpsUrl(rawUrl);
    if (parsed == null) return const <String>[];
    final String cleanUrl = parsed.toString();

    final List<String> urls = <String>[];
    final Set<String> seen = <String>{};

    if (isGitHubHost(parsed.host)) {
      for (final String prefix in mirrorPrefixes) {
        final Uri? mirrorUri = parseValidHttpsUrl(prefix);
        if (mirrorUri == null) continue;
        final String base = mirrorUri.toString();
        final String norm = base.endsWith('/') ? base : '$base/';
        final String proxied = '$norm$cleanUrl';
        if (seen.add(proxied)) {
          urls.add(proxied);
        }
      }
    }

    if (seen.add(cleanUrl)) {
      urls.add(cleanUrl);
    }
    return List<String>.unmodifiable(urls);
  }

  /// 为预览图生成更适合校园网直连的地址（GitHub 域优先走加速镜像，非有效 URL 返回 `null`）。
  static String? resolvePreviewUrl(String? rawPreviewUrl) {
    if (rawPreviewUrl == null || rawPreviewUrl.trim().isEmpty) return null;
    final List<String> candidates = buildMirrorUrls(rawPreviewUrl);
    return candidates.isEmpty ? null : candidates.first;
  }

  /// 检查广场条目是否已在本地 `PrismSkinRegistry` 中安装。
  static PrismSkinManifest? findInstalledSkin(PrismSkinCatalogEntry entry) {
    return PrismSkinRegistry.byId(entry.id) ??
        PrismSkinRegistry.byId(entry.sanitizedId);
  }

  /// 流式计算文件 64 位小写 SHA-256 哈希（低内存占用，复用 `pointycastle`）。
  static Future<String> computeFileSha256(File file) async {
    final SHA256Digest digest = SHA256Digest();
    await for (final List<int> chunk in file.openRead()) {
      final Uint8List bytes = chunk is Uint8List
          ? chunk
          : Uint8List.fromList(chunk);
      digest.update(bytes, 0, bytes.length);
    }
    final Uint8List out = Uint8List(digest.digestSize);
    digest.doFinal(out, 0);
    final StringBuffer buf = StringBuffer();
    for (final int b in out) {
      buf.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }

  /// 解析目录 JSON 负载（兼容 `{ "skins": [...], "mirrors": [...] }` 与顶层数组 `[...]`）。
  static ({List<PrismSkinCatalogEntry> entries, List<String> mirrors})
  parseCatalogPayload(String rawJson) {
    final Object? decoded = jsonDecode(rawJson);
    final List<Object?> rawItems;
    final List<String> parsedMirrors = <String>[];

    if (decoded is Map) {
      final Object? rawMirrors = decoded['mirrors'];
      if (rawMirrors is List) {
        for (final Object? m in rawMirrors) {
          if (m == null) continue;
          final String s = '$m'.trim();
          if (isValidHttpsUrl(s)) {
            parsedMirrors.add(s.endsWith('/') ? s : '$s/');
          }
        }
      }
      final Object? listField =
          decoded['skins'] ?? decoded['items'] ?? decoded['entries'];
      if (listField is! List) {
        throw const FormatException('catalog JSON 缺少 skins 列表字段');
      }
      rawItems = listField;
    } else if (decoded is List) {
      rawItems = decoded;
    } else {
      throw const FormatException('catalog JSON 根节点必须为对象或数组');
    }

    final List<PrismSkinCatalogEntry> entries = <PrismSkinCatalogEntry>[];
    for (final Object? item in rawItems) {
      if (item is! Map) continue;
      final PrismSkinCatalogEntry entry = PrismSkinCatalogEntry.fromJson(
        Map<String, dynamic>.from(item),
      );
      if (entry.id.isEmpty || entry.name.isEmpty) continue;
      entries.add(entry);
    }

    return (
      entries: List<PrismSkinCatalogEntry>.unmodifiable(entries),
      mirrors: List<String>.unmodifiable(parsedMirrors),
    );
  }

  /// 解析目录 JSON 并返回皮肤条目列表。
  static List<PrismSkinCatalogEntry> parseCatalogJson(String rawJson) =>
      parseCatalogPayload(rawJson).entries;

  /// 读取持久化在 `HotCache` (`settings/skin_catalog_custom_url`) 的自定义目录源地址。
  Future<String?> getCustomCatalogUrl() async {
    final String? raw = await _cache.get<String>(
      cachePartition,
      customUrlCacheKey,
    );
    final String trimmed = raw?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  /// 同步读取内存中的自定义目录源地址（热缓存已预热时可首帧直读）。
  String? getCustomCatalogUrlSync() {
    final String? raw = _cache.getSync<String>(
      cachePartition,
      customUrlCacheKey,
    );
    final String trimmed = raw?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  /// 保存或重置自定义皮肤目录 JSON 地址（传空或 `null` 恢复默认官方源）。
  Future<void> setCustomCatalogUrl(String? rawUrl) async {
    final String trimmed = rawUrl?.trim() ?? '';
    if (trimmed.isEmpty) {
      await _cache.remove(cachePartition, customUrlCacheKey);
      return;
    }
    final Uri? parsed = parseValidHttpsUrl(trimmed);
    if (parsed == null) {
      throw const PrismSkinCatalogException(
        '自定义皮肤源地址无效，请输入合法的 HTTPS JSON 链接',
      );
    }
    await _cache.put(cachePartition, customUrlCacheKey, parsed.toString());
  }

  /// 解析当前生效的皮肤广场目录地址（优先自定义源，否则回落官方默认源）。
  Future<String> resolveActiveCatalogUrl() async {
    final String? custom = await getCustomCatalogUrl();
    if (custom != null && isValidHttpsUrl(custom)) {
      return custom;
    }
    return defaultCatalogUrl;
  }

  /// 拉取在线皮肤广场目录清单（自动走多源镜像 + Android 原生代理感知通道与 Dio 兜底）。
  Future<PrismSkinCatalogResult> fetchCatalog({
    String? overrideUrl,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw const PrismSkinCatalogException('已取消加载在线皮肤广场');
    }

    final String? customUrl = overrideUrl == null
        ? await getCustomCatalogUrl()
        : null;
    if (cancelToken?.isCancelled == true) {
      throw const PrismSkinCatalogException('已取消加载在线皮肤广场');
    }
    final String activeUrl = (overrideUrl ?? customUrl ?? defaultCatalogUrl)
        .trim();
    final bool isCustom =
        overrideUrl != null
            ? activeUrl != defaultCatalogUrl
            : (customUrl != null && customUrl.isNotEmpty);

    final Uri? parsed = parseValidHttpsUrl(activeUrl);
    if (parsed == null) {
      throw const PrismSkinCatalogException(
        '皮肤广场目录地址无效，仅支持合法的 HTTPS 链接',
      );
    }

    if (_usesDefaultPool && _httpGetOverride == null) {
      await HttpPool.instance.refreshSystemProxy();
    }
    if (cancelToken?.isCancelled == true) {
      throw const PrismSkinCatalogException('已取消加载在线皮肤广场');
    }

    final List<String> candidates = buildMirrorUrls(parsed.toString());
    if (candidates.isEmpty) {
      throw const PrismSkinCatalogException('皮肤广场目录地址无效，无法构建请求节点');
    }

    _log.info(
      'skin_catalog.fetch.start',
      fields: <String, Object?>{
        'isCustom': isCustom,
        'candidates': candidates.length,
      },
    );

    Object? lastError;
    for (final String url in candidates) {
      if (cancelToken?.isCancelled == true) {
        throw const PrismSkinCatalogException('已取消加载在线皮肤广场');
      }
      try {
        final String? body = await _fetchText(url, cancelToken: cancelToken);
        if (cancelToken?.isCancelled == true) {
          throw const PrismSkinCatalogException('已取消加载在线皮肤广场');
        }
        if (body == null || body.trim().isEmpty) {
          continue;
        }
        final ({List<PrismSkinCatalogEntry> entries, List<String> mirrors})
        parsedPayload = parseCatalogPayload(body);
        _catalogMirrors = parsedPayload.mirrors;
        _log.info(
          'skin_catalog.fetch.ok',
          fields: <String, Object?>{
            'sourceUrl': url,
            'count': parsedPayload.entries.length,
            'isCustom': isCustom,
          },
        );
        return PrismSkinCatalogResult(
          entries: parsedPayload.entries,
          sourceUrl: url,
          isCustomSource: isCustom,
          mirrors: parsedPayload.mirrors,
        );
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) {
          throw const PrismSkinCatalogException('已取消加载在线皮肤广场');
        }
        lastError = e;
        _log.warning(
          'skin_catalog.fetch.candidate_failed',
          fields: <String, Object?>{'url': url},
          error: e,
        );
      } on PrismSkinCatalogException {
        rethrow;
      } catch (e) {
        lastError = e;
        _log.warning(
          'skin_catalog.fetch.candidate_failed',
          fields: <String, Object?>{'url': url},
          error: e,
        );
      }
    }

    _log.warning(
      'skin_catalog.fetch.all_failed',
      fields: <String, Object?>{'isCustom': isCustom},
      error: lastError,
    );
    throw const PrismSkinCatalogException(
      '无法连接在线皮肤广场，请检查网络或自定义源地址后重试',
    );
  }

  /// 下载指定皮肤包至临时 `.ahputheme` 文件并执行**强制 64 位 SHA-256 校验**。
  ///
  /// - 若条目缺少合法 64 位 SHA-256 或下载地址非法，直接拒绝并抛出中文错误；
  /// - 优先经 GHProxy / GHProxyNet 加速 GitHub 资产并支持直连回退；
  /// - 校验不匹配时立即清理临时文件并自动切换下一个节点；全部节点失败则抛出明确中文异常。
  Future<String> downloadSkinPack(
    PrismSkinCatalogEntry entry, {
    void Function(double? progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    if (!entry.hasValidSha256) {
      throw const PrismSkinCatalogException(
        '该皮肤包缺少有效的 64 位 SHA-256 校验值，出于安全原因已拒绝下载',
      );
    }

    final Uri? parsedUrl = parseValidHttpsUrl(entry.downloadUrl);
    if (parsedUrl == null) {
      throw const PrismSkinCatalogException(
        '皮肤包下载地址无效，仅支持合法的 HTTPS 链接',
      );
    }

    final List<String> mirrorPrefixes = <String>[
      ..._catalogMirrors,
      ...defaultMirrorPrefixes,
    ];
    final List<String> candidates = buildMirrorUrls(
      parsedUrl.toString(),
      mirrorPrefixes: mirrorPrefixes,
    );
    if (candidates.isEmpty) {
      throw const PrismSkinCatalogException('皮肤包下载地址无效，无法构建下载节点');
    }

    if (_usesDefaultPool && _downloadFileOverride == null) {
      await HttpPool.instance.refreshSystemProxy();
    }

    final Directory rootTemp = await _tempDirProvider();
    final Directory dlDir = Directory(
      '${rootTemp.path}${Platform.pathSeparator}skin_plaza',
    );
    if (!await dlDir.exists()) {
      await dlDir.create(recursive: true);
    }

    final String safeId = entry.sanitizedId;
    final File finalFile = File(
      '${dlDir.path}${Platform.pathSeparator}$safeId.ahputheme',
    );

    // 若临时目录中已存在同 ID 且通过 SHA-256 校验的皮肤包，直接复用
    if (await finalFile.exists()) {
      final int existingLen = await finalFile.length();
      if (existingLen > 0 &&
          existingLen <= PrismSkinStore.maxArchiveBytes &&
          await computeFileSha256(finalFile) == entry.normalizedSha256) {
        onProgress?.call(1.0);
        return finalFile.path;
      }
      await _safeDelete(finalFile);
    }

    Object? lastError;
    PrismSkinCatalogException? shaError;
    for (int i = 0; i < candidates.length; i++) {
      if (cancelToken?.isCancelled == true) {
        throw const PrismSkinCatalogException('已取消皮肤包下载');
      }
      final String candUrl = candidates[i];
      final File partFile = File(
        '${dlDir.path}${Platform.pathSeparator}${safeId}_${DateTime.now().microsecondsSinceEpoch}_$i.part',
      );
      await _safeDelete(partFile);
      onProgress?.call(null);

      try {
        await _downloadToFile(
          candUrl,
          partFile.path,
          (int received, int total) {
            final int effectiveTotal = total > 0 ? total : entry.sizeBytes;
            if (effectiveTotal > 0) {
              onProgress?.call((received / effectiveTotal).clamp(0.0, 1.0));
            } else {
              onProgress?.call(null);
            }
          },
          cancelToken,
        );

        if (cancelToken?.isCancelled == true) {
          await _safeDelete(partFile);
          throw const PrismSkinCatalogException('已取消皮肤包下载');
        }

        if (!await partFile.exists()) {
          lastError = const PrismSkinCatalogException('下载节点未写入皮肤包文件');
          continue;
        }
        final int fileLen = await partFile.length();
        if (fileLen <= 0) {
          await _safeDelete(partFile);
          lastError = const PrismSkinCatalogException('下载的皮肤包文件为空');
          continue;
        }
        if (fileLen > PrismSkinStore.maxArchiveBytes) {
          await _safeDelete(partFile);
          lastError = const PrismSkinCatalogException('皮肤包体积超过 25 MB 安全上限');
          continue;
        }

        final String actualSha = await computeFileSha256(partFile);
        if (actualSha != entry.normalizedSha256) {
          _log.warning(
            'skin_catalog.download.sha256_mismatch',
            fields: <String, Object?>{
              'skinId': entry.id,
              'url': candUrl,
              'expected': entry.normalizedSha256,
              'actual': actualSha,
            },
          );
          await _safeDelete(partFile);
          shaError = const PrismSkinCatalogException(
            '皮肤包 SHA-256 完整性校验未通过，文件可能已损坏或被篡改，已自动清理临时文件',
          );
          lastError = shaError;
          continue;
        }

        await _safeDelete(finalFile);
        await partFile.rename(finalFile.path);
        onProgress?.call(1.0);
        _log.info(
          'skin_catalog.download.verified',
          fields: <String, Object?>{
            'skinId': entry.id,
            'url': candUrl,
            'sizeBytes': fileLen,
          },
        );
        return finalFile.path;
      } on PrismSkinCatalogException catch (e) {
        await _safeDelete(partFile);
        if (cancelToken?.isCancelled == true) rethrow;
        lastError = e;
      } on DioException catch (e) {
        await _safeDelete(partFile);
        if (CancelToken.isCancel(e)) {
          throw const PrismSkinCatalogException('已取消皮肤包下载');
        }
        lastError = e;
        _log.warning(
          'skin_catalog.download.mirror_failed',
          fields: <String, Object?>{
            'skinId': entry.id,
            'url': candUrl,
            'status': e.response?.statusCode,
          },
          error: e.message ?? e.type.name,
        );
      } catch (e) {
        await _safeDelete(partFile);
        lastError = e;
        _log.warning(
          'skin_catalog.download.mirror_failed',
          fields: <String, Object?>{'skinId': entry.id, 'url': candUrl},
          error: e,
        );
      }
    }

    if (shaError != null) {
      throw shaError;
    }
    if (lastError is PrismSkinCatalogException) {
      throw lastError;
    }
    throw const PrismSkinCatalogException(
      '皮肤包下载失败，请检查网络连接或切换代理后重试',
    );
  }

  /// 文本拉取：优先调用注入抓取器，其次使用 Android 原生代理/VPN 感知通道，失败后自动回退 Dio。
  Future<String?> _fetchText(String url, {CancelToken? cancelToken}) async {
    if (_httpGetOverride != null) {
      return _httpGetOverride(url);
    }

    try {
      final NativeHttpResponse? nativeRes = await _nativeHttpGet(
        url,
        headers: const <String, String>{
          'User-Agent': 'AHPU-Next/1.0',
          'Accept': 'application/json',
          'Cache-Control': 'no-cache',
        },
        timeout: _requestTimeout,
      );
      if (cancelToken?.isCancelled == true) return null;
      if (nativeRes != null &&
          nativeRes.isOk &&
          nativeRes.body.trim().isNotEmpty) {
        return nativeRes.body;
      }
      if (nativeRes != null && !nativeRes.isOk) {
        _log.debug(
          'skin_catalog.native_get_fallback',
          fields: <String, Object?>{
            'url': url,
            'status': nativeRes.statusCode,
            'route': nativeRes.route,
            'error': nativeRes.error,
          },
        );
      }
    } catch (e) {
      _log.debug(
        'skin_catalog.native_get_error',
        fields: <String, Object?>{'url': url, 'error': '$e'},
      );
    }

    if (cancelToken?.isCancelled == true) return null;

    final Response<dynamic> res = await _dio.get<dynamic>(
      url,
      cancelToken: cancelToken,
      options: Options(
        sendTimeout: _requestTimeout,
        receiveTimeout: _requestTimeout,
        responseType: ResponseType.plain,
        headers: const <String, Object?>{
          'Accept': 'application/json',
          'Cache-Control': 'no-cache',
        },
        validateStatus: (int? s) => s != null && s < 500,
      ),
    );
    if (res.statusCode == 200 && res.data != null) {
      final String text = res.data is String
          ? res.data as String
          : jsonEncode(res.data);
      if (text.trim().isNotEmpty) {
        return text;
      }
    }
    return null;
  }

  /// 文件下载：优先调用注入下载器，其次使用 Dio（带进度）并在网络/VPN 异常时回退 Android 原生下载。
  Future<void> _downloadToFile(
    String url,
    String savePath,
    void Function(int received, int total) onProgress,
    CancelToken? cancelToken,
  ) async {
    if (_downloadFileOverride != null) {
      await _downloadFileOverride(url, savePath, onProgress);
      return;
    }

    try {
      await _dio.download(
        url,
        savePath,
        cancelToken: cancelToken,
        deleteOnError: true,
        options: Options(
          receiveTimeout: const Duration(minutes: 3),
          sendTimeout: const Duration(seconds: 15),
          followRedirects: true,
          maxRedirects: 6,
          responseType: ResponseType.stream,
        ),
        onReceiveProgress: onProgress,
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      await _safeDelete(File(savePath));
      if (e.type == DioExceptionType.badResponse) rethrow;
      final NativeDownloadResult? nativeDl = await _nativeDownloadFile(
        url,
        savePath,
        headers: const <String, String>{'User-Agent': 'AHPU-Next/1.0'},
        timeout: const Duration(minutes: 2),
      );
      if (cancelToken?.isCancelled == true) {
        await _safeDelete(File(savePath));
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: url),
          reason: 'user_cancelled',
        );
      }
      if (nativeDl == null || !nativeDl.ok || !await File(savePath).exists()) {
        rethrow;
      }
      onProgress(nativeDl.bytes, nativeDl.bytes);
    }
  }

  static Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}
