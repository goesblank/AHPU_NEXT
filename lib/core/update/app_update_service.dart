import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pointycastle/digests/sha256.dart';

import '../config/app_meta.dart';
import '../logging/app_log.dart';
import '../net/http_pool.dart';
import '../storage/hot_cache.dart';

/// 应用发行版元信息（兼容国内 `latest.json` 清单与 GitHub Releases API）。
@immutable
class AppReleaseInfo {
  const AppReleaseInfo({
    required this.tag,
    required this.name,
    required this.body,
    required this.htmlUrl,
    this.apkUrl = '',
    this.sha256 = '',
    this.sizeBytes = 0,
    this.publishedAt = '',
    this.isPrerelease = false,
    this.mirrors = const <String>[],
    this.sourceLabel = '',
  });

  final String tag;
  final String name;
  final String body;
  final String htmlUrl;
  final String apkUrl;

  /// 64 位小写 SHA-256 校验值；非空时下载完成必须严格比对，不匹配即丢弃并切源。
  final String sha256;
  final int sizeBytes;
  final String publishedAt;
  final bool isPrerelease;

  /// 由 `latest.json` 热更新下发的国内加速前缀列表。
  final List<String> mirrors;

  /// 本次命中拉取的数据源名称（用于诊断与状态提示）。
  final String sourceLabel;

  static final RegExp _sha256Re = RegExp(r'^[0-9a-fA-F]{64}$');

  /// 是否携带合法的 64 位 SHA-256 哈希。
  bool get hasValidSha256 => _sha256Re.hasMatch(sha256.trim());

  String get normalizedSha256 => sha256.trim().toLowerCase();

  /// 从国内清单 `latest.json` 解析发行版信息。
  static AppReleaseInfo? fromManifestJson(
    Object? raw, {
    String sourceLabel = '国内加速源',
  }) {
    final Object? decoded = raw is String ? _tryDecodeJson(raw) : raw;
    if (decoded is! Map) return null;
    final String tag = '${decoded['tag'] ?? decoded['tag_name'] ?? ''}'.trim();
    if (tag.isEmpty) return null;
    final List<String> parsedMirrors = <String>[];
    final Object? rawMirrors = decoded['mirrors'];
    if (rawMirrors is List) {
      for (final Object? m in rawMirrors) {
        final String s = '$m'.trim();
        if (s.startsWith('https://') || s.startsWith('http://')) {
          parsedMirrors.add(s.endsWith('/') ? s : '$s/');
        }
      }
    }
    final String pub = '${decoded['publishedAt'] ?? decoded['published_at'] ?? ''}'
        .trim();
    return AppReleaseInfo(
      tag: tag,
      name: '${decoded['name'] ?? tag}'.trim(),
      body: '${decoded['body'] ?? decoded['notes'] ?? ''}'.trim(),
      htmlUrl: '${decoded['htmlUrl'] ?? decoded['html_url'] ?? '$kRepoUrl/releases'}'
          .trim(),
      apkUrl: '${decoded['apkUrl'] ?? decoded['apk_url'] ?? ''}'.trim(),
      sha256: '${decoded['sha256'] ?? ''}'.trim().toLowerCase(),
      sizeBytes: int.tryParse('${decoded['sizeBytes'] ?? decoded['size'] ?? 0}') ?? 0,
      publishedAt: pub.length >= 10 ? pub.substring(0, 10) : pub,
      isPrerelease: decoded['isPrerelease'] == true || decoded['prerelease'] == true,
      mirrors: List<String>.unmodifiable(parsedMirrors),
      sourceLabel: sourceLabel,
    );
  }

