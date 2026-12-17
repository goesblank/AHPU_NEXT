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
      final String? raw = await _channel.invokeMethod<String>(
        'getWebViewCookies',
        <String, Object?>{'url': url},
      );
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
}
