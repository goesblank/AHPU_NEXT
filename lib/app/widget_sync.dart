import 'dart:convert';

import '../core/calendar/ahpu_calendar.dart';
import '../core/design/prism.dart';
import '../features/electricity/electricity_controller.dart';
import '../features/electricity/electricity_models.dart';
import '../features/timetable/timetable_controller.dart';
import '../features/timetable/timetable_models.dart';
import '../features/timetable/timetable_schedule_engine.dart';
import '../features/weather/weather_controller.dart';
import '../features/weather/weather_models.dart';

/// 构造推送给 Android Jetpack Glance 四尺寸桌面小组件的统一 JSON 载荷。
///
/// 统一复用 [TimetableScheduleEngine] 计算精确起止分钟数、跨天日期标记、明日早八、
/// 顺延下一有课日、当天考试与课前天气提示，确保小组件端可按系统时钟自主推进。
Map<String, dynamic> buildWidgetSyncPayload({
  required TimetableController timetable,
  required WeatherController weather,
  required PrismThemeConfig themeConfig,
  ElectricityController? electricity,
  DateTime? now,
}) {
  final DateTime clock = now ?? DateTime.now();
  final DateTime today = DateTime(clock.year, clock.month, clock.day);
  final DateTime tomorrow = today.add(const Duration(days: 1));
  final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(today);
  final int currentWeek = sem.weekOf(today).clamp(1, sem.maxWeeks);

  final HomeSchedulePlan plan = TimetableScheduleEngine.buildHomePlan(
    controller: timetable,
    now: clock,
  );

  // 本周（周一至周日）课表与考试摘要，同步应用「整天调课」规则，供 4×6 小组件及跨天回退使用
  final List<Map<String, dynamic>> weekDays = <Map<String, dynamic>>[];
  final TimetableSnapshot? snap = timetable.snapshot;
  final List<ExamItem> allExams = snap?.exams ?? const <ExamItem>[];
  final DateTime weekMonday = today.subtract(Duration(days: today.weekday - 1));
  for (int dow = 1; dow <= 7; dow++) {
    final DateTime dateOfDow = weekMonday.add(Duration(days: dow - 1));
    final List<ScheduledClass> dayClasses = snap == null
        ? const <ScheduledClass>[]
        : timetable.classesForDate(dateOfDow);
    final List<ExamItem> dayExams = allExams
        .where(
          (ExamItem ex) =>
              ex.date.year == dateOfDow.year &&
              ex.date.month == dateOfDow.month &&
              ex.date.day == dateOfDow.day,
        )
        .toList(growable: false);
    weekDays.add(<String, dynamic>{
      'isoDate': TimetableScheduleEngine.formatIsoDate(dateOfDow),
      'dayOfWeek': dow,
      'label': TimetableScheduleEngine.weekdayLabel(dow),
      'dateText': '${dateOfDow.month}.${dateOfDow.day}',
      'isToday': dow == today.weekday,
      'courses': <Map<String, dynamic>>[
        for (final ScheduledClass sc in dayClasses)
          _encodeRawCourse(
            sc,
            isEndingCourse: TimetableScheduleEngine.isLastSessionOfCourse(
              course: sc.course,
              slot: sc.slot,
              currentWeek: currentWeek,
            ),
          ),
      ],
      'exams': <Map<String, dynamic>>[
        for (final ExamItem ex in dayExams) _encodeRawExam(ex, today: today),
      ],
    });
  }

  // 未来 7 个自然日（含今天）的离线课表与考试快照，同步应用「整天调课/放假调休」规则，
  // 确保连续数日未打开 App 时桌面小组件与实况通知依然准确推进
  final List<Map<String, dynamic>> upcomingDays = <Map<String, dynamic>>[];
  for (int offset = 0; offset < 7; offset++) {
    final DateTime dayDate = today.add(Duration(days: offset));
    final AhpuSemesterCalendar daySem = AhpuCalendar.semesterForDate(dayDate);
    final int dayWeek = daySem.weekOf(dayDate).clamp(1, daySem.maxWeeks);
    final List<ScheduledClass> dayClasses = snap == null
        ? const <ScheduledClass>[]
        : timetable.classesForDate(dayDate);
    final List<ExamItem> dayExams = allExams
        .where(
          (ExamItem ex) =>
              ex.date.year == dayDate.year &&
              ex.date.month == dayDate.month &&
              ex.date.day == dayDate.day,
        )
        .toList(growable: false);
    upcomingDays.add(<String, dynamic>{
      'isoDate': TimetableScheduleEngine.formatIsoDate(dayDate),
      'dayOfWeek': dayDate.weekday,
      'label': TimetableScheduleEngine.weekdayLabel(dayDate.weekday),
      'dateText': '${dayDate.month}.${dayDate.day}',
      'isToday': offset == 0,
      'courses': <Map<String, dynamic>>[
        for (final ScheduledClass sc in dayClasses)
          _encodeRawCourse(
            sc,
            isEndingCourse: TimetableScheduleEngine.isLastSessionOfCourse(
              course: sc.course,
              slot: sc.slot,
              currentWeek: dayWeek,
            ),
          ),
      ],
      'exams': <Map<String, dynamic>>[
        for (final ExamItem ex in dayExams) _encodeRawExam(ex, today: today),
      ],
    });
  }

  final List<ExamItem> upcomingExams = allExams
      .where((ExamItem ex) => !ex.isFinishedAt(clock))
      .toList()
    ..sort((ExamItem a, ExamItem b) => a.date.compareTo(b.date));

  final TimetableSettings ttCfg = timetable.settings;

  // 天气联动（严格遵守用户总开关、小组件天气开关与新鲜度校验；晴好天气 tip 为空字符串）
  final bool weatherActive = weather.enabled && ttCfg.widgetShowWeather;
  final CampusWeatherSnapshot? rawWeather = weatherActive
      ? weather.current
      : null;
  final CampusWeatherSnapshot? weatherSnap =
      (rawWeather != null && !rawWeather.isStaleAt(clock)) ? rawWeather : null;
  WeatherTravelTip? travelTip;
  final ({DateTime start, DateTime end})? nextWin = plan.nextWeatherWindow;
  if (weatherSnap != null && nextWin != null) {
    travelTip = buildTimetableWeatherTip(
      weather: weatherSnap,
      now: clock,
      windows: <({DateTime start, DateTime end})>[nextWin],
      isTomorrow: plan.weatherWindowIsTomorrow,
      nextClassWindow: nextWin,
    );
  }

  final String tomorrowWeatherText = _tomorrowWeatherSummary(weatherSnap);
  final NextClassDayPreview? nextDay = plan.nextClassDay;
  final String todayWeekday = TimetableScheduleEngine.weekdayLabel(
    today.weekday,
  );
  final String tomorrowWeekday = TimetableScheduleEngine.weekdayLabel(
    tomorrow.weekday,
  );

  // 同步当前激活外部皮肤包的轻量视觉路径（Android 原生侧将预压缩至 ≤480px/≤120px 防超 1MB Binder 上限）
  final PrismSkinManifest? activeSkin = PrismSkinRegistry.byId(
    themeConfig.activeSkinId,
  );
  final bool syncSkinVisuals =
      themeConfig.syncWidgetTheme &&
      activeSkin != null &&
      activeSkin.isExternal;
  final PrismSkinSlotToggles slotToggles = themeConfig.skinSlotToggles;
  final String skinBgPath = (syncSkinVisuals && slotToggles.background)
      ? (activeSkin.resolveAssetFilePath(
              activeSkin.assets.timetableBackground ??
                  activeSkin.assets.globalBackground,
            ) ??
            '')
      : '';
  final String skinStickerPath = (syncSkinVisuals && slotToggles.heroMascot)
      ? (activeSkin.resolveAssetFilePath(
              activeSkin.assets.heroCardMascot ??
                  activeSkin.assets.cardStickers[PrismCardStickerSlot
                      .exam
                      .name] ??
                  activeSkin.assets.homeHeaderArt,
            ) ??
            '')
      : '';
  final String skinLiveAvatarPath =
      (syncSkinVisuals && (slotToggles.progressThumb || slotToggles.headerArt))
      ? (activeSkin.resolveAssetFilePath(
              activeSkin.assets.progressThumbArt ??
                  activeSkin.assets.homeHeaderArt ??
                  activeSkin.assets.heroCardMascot,
            ) ??
            '')
      : '';
  final double skinScrimAlpha = syncSkinVisuals
      ? (themeConfig.backgroundScrimOverride ??
                activeSkin.assets.backgroundScrimAlpha)
            .clamp(0.0, 0.75)
      : 0.0;

  return <String, dynamic>{
    'generatedAt': clock.toIso8601String(),
    'payloadDate': TimetableScheduleEngine.formatIsoDate(today),
    'tomorrowDate': TimetableScheduleEngine.formatIsoDate(tomorrow),
    'termCode': snap?.termCode ?? sem.termCode,
    'week': currentWeek,
    'weekLabel': sem.statusLabelAt(today),
    'todayTitle': '今天 ${today.month}.${today.day} $todayWeekday',
    'todayShortTitle': '${today.month}月${today.day}日 $todayWeekday',
    'todayCompactDate': '${today.month}.${today.day}',
    'tomorrowTitle': '明天 ${tomorrow.month}.${tomorrow.day} $tomorrowWeekday',
    'tomorrowShortTitle': '${tomorrow.month}月${tomorrow.day}日 $tomorrowWeekday',
    'tomorrowCompactDate': '${tomorrow.month}.${tomorrow.day}',
    'todayRemainingCount': plan.todayActive.length,
    'tomorrowHasEarlyEight': plan.hasTomorrowEarlyEight,
    'nextDayTitle': nextDay?.dayTitle ?? '',
    'nextDayHasEarlyEight': nextDay?.hasEarlyEight ?? false,
    'accentArgb': themeConfig.syncWidgetTheme
        ? themeConfig.effectiveSeedColor.toARGB32()
        : PrismSeedPreset.oceanBlue.seedColor.toARGB32(),
    'paletteArgbs': <int>[
      for (final c in ttCfg.palette.colors) c.toARGB32(),
    ],
    'skin': <String, dynamic>{
      'skinId': syncSkinVisuals ? activeSkin.id : '',
      'backgroundPath': skinBgPath,
      'stickerPath': skinStickerPath,
      'liveAvatarPath': skinLiveAvatarPath,
      'scrimAlpha': skinScrimAlpha,
    },
    'prefs': <String, dynamic>{
      'layoutMode': ttCfg.widgetLayoutMode,
      'dualColumn': ttCfg.widgetLayoutMode == TimetableSettings.layoutDualColumn,
      'compactStyle': ttCfg.widgetCompactStyle,
      'weekStyle': ttCfg.widgetWeekStyle,
      'themeMode': ttCfg.widgetThemeMode,
      'pureBlackDark': themeConfig.syncWidgetTheme && themeConfig.pureBlackDark,
      'opacity': ttCfg.widgetOpacity,
      'syncPalette': ttCfg.widgetSyncPalette,
      'showTomorrow': ttCfg.showTomorrowOnHome,
      'showWeather': ttCfg.widgetShowWeather,
      'showTeacher': ttCfg.widgetShowTeacher,
      'showRoom': ttCfg.widgetShowRoom,
      'showNodes': ttCfg.widgetShowNodes,
      'showRemaining': ttCfg.widgetShowRemaining,
      'liveUpdatesEnabled': ttCfg.liveUpdatesEnabled,
      'liveUpdatesLeadMinutes': ttCfg.liveUpdatesLeadMinutes,
      'liveUpdatesShowExam': ttCfg.liveUpdatesShowExam,
      'liveElectricityEnabled': ttCfg.liveElectricityEnabled,
      'liveElectricityThresholdYuan': ttCfg.liveElectricityThresholdYuan,
      'liveChipDisplayMode': ttCfg.liveChipDisplayMode,
      'liveShowNextClassHint': ttCfg.liveShowNextClassHint,
      'liveElectricityQuietNight': ttCfg.liveElectricityQuietNight,
    },
    'electricity': _encodeElectricity(electricity),
    'weather': <String, dynamic>{
      'enabled': weatherActive && weatherSnap != null,
      'tempText': weatherSnap == null
          ? ''
          : '${weatherSnap.currentTempC.round()}°',
      'condLabel': weatherSnap?.currentInfo.label ?? '',
      'tomorrowText': tomorrowWeatherText,
      'campusShort': weather.campus.shortLabel,
      'tip': travelTip?.message ?? '',
      'isSevere': travelTip?.isSevere ?? false,
    },
    'todayExams': <Map<String, dynamic>>[
      for (final ScheduledExamState ex in plan.todayExams)
        _encodeExam(ex, today: today),
    ],
    'tomorrowExams': <Map<String, dynamic>>[
      for (final ScheduledExamState ex in plan.tomorrowExams)
        _encodeExam(ex, today: today),
    ],
    'upcomingExams': <Map<String, dynamic>>[
      for (final ExamItem ex in upcomingExams.take(3))
        _encodeRawExam(ex, today: today),
    ],
    'today': <Map<String, dynamic>>[
      for (final ScheduledCourseState st in plan.todayAll)
        _encodeCourseState(st),
    ],
    'tomorrow': <Map<String, dynamic>>[
      for (final ScheduledCourseState st in plan.tomorrowClasses)
        _encodeCourseState(st),
    ],
    'nextDayCourses': <Map<String, dynamic>>[
      if (nextDay != null)
        for (final ScheduledCourseState st in nextDay.courses)
          _encodeCourseState(st),
    ],
    'weekDays': weekDays,
    'upcomingDays': upcomingDays,
  };
}

