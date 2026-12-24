import 'package:flutter/services.dart';

import '../logging/app_log.dart';

/// 8 款内置应用图标元数据。
enum AppIconPreset {
  defaultIcon('default', '经典海韵', 'assets/icons/app_icon.png'),
  alt('alt', '极简蓝印', 'assets/icons/app_icon_alt.png'),
  mascot('mascot', '工小程 · 线稿', 'assets/icons/app_icon_mascot.png'),
  mascotColor('mascot_color', '工小程 · 彩绘', 'assets/icons/app_icon_mascot_color.png'),
  starry('starry', '星夜梦溪', 'assets/icons/app_icon_starry.png'),
  crestIvory('crest_ivory', '校徽 · 象牙白', 'assets/icons/app_icon_crest_ivory.png'),
  crestCrimson('crest_crimson', '校徽 · 徽墨红', 'assets/icons/app_icon_crest_crimson.png'),
  crestMinimal('crest_minimal', '校徽 · 极简', 'assets/icons/app_icon_crest_minimal.png');

  const AppIconPreset(this.key, this.label, this.assetPath);

  final String key;
  final String label;
  final String assetPath;

  static AppIconPreset fromKey(String? key) {
    for (final AppIconPreset preset in values) {
      if (preset.key == key) return preset;
    }
    return AppIconPreset.defaultIcon;
  }
}

/// Android 系统代理与 VPN 通道快照。
class SystemProxyInfo {
  const SystemProxyInfo({
    this.host = '',
    this.port = 0,
    this.hasVpn = false,
    this.isPac = false,
  });

  final String host;
  final int port;
  final bool hasVpn;
  final bool isPac;

  bool get hasProxy => !isPac && host.isNotEmpty && port > 0;
  bool get isLoopback =>
      host == '127.0.0.1' || host == 'localhost' || host == '::1';
}

/// Android 原生 `HttpsURLConnection` GET 响应载体（自动适配系统 VPN 与代理配置）。
class NativeHttpResponse {
  const NativeHttpResponse({
    required this.statusCode,
    required this.body,
    this.finalUrl = '',
    this.error,
    this.route = '',
    this.elapsedMs = 0,
  });

  final int statusCode;
  final String body;
  final String finalUrl;
  final String? error;
  final String route;
  final int elapsedMs;

  bool get isOk => error == null && statusCode >= 200 && statusCode < 300;
}

/// Android 原生流式下载结果载体。
class NativeDownloadResult {
  const NativeDownloadResult({
    required this.ok,
    this.bytes = 0,
    this.route = '',
    this.error,
  });

  final bool ok;
  final int bytes;
  final String route;
  final String? error;
}

/// Android 原生 SAF 文件/图片选择结果（零存储权限直读流式拷贝至私有缓存）。
class NativePickedFile {
  const NativePickedFile({
    required this.ok,
    this.path = '',
    this.displayName = '',
    this.cancelled = false,
    this.unsupported = false,
    this.error,
  });

  final bool ok;
  final String path;
  final String displayName;
  final bool cancelled;
  final bool unsupported;
  final String? error;
}

/// Android 16 实况通知（Live Updates）系统能力快照。
class LiveUpdateCapability {
  const LiveUpdateCapability({
    this.sdkInt = 0,
    this.supportsPromoted = false,
    this.canPostPromoted = false,
    this.notificationsEnabled = true,
    this.canScheduleExactAlarms = true,
  });

  final int sdkInt;
  final bool supportsPromoted;
  final bool canPostPromoted;
  final bool notificationsEnabled;
  final bool canScheduleExactAlarms;
}