  /// 从 GitHub Releases API 响应解析发行版信息。
  static AppReleaseInfo? fromGitHubReleaseJson(
    Object? raw, {
    String sourceLabel = 'GitHub 官方源',
  }) {
    if (raw is! Map) return null;
    final String tag = '${raw['tag_name'] ?? ''}'.trim();
    if (tag.isEmpty) return null;
    String apkUrl = '';
    int sizeBytes = 0;
    final Object? assets = raw['assets'];
    if (assets is List) {
      for (final Object? item in assets) {
        if (item is Map) {
          final String name = '${item['name'] ?? ''}'.toLowerCase();
          final String url = '${item['browser_download_url'] ?? ''}'.trim();
          if (name.endsWith('.apk') && url.isNotEmpty) {
            apkUrl = url;
            sizeBytes = int.tryParse('${item['size'] ?? 0}') ?? 0;
            if (name.contains('arm64')) break;
          }
        }
      }
    }
    final String body = '${raw['body'] ?? ''}'.trim();
    final String shaFromBody = _extractSha256FromText(body);
    final String pub = '${raw['published_at'] ?? ''}'.trim();
    return AppReleaseInfo(
      tag: tag,
      name: '${raw['name'] ?? tag}'.trim(),
      body: body,
      htmlUrl: '${raw['html_url'] ?? '$kRepoUrl/releases'}'.trim(),
      apkUrl: apkUrl,
      sha256: shaFromBody,
      sizeBytes: sizeBytes,
      publishedAt: pub.length >= 10 ? pub.substring(0, 10) : pub,
      isPrerelease: raw['prerelease'] == true,
      sourceLabel: sourceLabel,
    );
  }

  static Object? _tryDecodeJson(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  static String _extractSha256FromText(String text) {
    final RegExpMatch? m = RegExp(
      r'sha-?256\s*[:：=]?\s*`?([0-9a-fA-F]{64})`?',
      caseSensitive: false,
    ).firstMatch(text);
    return m?.group(1)?.toLowerCase() ?? '';
  }
}

/// 更新下载候选节点。
@immutable
class ApkDownloadCandidate {
  const ApkDownloadCandidate({
    required this.label,
    required this.url,
    required this.isThirdPartyMirror,
  });

  final String label;
  final String url;
  final bool isThirdPartyMirror;
}

/// 更新下载阶段枚举。
enum ApkDownloadPhase {
  connecting,
  downloading,
  verifying,
  switchingMirror,
  completed,
}

/// 下载进度与节点切换回调载荷。
@immutable
class ApkDownloadProgress {
  const ApkDownloadProgress({
    required this.phase,
    required this.sourceLabel,
    required this.attempt,
    required this.totalCandidates,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.message = '',
  });

  final ApkDownloadPhase phase;
  final String sourceLabel;
  final int attempt;
  final int totalCandidates;
  final int receivedBytes;
  final int totalBytes;
  final String message;

  double? get fraction =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null;
}

/// 国内直连更新检查结果。
@immutable
class UpdateCheckResult {
  const UpdateCheckResult({
    required this.currentVersion,
    this.release,
    this.isNewer = false,
    this.rateLimited = false,
    this.errorMessage,
  });

  final String currentVersion;
  final AppReleaseInfo? release;
  final bool isNewer;
  final bool rateLimited;
  final String? errorMessage;
}

/// 国内多源竞速更新检查 + 每次发版一次性弹窗 + 强制 SHA-256 校验直装服务。
class AppUpdateService {
  AppUpdateService({
    Dio? dio,
    HotCache? cache,
    Future<String> Function()? versionProvider,
    Future<Directory> Function()? tempDirProvider,
    Duration? manifestTimeout,
  }) : _dio = dio ?? HttpPool.instance.publicDio,
       _cache = cache ?? HotCache.instance,
       _versionProvider = versionProvider ?? _defaultVersionProvider,
       _tempDirProvider = tempDirProvider ?? getTemporaryDirectory,
       _manifestTimeout = manifestTimeout ?? const Duration(seconds: 4);

  static final AppUpdateService instance = AppUpdateService();
  static final ScopedLogger _log = AppLog.logger('core.update');

  static const String _promptedTagCacheKey = 'update_last_prompted_tag';

  /// 仓库内由 `release.yml` 自动维护的发行版元数据分支名。
  static const String manifestBranch = 'release-meta';

  /// 客户端内置默认国内镜像前缀（若 `latest.json` 下发了更新的 `mirrors`，将优先使用清单下发列表）。
  static const List<String> defaultMirrorPrefixes = <String>[
    'https://gh-proxy.com/',
    'https://ghfast.top/',
    'https://ghproxy.net/',
  ];

