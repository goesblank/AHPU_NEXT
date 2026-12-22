import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../logging/app_log.dart';

/// 安全键值存储后端接口（便于单测注入纯内存实现）。
abstract class SecureStorageBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<Map<String, String>> readAll();
}

class _PlatformSecureBackend implements SecureStorageBackend {
  const _PlatformSecureBackend()
      : _storage = const FlutterSecureStorage(
          aOptions: AndroidOptions(),
        );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<Map<String, String>> readAll() => _storage.readAll();
}

/// 测试用纯内存安全存储后端。
class InMemorySecureBackend implements SecureStorageBackend {
  final Map<String, String> _data = <String, String>{};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async => _data[key] = value;

  @override
  Future<void> delete(String key) async => _data.remove(key);

  @override
  Future<Map<String, String>> readAll() async =>
      Map<String, String>.from(_data);
}

/// 带内存镜像的安全凭据保险库。
///
/// - 首次调用 [warmUp] 时批量读入内存镜像，避免每次网络请求重复跨平台通道读取 Keystore；
/// - 全部读写带有 `try/catch` 兜底，遇到系统密钥库异常或无通道测试环境自动降级不崩溃。
class SecureVault {
  SecureVault({SecureStorageBackend? backend})
      : _backend = backend ?? const _PlatformSecureBackend();

  static final SecureVault instance = SecureVault();
  static final ScopedLogger _log = AppLog.logger('core.storage.secure_vault');

  @visibleForTesting
  factory SecureVault.inMemory() =>
      SecureVault(backend: InMemorySecureBackend());

  final SecureStorageBackend _backend;
  final Map<String, String> _mirror = <String, String>{};
  final Set<String> _mutatedDuringWarmUp = <String>{};
  Future<void>? _warmUpInflight;
  bool _warmedUp = false;

  /// 并行启动期预热全部安全键值至内存镜像（并发共享 Future，失败可重试且不覆盖并发写删）。
  Future<void> warmUp() {
    if (_warmedUp) return Future<void>.value();
    final Future<void>? inflight = _warmUpInflight;
    if (inflight != null) return inflight;
    final Future<void> task = () async {
      try {
        final Map<String, String> all = await _backend.readAll();
        for (final MapEntry<String, String> e in all.entries) {
          if (!_mutatedDuringWarmUp.contains(e.key)) {
            _mirror.putIfAbsent(e.key, () => e.value);
          }
        }
        _warmedUp = true;
      } catch (error, stackTrace) {
        _warmedUp = false;
        _log.warning(
          'vault.warmup_degraded',
          error: error,
          stackTrace: stackTrace,
        );
      } finally {
        _mutatedDuringWarmUp.clear();
        _warmUpInflight = null;
      }
    }();
    _warmUpInflight = task;
    return task;
  }

  /// 同步读取内存镜像（预热后可用）。
  String? readSync(String key) => _mirror[key];

  /// 读取指定安全键值。
  Future<String?> read(String key) async {
    if (_mirror.containsKey(key)) return _mirror[key];
    try {
      final String? value = await _backend.read(key);
      if (value != null) {
        _mirror[key] = value;
      }
      return value;
    } catch (error, stackTrace) {
      _log.warning(
        'vault.read_failed',
        fields: <String, Object?>{'key': key},
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// 写入安全键值并更新内存镜像。
  Future<void> write(String key, String value) async {
    if (_warmUpInflight != null) _mutatedDuringWarmUp.add(key);
    _mirror[key] = value;
    try {
      await _backend.write(key, value);
    } catch (error, stackTrace) {
      _log.warning(
        'vault.write_failed',
        fields: <String, Object?>{'key': key},
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// 删除指定安全键值。
  Future<void> delete(String key) async {
    if (_warmUpInflight != null) _mutatedDuringWarmUp.add(key);
    _mirror.remove(key);
    try {
      await _backend.delete(key);
    } catch (error, stackTrace) {
      _log.warning(
        'vault.delete_failed',
        fields: <String, Object?>{'key': key},
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// 删除所有带指定前缀的键值。
  Future<void> deleteByPrefix(String prefix) async {
    await warmUp();
    final List<String> targets = _mirror.keys
        .where((String k) => k.startsWith(prefix))
        .toList(growable: false);
    for (final String key in targets) {
      await delete(key);
    }
  }
}
