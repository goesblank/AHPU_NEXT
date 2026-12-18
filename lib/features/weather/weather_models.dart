import 'package:flutter/material.dart';

/// 安徽工程大学双校区固定坐标（零定位权限采集）。
enum CampusZone {
  main('main', '校本部', '本部', 31.352, 118.414),
  iec('iec', '国际工程师学院', '国工院', 31.368, 118.458);

  const CampusZone(
    this.id,
    this.label,
    this.shortLabel,
    this.latitude,
    this.longitude,
  );

  final String id;
  final String label;
  final String shortLabel;
  final double latitude;
  final double longitude;

  static CampusZone fromId(Object? raw) {
    final String text = '$raw'.trim();
    for (final CampusZone z in values) {
      if (z.id == text) return z;
    }
    return CampusZone.main;
  }
}

/// WMO 天气码展示信息。
class WeatherCodeInfo {
  const WeatherCodeInfo({
    required this.label,
    required this.icon,
    required this.isPrecipitation,
    this.isSevere = false,
  });

  final String label;
  final IconData icon;
  final bool isPrecipitation;
  final bool isSevere;
}

WeatherCodeInfo describeWeatherCode(int code) {
  return switch (code) {
    0 => const WeatherCodeInfo(
      label: '晴',
      icon: Icons.wb_sunny_rounded,
      isPrecipitation: false,
    ),
    1 || 2 => const WeatherCodeInfo(
      label: '多云',
      icon: Icons.wb_cloudy_rounded,
      isPrecipitation: false,
    ),
    3 => const WeatherCodeInfo(
      label: '阴',
      icon: Icons.cloud_rounded,
      isPrecipitation: false,
    ),
    45 || 48 => const WeatherCodeInfo(
      label: '有雾',
      icon: Icons.cloud_queue_rounded,
      isPrecipitation: false,
    ),
    51 || 53 || 55 => const WeatherCodeInfo(
      label: '小雨',
      icon: Icons.water_drop_rounded,
      isPrecipitation: true,
    ),
    56 || 57 => const WeatherCodeInfo(
      label: '冻雨',
      icon: Icons.ac_unit_rounded,
      isPrecipitation: true,
      isSevere: true,
    ),
    61 => const WeatherCodeInfo(
      label: '小雨',
      icon: Icons.umbrella_outlined,
      isPrecipitation: true,
    ),
    63 => const WeatherCodeInfo(
      label: '中雨',
      icon: Icons.umbrella_rounded,
      isPrecipitation: true,
    ),
    65 || 66 || 67 => const WeatherCodeInfo(
      label: '大雨',
      icon: Icons.umbrella_rounded,
      isPrecipitation: true,
      isSevere: true,
    ),
    71 || 73 || 75 || 77 || 85 || 86 => const WeatherCodeInfo(
      label: '降雪',
      icon: Icons.ac_unit_rounded,
      isPrecipitation: true,
      isSevere: true,
    ),
    80 || 81 => const WeatherCodeInfo(
      label: '阵雨',
      icon: Icons.umbrella_outlined,
      isPrecipitation: true,
    ),
    82 || 95 || 96 || 99 => const WeatherCodeInfo(
      label: '雷阵雨',
      icon: Icons.thunderstorm_outlined,
      isPrecipitation: true,
      isSevere: true,
    ),
    _ => const WeatherCodeInfo(
      label: '多云',
      icon: Icons.cloud_outlined,
      isPrecipitation: false,
    ),
  };
}

/// 逐小时预报。
class HourlyWeather {
  const HourlyWeather({
    required this.time,
    required this.temperatureC,
    required this.precipitationProbability,
    required this.precipitationMm,
    required this.weatherCode,
    required this.windSpeedKmh,
  });

  factory HourlyWeather.fromJson(Map<String, dynamic> json) => HourlyWeather(
    time: DateTime.parse('${json['time']}'),
    temperatureC: _toDouble(json['temperatureC']) ?? 0,
    precipitationProbability: _toInt(json['precipitationProbability']) ?? 0,
    precipitationMm: _toDouble(json['precipitationMm']) ?? 0,
    weatherCode: _toInt(json['weatherCode']) ?? 0,
    windSpeedKmh: _toDouble(json['windSpeedKmh']) ?? 0,
  );

  final DateTime time;
  final double temperatureC;
  final int precipitationProbability;
  final double precipitationMm;
  final int weatherCode;
  final double windSpeedKmh;

  WeatherCodeInfo get info => describeWeatherCode(weatherCode);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'time': time.toIso8601String(),
    'temperatureC': temperatureC,
    'precipitationProbability': precipitationProbability,
    'precipitationMm': precipitationMm,
    'weatherCode': weatherCode,
    'windSpeedKmh': windSpeedKmh,
  };
}