  /// 国内并发竞速元数据清单源列表（单源 4 秒短超时，谁先返回合法 JSON 用谁）。
  static List<({String label, String url})> get manifestSources =>
      <({String label, String url})>[
        (
          label: 'Fastly CDN',
          url:
              'https://fastly.jsdelivr.net/gh/$kRepoOwner/$kRepoName@$manifestBranch/latest.json',
        ),
        (
          label: 'GCore CDN',
          url:
              'https://gcore.jsdelivr.net/gh/$kRepoOwner/$kRepoName@$manifestBranch/latest.json',
        ),
        (
          label: 'Cloudflare CDN',
          url:
              'https://testingcf.jsdelivr.net/gh/$kRepoOwner/$kRepoName@$manifestBranch/latest.json',
        ),
        (
          label: 'GHFast',
          url:
              'https://ghfast.top/https://raw.githubusercontent.com/$kRepoOwner/$kRepoName/$manifestBranch/latest.json',
        ),
        (
          label: 'GHProxy',
          url:
              'https://gh-proxy.com/https://raw.githubusercontent.com/$kRepoOwner/$kRepoName/$manifestBranch/latest.json',
        ),
        (
          label: 'jsDelivr',
          url:
              'https://cdn.jsdelivr.net/gh/$kRepoOwner/$kRepoName@$manifestBranch/latest.json',
        ),
      ];

  final Dio _dio;
  final HotCache _cache;
  final Future<String> Function() _versionProvider;
  final Future<Directory> Function() _tempDirProvider;
  final Duration _manifestTimeout;

  static Future<String> _defaultVersionProvider() async {
    try {
      final PackageInfo info = await PackageInfo.fromPlatform();
      return info.version;
    } catch (_) {
      return '1.0.0';
    }
  }

  /// 语义化版本对比：`> 0` 表示 `remoteTag` 更新，`0` 表示同版本，`< 0` 表示本地更新。
  static int compareSemver(String remoteTag, String currentVersion) {
    List<int> parse(String raw) {
      final String clean = raw
          .trim()
          .replaceFirst(RegExp(r'^[vV]'), '')
          .split(RegExp(r'[-+\s]'))
          .first;
      return clean
          .split('.')
          .map((String s) => int.tryParse(s) ?? 0)
          .toList(growable: false);
    }

    final List<int> r = parse(remoteTag);
    final List<int> c = parse(currentVersion);
    final int len = r.length > c.length ? r.length : c.length;
    for (int i = 0; i < len; i++) {
      final int rv = i < r.length ? r[i] : 0;
      final int cv = i < c.length ? c[i] : 0;
      if (rv != cv) return rv.compareTo(cv);
    }
    return 0;
  }

  /// 根据发行版信息构造下载候选链。
  ///
  /// 安全规则：仅当 [AppReleaseInfo.hasValidSha256] 为 `true` 时才启用第三方公益加速镜像；
  /// 若缺少 SHA-256 哈希，则跳过第三方镜像、仅保留官方直链，杜绝无校验劫持风险。
  static List<ApkDownloadCandidate> buildDownloadCandidates(
    AppReleaseInfo release,
  ) {
    final String rawUrl = release.apkUrl.trim();
    if (rawUrl.isEmpty) return const <ApkDownloadCandidate>[];
    final Uri? parsed = Uri.tryParse(rawUrl);
    if (parsed == null) return const <ApkDownloadCandidate>[];

    final bool isGitHubAsset =
        parsed.host.toLowerCase() == 'github.com' ||
        parsed.host.toLowerCase().endsWith('.githubusercontent.com');
    final List<ApkDownloadCandidate> list = <ApkDownloadCandidate>[];
    final Set<String> seen = <String>{};

    if (isGitHubAsset && release.hasValidSha256) {
      final List<String> prefixes = <String>[
        ...release.mirrors,
        ...defaultMirrorPrefixes,
      ];
      int idx = 1;
      for (final String p in prefixes) {
        final String norm = p.endsWith('/') ? p : '$p/';
        final String proxied = '$norm$rawUrl';
        if (seen.add(proxied)) {
          list.add(
            ApkDownloadCandidate(
              label: '国内加速节点 $idx',
              url: proxied,
              isThirdPartyMirror: true,
            ),
          );
          idx++;
        }
      }
    }

    if (seen.add(rawUrl)) {
      list.add(
        ApkDownloadCandidate(
          label: isGitHubAsset ? 'GitHub 官方直链' : '官方直链',
          url: rawUrl,
          isThirdPartyMirror: false,
        ),
      );
    }
    return list;
  }

  /// 流式计算文件 SHA-256（小写 64 位 hex，低内存占用）。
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