/// 课表实况通知实时运行状态快照（含系统权限健康度、当前活动事件与下次自动触发时刻）。
class LiveUpdateStatus {
  const LiveUpdateStatus({
    this.status = 'idle',
    this.enabled = false,
    this.activeKind = '',
    this.activeTitle = '',
    this.activeChip = '',
    this.dismissed = false,
    this.previewActive = false,
    this.nextTickEpochMs = 0,
    this.nextTriggerText = '',
    this.hasPayload = false,
    this.sdkInt = 0,
    this.notificationsEnabled = true,
    this.supportsPromoted = false,
    this.canPostPromoted = false,
    this.canScheduleExactAlarms = true,
  });

  /// 运行态标识：`disabled` | `idle` | `active` | `dismissed` | `preview`。
  final String status;
  final bool enabled;
  final String activeKind;
  final String activeTitle;
  final String activeChip;
  final bool dismissed;
  final bool previewActive;
  final int nextTickEpochMs;
  final String nextTriggerText;
  final bool hasPayload;
  final int sdkInt;
  final bool notificationsEnabled;
  final bool supportsPromoted;
  final bool canPostPromoted;
  final bool canScheduleExactAlarms;

  factory LiveUpdateStatus.fromMap(Map<Object?, Object?> raw) {
    return LiveUpdateStatus(
      status: '${raw['status'] ?? 'idle'}'.trim(),
      enabled: raw['enabled'] == true,
      activeKind: '${raw['activeKind'] ?? ''}'.trim(),
      activeTitle: '${raw['activeTitle'] ?? ''}'.trim(),
      activeChip: '${raw['activeChip'] ?? ''}'.trim(),
      dismissed: raw['dismissed'] == true,
      previewActive: raw['previewActive'] == true,
      nextTickEpochMs: (raw['nextTickEpochMs'] is num)
          ? (raw['nextTickEpochMs'] as num).toInt()
          : 0,
      nextTriggerText: '${raw['nextTriggerText'] ?? ''}'.trim(),
      hasPayload: raw['hasPayload'] == true,
      sdkInt: (raw['sdkInt'] is num) ? (raw['sdkInt'] as num).toInt() : 0,
      notificationsEnabled: raw['notificationsEnabled'] != false,
      supportsPromoted: raw['supportsPromoted'] == true,
      canPostPromoted: raw['canPostPromoted'] == true,
      canScheduleExactAlarms: raw['canScheduleExactAlarms'] != false,
    );
  }
}

/// 精简 Android 原生通道桥接。
///
/// 所有方法均优雅兼容无平台通道的测试/桌面环境。
class NativeBridge {
  NativeBridge._();

  static final NativeBridge instance = NativeBridge._();
  static const MethodChannel _channel = MethodChannel(
    'com.goesblank.ahpu_next/native',
  );
  static final ScopedLogger _log = AppLog.logger('core.native.bridge');

  void Function(String route)? _routeHandler;
  void Function(String filePath)? _skinImportHandler;
  bool _channelHandlerBound = false;

