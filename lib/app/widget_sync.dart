import 'dart:convert';

import '../core/calendar/ahpu_calendar.dart';
import '../core/design/prism.dart';
import '../features/timetable/timetable_controller.dart';
import '../features/timetable/timetable_models.dart';
import '../features/weather/weather_controller.dart';
import '../features/weather/weather_models.dart';

/// 构造推送给 Android Jetpack Glance 四尺寸桌面小组件的统一 JSON 载荷。
///
/// 保持克制的天气联动：仅当用户未关闭校园天气总开关时输出气温角标与异常出行提示。
Map<String, dynamic> buildWidgetSyncPayload({
  required TimetableController timetable,
  required WeatherController weather,
  required PrismThemeConfig themeConfig,
  DateTime? now,
}) {
  final DateTime clock = now ?? DateTime.now();
  final DateTime today = DateTime(clock.year, clock.month, clock.day);
  final DateTime tomorrow = today.add(const Duration(days: 1));
  final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(today);
  final int currentWeek = sem.weekOf(today).clamp(1, sem.maxWeeks);

  final List<ScheduledClass> todayClasses = timetable.classesForDate(today);
  final List<ScheduledClass> tomorrowClasses = timetable.classesForDate(
    tomorrow,
  );

  // 本周（周一至周日）课表摘要，供 4×6 小组件使用
  final List<Map<String, dynamic>> weekDays = <Map<String, dynamic>>[];
  final TimetableSnapshot? snap = timetable.snapshot;
  for (int dow = 1; dow <= 7; dow++) {
    final List<ScheduledClass> dayClasses = snap == null
        ? const <ScheduledClass>[]
        : snap.classesOn(week: currentWeek, dayOfWeek: dow);
    weekDays.add(<String, dynamic>{
      'dayOfWeek': dow,
      'label': _weekdayLabel(dow),
      'isToday': dow == today.weekday,
      'courses': <Map<String, dynamic>>[
        for (final ScheduledClass sc in dayClasses) _encodeCourse(sc),
      ],
    });
  }

  // 天气联动（严格遵守用户总开关；晴好天气 tip 为空字符串，不喧宾夺主）
  final CampusWeatherSnapshot? weatherSnap =
      weather.enabled ? weather.current : null;
  WeatherTravelTip? travelTip;
  if (weatherSnap != null) {
    final List<({DateTime start, DateTime end})> todayWindows = timetable
        .classWindowsForDate(today);
    if (todayWindows.isNotEmpty) {
      travelTip = buildTimetableWeatherTip(
        weather: weatherSnap,
        now: clock,
        windows: todayWindows,
        isTomorrow: false,
      );
    } else {
      final List<({DateTime start, DateTime end})> tomorrowWindows = timetable
          .classWindowsForDate(tomorrow);
      if (tomorrowWindows.isNotEmpty) {
        travelTip = buildTimetableWeatherTip(
          weather: weatherSnap,
          now: clock,
          windows: tomorrowWindows,
          isTomorrow: true,
        );
      }
    }
  }

  final TimetableSettings ttCfg = timetable.settings;
  final int todayRemaining = _countRemainingClasses(todayClasses, clock);
  final String tomorrowWeatherText = _tomorrowWeatherSummary(weatherSnap);
  return <String, dynamic>{
    'generatedAt': clock.toIso8601String(),
    'termCode': snap?.termCode ?? sem.termCode,
    'week': currentWeek,
    'weekLabel': sem.statusLabelAt(today),
    'todayTitle': '今天 ${today.month}.${today.day} ${_weekdayLabel(today.weekday)}',
    'tomorrowTitle': '明天 ${tomorrow.month}.${tomorrow.day} ${_weekdayLabel(tomorrow.weekday)}',
    'todayRemainingCount': todayRemaining,
    'accentArgb': themeConfig.seedPreset.seedColor.toARGB32(),
    'prefs': <String, dynamic>{
      'dualColumn': ttCfg.widgetDualColumn,
      'showTeacher': ttCfg.widgetShowTeacher,
      'showRoom': ttCfg.widgetShowRoom,
      'showNodes': ttCfg.widgetShowNodes,
      'showRemaining': ttCfg.widgetShowRemaining,
    },
    'weather': <String, dynamic>{
      'enabled': weather.enabled && weatherSnap != null,
      'tempText': weatherSnap == null
          ? ''
          : '${weatherSnap.currentTempC.round()}°',
      'condLabel': weatherSnap?.currentInfo.label ?? '',
      'tomorrowText': tomorrowWeatherText,
      'campusShort': weather.campus.shortLabel,
      'tip': travelTip?.message ?? '',
      'isSevere': travelTip?.isSevere ?? false,
    },
    'today': <Map<String, dynamic>>[
      for (final ScheduledClass sc in todayClasses) _encodeCourse(sc),
    ],
    'tomorrow': <Map<String, dynamic>>[
      for (final ScheduledClass sc in tomorrowClasses) _encodeCourse(sc),
    ],
    'weekDays': weekDays,
  };
}

