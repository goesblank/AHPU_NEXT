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
import '../native/native_bridge.dart';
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
        if (s.startsWith('https://')) {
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

/// 后台下载全局状态枚举。
enum AppUpdateDownloadStatus {
  idle,
  downloading,
  verifying,
  readyToInstall,
  failed,
  cancelled,
}

/// 全局应用更新下载状态（弹窗关闭或应用切至后台后持续保留）。
@immutable
class AppUpdateDownloadState {
  const AppUpdateDownloadState({
    required this.status,
    this.release,
    this.progress,
    this.downloadedPath,
    this.errorMessage,
    this.inBackground = false,
  });

  const AppUpdateDownloadState.idle()
    : status = AppUpdateDownloadStatus.idle,
      release = null,
      progress = null,
      downloadedPath = null,
      errorMessage = null,
      inBackground = false;

  final AppUpdateDownloadStatus status;
  final AppReleaseInfo? release;
  final ApkDownloadProgress? progress;
  final String? downloadedPath;
  final String? errorMessage;
  final bool inBackground;

  bool get isActive =>
      status == AppUpdateDownloadStatus.downloading ||
      status == AppUpdateDownloadStatus.verifying;

  bool get isReady =>
      status == AppUpdateDownloadStatus.readyToInstall &&
      downloadedPath != null &&
      downloadedPath!.isNotEmpty;

  int? get percent {
    final double? f = progress?.fraction;
    if (f == null) return null;
    return (f * 100).round().clamp(0, 100);
  }

  bool matchesTag(String tag) =>
      release != null && release!.tag.trim() == tag.trim();

  AppUpdateDownloadState copyWith({
    AppUpdateDownloadStatus? status,
    AppReleaseInfo? release,
    ApkDownloadProgress? progress,
    bool clearProgress = false,
    String? downloadedPath,
    bool clearDownloadedPath = false,
    String? errorMessage,
    bool clearError = false,
    bool? inBackground,
  }) {
    return AppUpdateDownloadState(
      status: status ?? this.status,
      release: release ?? this.release,
      progress: clearProgress ? null : (progress ?? this.progress),
      downloadedPath: clearDownloadedPath
          ? null
          : (downloadedPath ?? this.downloadedPath),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      inBackground: inBackground ?? this.inBackground,
    );
  }
}

/// 通知栏进度回调签名（便于单测注入拦截器）。
typedef UpdateDownloadNotifierFn =
    Future<void> Function({
      required String state,
      String title,
      String body,
      int progress,
      int maxProgress,
      bool indeterminate,
      String apkPath,
    });

/// Android 原生 GET 兜底回调签名（便于单测注入）。
typedef NativeHttpGetFn =
    Future<NativeHttpResponse?> Function(
      String url, {
      Map<String, String> headers,
      Duration timeout,
    });

/// Android 原生流式下载兜底回调签名（便于单测注入）。
typedef NativeDownloadFileFn =
    Future<NativeDownloadResult?> Function(
      String url,
      String savePath, {
      Map<String, String> headers,
      Duration timeout,
    });

/// 国内多源竞速更新检查 + 每次发版一次性弹窗 + 后台保活下载 + 强制 SHA-256 校验直装服务。
class AppUpdateService {
  AppUpdateService({
    Dio? dio,
    HotCache? cache,
    Future<String> Function()? versionProvider,
    Future<Directory> Function()? tempDirProvider,
    Duration? manifestTimeout,
    UpdateDownloadNotifierFn? downloadNotifier,
    NativeHttpGetFn? nativeHttpGet,
    NativeDownloadFileFn? nativeDownloadFile,
  }) : _dio = dio ?? HttpPool.instance.publicDio,
       _usesDefaultPool = dio == null,
       _cache = cache ?? HotCache.instance,
       _versionProvider = versionProvider ?? _defaultVersionProvider,
       _tempDirProvider = tempDirProvider ?? getTemporaryDirectory,
       _manifestTimeout = manifestTimeout ?? const Duration(seconds: 6),
       _downloadNotifier =
           downloadNotifier ?? _defaultDownloadNotifier,
       _nativeHttpGet = nativeHttpGet ?? NativeBridge.instance.nativeHttpGet,
       _nativeDownloadFile =
           nativeDownloadFile ?? NativeBridge.instance.nativeDownloadFile;

  static final AppUpdateService instance = AppUpdateService();
  static final ScopedLogger _log = AppLog.logger('core.update');

  static Future<void> _defaultDownloadNotifier({
    required String state,
    String title = '',
    String body = '',
    int progress = 0,
    int maxProgress = 100,
    bool indeterminate = true,
    String apkPath = '',
  }) async {
    await NativeBridge.instance.updateDownloadNotification(
      state: state,
      title: title,
      body: body,
      progress: progress,
      maxProgress: maxProgress,
      indeterminate: indeterminate,
      apkPath: apkPath,
    );
  }

  static const String _promptedTagCacheKey = 'update_last_prompted_tag';

  /// 仓库内由 `release.yml` 自动维护的发行版元数据分支名。
  static const String manifestBranch = 'release-meta';

  /// 客户端内置默认国内镜像前缀（若 `latest.json` 下发了更新的 `mirrors`，将优先使用清单下发列表）。
  static const List<String> defaultMirrorPrefixes = <String>[
    'https://gh-proxy.com/',
    'https://ghproxy.net/',
  ];

  /// 多源并发元数据清单列表：直连 GitHub Raw（无 CDN 滞后，开 VPN 最快）+ 双国内加速代理 + jsDelivr 双节点。
  static List<({String label, String url})> get manifestSources {
    final int minuteBucket = DateTime.now().millisecondsSinceEpoch ~/ 60000;
    return <({String label, String url})>[
      (
        label: 'GitHub Raw',
        url:
            'https://raw.githubusercontent.com/$kRepoOwner/$kRepoName/$manifestBranch/latest.json?v=$minuteBucket',
      ),
      (
        label: 'GHProxy',
        url:
            'https://gh-proxy.com/https://raw.githubusercontent.com/$kRepoOwner/$kRepoName/$manifestBranch/latest.json?v=$minuteBucket',
      ),
      (
        label: 'GHProxyNet',
        url:
            'https://ghproxy.net/https://raw.githubusercontent.com/$kRepoOwner/$kRepoName/$manifestBranch/latest.json?v=$minuteBucket',
      ),
      (
        label: 'jsDelivr',
        url:
            'https://cdn.jsdelivr.net/gh/$kRepoOwner/$kRepoName@$manifestBranch/latest.json',
      ),
      (
        label: 'Fastly CDN',
        url:
            'https://fastly.jsdelivr.net/gh/$kRepoOwner/$kRepoName@$manifestBranch/latest.json',
      ),
    ];
  }

  /// 是否为容易存在数小时分支缓存滞后的公共 CDN 源（不可触发提前截断实时源）。
  @visibleForTesting
  static bool isCdnCachedManifestSource(String url) {
    final Uri? uri = Uri.tryParse(url.trim());
    if (uri == null) return false;
    final String host = uri.host.toLowerCase();
    return host == 'cdn.jsdelivr.net' ||
        host == 'fastly.jsdelivr.net' ||
        host == 'gcore.jsdelivr.net';
  }

  @visibleForTesting
  static bool isAuthoritativeManifestSource(String url) {
    final Uri? uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme.toLowerCase() != 'https') return false;
    final String host = uri.host.toLowerCase();
    return host == 'raw.githubusercontent.com' || host == 'api.github.com';
  }

  /// 校验 APK 下载地址是否源自官方 GitHub 域（HTTPS）。
  @visibleForTesting
  static bool isAllowedApkOrigin(Uri uri) {
    if (uri.scheme.toLowerCase() != 'https') return false;
    final String host = uri.host.toLowerCase();
    return host == 'github.com' || host.endsWith('.githubusercontent.com');
  }

  final Dio _dio;
  final bool _usesDefaultPool;
  final HotCache _cache;
  final Future<String> Function() _versionProvider;
  final Future<Directory> Function() _tempDirProvider;
  final Duration _manifestTimeout;
  final UpdateDownloadNotifierFn _downloadNotifier;
  final NativeHttpGetFn _nativeHttpGet;
  final NativeDownloadFileFn _nativeDownloadFile;

  /// 全局响应式下载状态（弹窗收起或切到后台时持续更新，供首页/关于页/弹窗三处共享）。
  final ValueNotifier<AppUpdateDownloadState> downloadState =
      ValueNotifier<AppUpdateDownloadState>(
        const AppUpdateDownloadState.idle(),
      );

  CancelToken? _activeCancelToken;
  Future<String?>? _activeDownloadFuture;
  DateTime _lastNotifSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  ApkDownloadPhase? _lastNotifPhase;

  static String _formatSize(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// 启动或复用全局后台下载任务（关闭弹窗/切换后台不会中断，自动同步系统通知栏进度）。
  Future<String?> startDownload(
    AppReleaseInfo release, {
    bool inBackground = false,
  }) {
    final AppUpdateDownloadState cur = downloadState.value;
    if (cur.isActive &&
        cur.matchesTag(release.tag) &&
        _activeDownloadFuture != null) {
      if (inBackground && !cur.inBackground) {
        moveToBackground();
      }
      return _activeDownloadFuture!;
    }
    if (cur.isReady &&
        cur.matchesTag(release.tag) &&
        cur.downloadedPath != null &&
        File(cur.downloadedPath!).existsSync()) {
      final File cachedFile = File(cur.downloadedPath!);
      if (!release.hasValidSha256) {
        return Future<String?>.value(cur.downloadedPath);
      }
      return (() async {
        final bool magicOk = await hasValidApkMagic(cachedFile);
        if (magicOk &&
            await computeFileSha256(cachedFile) == release.normalizedSha256) {
          return cachedFile.path;
        }
        await _safeDelete(cachedFile);
        downloadState.value = const AppUpdateDownloadState.idle();
        return startDownload(release, inBackground: inBackground);
      })();
    }

    // 若之前有其他版本正在下载，先取消旧任务
    _activeCancelToken?.cancel('superseded_by_new_download');
    final CancelToken token = CancelToken();
    _activeCancelToken = token;
    _lastNotifSentAt = DateTime.fromMillisecondsSinceEpoch(0);
    _lastNotifPhase = null;

    downloadState.value = AppUpdateDownloadState(
      status: AppUpdateDownloadStatus.downloading,
      release: release,
      inBackground: inBackground,
    );

    unawaited(
      _downloadNotifier(
        state: 'downloading',
        title: '正在下载 $kAppName ${release.tag}',
        body: '正在连接国内加速节点…',
        progress: 0,
        maxProgress: 100,
        indeterminate: true,
      ),
    );

    final Future<String?> task = _runManagedDownload(release, token);
    _activeDownloadFuture = task;
    return task;
  }

  Future<String?> _runManagedDownload(
    AppReleaseInfo release,
    CancelToken token,
  ) async {
    try {
      final String apkPath = await downloadAndVerifyApk(
        release,
        cancelToken: token,
        onProgress: (ApkDownloadProgress p) {
          if (_activeCancelToken != token) return;
          final AppUpdateDownloadStatus st =
              p.phase == ApkDownloadPhase.verifying
              ? AppUpdateDownloadStatus.verifying
              : AppUpdateDownloadStatus.downloading;
          downloadState.value = downloadState.value.copyWith(
            status: st,
            progress: p,
            clearError: true,
          );
          _maybePushProgressNotification(release, p);
        },
      );
      if (_activeCancelToken != token) return null;
      downloadState.value = downloadState.value.copyWith(
        status: AppUpdateDownloadStatus.readyToInstall,
        downloadedPath: apkPath,
        clearError: true,
      );
      unawaited(
        _downloadNotifier(
          state: 'completed',
          title: '$kAppName ${release.tag} 下载完成',
          body: '已通过 SHA-256 完整性校验，点击立即安装',
          progress: 100,
          maxProgress: 100,
          indeterminate: false,
          apkPath: apkPath,
        ),
      );
      return apkPath;
    } on DioException catch (e) {
      if (_activeCancelToken != token) return null;
      if (CancelToken.isCancel(e)) {
        downloadState.value = AppUpdateDownloadState(
          status: AppUpdateDownloadStatus.cancelled,
          release: release,
        );
        unawaited(_downloadNotifier(state: 'cancelled'));
        return null;
      }
      downloadState.value = downloadState.value.copyWith(
        status: AppUpdateDownloadStatus.failed,
        errorMessage: '下载中断，请重试或改用浏览器下载',
        inBackground: false,
      );
      unawaited(
        _downloadNotifier(
          state: 'failed',
          title: '$kAppName ${release.tag} 下载失败',
          body: '网络连接中断，点击返回应用重试',
        ),
      );
      return null;
    } catch (e) {
      if (_activeCancelToken != token) return null;
      final String msg = e is StateError
          ? e.message
          : '下载或校验失败，请重试或使用浏览器下载';
      downloadState.value = downloadState.value.copyWith(
        status: AppUpdateDownloadStatus.failed,
        errorMessage: msg,
        inBackground: false,
      );
      unawaited(
        _downloadNotifier(
          state: 'failed',
          title: '$kAppName ${release.tag} 下载失败',
          body: msg,
        ),
      );
      return null;
    } finally {
      if (_activeCancelToken == token) {
        _activeDownloadFuture = null;
      }
    }
  }

  void _maybePushProgressNotification(
    AppReleaseInfo release,
    ApkDownloadProgress p,
  ) {
    final DateTime now = DateTime.now();
    final bool phaseChanged = _lastNotifPhase != p.phase;
    if (!phaseChanged &&
        now.difference(_lastNotifSentAt) < const Duration(milliseconds: 450)) {
      return;
    }
    _lastNotifSentAt = now;
    _lastNotifPhase = p.phase;

    if (p.phase == ApkDownloadPhase.verifying) {
      unawaited(
        _downloadNotifier(
          state: 'verifying',
          title: '正在校验 $kAppName ${release.tag}',
          body: '正在进行 SHA-256 完整性校验…',
          progress: 100,
          maxProgress: 100,
          indeterminate: true,
        ),
      );
      return;
    }

    final int? pct = p.fraction == null
        ? null
        : (p.fraction! * 100).round().clamp(0, 100);
    final String bytesText = p.receivedBytes > 0
        ? (p.totalBytes > 0
              ? '${_formatSize(p.receivedBytes)} / ${_formatSize(p.totalBytes)}'
              : _formatSize(p.receivedBytes))
        : '';
    final String body = p.message.isNotEmpty
        ? p.message
        : (pct != null && bytesText.isNotEmpty
              ? '${p.sourceLabel} · $pct% ($bytesText)'
              : '${p.sourceLabel} 下载中…');
    unawaited(
      _downloadNotifier(
        state: 'downloading',
        title: pct != null
            ? '正在下载 $kAppName ${release.tag} ($pct%)'
            : '正在下载 $kAppName ${release.tag}',
        body: body,
        progress: pct ?? 0,
        maxProgress: 100,
        indeterminate: pct == null,
      ),
    );
  }

  /// 将正在进行的下载转入后台（弹窗关闭时保持下载与通知栏进度）。
  void moveToBackground() {
    final AppUpdateDownloadState cur = downloadState.value;
    if (!cur.isActive) return;
    if (!cur.inBackground) {
      downloadState.value = cur.copyWith(inBackground: true);
    }
    final AppReleaseInfo? rel = cur.release;
    final ApkDownloadProgress? prog = cur.progress;
    if (rel != null && prog != null) {
      _lastNotifSentAt = DateTime.fromMillisecondsSinceEpoch(0);
      _maybePushProgressNotification(rel, prog);
    }
  }

  /// 主动取消当前正在进行的下载并清除通知栏进度。
  void cancelDownload() {
    final CancelToken? token = _activeCancelToken;
    _activeCancelToken = null;
    _activeDownloadFuture = null;
    if (token != null && !token.isCancelled) {
      token.cancel('user_cancelled');
    }
    downloadState.value = AppUpdateDownloadState(
      status: AppUpdateDownloadStatus.cancelled,
      release: downloadState.value.release,
    );
    unawaited(_downloadNotifier(state: 'cancelled'));
  }

  /// 重置下载状态（例如安装已触发或用户忽略错误）。
  void clearDownloadState() {
    if (downloadState.value.isActive) return;
    downloadState.value = const AppUpdateDownloadState.idle();
    unawaited(_downloadNotifier(state: 'cancelled'));
  }

  static Future<String> _defaultVersionProvider() async {
    try {
      final PackageInfo info = await PackageInfo.fromPlatform();
      return info.version;
    } catch (_) {
      return '1.0.0';
    }
  }

  /// 语义化版本对比：`> 0` 表示 `remoteTag` 更新，`0` 表示同版本，`< 0` 表示本地更新。
  /// 严格支持 `-prerelease` 优先级（正式版 > 同版本号预发布版）。
  static int compareSemver(String remoteTag, String currentVersion) {
    ({List<int> core, List<String> pre}) parse(String raw) {
      final String stripped = raw
          .trim()
          .replaceFirst(RegExp(r'^[vV]'), '')
          .split(RegExp(r'[+\s]'))
          .first;
      final int dashIdx = stripped.indexOf('-');
      final String corePart =
          dashIdx >= 0 ? stripped.substring(0, dashIdx) : stripped;
      final String prePart =
          dashIdx >= 0 ? stripped.substring(dashIdx + 1) : '';
      final List<int> core = corePart
          .split('.')
          .map((String s) => int.tryParse(s) ?? 0)
          .toList(growable: false);
      final List<String> pre = prePart.isEmpty
          ? const <String>[]
          : prePart
                .split('.')
                .where((String s) => s.isNotEmpty)
                .toList(growable: false);
      return (core: core, pre: pre);
    }

    final r = parse(remoteTag);
    final c = parse(currentVersion);
    final int len = r.core.length > c.core.length ? r.core.length : c.core.length;
    for (int i = 0; i < len; i++) {
      final int rv = i < r.core.length ? r.core[i] : 0;
      final int cv = i < c.core.length ? c.core[i] : 0;
      if (rv != cv) return rv.compareTo(cv);
    }
    if (r.pre.isEmpty && c.pre.isEmpty) return 0;
    if (r.pre.isEmpty) return 1;
    if (c.pre.isEmpty) return -1;
    final int preLen = r.pre.length > c.pre.length ? r.pre.length : c.pre.length;
    for (int i = 0; i < preLen; i++) {
      if (i >= r.pre.length) return -1;
      if (i >= c.pre.length) return 1;
      final int? rn = int.tryParse(r.pre[i]);
      final int? cn = int.tryParse(c.pre[i]);
      if (rn != null && cn != null) {
        if (rn != cn) return rn.compareTo(cn);
      } else if (rn != null) {
        return -1;
      } else if (cn != null) {
        return 1;
      } else {
        final int cmp = r.pre[i].compareTo(c.pre[i]);
        if (cmp != 0) return cmp;
      }
    }
    return 0;
  }

  /// 根据发行版信息构造下载候选链。
  ///
  /// 安全规则：仅接受 HTTPS `github.com` / `*.githubusercontent.com` 官方源；
  /// 仅当 [AppReleaseInfo.hasValidSha256] 为 `true` 时才启用第三方 HTTPS 公益加速镜像。
  static List<ApkDownloadCandidate> buildDownloadCandidates(
    AppReleaseInfo release,
  ) {
    final String rawUrl = release.apkUrl.trim();
    if (rawUrl.isEmpty) return const <ApkDownloadCandidate>[];
    final Uri? parsed = Uri.tryParse(rawUrl);
    if (parsed == null || !isAllowedApkOrigin(parsed)) {
      return const <ApkDownloadCandidate>[];
    }

    final List<ApkDownloadCandidate> list = <ApkDownloadCandidate>[];
    final Set<String> seen = <String>{};

    if (release.hasValidSha256) {
      final List<String> prefixes = <String>[
        ...release.mirrors,
        ...defaultMirrorPrefixes,
      ];
      int idx = 1;
      for (final String p in prefixes) {
        final String trimmed = p.trim();
        if (!trimmed.startsWith('https://')) continue;
        final String norm = trimmed.endsWith('/') ? trimmed : '$trimmed/';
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
          label: 'GitHub 官方直链',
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

  /// 并发拉取多源 `latest.json` 并择优取最高版本（杜绝 CDN 旧缓存抢跑）：
  ///
  /// - 检测到活跃 VPN 时直接同步并发竞速 Dart 层与 Android 原生 `HttpsURLConnection`（支持 `auto -> Proxy.NO_PROXY` 双路由）；
  /// - 非 VPN 下先由 Dart 多源并发抢跑，若失败或超时再迅速切入 Android 原生流式竞速与 GitHub API 兜底；
  /// - 全程记录网络代理/VPN 状态与原生通道结果，杜绝诊断盲区。
  Future<UpdateCheckResult> checkLatest({
    List<({String label, String url})>? overrideManifestSources,
  }) async {
    SystemProxyInfo proxyInfo = const SystemProxyInfo();
    if (_usesDefaultPool) {
      proxyInfo = await HttpPool.instance.refreshSystemProxy();
    }
    final String currentVersion = await _versionProvider();
    final List<({String label, String url})> sources =
        overrideManifestSources ?? manifestSources;

    _log.info(
      'update.check.start',
      fields: <String, Object?>{
        'current': currentVersion,
        'sources': sources.length,
        'hasVpn': proxyInfo.hasVpn,
        'hasProxy': proxyInfo.hasProxy,
        'isPac': proxyInfo.isPac,
        'isLoopback': proxyInfo.isLoopback,
      },
    );

    // 1) VPN 环境下直接并行竞速 Dart + Android 原生双通道，杜绝 18s+ 串行等待
    if (proxyInfo.hasVpn) {
      final AppReleaseInfo? raced = await _raceDartAndNative(
        sources,
        currentVersion: currentVersion,
      );
      if (raced != null) {
        final bool isNewer = compareSemver(raced.tag, currentVersion) > 0;
        _log.info(
          'update.check.vpn_race_hit',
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
      final UpdateCheckResult ghRes = await _fallbackGitHubApi(
        currentVersion,
        hasVpn: true,
      );
      if (ghRes.release != null || ghRes.rateLimited) {
        return ghRes;
      }
      return UpdateCheckResult(
        currentVersion: currentVersion,
        errorMessage:
            '当前已开启 VPN/代理，全部更新源连接超时；请切换节点或暂时关闭代理后重试，也可前往浏览器查看',
      );
    }

    // 2) 常规网络：并发拉取 Dart 清单并择优取最高 semver（严禁 CDN 旧缓存提前截断权威源）
    AppReleaseInfo? bestManifest = await _collectBestManifest(
      sources,
      currentVersion: currentVersion,
    );
    if (bestManifest != null) {
      // 若仅命中公共 CDN（全部实时源失败/超时），追加一次 GitHub API 校正避免跨版本滞后
      final bool onlyCdn =
          bestManifest.sourceLabel.contains('jsDelivr') ||
          bestManifest.sourceLabel.contains('Fastly');
      if (onlyCdn) {
        final UpdateCheckResult ghCheck = await _fallbackGitHubApi(
          currentVersion,
        );
        final AppReleaseInfo? ghRel = ghCheck.release;
        if (ghRel != null && compareSemver(ghRel.tag, bestManifest.tag) > 0) {
          final AppReleaseInfo? enriched = await _tryEnrichTagManifest(ghRel);
          bestManifest = enriched ?? ghRel;
        }
      }
      final bool isNewer = compareSemver(bestManifest.tag, currentVersion) > 0;
      _log.info(
        'update.check.manifest_hit',
        fields: <String, Object?>{
          'channel': 'dart',
          'source': bestManifest.sourceLabel,
          'remote': bestManifest.tag,
          'current': currentVersion,
          'isNewer': isNewer,
          'hasSha256': bestManifest.hasValidSha256,
        },
      );
      return UpdateCheckResult(
        currentVersion: currentVersion,
        release: bestManifest,
        isNewer: isNewer,
      );
    }

    // 3) Dart 清单全线失败时并发拉起 Android 原生流式竞速 + GitHub Releases API 兜底
    final List<Object?> fallbackResults = await Future.wait<Object?>(<Future<Object?>>[
      _checkViaNativeHttp(sources, currentVersion: currentVersion),
      _fallbackGitHubApi(currentVersion, hasVpn: proxyInfo.hasVpn),
    ]);
    final AppReleaseInfo? nativeHit = fallbackResults[0] as AppReleaseInfo?;
    final UpdateCheckResult ghRes = fallbackResults[1]! as UpdateCheckResult;

    AppReleaseInfo? bestFallback = nativeHit;
    if (ghRes.release != null &&
        (bestFallback == null ||
            compareSemver(ghRes.release!.tag, bestFallback.tag) > 0)) {
      bestFallback = ghRes.release;
    }
    if (bestFallback != null) {
      final bool isNewer = compareSemver(bestFallback.tag, currentVersion) > 0;
      _log.info(
        'update.check.fallback_hit',
        fields: <String, Object?>{
          'source': bestFallback.sourceLabel,
          'remote': bestFallback.tag,
          'current': currentVersion,
          'isNewer': isNewer,
          'hasSha256': bestFallback.hasValidSha256,
        },
      );
      return UpdateCheckResult(
        currentVersion: currentVersion,
        release: bestFallback,
        isNewer: isNewer,
      );
    }

    return ghRes;
  }

  /// VPN 活跃时并行竞速 Dart 清单源与 Android 原生双路由通道，任一通道拿到更高版本或权威源即快速收敛。
  Future<AppReleaseInfo?> _raceDartAndNative(
    List<({String label, String url})> sources, {
    required String currentVersion,
  }) async {
    final Completer<AppReleaseInfo?> winner = Completer<AppReleaseInfo?>();
    AppReleaseInfo? best;
    int pending = 2;
    Timer? settleTimer;

    void done() {
      settleTimer?.cancel();
      settleTimer = null;
      if (!winner.isCompleted) {
        winner.complete(best);
      }
    }

    void onCandidate(AppReleaseInfo? hit) {
      if (hit != null && !winner.isCompleted) {
        final int cmp = best == null ? 1 : compareSemver(hit.tag, best!.tag);
        if (cmp > 0 ||
            (cmp == 0 && hit.hasValidSha256 && !(best?.hasValidSha256 ?? false))) {
          best = hit;
        }
        final bool fromCdn =
            hit.sourceLabel.contains('jsDelivr') ||
            hit.sourceLabel.contains('Fastly');
        if (!fromCdn && compareSemver(best!.tag, currentVersion) > 0) {
          settleTimer?.cancel();
          settleTimer = Timer(const Duration(milliseconds: 350), done);
        }
      }
      pending--;
      if (pending <= 0 && !winner.isCompleted) {
        done();
      }
    }

    unawaited(
      _collectBestManifest(sources, currentVersion: currentVersion)
          .then(onCandidate)
          .catchError((Object _) => onCandidate(null)),
    );
    unawaited(
      _checkViaNativeHttp(sources, currentVersion: currentVersion)
          .then(onCandidate)
          .catchError((Object _) => onCandidate(null)),
    );
    return winner.future;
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
    if (_usesDefaultPool) {
      await HttpPool.instance.refreshSystemProxy();
    }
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
        } on DioException catch (e) {
          if (CancelToken.isCancel(e)) rethrow;
          await _safeDelete(partFile);
          // 仅在网络/代理/TLS 异常时启用原生双路由兜底；明确的 HTTP 4xx/5xx 响应直接换源
          if (e.type == DioExceptionType.badResponse) rethrow;
          final NativeDownloadResult? nativeDl = await _nativeDownloadFile(
            cand.url,
            partFile.path,
            headers: const <String, String>{'User-Agent': 'AHPU-Next/1.0'},
            timeout: const Duration(minutes: 3),
          );
          if (cancelToken?.isCancelled == true) {
            await _safeDelete(partFile);
            throw DioException.requestCancelled(
              requestOptions: RequestOptions(path: cand.url),
              reason: '用户已取消下载',
            );
          }
          if (nativeDl == null || !nativeDl.ok || !await partFile.exists()) {
            _log.warning(
              'update.download.native_fallback_failed',
              fields: <String, Object?>{
                'source': cand.label,
                'nativeErr': nativeDl?.error ?? 'unavailable',
              },
            );
            rethrow;
          }
          _log.info(
            'update.download.native_fallback_ok',
            fields: <String, Object?>{
              'source': cand.label,
              'route': nativeDl.route,
              'bytes': nativeDl.bytes,
            },
          );
        }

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

  /// 并发请求多个元数据清单源并按「最高语义化版本」择优返回：
  ///
  /// - 仅当权威实时源（`raw.githubusercontent.com` / `api.github.com`）或非 CDN 反代源已返回时，
  ///   才允许短等收敛（350–500ms）；
  /// - 若仅有公共 CDN（`jsDelivr` / `Fastly`）率先返回，**即便其版本高于当前版本（如跳版场景）
  ///   也绝不提前截断**，必须保留最多 2.4 秒等待实时源返回真正的最新版本，杜绝“逐版本更新”。
  Future<AppReleaseInfo?> _collectBestManifest(
    List<({String label, String url})> sources, {
    required String currentVersion,
  }) async {
    if (sources.isEmpty) return null;
    final Completer<AppReleaseInfo?> winner = Completer<AppReleaseInfo?>();
    final List<CancelToken> tokens = List<CancelToken>.generate(
      sources.length,
      (_) => CancelToken(),
    );
    int pending = sources.length;
    AppReleaseInfo? best;
    bool hasFreshResponse = false;
    Timer? settleTimer;

    void cancelAllRemaining() {
      for (final CancelToken tk in tokens) {
        if (!tk.isCancelled) {
          tk.cancel('faster_source_won');
        }
      }
    }

    void completeWithBest() {
      settleTimer?.cancel();
      settleTimer = null;
      if (!winner.isCompleted) {
        winner.complete(best);
      }
      cancelAllRemaining();
    }

    void scheduleSettle(Duration delay) {
      if (winner.isCompleted) return;
      settleTimer?.cancel();
      settleTimer = Timer(delay, completeWithBest);
    }

    void finishOne(
      AppReleaseInfo? result,
      ({String label, String url}) src,
    ) {
      if (result != null && !winner.isCompleted) {
        final int cmp = best == null ? 1 : compareSemver(result.tag, best!.tag);
        if (cmp > 0 ||
            (cmp == 0 &&
                result.hasValidSha256 &&
                !(best?.hasValidSha256 ?? false))) {
          best = result;
        }
        final bool isCdn = isCdnCachedManifestSource(src.url);
        final bool isAuth = isAuthoritativeManifestSource(src.url);
        if (!isCdn) {
          hasFreshResponse = true;
        }
        final bool foundNewer =
            best != null && compareSemver(best!.tag, currentVersion) > 0;
        if (isAuth) {
          scheduleSettle(const Duration(milliseconds: 350));
        } else if (hasFreshResponse && foundNewer) {
          scheduleSettle(const Duration(milliseconds: 500));
        } else if (settleTimer == null) {
          final Duration grace =
              _manifestTimeout < const Duration(milliseconds: 2400)
              ? _manifestTimeout
              : const Duration(milliseconds: 2400);
          scheduleSettle(grace);
        }
      }
      pending--;
      if (pending <= 0 && !winner.isCompleted) {
        completeWithBest();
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
                  headers: const <String, Object?>{
                    'Cache-Control': 'no-cache',
                  },
                  validateStatus: (int? s) => s != null && s < 500,
                ),
              )
              .timeout(_manifestTimeout);
          if (res.statusCode == 200) {
            final AppReleaseInfo? parsed = AppReleaseInfo.fromManifestJson(
              res.data,
              sourceLabel: src.label,
            );
            finishOne(parsed, src);
            return;
          }
        } catch (_) {
          if (!tokens[i].isCancelled) {
            tokens[i].cancel('manifest_timeout_or_error');
          }
        }
        finishOne(null, src);
      }());
    }

    return winner.future;
  }

  /// 通过 Android 原生 `HttpsURLConnection` 流式并发拉取更新元数据与 GitHub Releases API。
  ///
  /// 相比阻塞式 `Future.wait`，任一健康节点命中新版或权威源后仅短等 350ms 即收敛，
  /// 并全程记录每个原生请求的路由与耗时/错误，便于诊断 VPN 异常。
  Future<AppReleaseInfo?> _checkViaNativeHttp(
    List<({String label, String url})> sources, {
    required String currentVersion,
  }) async {
    final List<({String label, String url, bool isGitHubApi})> targets =
        <({String label, String url, bool isGitHubApi})>[
          for (final ({String label, String url}) s in sources)
            (label: '${s.label} (系统通道)', url: s.url, isGitHubApi: false),
          (
            label: 'GitHub API (系统通道)',
            url:
                'https://api.github.com/repos/$kRepoOwner/$kRepoName/releases/latest',
            isGitHubApi: true,
          ),
        ];
    if (targets.isEmpty) return null;

    final Completer<AppReleaseInfo?> winner = Completer<AppReleaseInfo?>();
    int pending = targets.length;
    AppReleaseInfo? best;
    bool hasFreshResponse = false;
    Timer? settleTimer;
    final List<String> diagnostics = <String>[];

    void completeNow() {
      settleTimer?.cancel();
      settleTimer = null;
      if (!winner.isCompleted) {
        if (best == null && diagnostics.isNotEmpty) {
          _log.warning(
            'update.native.all_failed',
            fields: <String, Object?>{'details': diagnostics.join(' | ')},
          );
        }
        winner.complete(best);
      }
    }

    void scheduleSettle(Duration delay) {
      if (winner.isCompleted) return;
      settleTimer?.cancel();
      settleTimer = Timer(delay, completeNow);
    }

    void finishOne(
      AppReleaseInfo? parsed,
      ({String label, String url, bool isGitHubApi}) target,
    ) {
      if (parsed != null && !winner.isCompleted) {
        final int cmp = best == null ? 1 : compareSemver(parsed.tag, best!.tag);
        if (cmp > 0 ||
            (cmp == 0 &&
                parsed.hasValidSha256 &&
                !(best?.hasValidSha256 ?? false))) {
          best = parsed;
        }
        final bool isCdn = isCdnCachedManifestSource(target.url);
        final bool isAuth =
            target.isGitHubApi || isAuthoritativeManifestSource(target.url);
        if (!isCdn) {
          hasFreshResponse = true;
        }
        final bool foundNewer =
            best != null && compareSemver(best!.tag, currentVersion) > 0;
        if (isAuth) {
          scheduleSettle(const Duration(milliseconds: 350));
        } else if (hasFreshResponse && foundNewer) {
          scheduleSettle(const Duration(milliseconds: 500));
        } else if (settleTimer == null) {
          final Duration grace =
              _manifestTimeout < const Duration(milliseconds: 2400)
              ? _manifestTimeout
              : const Duration(milliseconds: 2400);
          scheduleSettle(grace);
        }
      }
      pending--;
      if (pending <= 0 && !winner.isCompleted) {
        completeNow();
      }
    }

    for (final ({String label, String url, bool isGitHubApi}) t in targets) {
      unawaited(() async {
        AppReleaseInfo? parsed;
        try {
          final NativeHttpResponse? res = await _nativeHttpGet(
            t.url,
            headers: t.isGitHubApi
                ? const <String, String>{
                    'User-Agent': 'AHPU-Next/1.0',
                    'Accept': 'application/vnd.github+json',
                    'X-GitHub-Api-Version': '2022-11-28',
                  }
                : const <String, String>{
                    'User-Agent': 'AHPU-Next/1.0',
                    'Accept': 'application/json',
                    'Cache-Control': 'no-cache',
                  },
            timeout: _manifestTimeout,
          );
          if (res == null) {
            // 非 Android 或单测未注入原生通道
          } else if (!res.isOk || res.body.trim().isEmpty) {
            diagnostics.add(
              '${t.label}[${res.route.isEmpty ? "auto" : res.route},${res.elapsedMs}ms]:'
              '${res.error ?? "http_${res.statusCode}"}',
            );
          } else {
            parsed = t.isGitHubApi
                ? AppReleaseInfo.fromGitHubReleaseJson(
                    jsonDecode(res.body),
                    sourceLabel: t.label,
                  )
                : AppReleaseInfo.fromManifestJson(
                    res.body,
                    sourceLabel: t.label,
                  );
            if (parsed != null) {
              _log.info(
                'update.native.hit',
                fields: <String, Object?>{
                  'source': t.label,
                  'route': res.route,
                  'elapsedMs': res.elapsedMs,
                  'tag': parsed.tag,
                },
              );
            }
          }
        } catch (e) {
          diagnostics.add('${t.label}:$e');
        }
        finishOne(parsed, t);
      }());
    }

    return winner.future;
  }

  Future<UpdateCheckResult> _fallbackGitHubApi(
    String currentVersion, {
    bool hasVpn = false,
  }) async {
    final CancelToken cancelToken = CancelToken();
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
      final Response<dynamic> latestRes = await _dio
          .get<dynamic>(
            'https://api.github.com/repos/$kRepoOwner/$kRepoName/releases/latest',
            cancelToken: cancelToken,
            options: ghOpts,
          )
          .timeout(const Duration(seconds: 6));
      if (latestRes.statusCode == 200) {
        release = AppReleaseInfo.fromGitHubReleaseJson(latestRes.data);
      } else if (latestRes.statusCode == 404) {
        final Response<dynamic> listRes = await _dio
            .get<dynamic>(
              'https://api.github.com/repos/$kRepoOwner/$kRepoName/releases?per_page=1',
              cancelToken: cancelToken,
              options: ghOpts,
            )
            .timeout(const Duration(seconds: 6));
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
      if (!cancelToken.isCancelled) {
        cancelToken.cancel('github_api_timeout');
      }
      return UpdateCheckResult(
        currentVersion: currentVersion,
        errorMessage: hasVpn
            ? '当前已开启 VPN/代理，更新源连接超时；可切换节点或暂时关闭代理后重试'
            : '检查更新失败，请检查网络连接后重试',
      );
    }
  }

  /// 当 GitHub Releases API 检出比 CDN 更高的新版本时，尝试拉取该 tag 资产中的 `latest.json`
  /// 以补全 `sha256` 与国内加速镜像前缀，确保跨版本直达的同时依然支持国内高速强校验下载。
  Future<AppReleaseInfo?> _tryEnrichTagManifest(AppReleaseInfo ghRel) async {
    final String tag = ghRel.tag.trim();
    if (tag.isEmpty) return null;
    final String directUrl =
        'https://github.com/$kRepoOwner/$kRepoName/releases/download/$tag/latest.json';
    final List<({String label, String url})> urls =
        <({String label, String url})>[
          for (final String p in defaultMirrorPrefixes)
            (label: 'Release 清单加速', url: '$p$directUrl'),
          (label: 'GitHub Release 清单', url: directUrl),
        ];
    for (final ({String label, String url}) u in urls) {
      try {
        final Response<dynamic> res = await _dio
            .get<dynamic>(
              u.url,
              options: Options(
                sendTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 4),
                responseType: ResponseType.plain,
                validateStatus: (int? s) => s != null && s < 500,
              ),
            )
            .timeout(const Duration(seconds: 4));
        if (res.statusCode == 200) {
          final AppReleaseInfo? parsed = AppReleaseInfo.fromManifestJson(
            res.data,
            sourceLabel: u.label,
          );
          if (parsed != null && compareSemver(parsed.tag, tag) == 0) {
            return parsed;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  static Future<void> _safeDelete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