  void _ensureChannelHandler() {
    if (_channelHandlerBound) return;
    _channelHandlerBound = true;
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onNavigateRoute') {
        final String route = '${call.arguments ?? ''}'.trim();
        if (route.isNotEmpty) {
          _routeHandler?.call(route);
        }
      } else if (call.method == 'onIncomingSkinFile') {
        final String path = '${call.arguments ?? ''}'.trim();
        if (path.isNotEmpty) {
          _skinImportHandler?.call(path);
        }
      }
      return null;
    });
  }

  /// 注册由 Android 通知点击触发的路由跳转回调（用于热启动直达课表/考试/电费详情）。
  void setRouteHandler(void Function(String route)? handler) {
    _routeHandler = handler;
    _ensureChannelHandler();
  }

  /// 注册由外部点击 `.ahputheme` 文件触发的皮肤包导入回调。
  void setSkinImportHandler(void Function(String filePath)? handler) {
    _skinImportHandler = handler;
    _ensureChannelHandler();
  }

  /// 消费冷启动时由原生通知 Intent 携带的目标路由（消费后自动清空）。
  Future<String?> consumePendingRoute() async {
    try {
      final String? route = await _channel.invokeMethod<String>(
        'consumePendingRoute',
      );
      if (route == null || route.trim().isEmpty) return null;
      return route.trim();
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 消费冷启动时由外部 `.ahputheme` 文件 Intent 携带的缓存路径（消费后自动清空）。
  Future<String?> consumePendingSkinPath() async {
    try {
      final String? path = await _channel.invokeMethod<String>(
        'consumePendingSkinPath',
      );
      if (path == null || path.trim().isEmpty) return null;
      return path.trim();
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 调用 Android 原生 SAF（`ACTION_OPEN_DOCUMENT` + `*/*`）零权限选择 `.ahputheme` / `.zip` 皮肤包。
  Future<NativePickedFile> pickSkinFile() => _invokeNativePick('pickSkinFile');

  /// 调用 Android 原生 SAF（`ACTION_OPEN_DOCUMENT` + `image/*`）零权限选择 DIY 皮肤图片素材。
  Future<NativePickedFile> pickImageFile() => _invokeNativePick('pickImageFile');

  Future<NativePickedFile> _invokeNativePick(String method) async {
    try {
      final Map<Object?, Object?>? raw = await _channel
          .invokeMapMethod<Object?, Object?>(method);
      if (raw == null) {
        return const NativePickedFile(ok: false, unsupported: true);
      }
      return NativePickedFile(
        ok: raw['ok'] == true,
        path: '${raw['path'] ?? ''}'.trim(),
        displayName: '${raw['displayName'] ?? ''}'.trim(),
        cancelled: raw['cancelled'] == true,
        error: raw['error']?.toString(),
      );
    } on MissingPluginException {
      return const NativePickedFile(ok: false, unsupported: true);
    } catch (e) {
      return NativePickedFile(ok: false, error: '$e');
    }
  }

  /// 查询当前设备是否支持 Android 16 原生实况通知胶囊及授权状态。
  Future<LiveUpdateCapability> getLiveUpdateCapability() async {
    try {
      final Map<Object?, Object?>? raw = await _channel
          .invokeMapMethod<Object?, Object?>('getLiveUpdateCapability');
      if (raw == null) return const LiveUpdateCapability();
      return LiveUpdateCapability(
        sdkInt: (raw['sdkInt'] is num) ? (raw['sdkInt'] as num).toInt() : 0,
        supportsPromoted: raw['supportsPromoted'] == true,
        canPostPromoted: raw['canPostPromoted'] == true,
        notificationsEnabled: raw['notificationsEnabled'] != false,
        canScheduleExactAlarms: raw['canScheduleExactAlarms'] != false,
      );
    } on MissingPluginException {
      return const LiveUpdateCapability();
    } catch (_) {
      return const LiveUpdateCapability();
    }
  }

  /// 查询课表实况通知实时运行态、手动收起状态、下次自动触发时间与三项系统权限健康度。
  Future<LiveUpdateStatus> getLiveUpdateStatus() async {
    try {
      final Map<Object?, Object?>? raw = await _channel
          .invokeMapMethod<Object?, Object?>('getLiveUpdateStatus');
      if (raw == null) return const LiveUpdateStatus();
      return LiveUpdateStatus.fromMap(raw);
    } on MissingPluginException {
      return const LiveUpdateStatus();
    } catch (_) {
      return const LiveUpdateStatus();
    }
  }

  /// 清除当前手动收起/低电费冷却状态并立即重新同步课表实况通知，返回最新运行态。
  Future<LiveUpdateStatus> restoreLiveUpdate() async {
    try {
      final Map<Object?, Object?>? raw = await _channel
          .invokeMapMethod<Object?, Object?>('restoreLiveUpdate');
      if (raw == null) return const LiveUpdateStatus();
      return LiveUpdateStatus.fromMap(raw);
    } on MissingPluginException {
      return const LiveUpdateStatus();
    } catch (_) {
      return const LiveUpdateStatus();
    }
  }

  /// 跳转系统实况通知权限页（Android 16+ 优先实况权限页，低版本回退应用通知设置）。
  Future<bool> openLiveUpdateSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openLiveUpdateSettings') ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 跳转系统「闹钟和提醒（准时闹钟）」授权设置页（Android 12+）。
  Future<bool> openExactAlarmSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openExactAlarmSettings') ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 发送 30 秒真机实况通知预览（支持模拟 3 态：课前 / 考前 / 低电费，或 `useRealSchedule: true` 使用本人真实下节课）。
  Future<bool> previewLiveUpdate({
    String scenario = 'class_upcoming',
    bool useRealSchedule = false,
  }) async {
    try {
      return await _channel.invokeMethod<bool>(
            'previewLiveUpdate',
            <String, Object?>{
              'scenario': scenario,
              'useRealSchedule': useRealSchedule,
            },
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 获取当前已启用的桌面应用图标标识。
  Future<AppIconPreset> getAppIcon() async {
    try {
      final String? key = await _channel.invokeMethod<String>('getAppIcon');
      return AppIconPreset.fromKey(key);
    } on MissingPluginException {
      return AppIconPreset.defaultIcon;
    } catch (error, stackTrace) {
      _log.warning(
        'icon.get_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return AppIconPreset.defaultIcon;
    }
  }

  /// 原地切换 Android 桌面启动图标（通过 `<activity-alias>`，不创建重复快捷方式）。
  Future<bool> setAppIcon(AppIconPreset preset) async {
    try {
      final bool? ok = await _channel.invokeMethod<bool>(
        'setAppIcon',
        <String, Object?>{'key': preset.key},
      );
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } catch (error, stackTrace) {
      _log.warning(
        'icon.set_failed',
        fields: <String, Object?>{'icon': preset.key},
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  /// 获取 Android SDK 版本与当前包名信息。
  Future<Map<String, Object?>> getPlatformInfo() async {
    try {
      final Map<Object?, Object?>? raw = await _channel
          .invokeMapMethod<Object?, Object?>('getPlatformInfo');
      if (raw == null) return const <String, Object?>{};
      return raw.map<String, Object?>(
        (Object? k, Object? v) => MapEntry<String, Object?>('$k', v),
      );
    } on MissingPluginException {
      return const <String, Object?>{};
    } catch (_) {
      return const <String, Object?>{};
    }
  }

  /// 将最新课表与克制天气快照同步至 Android 四尺寸 Glance 桌面小组件。
  Future<bool> syncWidgets(String payloadJson) async {
    try {
      final bool? ok = await _channel.invokeMethod<bool>(
        'syncWidgets',
        <String, Object?>{'payloadJson': payloadJson},
      );
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } catch (error, stackTrace) {
      _log.warning(
        'widgets.sync_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  /// 通过 Android 原生 `CookieManager` 读取指定 URL 的完整 Cookie（包含 `HttpOnly` 的 `JSESSIONID`）。
  Future<String> getWebViewCookies(String url) async {
    try {
      final String? raw = await _channel
          .invokeMethod<String>(
            'getWebViewCookies',
            <String, Object?>{'url': url},
          )
          .timeout(const Duration(seconds: 6));
      return raw ?? '';
    } on MissingPluginException {
      return '';
    } catch (error, stackTrace) {
      _log.warning(
        'webview.cookies_read_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return '';
    }
  }

  /// 强制将 Android WebView Cookie 刷入底层存储。
  Future<void> flushWebViewCookies() async {
    try {
      await _channel.invokeMethod<bool>('flushWebViewCookies');
    } catch (_) {}
  }

  /// 一键请求将指定尺寸（`2x2` / `4x2` / `4x4` / `4x6`）的课表桌面小组件固定到系统桌面。
  ///
  /// 返回 `requested`（已唤起系统固定弹窗）或 `manual`（当前 ROM 需长按桌面手动添加）。
  Future<String> pinWidget(String sizeKey) async {
    try {
      final String? res = await _channel.invokeMethod<String>(
        'pinWidget',
        <String, Object?>{'size': sizeKey},
      );
      return res ?? 'manual';
    } on MissingPluginException {
      return 'manual';
    } catch (error, stackTrace) {
      _log.warning(
        'widgets.pin_failed',
        fields: <String, Object?>{'size': sizeKey},
        error: error,
        stackTrace: stackTrace,
      );
      return 'manual';
    }
  }

  /// 下发上课提醒与次日课表提醒计划至 Android 原生 AlarmManager。
  Future<bool> syncReminders(String payloadJson) async {
    try {
      final bool? ok = await _channel.invokeMethod<bool>(
        'syncReminders',
        <String, Object?>{'payloadJson': payloadJson},
      );
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } catch (error, stackTrace) {
      _log.warning(
        'reminders.sync_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  /// 请求 Android 13+ 通知权限（返回当前是否已授权）。
  Future<bool> requestNotificationPermission() async {
    try {
      final bool? granted = await _channel.invokeMethod<bool>(
        'requestNotificationPermission',
      );
      return granted ?? true;
    } on MissingPluginException {
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 打开系统应用通知管理页。
  Future<bool> openNotificationSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openNotificationSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 打开系统电池优化 / 后台运行设置页。
  Future<bool> openBatterySettings() async {
    try {
      return await _channel.invokeMethod<bool>('openBatterySettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 调用系统默认浏览器打开外部 HTTP(S) 链接（用于 GitHub Releases 下载与官方校历页面）。
  Future<bool> openExternalUrl(String url) async {
    try {
      return await _channel.invokeMethod<bool>(
            'openExternalUrl',
            <String, Object?>{'url': url},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 检查 Android 8+ 是否已授予本应用「安装未知应用」权限。
  Future<bool> canRequestPackageInstalls() async {
    try {
      return await _channel.invokeMethod<bool>('canRequestPackageInstalls') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 打开系统「安装未知应用」授权设置页。
  Future<bool> openInstallUnknownAppsSettings() async {
    try {
      return await _channel.invokeMethod<bool>(
            'openInstallUnknownAppsSettings',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 通过 `FileProvider` 调起 Android 系统安装器安装已校验完成的本地 APK。
  Future<bool> installApk(String filePath) async {
    try {
      return await _channel.invokeMethod<bool>(
            'installApk',
            <String, Object?>{'filePath': filePath},
          ) ??
          false;
    } catch (error, stackTrace) {
      _log.warning(
        'apk.install_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  /// 查询 Android 系统代理与活跃 VPN 通道状态（兼容 PAC 过滤与回环地址规范化）。
  Future<SystemProxyInfo> getNetworkProxyInfo() async {
    try {
      final Map<Object?, Object?>? raw = await _channel
          .invokeMapMethod<Object?, Object?>('getSystemProxy')
          .timeout(const Duration(seconds: 5));
      if (raw == null) return const SystemProxyInfo();
      final String host = '${raw['host'] ?? ''}'.trim();
      final int port = (raw['port'] is int)
          ? raw['port'] as int
          : int.tryParse('${raw['port'] ?? ''}') ?? 0;
      final bool hasVpn = raw['hasVpn'] == true;
      final bool isPac = raw['isPac'] == true;
      return SystemProxyInfo(
        host: (!isPac && host.isNotEmpty && port > 0) ? host : '',
        port: (!isPac && host.isNotEmpty && port > 0) ? port : 0,
        hasVpn: hasVpn,
        isPac: isPac,
      );
    } on MissingPluginException {
      return const SystemProxyInfo();
    } catch (_) {
      return const SystemProxyInfo();
    }
  }

  /// 查询 Android 系统当前配置的 HTTP 代理（如 Clash/v2ray 代理模式或 Wi-Fi 代理）。
  Future<({String host, int port})?> getSystemProxy() async {
    final SystemProxyInfo info = await getNetworkProxyInfo();
    if (!info.hasProxy) return null;
    return (host: info.host, port: info.port);
  }

  /// 经 Android 原生网络栈（`HttpsURLConnection` + 系统代理/直连双路由容错 + Conscrypt TLS）发起 GET 请求。
  ///
  /// 用于在 Dart `HttpClient` 受 VPN 握手或系统代理限制时作为高可靠并行/兜底通道。
  Future<NativeHttpResponse?> nativeHttpGet(
    String url, {
    Map<String, String> headers = const <String, String>{},
    Duration timeout = const Duration(seconds: 6),
    String proxyMode = 'auto',
  }) async {
    try {
      final Map<Object?, Object?>? raw = await _channel
          .invokeMapMethod<Object?, Object?>(
            'nativeHttpGet',
            <String, Object?>{
              'url': url,
              'headers': headers,
              'timeoutMs': timeout.inMilliseconds,
              'proxyMode': proxyMode,
            },
          )
          .timeout(timeout + const Duration(seconds: 8));
      if (raw == null) return null;
      final String route = '${raw['route'] ?? ''}';
      final int elapsedMs = (raw['elapsedMs'] is num)
          ? (raw['elapsedMs'] as num).toInt()
          : 0;
      final String? err = raw['error']?.toString();
      if (err != null && err.isNotEmpty) {
        return NativeHttpResponse(
          statusCode: 0,
          body: '',
          error: err,
          route: route,
          elapsedMs: elapsedMs,
        );
      }
      final int status = (raw['statusCode'] is int)
          ? raw['statusCode'] as int
          : int.tryParse('${raw['statusCode'] ?? 0}') ?? 0;
      return NativeHttpResponse(
        statusCode: status,
        body: '${raw['body'] ?? ''}',
        finalUrl: '${raw['finalUrl'] ?? url}',
        route: route,
        elapsedMs: elapsedMs,
      );
    } on MissingPluginException {
      return null;
    } catch (error) {
      return NativeHttpResponse(
        statusCode: 0,
        body: '',
        error: error.toString(),
      );
    }
  }

  /// 通过 Android 原生 `HttpsURLConnection` 流式下载文件至应用缓存目录（用于 VPN 场景下载兜底）。
  Future<NativeDownloadResult?> nativeDownloadFile(
    String url,
    String savePath, {
    Map<String, String> headers = const <String, String>{},
    Duration timeout = const Duration(minutes: 2),
  }) async {
    try {
      final Map<Object?, Object?>? raw = await _channel
          .invokeMapMethod<Object?, Object?>(
            'nativeDownloadFile',
            <String, Object?>{
              'url': url,
              'savePath': savePath,
              'headers': headers,
              'timeoutMs': timeout.inMilliseconds,
            },
          )
          .timeout(timeout * 2 + const Duration(seconds: 15));
      if (raw == null) return null;
      return NativeDownloadResult(
        ok: raw['ok'] == true,
        bytes: (raw['bytes'] is num) ? (raw['bytes'] as num).toInt() : 0,
        route: '${raw['route'] ?? ''}',
        error: raw['error']?.toString(),
      );
    } on MissingPluginException {
      return null;
    } catch (error) {
      return NativeDownloadResult(ok: false, error: error.toString());
    }
  }

  /// 更新或清除 Android 后台下载更新的前台服务进度通知与下载完成点击直装通知。
  Future<bool> updateDownloadNotification({
    required String state,
    String title = '',
    String body = '',
    int progress = 0,
    int maxProgress = 100,
    bool indeterminate = true,
    String apkPath = '',
  }) async {
    try {
      return await _channel.invokeMethod<bool>(
            'updateDownloadNotification',
            <String, Object?>{
              'state': state,
              'title': title,
              'body': body,
              'progress': progress,
              'maxProgress': maxProgress,
              'indeterminate': indeterminate,
              'apkPath': apkPath,
            },
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