/// 将桌面小组件快照编码为 JSON 字符串。
String encodeWidgetSyncPayload({
  required TimetableController timetable,
  required WeatherController weather,
  required PrismThemeConfig themeConfig,
  ElectricityController? electricity,
  DateTime? now,
}) {
  return jsonEncode(
    buildWidgetSyncPayload(
      timetable: timetable,
      weather: weather,
      themeConfig: themeConfig,
      electricity: electricity,
      now: now,
    ),
  );
}

Map<String, dynamic> _encodeElectricity(ElectricityController? ctrl) {
  final ElecRecord? latest = ctrl?.latest;
  final ElecRoom? room = ctrl?.room;
  if (latest == null) {
    return const <String, dynamic>{
      'hasData': false,
      'balanceYuan': 0.0,
      'buildingName': '',
      'roomLabel': '',
      'recordedAt': '',
    };
  }
  final String building = room?.building.name ?? '';
  final String roomNo = room?.roomNo ?? '';
  final String roomLabel = building.isNotEmpty && roomNo.isNotEmpty
      ? '$building · $roomNo'
      : (building.isNotEmpty ? building : roomNo);
  return <String, dynamic>{
    'hasData': true,
    'balanceYuan': latest.balanceYuan,
    'buildingName': building,
    'roomLabel': roomLabel,
    'recordedAt': latest.recordedAt.toIso8601String(),
  };
}

