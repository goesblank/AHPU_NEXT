import 'dart:ui';

import 'package:flutter/material.dart';

import 'app/app.dart';
import 'core/auth/ahpu_auth_engine.dart';
import 'core/config/app_meta.dart';
import 'core/logging/app_log.dart';
import 'core/net/campus_net.dart';
import 'core/net/http_pool.dart';
import 'core/storage/hot_cache.dart';
import 'core/storage/secure_vault.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final ScopedLogger runtimeLog = AppLog.logger('app.runtime');
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    runtimeLog.error(
      'flutter.error',
      fields: <String, Object?>{
        'library': details.library ?? '',
        'context': details.context?.toDescription() ?? '',
      },
      error: details.exception,
      stackTrace: details.stack,
    );
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    runtimeLog.error('platform.uncaught', error: error, stackTrace: stack);
    return false;
  };

  // 启动期并行预热热缓存与安全存储内存镜像，确保首页首帧零等待直出
  await Future.wait<void>(<Future<void>>[
    HotCache.instance.preload(),
    SecureVault.instance.warmUp(),
  ]);
  final bool diagEnabled =
      HotCache.instance.getSync<bool>('settings', AppLog.enabledCacheKey) ??
      false;
  AppLog.instance.loadEnabledState(diagEnabled);
  await Future.wait<void>(<Future<void>>[
    AhpuAuthEngine.instance.warmUp(),
    CampusNetDetector.instance.init(
      onNetworkChanged: HttpPool.instance.onNetworkChanged,
    ),
  ]);

  runtimeLog.info(
    'app.started',
    fields: <String, Object?>{
      'channel': kAppChannel,
      'bound': AhpuAuthEngine.instance.isBound,
      'netMode': CampusNetDetector.instance.mode.value.name,
    },
  );

  runApp(const AhpuNextApp());
}
