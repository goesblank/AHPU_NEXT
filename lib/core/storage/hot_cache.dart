import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

import '../logging/app_log.dart';

/// 分区热缓存引擎（SWR 瞬时首帧基座）。
///
/// 按业务分区（如 `settings`、`timetable`、`electricity`、`weather`、`second_class`）
/// 维护内存热镜像与异步 JSON 文件持久化：
/// - 启动期通过 [preload] 并行预热所有常用分区，首帧直接同步读取 [getSync] 零白屏；
/// - 写入先更新内存镜像再按分区防抖落盘，保证高频交互零 I/O 卡顿；
/// - 全部磁盘访问均有 `try/catch` 兜底，无平台通道的单元测试自动退化为纯内存模式。
class HotCache {
  HotCache({Future<Directory?> Function()? resolveRootDir})
      : _resolveRootDir = resolveRootDir ?? _defaultRootDir;

  static final HotCache instance = HotCache();
  static final ScopedLogger _log = AppLog.logger('core.storage.hot_cache');

  final Future<Directory?> Function() _resolveRootDir;
  final Map<String, Map<String, dynamic>> _partitions =
      <String, Map<String, dynamic>>{};
  final Set<String> _loadedPartitions = <String>{};
  final Map<String, Future<void>> _loadInflight = <String, Future<void>>{};
  final Map<String, int> _partitionWriteGen = <String, int>{};
  final Map<String, int> _partitionClearGen = <String, int>{};
  final Map<String, Future<void>> _writeChains = <String, Future<void>>{};
  Directory? _cachedRoot;

  /// 测试专用内存模式实例，不接触真实磁盘。
  @visibleForTesting
  factory HotCache.inMemory() => HotCache(resolveRootDir: () async => null);

  /// 常用业务分区名清单。
  static const List<String> defaultPartitions = <String>[
    'settings',
    'timetable',
    'electricity',
    'academic',
    'second_class',
    'weather',
    'bulletin',
    'wxsmart',
    'auth_meta',
  ];

  /// 启动期并行预热指定分区到内存。
  Future<void> preload([List<String> partitions = defaultPartitions]) async {
    await Future.wait<void>(
      partitions.map<Future<void>>(loadPartition),
    );
  }