int _stableCourseColorIndex(String name) =>
    name.codeUnits.fold<int>(0, (int a, int b) => a + b * 31).abs() % 8;

Map<String, dynamic> _encodeCourseState(ScheduledCourseState st) {
  final ScheduledClass sc = st.item;
  final String compactRoom = _compactWidgetRoom(sc.slot.room);
  return <String, dynamic>{
    'name': sc.course.name,
    'room': compactRoom,
    'teacher': sc.slot.teacher,
    'startNode': sc.slot.startNode,
    'endNode': sc.slot.endNode,
    'timeRange': st.compactTimeRange,
    'startTime': st.startTimeText,
    'endTime': st.endTimeText,
    'startMinutes': st.startMinutes,
    'endMinutes': st.endMinutes,
    'isEndingCourse': st.isEndingCourse,
    'colorIndex': _stableCourseColorIndex(sc.course.name),
  };
}

Map<String, dynamic> _encodeRawCourse(
  ScheduledClass sc, {
  required bool isEndingCourse,
}) {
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
    'endTime': end,
    'startMinutes': _hhmmToMinutes(start),
    'endMinutes': _hhmmToMinutes(end),
    'isEndingCourse': isEndingCourse,
    'colorIndex': _stableCourseColorIndex(sc.course.name),
  };
}