/// 逐日预报。
class DailyWeather {
  const DailyWeather({
    required this.date,
    required this.weatherCode,
    required this.tempMaxC,
    required this.tempMinC,
    required this.precipitationProbabilityMax,
    required this.windSpeedMaxKmh,
  });

  factory DailyWeather.fromJson(Map<String, dynamic> json) => DailyWeather(
    date: DateTime.parse('${json['date']}'),
    weatherCode: _toInt(json['weatherCode']) ?? 0,
    tempMaxC: _toDouble(json['tempMaxC']) ?? 0,
    tempMinC: _toDouble(json['tempMinC']) ?? 0,
    precipitationProbabilityMax:
        _toInt(json['precipitationProbabilityMax']) ?? 0,
    windSpeedMaxKmh: _toDouble(json['windSpeedMaxKmh']) ?? 0,
  );

  final DateTime date;
  final int weatherCode;
  final double tempMaxC;
  final double tempMinC;
  final int precipitationProbabilityMax;
  final double windSpeedMaxKmh;

  WeatherCodeInfo get info => describeWeatherCode(weatherCode);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'date': _dateKey(date),
    'weatherCode': weatherCode,
    'tempMaxC': tempMaxC,
    'tempMinC': tempMinC,
    'precipitationProbabilityMax': precipitationProbabilityMax,
    'windSpeedMaxKmh': windSpeedMaxKmh,
  };
}

/// 单校区完整天气快照。
class CampusWeatherSnapshot {
  const CampusWeatherSnapshot({
    required this.campus,
    required this.fetchedAt,
    required this.currentTempC,
    required this.apparentTempC,
    required this.currentWeatherCode,
    required this.currentWindSpeedKmh,
    required this.hourly,
    required this.daily,
  });

  factory CampusWeatherSnapshot.fromJson(Map<String, dynamic> json) =>
      CampusWeatherSnapshot(
        campus: CampusZone.fromId(json['campus']),
        fetchedAt: DateTime.parse('${json['fetchedAt']}'),
        currentTempC: _toDouble(json['currentTempC']) ?? 0,
        apparentTempC: _toDouble(json['apparentTempC']) ?? 0,
        currentWeatherCode: _toInt(json['currentWeatherCode']) ?? 0,
        currentWindSpeedKmh: _toDouble(json['currentWindSpeedKmh']) ?? 0,
        hourly: List<HourlyWeather>.unmodifiable(<HourlyWeather>[
          for (final Object? item in (json['hourly'] as List<dynamic>? ?? const <dynamic>[]))
            if (item is Map)
              HourlyWeather.fromJson(Map<String, dynamic>.from(item)),
        ]),
        daily: List<DailyWeather>.unmodifiable(<DailyWeather>[
          for (final Object? item in (json['daily'] as List<dynamic>? ?? const <dynamic>[]))
            if (item is Map)
              DailyWeather.fromJson(Map<String, dynamic>.from(item)),
        ]),
      );