/// 将桌面小组件快照编码为 JSON 字符串。
String encodeWidgetSyncPayload({
  required TimetableController timetable,
  required WeatherController weather,
  required PrismThemeConfig themeConfig,
  DateTime? now,
}) {
  return jsonEncode(
    buildWidgetSyncPayload(
      timetable: timetable,
      weather: weather,
      themeConfig: themeConfig,
      now: now,
    ),
  );
}

Map<String, dynamic> _encodeCourse(ScheduledClass sc) {
  final int sIdx = (sc.slot.startNode - 1).clamp(
    0,
    AhpuCalendar.standardPeriods.length - 1,
  );
  final int eIdx = (sc.slot.endNode - 1).clamp(
    0,
    AhpuCalendar.standardPeriods.length - 1,
  );
  final String start = AhpuCalendar.standardPeriods[sIdx].start;
  final String end = AhpuCalendar.standardPeriods[eIdx].end;
  final String compactRoom = _compactWidgetRoom(sc.slot.room);
  return <String, dynamic>{
    'name': sc.course.name,
    'room': compactRoom,
    'teacher': sc.slot.teacher,
    'startNode': sc.slot.startNode,
    'endNode': sc.slot.endNode,
    'timeRange': '$start-$end',
    'startTime': start,
    'colorIndex': sc.course.name.hashCode.abs() % 8,
  };
}

String _compactWidgetRoom(String raw) {
  final String trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final String cleaned = trimmed
      .replaceAll(
        RegExp(r'[\(（][^\)）]*(校区|国际工程师学院|校本部|苏滁|芜湖)[^\)）]*[\)）]'),
        '',
      )
      .trim();
  return cleaned.isEmpty ? trimmed : cleaned;
}

int _countRemainingClasses(List<ScheduledClass> classes, DateTime clock) {
  int remaining = 0;
  final int nowMin = clock.hour * 60 + clock.minute;
  for (final ScheduledClass sc in classes) {
    final int eIdx = (sc.slot.endNode - 1).clamp(
      0,
      AhpuCalendar.standardPeriods.length - 1,
    );
    final List<String> parts = AhpuCalendar.standardPeriods[eIdx].end.split(':');
    final int endMin = parts.length == 2
        ? (int.tryParse(parts[0]) ?? 23) * 60 + (int.tryParse(parts[1]) ?? 59)
        : 24 * 60;
    if (endMin > nowMin) remaining++;
  }
  return remaining;
}

String _tomorrowWeatherSummary(CampusWeatherSnapshot? snap) {
  if (snap == null || snap.daily.length < 2) return '';
  final DailyWeather tmr = snap.daily[1];
  return '${tmr.info.label} ${tmr.tempMaxC.round()}°';
}

String _weekdayLabel(int dayOfWeek) {
  const List<String> labels = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];
  return labels[(dayOfWeek - 1).clamp(0, 6)];
}