Map<String, dynamic> _encodeExam(
  ScheduledExamState ex, {
  required DateTime today,
}) {
  final DateTime? s = ex.startTime;
  final DateTime? e = ex.endTime;
  final DateTime exDay = DateTime(
    ex.exam.date.year,
    ex.exam.date.month,
    ex.exam.date.day,
  );
  return <String, dynamic>{
    'courseName': ex.exam.courseName,
    'dateText': '${ex.exam.date.month}.${ex.exam.date.day}',
    'daysLeft': exDay.difference(today).inDays,
    'timeRange': ex.exam.timeRange,
    'room': _compactWidgetRoom(ex.exam.room),
    'seat': ex.exam.seat,
    'startMinutes': s != null ? s.hour * 60 + s.minute : 0,
    'endMinutes': e != null ? e.hour * 60 + e.minute : 0,
  };
}

Map<String, dynamic> _encodeRawExam(ExamItem ex, {required DateTime today}) {
  final ({DateTime? start, DateTime? end}) win =
      TimetableScheduleEngine.examWindowFor(ex);
  final DateTime exDay = DateTime(ex.date.year, ex.date.month, ex.date.day);
  return <String, dynamic>{
    'courseName': ex.courseName,
    'dateText': '${ex.date.month}.${ex.date.day}',
    'daysLeft': exDay.difference(today).inDays,
    'timeRange': ex.timeRange,
    'room': _compactWidgetRoom(ex.room),
    'seat': ex.seat,
    'startMinutes': win.start != null
        ? win.start!.hour * 60 + win.start!.minute
        : 0,
    'endMinutes': win.end != null ? win.end!.hour * 60 + win.end!.minute : 0,
  };
}

int _hhmmToMinutes(String hhmm) {
  final List<String> parts = hhmm.split(':');
  if (parts.length != 2) return 0;
  return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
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

String _tomorrowWeatherSummary(CampusWeatherSnapshot? snap) {
  if (snap == null || snap.daily.length < 2) return '';
  final DailyWeather tmr = snap.daily[1];
  return '${tmr.info.label} ${tmr.tempMaxC.round()}°';
}
