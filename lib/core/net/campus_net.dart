import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../config/campus_config.dart';
import '../logging/app_log.dart';
import '../storage/hot_cache.dart';

/// 校园网络访问模式（可在设置页三段式切换）。
enum CampusNetMode {
  auto('自动'),
  directOnly('校内直连'),
  webVpnOnly('校外 WebVPN');

  const CampusNetMode(this.label);
  final String label;

  static CampusNetMode fromName(String? name) {
    for (final CampusNetMode m in values) {
      if (m.name == name) return m;
    }
    return CampusNetMode.auto;
  }
}

/// 探测得到的当前校园网络状态。
enum CampusNetState {
  onCampus,
  offCampus,
}

/// 校园网可达性单飞探测器。
///
/// - 60 秒短 TTL 缓存 + 并发合流（同一时刻最多发出 1 次探活）；
/// - 监听系统 Wi-Fi / 蜂窝网络切换，毫秒级失效旧缓存并触发回调；
/// - 探测采用 2 秒短超时 HTTP HEAD 请求校内教务主机，避免本机虚拟 TUN 网卡假握手误判。
class CampusNetDetector {
  CampusNetDetector({
    Future<bool> Function()? probe,
    this.cacheTtl = const Duration(seconds: 60),
    HotCache? cache,
  }) : _probe = probe ?? _defaultProbe,
       _cache = cache ?? HotCache.instance;

  static final CampusNetDetector instance = CampusNetDetector();
  static final ScopedLogger _log = AppLog.logger('core.net.detector');
  static const String _modeCacheKey = 'campus_net_mode';

  final ValueNotifier<CampusNetMode> mode = ValueNotifier<CampusNetMode>(
    CampusNetMode.auto,
  );
  final ValueNotifier<CampusNetState?> lastState =
      ValueNotifier<CampusNetState?>(null);

  final Future<bool> Function() _probe;
  final Duration cacheTtl;
  final HotCache _cache;

  CampusNetState? _cached;
  DateTime? _cachedAt;
  Future<CampusNetState>? _inflight;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  int _epoch = 0;

  /// 初始化：读取持久化的网络模式并开始监听网络切换。
  Future<void> init({void Function()? onNetworkChanged}) async {
    final String? saved = await _cache.get<String>('settings', _modeCacheKey);
    mode.value = CampusNetMode.fromName(saved);
    try {
      await _connSub?.cancel();
      _connSub = Connectivity().onConnectivityChanged.listen((_) {
        invalidate();
        onNetworkChanged?.call();
      });
    } catch (_) {
      // 测试环境无平台通道时静默跳过监听
    }
  }

  /// 切换并持久化校园网络访问模式。
  Future<void> setMode(CampusNetMode next) async {
    if (mode.value == next) return;
    mode.value = next;
    invalidate();
    await _cache.put('settings', _modeCacheKey, next.name);
  }

  /// 获取当前校园网状态。
  Future<CampusNetState> detect({bool forceRefresh = false}) {
    switch (mode.value) {
      case CampusNetMode.directOnly:
        lastState.value = CampusNetState.onCampus;
        return Future<CampusNetState>.value(CampusNetState.onCampus);
      case CampusNetMode.webVpnOnly:
        lastState.value = CampusNetState.offCampus;
        return Future<CampusNetState>.value(CampusNetState.offCampus);
      case CampusNetMode.auto:
        break;
    }

    final CampusNetState? cached = _cached;
    final DateTime? at = _cachedAt;
    if (!forceRefresh &&
        cached != null &&
        at != null &&
        DateTime.now().difference(at) < cacheTtl) {
      return Future<CampusNetState>.value(cached);
    }
    if (!forceRefresh && _inflight != null) {
      return _inflight!;
    }

    final int epoch = ++_epoch;
    late final Future<CampusNetState> future;
    future = _runProbe(epoch).whenComplete(() {
      if (identical(_inflight, future)) {
        _inflight = null;
      }
    });
    _inflight = future;
    return future;
  }

  /// 当前是否应经由 WebVPN 访问受限校内主机。
  Future<bool> shouldUseWebVpn({bool forceRefresh = false}) async {
    return await detect(forceRefresh: forceRefresh) != CampusNetState.onCampus;
  }

  /// 立即作废缓存与在途探测。
  void invalidate() {
    _epoch++;
    _cached = null;
    _cachedAt = null;
    _inflight = null;
  }

  Future<void> dispose() async {
    await _connSub?.cancel();
    _connSub = null;
  }

  Future<CampusNetState> _runProbe(int epoch) async {
    try {
      final bool reachable = await _probe();
      final CampusNetState state = reachable
          ? CampusNetState.onCampus
          : CampusNetState.offCampus;
      if (epoch == _epoch) {
        _cached = state;
        _cachedAt = DateTime.now();
        lastState.value = state;
      }
      _log.debug('probe.done', fields: <String, Object?>{'state': state.name});
      return state;
    } catch (error) {
      _log.debug(
        'probe.failed',
        fields: <String, Object?>{'error': error.runtimeType.toString()},
      );
      if (epoch == _epoch) {
        _cached = CampusNetState.offCampus;
        _cachedAt = DateTime.now();
        lastState.value = CampusNetState.offCampus;
      }
      return CampusNetState.offCampus;
    }
  }

  static Future<bool> _defaultProbe() async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 2);
    try {
      final HttpClientRequest req = await client
          .head(CampusHosts.jwxt, 80, '/ahpu/login.action')
          .timeout(const Duration(seconds: 2));
      req.followRedirects = false;
      final HttpClientResponse res = await req.close().timeout(
        const Duration(seconds: 2),
      );
      await res.drain<void>().timeout(const Duration(milliseconds: 500));
      return res.statusCode >= 200 && res.statusCode < 500;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}