  /// 确保单个分区已从磁盘加载到内存（并发调用共享同一 Future，且不覆盖加载期间的新写入）。
  Future<void> loadPartition(String partition) {
    if (_loadedPartitions.contains(partition)) {
      return Future<void>.value();
    }
    final Future<void>? inflight = _loadInflight[partition];
    if (inflight != null) return inflight;
    final int genAtStart = _partitionWriteGen[partition] ?? 0;
    final int clearGenAtStart = _partitionClearGen[partition] ?? 0;
    final Future<void> task = () async {
      try {
        final File? file = await _fileFor(partition);
        if (file == null || !await file.exists()) {
          _partitions.putIfAbsent(partition, () => <String, dynamic>{});
          return;
        }
        final String raw = await file.readAsString();
        if (raw.trim().isEmpty) {
          _partitions.putIfAbsent(partition, () => <String, dynamic>{});
          return;
        }
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map) {
          final Map<String, dynamic> diskMap = Map<String, dynamic>.from(
            decoded,
          );
          if ((_partitionClearGen[partition] ?? 0) != clearGenAtStart) {
            _partitions.putIfAbsent(partition, () => <String, dynamic>{});
          } else if ((_partitionWriteGen[partition] ?? 0) == genAtStart) {
            _partitions[partition] = diskMap;
          } else {
            final Map<String, dynamic> mem = _partitions.putIfAbsent(
              partition,
              () => <String, dynamic>{},
            );
            for (final MapEntry<String, dynamic> e in diskMap.entries) {
              mem.putIfAbsent(e.key, () => e.value);
            }
          }
        } else {
          _partitions.putIfAbsent(partition, () => <String, dynamic>{});
        }
      } catch (error, stackTrace) {
        _log.warning(
          'partition.load_degraded',
          fields: <String, Object?>{'partition': partition},
          error: error,
          stackTrace: stackTrace,
        );
        _partitions.putIfAbsent(partition, () => <String, dynamic>{});
      } finally {
        _loadedPartitions.add(partition);
        _loadInflight.remove(partition);
      }
    }();
    _loadInflight[partition] = task;
    return task;
  }

  /// 同步读取内存中的热缓存值（供首帧无等待直出）。
  T? getSync<T>(String partition, String key) {
    final Map<String, dynamic>? bucket = _partitions[partition];
    if (bucket == null) return null;
    final Object? value = bucket[key];
    return value is T ? value : null;
  }

  /// 异步读取（若分区尚未预热则先加载）。
  Future<T?> get<T>(String partition, String key) async {
    await loadPartition(partition);
    return getSync<T>(partition, key);
  }

  /// 写入键值对：立即生效于内存并异步串行落盘。
  Future<void> put(String partition, String key, Object? value) async {
    await loadPartition(partition);
    if (value != null) {
      // 提前校验可序列化性，避免污染内存镜像导致该分区后续所有落盘失败
      jsonEncode(value);
    }
    _partitionWriteGen[partition] = (_partitionWriteGen[partition] ?? 0) + 1;
    final Map<String, dynamic> bucket =
        _partitions.putIfAbsent(partition, () => <String, dynamic>{});
    if (value == null) {
      bucket.remove(key);
    } else {
      bucket[key] = value;
    }
    await _persistPartition(partition);
  }

  /// 删除单个键。
  Future<void> remove(String partition, String key) =>
      put(partition, key, null);

  /// 清空整个分区（内存 + 磁盘）。
  Future<void> clearPartition(String partition) async {
    _partitionClearGen[partition] = (_partitionClearGen[partition] ?? 0) + 1;
    _partitionWriteGen[partition] = (_partitionWriteGen[partition] ?? 0) + 1;
    _partitions[partition] = <String, dynamic>{};
    _loadedPartitions.add(partition);
    await _persistPartition(partition, deleteFile: true);
  }

  /// 清空全部已加载分区。
  Future<void> clearAll() async {
    final List<String> names = <String>{
      ...defaultPartitions,
      ..._partitions.keys,
    }.toList(growable: false);
    await Future.wait<void>(names.map<Future<void>>(clearPartition));
  }

  Future<void> _persistPartition(
    String partition, {
    bool deleteFile = false,
  }) {
    final Future<void> prev = _writeChains[partition] ?? Future<void>.value();
    final Future<void> next = prev.then((_) async {
      try {
        final File? file = await _fileFor(partition);
        if (file == null) return;
        if (deleteFile) {
          if (await file.exists()) await file.delete();
          return;
        }
        final Map<String, dynamic> snapshot = Map<String, dynamic>.from(
          _partitions[partition] ?? const <String, dynamic>{},
        );
        await file.parent.create(recursive: true);
        final File tmp = File('${file.path}.tmp');
        await tmp.writeAsString(jsonEncode(snapshot), flush: true);
        await tmp.rename(file.path);
      } catch (error, stackTrace) {
        _log.warning(
          'partition.write_degraded',
          fields: <String, Object?>{'partition': partition},
          error: error,
          stackTrace: stackTrace,
        );
      }
    });
    _writeChains[partition] = next;
    return next;
  }

  Future<File?> _fileFor(String partition) async {
    final Directory? root = _cachedRoot ??= await _resolveRootDir();
    if (root == null) return null;
    final String safeName = partition.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return File(
      '${root.path}${Platform.pathSeparator}hot_cache'
      '${Platform.pathSeparator}$safeName.json',
    );
  }

  static Future<Directory?> _defaultRootDir() async {
    try {
      return await getApplicationSupportDirectory();
    } catch (_) {
      return null;
    }
  }
}