  /// 检查下载文件是否为合法 APK（ZIP 魔数 `PK\x03\x04` 且非极小错误页）。
  static Future<bool> hasValidApkMagic(File file, {int minBytes = 64}) async {
    try {
      final int len = await file.length();
      if (len < minBytes) return false;
      final RandomAccessFile raf = await file.open();
      try {
        final Uint8List head = await raf.read(4);
        return head.length == 4 &&
            head[0] == 0x50 &&
            head[1] == 0x4B &&
            head[2] == 0x03 &&
            head[3] == 0x04;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// 并发竞速拉取国内 `latest.json`（每源 4 秒短超时，取最快合法响应），全部失败后兜底 GitHub API。
  Future<UpdateCheckResult> checkLatest({
    List<({String label, String url})>? overrideManifestSources,
  }) async {
    final String currentVersion = await _versionProvider();
    final List<({String label, String url})> sources =
        overrideManifestSources ?? manifestSources;

    // 1) 并发竞速国内加速元数据清单
    final AppReleaseInfo? raced = await _raceManifestSources(sources);
    if (raced != null) {
      final bool isNewer = compareSemver(raced.tag, currentVersion) > 0;
      _log.info(
        'update.check.manifest_hit',
        fields: <String, Object?>{
          'source': raced.sourceLabel,
          'remote': raced.tag,
          'current': currentVersion,
          'isNewer': isNewer,
          'hasSha256': raced.hasValidSha256,
        },
      );
      return UpdateCheckResult(
        currentVersion: currentVersion,
        release: raced,
        isNewer: isNewer,
      );
    }

    // 2) 国内清单暂不可用时（例如尚未推首版 release-meta 分支）回退 GitHub Releases API
    return _fallbackGitHubApi(currentVersion);
  }

  /// 冷启动静默检查：仅当远端存在更高版本且该 `tag` 从未弹过提示窗时返回结果。
  Future<UpdateCheckResult?> checkForStartupPopup() async {
    try {
      final UpdateCheckResult res = await checkLatest();
      final AppReleaseInfo? rel = res.release;
      if (!res.isNewer || rel == null) return null;
      final String? lastPrompted = await _cache.get<String>(
        'settings',
        _promptedTagCacheKey,
      );
      if (lastPrompted == rel.tag) return null;
      return res;
    } catch (_) {
      return null;
    }
  }

  /// 记录该发行版已完成一次性弹窗提示，后续冷启动不再重复打扰，直到发布更高版本。
  Future<void> markVersionPrompted(String tag) async {
    final String clean = tag.trim();
    if (clean.isEmpty) return;
    await _cache.put('settings', _promptedTagCacheKey, clean);
  }

  /// 依次尝试下载候选节点，并强制校验 APK 魔数与 SHA-256；校验失败自动删除并切下一个节点。
  Future<String> downloadAndVerifyApk(
    AppReleaseInfo release, {
    void Function(ApkDownloadProgress progress)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final List<ApkDownloadCandidate> candidates = buildDownloadCandidates(
      release,
    );
    if (candidates.isEmpty) {
      throw StateError('该发行版未提供可下载的 APK 安装包');
    }

    final Directory rootTemp = await _tempDirProvider();
    final Directory dir = Directory('${rootTemp.path}/updates');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final String safeTag = release.tag.replaceAll(
      RegExp(r'[^A-Za-z0-9._-]'),
      '_',
    );
    final File finalFile = File('${dir.path}/ahpu_next_$safeTag.apk');

    // 若本地已有通过强校验的同版本缓存包，直接复用秒装
    if (await finalFile.exists()) {
      final bool magicOk = await hasValidApkMagic(finalFile);
      if (magicOk && release.hasValidSha256) {
        final String existingSha = await computeFileSha256(finalFile);
        if (existingSha == release.normalizedSha256) {
          onProgress?.call(
            ApkDownloadProgress(
              phase: ApkDownloadPhase.completed,
              sourceLabel: '本地已校验缓存',
              attempt: 1,
              totalCandidates: candidates.length,
              receivedBytes: await finalFile.length(),
              totalBytes: await finalFile.length(),
              message: '已复用通过 SHA-256 校验的安装包',
            ),
          );
          return finalFile.path;
        }
      }
      await _safeDelete(finalFile);
    }

    Object? lastError;
    for (int i = 0; i < candidates.length; i++) {
      if (cancelToken?.isCancelled == true) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: candidates[i].url),
          reason: '用户已取消下载',
        );
      }
      final ApkDownloadCandidate cand = candidates[i];
      final File partFile = File('${dir.path}/ahpu_next_${safeTag}_$i.part');
      await _safeDelete(partFile);

      onProgress?.call(
        ApkDownloadProgress(
          phase: i == 0
              ? ApkDownloadPhase.connecting
              : ApkDownloadPhase.switchingMirror,
          sourceLabel: cand.label,
          attempt: i + 1,
          totalCandidates: candidates.length,
          message: i == 0
              ? '正在连接 ${cand.label}…'
              : '正在切换至 ${cand.label} 重试…',
        ),
      );

      try {
        await _dio.download(
          cand.url,
          partFile.path,
          cancelToken: cancelToken,
          deleteOnError: true,
          options: Options(
            receiveTimeout: const Duration(minutes: 4),
            sendTimeout: const Duration(seconds: 15),
            followRedirects: true,
            maxRedirects: 6,
            responseType: ResponseType.stream,
          ),
          onReceiveProgress: (int received, int total) {
            final int effectiveTotal = total > 0 ? total : release.sizeBytes;
            onProgress?.call(
              ApkDownloadProgress(
                phase: ApkDownloadPhase.downloading,
                sourceLabel: cand.label,
                attempt: i + 1,
                totalCandidates: candidates.length,
                receivedBytes: received,
                totalBytes: effectiveTotal,
              ),
            );
          },
        );

        onProgress?.call(
          ApkDownloadProgress(
            phase: ApkDownloadPhase.verifying,
            sourceLabel: cand.label,
            attempt: i + 1,
            totalCandidates: candidates.length,
            receivedBytes: await partFile.length(),
            totalBytes: await partFile.length(),
            message: release.hasValidSha256
                ? '正在强制校验 SHA-256 完整性…'
                : '正在校验安装包完整性…',
          ),
        );

        // 1) APK ZIP 魔数校验
        final bool magicOk = await hasValidApkMagic(partFile);
        if (!magicOk) {
          _log.warning(
            'update.download.invalid_magic',
            fields: <String, Object?>{'source': cand.label},
          );
          await _safeDelete(partFile);
          lastError = const FormatException('下载内容不是有效的 APK 安装包，已自动切换节点');
          continue;
        }

        // 2) 强制 SHA-256 哈希校验（不匹配立即删除并自动换源重试）
        if (release.hasValidSha256) {
          final String actualSha = await computeFileSha256(partFile);
          if (actualSha != release.normalizedSha256) {
            _log.warning(
              'update.download.sha256_mismatch',
              fields: <String, Object?>{
                'source': cand.label,
                'expected': release.normalizedSha256,
                'actual': actualSha,
              },
            );
            await _safeDelete(partFile);
            lastError = const FormatException(
              '安装包 SHA-256 校验未通过（疑似节点损坏或被劫持），已自动切换下一个节点',
            );
            continue;
          }
        } else if (cand.isThirdPartyMirror) {
          // 防御性兜底：绝不允许无 SHA-256 的第三方镜像落地安装
          await _safeDelete(partFile);
          lastError = const FormatException('缺少 SHA-256 哈希，已拒绝第三方镜像产物');
          continue;
        }

        await _safeDelete(finalFile);
        await partFile.rename(finalFile.path);
        final int finalLen = await finalFile.length();
        _log.info(
          'update.download.verified',
          fields: <String, Object?>{
            'source': cand.label,
            'tag': release.tag,
            'sizeBytes': finalLen,
            'sha256Verified': release.hasValidSha256,
          },
        );
        onProgress?.call(
          ApkDownloadProgress(
            phase: ApkDownloadPhase.completed,
            sourceLabel: cand.label,
            attempt: i + 1,
            totalCandidates: candidates.length,
            receivedBytes: finalLen,
            totalBytes: finalLen,
            message: release.hasValidSha256
                ? 'SHA-256 校验通过，准备拉起系统安装'
                : '安装包校验完成，准备拉起系统安装',
          ),
        );
        return finalFile.path;
      } on DioException catch (e) {
        await _safeDelete(partFile);
        if (CancelToken.isCancel(e)) rethrow;
        lastError = e;
        _log.warning(
          'update.download.mirror_failed',
          fields: <String, Object?>{
            'source': cand.label,
            'status': e.response?.statusCode,
          },
          error: e.message ?? e.type.name,
        );
      } catch (e) {
        await _safeDelete(partFile);
        lastError = e;
        _log.warning(
          'update.download.mirror_failed',
          fields: <String, Object?>{'source': cand.label},
          error: e,
        );
      }
    }

    throw StateError(
      lastError is FormatException
          ? lastError.message
          : '全部下载节点均不可用或校验未通过，请稍后重试或通过浏览器下载',
    );
  }

  /// 并发请求多个国内清单源，任一源率先返回合法 JSON 即胜出并取消其余请求。
  Future<AppReleaseInfo?> _raceManifestSources(
    List<({String label, String url})> sources,
  ) async {
    if (sources.isEmpty) return null;
    final Completer<AppReleaseInfo?> winner = Completer<AppReleaseInfo?>();
    final List<CancelToken> tokens = List<CancelToken>.generate(
      sources.length,
      (_) => CancelToken(),
    );
    int pending = sources.length;

    void finishOne(AppReleaseInfo? result, int idx) {
      if (result != null && !winner.isCompleted) {
        winner.complete(result);
        for (int j = 0; j < tokens.length; j++) {
          if (j != idx && !tokens[j].isCancelled) {
            tokens[j].cancel('faster_source_won');
          }
        }
        return;
      }
      pending--;
      if (pending <= 0 && !winner.isCompleted) {
        winner.complete(null);
      }
    }

    for (int i = 0; i < sources.length; i++) {
      final ({String label, String url}) src = sources[i];
      unawaited(() async {
        try {
          final Response<dynamic> res = await _dio
              .get<dynamic>(
                src.url,
                cancelToken: tokens[i],
                options: Options(
                  sendTimeout: _manifestTimeout,
                  receiveTimeout: _manifestTimeout,
                  responseType: ResponseType.plain,
                  validateStatus: (int? s) => s != null && s < 500,
                ),
              )
              .timeout(_manifestTimeout);
          if (res.statusCode == 200) {
            final AppReleaseInfo? parsed = AppReleaseInfo.fromManifestJson(
              res.data,
              sourceLabel: src.label,
            );
            finishOne(parsed, i);
            return;
          }
        } catch (_) {}
        finishOne(null, i);
      }());
    }

    return winner.future;
  }

  Future<UpdateCheckResult> _fallbackGitHubApi(String currentVersion) async {
    final Options ghOpts = Options(
      sendTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 6),
      headers: const <String, Object?>{
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      },
      validateStatus: (int? s) => s != null && s < 500,
    );
    try {
      AppReleaseInfo? release;
      final Response<dynamic> latestRes = await _dio.get<dynamic>(
        'https://api.github.com/repos/$kRepoOwner/$kRepoName/releases/latest',
        options: ghOpts,
      );
      if (latestRes.statusCode == 200) {
        release = AppReleaseInfo.fromGitHubReleaseJson(latestRes.data);
      } else if (latestRes.statusCode == 404) {
        final Response<dynamic> listRes = await _dio.get<dynamic>(
          'https://api.github.com/repos/$kRepoOwner/$kRepoName/releases?per_page=1',
          options: ghOpts,
        );
        if (listRes.statusCode == 200 &&
            listRes.data is List &&
            (listRes.data as List).isNotEmpty) {
          release = AppReleaseInfo.fromGitHubReleaseJson(
            (listRes.data as List).first,
          );
        }
      } else if (latestRes.statusCode == 403) {
        return UpdateCheckResult(
          currentVersion: currentVersion,
          rateLimited: true,
          errorMessage: '更新源暂时繁忙（GitHub API 限流），请稍后再试',
        );
      }
      if (release == null) {
        return UpdateCheckResult(currentVersion: currentVersion);
      }
      return UpdateCheckResult(
        currentVersion: currentVersion,
        release: release,
        isNewer: compareSemver(release.tag, currentVersion) > 0,
      );
    } catch (_) {
      return UpdateCheckResult(
        currentVersion: currentVersion,
        errorMessage: '检查更新失败，请检查网络连接后重试',
      );
    }
  }

  static Future<void> _safeDelete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