  factory CampusWeatherSnapshot.fromOpenMeteoJson(
    Map<String, dynamic> json, {
    required CampusZone campus,
    required DateTime fetchedAt,
  }) {
    final Map<String, dynamic> current = Map<String, dynamic>.from(
      json['current'] as Map<dynamic, dynamic>? ?? const <String, dynamic>{},
    );
    final Map<String, dynamic> h = Map<String, dynamic>.from(
      json['hourly'] as Map<dynamic, dynamic>? ?? const <String, dynamic>{},
    );
    final List<dynamic> hTimes = (h['time'] as List<dynamic>?) ?? const <dynamic>[];
    final List<dynamic> hTemps = (h['temperature_2m'] as List<dynamic>?) ?? const <dynamic>[];
    final List<dynamic> hProbs =
        (h['precipitation_probability'] as List<dynamic>?) ?? const <dynamic>[];
    final List<dynamic> hPrecip = (h['precipitation'] as List<dynamic>?) ?? const <dynamic>[];
    final List<dynamic> hCodes = (h['weather_code'] as List<dynamic>?) ?? const <dynamic>[];
    final List<dynamic> hWinds = (h['wind_speed_10m'] as List<dynamic>?) ?? const <dynamic>[];

    final List<HourlyWeather> hourly = <HourlyWeather>[];
    for (int i = 0; i < hTimes.length; i++) {
      final DateTime? t = DateTime.tryParse('${hTimes[i]}');
      if (t == null) continue;
      hourly.add(
        HourlyWeather(
          time: t,
          temperatureC: _atDouble(hTemps, i) ?? 0,
          precipitationProbability: _atInt(hProbs, i) ?? 0,
          precipitationMm: _atDouble(hPrecip, i) ?? 0,
          weatherCode: _atInt(hCodes, i) ?? 0,
          windSpeedKmh: _atDouble(hWinds, i) ?? 0,
        ),
      );
    }

    final Map<String, dynamic> d = Map<String, dynamic>.from(
      json['daily'] as Map<dynamic, dynamic>? ?? const <String, dynamic>{},
    );
    final List<dynamic> dTimes = (d['time'] as List<dynamic>?) ?? const <dynamic>[];
    final List<dynamic> dCodes = (d['weather_code'] as List<dynamic>?) ?? const <dynamic>[];
    final List<dynamic> dMax = (d['temperature_2m_max'] as List<dynamic>?) ?? const <dynamic>[];
    final List<dynamic> dMin = (d['temperature_2m_min'] as List<dynamic>?) ?? const <dynamic>[];
    final List<dynamic> dProb =
        (d['precipitation_probability_max'] as List<dynamic>?) ?? const <dynamic>[];
    final List<dynamic> dWind = (d['wind_speed_10m_max'] as List<dynamic>?) ?? const <dynamic>[];

    final List<DailyWeather> daily = <DailyWeather>[];
    for (int i = 0; i < dTimes.length; i++) {
      final DateTime? date = DateTime.tryParse('${dTimes[i]}');
      if (date == null) continue;
      daily.add(
        DailyWeather(
          date: DateTime(date.year, date.month, date.day),
          weatherCode: _atInt(dCodes, i) ?? 0,
          tempMaxC: _atDouble(dMax, i) ?? 0,
          tempMinC: _atDouble(dMin, i) ?? 0,
          precipitationProbabilityMax: _atInt(dProb, i) ?? 0,
          windSpeedMaxKmh: _atDouble(dWind, i) ?? 0,
        ),
      );
    }

    return CampusWeatherSnapshot(
      campus: campus,
      fetchedAt: fetchedAt,
      currentTempC: _toDouble(current['temperature_2m']) ?? 0,
      apparentTempC:
          _toDouble(current['apparent_temperature']) ??
          _toDouble(current['temperature_2m']) ??
          0,
      currentWeatherCode: _toInt(current['weather_code']) ?? 0,
      currentWindSpeedKmh: _toDouble(current['wind_speed_10m']) ?? 0,
      hourly: List<HourlyWeather>.unmodifiable(hourly),
      daily: List<DailyWeather>.unmodifiable(daily),
    );
  }

  final CampusZone campus;
  final DateTime fetchedAt;
  final double currentTempC;
  final double apparentTempC;
  final int currentWeatherCode;
  final double currentWindSpeedKmh;
  final List<HourlyWeather> hourly;
  final List<DailyWeather> daily;

  WeatherCodeInfo get currentInfo => describeWeatherCode(currentWeatherCode);

  DailyWeather? dailyForDate(DateTime date) {
    for (final DailyWeather d in daily) {
      if (d.date.year == date.year &&
          d.date.month == date.month &&
          d.date.day == date.day) {
        return d;
      }
    }
    return null;
  }

  List<HourlyWeather> nextHours(DateTime now, {int count = 12}) {
    final DateTime floor = DateTime(now.year, now.month, now.day, now.hour);
    return hourly
        .where((HourlyWeather h) => !h.time.isBefore(floor))
        .take(count)
        .toList(growable: false);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'campus': campus.id,
    'fetchedAt': fetchedAt.toIso8601String(),
    'currentTempC': currentTempC,
    'apparentTempC': apparentTempC,
    'currentWeatherCode': currentWeatherCode,
    'currentWindSpeedKmh': currentWindSpeedKmh,
    'hourly': <Map<String, dynamic>>[
      for (final HourlyWeather h in hourly) h.toJson(),
    ],
    'daily': <Map<String, dynamic>>[
      for (final DailyWeather d in daily) d.toJson(),
    ],
  };
}

/// 异常天气出行轻提示（晴好天气返回 null，不喧宾夺主）。
class WeatherTravelTip {
  const WeatherTravelTip({
    required this.message,
    required this.icon,
    this.isSevere = false,
  });

  final String message;
  final IconData icon;
  final bool isSevere;
}

