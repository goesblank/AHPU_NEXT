import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/logging/app_log.dart';
import '../../core/net/http_pool.dart';
import '../../core/storage/hot_cache.dart';
import 'weather_models.dart';

/// 双校区校园天气控制器（SWR 瞬时首帧 + 公网独立连接池 + 一键关闭开关）。
class WeatherController extends ChangeNotifier {
  WeatherController({
    HttpPool? pool,
    HotCache? cache,
  }) : _pool = pool ?? HttpPool.instance,
       _cache = cache ?? HotCache.instance;

  static final WeatherController instance = WeatherController();
  static final ScopedLogger _log = AppLog.logger('features.weather');

  static const String _nmcEndpoint = 'https://www.nmc.cn/rest/weather';
  static const String _nmcWuhuStationId = 'YCdBx';
  static const String _openMeteoEndpoint =
      'https://api.open-meteo.com/v1/forecast';
  static const Duration _freshTtl = Duration(minutes: 15);

  final HttpPool _pool;
  final HotCache _cache;

  bool _enabled = true;
  CampusZone _campus = CampusZone.main;
  final Map<CampusZone, CampusWeatherSnapshot> _snapshots =
      <CampusZone, CampusWeatherSnapshot>{};
  bool _loading = false;
  int _reqSeq = 0;
  String? _error;

  bool get enabled => _enabled;
  CampusZone get campus => _campus;
  bool get loading => _loading;
  String? get error => _error;
  CampusWeatherSnapshot? get current => _snapshots[_campus];
  CampusWeatherSnapshot? snapshotOf(CampusZone zone) => _snapshots[zone];

  /// 同步从热缓存预热首帧数据（启动 `HotCache.preload` 完成后调用）。
  void hydrateSync() {
    final bool? savedEnabled = _cache.getSync<bool>('weather', 'enabled');
    if (savedEnabled != null) _enabled = savedEnabled;
    final String? savedCampus = _cache.getSync<String>('weather', 'campus');
    if (savedCampus != null) _campus = CampusZone.fromId(savedCampus);

    for (final CampusZone zone in CampusZone.values) {
      final Object? raw = _cache.getSync<Object>('weather', 'snap_${zone.id}');
      if (raw is Map) {
        try {
          _snapshots[zone] = CampusWeatherSnapshot.fromJson(
            Map<String, dynamic>.from(raw),
          );
        } catch (_) {
          // 忽略损坏快照
        }
      }
    }
  }

  /// 切换校园天气总开关（关闭后首页/课表/二课均不再展示天气提示）。
  Future<void> setEnabled(bool value) async {
    if (_enabled == value) return;
    _enabled = value;
    notifyListeners();
    await _cache.put('weather', 'enabled', value);
    if (value) {
      await refresh();
    }
  }

  /// 切换默认校区（校本部 / 国际工程师学院）。
  Future<void> setCampus(CampusZone zone) async {
    if (_campus == zone) return;
    _campus = zone;
    _reqSeq++;
    notifyListeners();
    await _cache.put('weather', 'campus', zone.id);
    await refresh(force: true);
  }

  /// 静默刷新当前校区天气（命中 15 分钟新鲜缓存且非强制刷新时不发起网络请求）。
  Future<void> refresh({bool force = false}) async {
    if (!_enabled) return;
    final CampusWeatherSnapshot? existing = _snapshots[_campus];
    if (!force &&
        existing != null &&
        DateTime.now().difference(existing.fetchedAt) < _freshTtl) {
      return;
    }
    if (_loading && !force) return;
    final int mySeq = ++_reqSeq;
    _loading = true;
    _error = null;
    notifyListeners();

    final CampusZone target = _campus;
    try {
      final List<Map<String, dynamic>?> pair = await Future.wait(
        <Future<Map<String, dynamic>?>>[
          _fetchNmc(),
          _fetchOpenMeteo(target),
        ],
      );
      if (mySeq != _reqSeq) return;
      final Map<String, dynamic>? nmcJson = pair[0];
      final Map<String, dynamic>? omJson = pair[1];
      if (nmcJson == null && omJson == null) {
        throw const FormatException('气象服务暂不可用');
      }
      final CampusWeatherSnapshot snap = CampusWeatherSnapshot.fromHybrid(
        nmcJson: nmcJson,
        openMeteoJson: omJson,
        campus: target,
        fetchedAt: DateTime.now(),
      );
      _snapshots[target] = snap;
      await _cache.put('weather', 'snap_${target.id}', snap.toJson());
      _log.debug(
        'weather.updated',
        fields: <String, Object?>{
          'campus': target.id,
          'source': snap.sourceLabel,
          'tempC': snap.currentTempC,
        },
      );
    } catch (error, stackTrace) {
      if (mySeq != _reqSeq) return;
      _error = '天气暂时无法更新';
      _log.warning(
        'weather.refresh_failed',
        fields: <String, Object?>{'campus': target.id},
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      if (mySeq == _reqSeq) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<Map<String, dynamic>?> _fetchNmc() async {
    try {
      final Response<dynamic> res = await _pool.publicDio.get<dynamic>(
        _nmcEndpoint,
        queryParameters: <String, Object?>{'stationid': _nmcWuhuStationId},
        options: Options(
          sendTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 8),
          headers: const <String, String>{
            'Referer': 'https://www.nmc.cn/',
            'Accept': 'application/json, text/plain, */*',
          },
        ),
      );
      final Object? raw = res.data;
      final Object? decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (error) {
      _log.debug(
        'weather.nmc_fallback',
        fields: <String, Object?>{'reason': '$error'},
      );
    }
    return null;
  }

  Future<Map<String, dynamic>?> _fetchOpenMeteo(CampusZone target) async {
    final Map<String, Object?> baseQuery = <String, Object?>{
      'latitude': target.latitude,
      'longitude': target.longitude,
      'current':
          'temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m',
      'hourly':
          'temperature_2m,precipitation_probability,precipitation,weather_code,wind_speed_10m',
      'daily':
          'weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,wind_speed_10m_max',
      'timezone': 'Asia/Shanghai',
      'forecast_days': 5,
    };
    for (final String? model in const <String?>['cma_grapes_global', null]) {
      try {
        final Response<dynamic> res = await _pool.publicDio.get<dynamic>(
          _openMeteoEndpoint,
          queryParameters: <String, Object?>{
            ...baseQuery,
            'models': ?model,
          },
          options: Options(
            sendTimeout: const Duration(seconds: 6),
            receiveTimeout: const Duration(seconds: 8),
          ),
        );
        final Object? raw = res.data;
        final Object? decoded = raw is String ? jsonDecode(raw) : raw;
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (error) {
        _log.debug(
          'weather.open_meteo_attempt_failed',
          fields: <String, Object?>{
            'model': model ?? 'default',
            'reason': '$error',
          },
        );
      }
    }
    return null;
  }
}
