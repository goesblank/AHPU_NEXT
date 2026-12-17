import 'package:flutter/material.dart';

import 'app/app.dart';
import 'core/auth/ahpu_auth_engine.dart';
import 'core/net/campus_net.dart';
import 'core/net/http_pool.dart';
import 'core/storage/hot_cache.dart';
import 'core/storage/secure_vault.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 启动期并行预热热缓存与安全存储内存镜像，确保首页首帧零等待直出
  await Future.wait<void>(<Future<void>>[
    HotCache.instance.preload(),
    SecureVault.instance.warmUp(),
  ]);
  await Future.wait<void>(<Future<void>>[
    AhpuAuthEngine.instance.warmUp(),
    CampusNetDetector.instance.init(
      onNetworkChanged: HttpPool.instance.onNetworkChanged,
    ),
  ]);

  runApp(const AhpuNextApp());
}