WeatherTravelTip? buildTimetableWeatherTip({
  required CampusWeatherSnapshot weather,
  required DateTime now,
  required List<({DateTime start, DateTime end})> windows,
  required bool isTomorrow,
  ({DateTime start, DateTime end})? nextClassWindow,
}) {
  // 1) 聚焦目标课程：优先使用显式传入的下一节课窗口；否则过滤掉已结束课程并取最近一节
  ({DateTime start, DateTime end})? target = nextClassWindow;
  if (target == null) {
    final List<({DateTime start, DateTime end})> activeWindows =
        windows
            .where((w) => isTomorrow || w.end.isAfter(now))
            .toList(growable: false)
          ..sort((a, b) => a.start.compareTo(b.start));
    if (activeWindows.isEmpty) return null;
    target = activeWindows.first;
  }

  final DateTime windowStart = target.start.subtract(
    const Duration(minutes: 30),
  );
  final DateTime windowEnd = target.end.add(const Duration(minutes: 30));
  final DateTime preClassStart = windowStart;
  final DateTime preClassEnd = target.start.add(const Duration(minutes: 15));
  final DateTime postClassStart = target.end.subtract(
    const Duration(minutes: 15),
  );
  final DateTime postClassEnd = windowEnd;

  // 2) 严格过滤早于 now 的历史逐小时节点，仅保留与 [start-30min, end+30min] 重叠的未来/当前小时
  final List<HourlyWeather> matched = <HourlyWeather>[];
  for (final HourlyWeather h in weather.hourly) {
    final DateTime hEnd = h.time.add(const Duration(hours: 1));
    if (!isTomorrow && !hEnd.isAfter(now)) continue;
    if (h.time.isBefore(windowEnd) && hEnd.isAfter(windowStart)) {
      matched.add(h);
    }
  }
  if (matched.isEmpty) return null;

  bool overlaps(HourlyWeather h, DateTime s, DateTime e) {
    final DateTime hEnd = h.time.add(const Duration(hours: 1));
    return h.time.isBefore(e) && hEnd.isAfter(s);
  }

  // 3) 降水检测（优先课前出门窗口，其次课后返程窗口）
  HourlyWeather? rain;
  for (final HourlyWeather h in matched) {
    if (h.precipitationProbability >= 40 ||
        h.info.isPrecipitation ||
        h.precipitationMm >= 0.3) {
      if (rain == null ||
          h.precipitationProbability > rain.precipitationProbability) {
        rain = h;
      }
    }
  }
  if (rain != null) {
    final String label = rain.info.isPrecipitation ? rain.info.label : '降水';
    final String prefix = isTomorrow ? '明日 ' : '';
    final String prob = rain.precipitationProbability > 0
        ? '（${rain.precipitationProbability}%）'
        : '';
    final String timingText;
    if (overlaps(rain, preClassStart, preClassEnd) &&
        (isTomorrow || target.start.isAfter(now))) {
      timingText = '$prefix${_hhmm(target.start)} 上课前';
    } else if (overlaps(rain, postClassStart, postClassEnd)) {
      timingText = '$prefix${_hhmm(target.end)} 下课前后';
    } else {
      timingText = '$prefix${_hhmm(rain.time)}前后';
    }
    return WeatherTravelTip(
      message: '$timingText预计有$label$prob，记得带伞',
      icon: rain.info.isSevere
          ? Icons.thunderstorm_outlined
          : Icons.umbrella_outlined,
      isSevere: rain.info.isSevere,
    );
  }

  // 4) 大风检测
  if (matched.any((HourlyWeather h) => h.windSpeedKmh >= 38)) {
    return WeatherTravelTip(
      message: '${isTomorrow ? '明日' : '今日'}上课前后风力较大，出行注意防风',
      icon: Icons.air_rounded,
    );
  }

  // 5) 明显降温（较当前降温 >= 4°C）或低温（<= 4°C）检测
  final HourlyWeather coldest = matched.reduce(
    (HourlyWeather a, HourlyWeather b) =>
        a.temperatureC <= b.temperatureC ? a : b,
  );
  final String prefix = isTomorrow ? '明日 ' : '';
  if (coldest.temperatureC <= 4.0) {
    return WeatherTravelTip(
      message: '$prefix${_hhmm(target.start)} 上课时段气温约 ${coldest.temperatureC.round()}°C，注意添衣保暖',
      icon: Icons.thermostat_outlined,
    );
  }
  if (weather.currentTempC - coldest.temperatureC >= 4.0) {
    return WeatherTravelTip(
      message: '$prefix${_hhmm(target.start)} 上课前后将降温至 ${coldest.temperatureC.round()}°C，注意添衣',
      icon: Icons.thermostat_outlined,
    );
  }
  return null;
}

String _hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

double? _toDouble(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}

int? _toInt(Object? v) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return int.tryParse(v.trim());
  return null;
}

double? _atDouble(List<dynamic> list, int i) =>
    i >= 0 && i < list.length ? _toDouble(list[i]) : null;

int? _atInt(List<dynamic> list, int i) =>
    i >= 0 && i < list.length ? _toInt(list[i]) : null;
