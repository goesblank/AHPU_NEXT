import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/calendar/ahpu_calendar.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/features/timetable/timetable_controller.dart';
import 'package:ahpu_next/features/timetable/timetable_models.dart';
import 'package:ahpu_next/features/timetable/timetable_page.dart';
import 'package:ahpu_next/features/timetable/timetable_schedule_engine.dart';
import 'package:ahpu_next/features/weather/weather_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TimetableScheduleEngine 状态机与排课计算', () {
    const CourseSlot slotMon12 = CourseSlot(
      dayOfWeek: 1,
      startNode: 1,
      endNode: 2,
      weeks: <int>[1, 2],
      teacher: '张老师',
      room: '5教101',
    );
    const CourseSlot slotMon67 = CourseSlot(
      dayOfWeek: 1,
      startNode: 6,
      endNode: 7,
      weeks: <int>[1, 2],
      teacher: '李老师',
      room: '6教202',
    );
    const CourseSlot slotMon1011 = CourseSlot(
      dayOfWeek: 1,
      startNode: 10,
      endNode: 11,
      weeks: <int>[1, 2],
      teacher: '王老师',
      room: '4教305',
    );

    final CourseItem courseA = const CourseItem(
      id: 'c_a',
      name: '高等数学',
      slots: <CourseSlot>[slotMon12, slotMon67],
    );
    final CourseItem courseB = const CourseItem(
      id: 'c_b',
      name: '线性代数',
      slots: <CourseSlot>[slotMon1011],
    );

    test('准确判定进行中/下一节/待上/已结束四态与倒计时分钟数，并识别最后一节结课徽章', () {
      // 2026-09-07 为 2026-2027-1 第 2 周周一
      final DateTime now = DateTime(2026, 9, 7, 15, 0); // 第6-7节 14:30-16:05 进行中
      final HomeSchedulePlan plan = TimetableScheduleEngine.buildPlanFromLookup(
        now: now,
        classesForDate: (DateTime d) {
          if (d.year == 2026 && d.month == 9 && d.day == 7) {
            return <ScheduledClass>[
              ScheduledClass(course: courseA, slot: slotMon12),
              ScheduledClass(course: courseA, slot: slotMon67),
              ScheduledClass(course: courseB, slot: slotMon1011),
            ];
          }
          return const <ScheduledClass>[];
        },
      );

      expect(plan.todayFinished, hasLength(1));
      expect(plan.todayFinished.single.item.slot.startNode, 1);
      expect(plan.todayFinished.single.isEndingCourse, isFalse);

      expect(plan.todayActive, hasLength(2));
      final ScheduledCourseState ongoing = plan.todayActive.first;
      expect(ongoing.status, CourseSessionStatus.ongoing);
      expect(ongoing.minutesUntilEnd, 65); // 15:00 -> 16:05
      expect(ongoing.statusBadgeText, contains('上课中'));
      expect(ongoing.statusBadgeText, contains('65'));
      // 第2周为 courseA 最大周，且周一 6-7 节晚于周一 1-2 节 -> 结课！
      expect(ongoing.isEndingCourse, isTrue);

      final ScheduledCourseState nextUp = plan.todayActive[1];
      expect(nextUp.status, CourseSessionStatus.nextUp);
      expect(nextUp.minutesUntilStart, 240); // 15:00 -> 19:00
      expect(nextUp.isEndingCourse, isTrue);
      expect(plan.allFinishedToday, isFalse);
      expect(plan.showingTomorrow, isFalse);
    });

    test('当天考试置顶混排，全部结束后切换明日预览并识别明日早八', () {
      final DateTime mondayEvening = DateTime(2026, 9, 7, 21, 40);
      final ExamItem finishedExam = ExamItem(
        id: 'e1',
        courseName: '计算机基础',
        date: DateTime(2026, 9, 7),
        timeRange: '14:00-16:00',
        room: 'X207',
        seat: '12',
      );
      final CourseItem tueEarly = const CourseItem(
        id: 'c_tue',
        name: '大学物理',
        slots: <CourseSlot>[
          CourseSlot(
            dayOfWeek: 2,
            startNode: 1,
            endNode: 2,
            weeks: <int>[2],
            room: '5教203',
          ),
        ],
      );

      final HomeSchedulePlan plan = TimetableScheduleEngine.buildPlanFromLookup(
        now: mondayEvening,
        exams: <ExamItem>[finishedExam],
        classesForDate: (DateTime d) {
          if (d.day == 7) {
            return <ScheduledClass>[
              ScheduledClass(course: courseA, slot: slotMon12),
            ];
          }
          if (d.day == 8) {
            return <ScheduledClass>[
              ScheduledClass(course: tueEarly, slot: tueEarly.slots.first),
            ];
          }
          return const <ScheduledClass>[];
        },
      );

      expect(plan.todayExams, hasLength(1));
      expect(plan.todayExams.single.isFinished, isTrue);
      expect(plan.allFinishedToday, isTrue);
      expect(plan.showingTomorrow, isTrue);
      expect(plan.hasTomorrowEarlyEight, isTrue);
      expect(plan.tomorrowClasses.single.item.course.name, '大学物理');
      expect(plan.weatherWindowIsTomorrow, isTrue);
    });

    test('周五放学后周末无课时顺延探测下一有课日（下周一）', () {
      // 2026-09-11 为周五
      final DateTime fridayNight = DateTime(2026, 9, 11, 21, 30);
      final CourseItem monNext = const CourseItem(
        id: 'c_mon',
        name: '离散数学',
        slots: <CourseSlot>[
          CourseSlot(
            dayOfWeek: 1,
            startNode: 1,
            endNode: 2,
            weeks: <int>[3],
            room: '6教101',
          ),
        ],
      );
      final HomeSchedulePlan plan = TimetableScheduleEngine.buildPlanFromLookup(
        now: fridayNight,
        classesForDate: (DateTime d) {
          if (d.year == 2026 && d.month == 9 && d.day == 14) {
            return <ScheduledClass>[
              ScheduledClass(course: monNext, slot: monNext.slots.first),
            ];
          }
          return const <ScheduledClass>[];
        },
      );

      expect(plan.allFinishedToday, isTrue);
      expect(plan.showingTomorrow, isFalse);
      expect(plan.isTomorrowWeekendNoClass, isTrue);
      expect(plan.nextClassDay, isNotNull);
      expect(plan.nextClassDay!.daysFromToday, 3);
      expect(plan.nextClassDay!.weekdayLabel, '周一');
      expect(plan.nextClassDay!.hasEarlyEight, isTrue);
    });

    test('关闭今日已上完与明日预览开关后不切明日、不提示早八或周末顺延', () {
      const CourseSlot friSlot = CourseSlot(
        dayOfWeek: 5,
        startNode: 1,
        endNode: 2,
        weeks: <int>[2],
        teacher: '张老师',
        room: '5教101',
      );
      const CourseSlot satEarly = CourseSlot(
        dayOfWeek: 6,
        startNode: 1,
        endNode: 2,
        weeks: <int>[2],
        teacher: '李老师',
        room: '6教202',
      );
      const CourseItem todayCourse = CourseItem(
        id: 't1',
        name: '大学英语',
        slots: <CourseSlot>[friSlot],
      );
      const CourseItem tomorrowEarly = CourseItem(
        id: 't2',
        name: '高等数学',
        slots: <CourseSlot>[satEarly],
      );
      final DateTime fridayEvening = DateTime(2026, 9, 11, 20, 0);

      final HomeSchedulePlan plan = TimetableScheduleEngine.buildPlanFromLookup(
        now: fridayEvening,
        showTomorrowWhenDone: false,
        classesForDate: (DateTime d) {
          if (d.day == 11) {
            return const <ScheduledClass>[
              ScheduledClass(course: todayCourse, slot: friSlot),
            ];
          }
          if (d.day == 12) {
            return const <ScheduledClass>[
              ScheduledClass(course: tomorrowEarly, slot: satEarly),
            ];
          }
          return const <ScheduledClass>[];
        },
        weekOfDate: (_) => 2,
      );

      expect(plan.tomorrowPreviewEnabled, isFalse);
      expect(plan.allFinishedToday, isTrue);
      expect(plan.showingTomorrow, isFalse);
      expect(plan.hasTomorrowEarlyEight, isFalse);
      expect(plan.isTomorrowWeekendNoClass, isFalse);
      expect(plan.nextClassDay, isNull);
      expect(plan.weatherWindowIsTomorrow, isFalse);
      expect(plan.nextWeatherWindow, isNull);
    });
  });

  group('buildTimetableWeatherTip 课前联动与历史过滤', () {
    CampusWeatherSnapshot makeWeather(List<HourlyWeather> hourly, {double cur = 22}) {
      return CampusWeatherSnapshot(
        campus: CampusZone.main,
        fetchedAt: DateTime(2026, 9, 7, 16, 12),
        currentTempC: cur,
        apparentTempC: cur,
        currentWeatherCode: 1,
        currentWindSpeedKmh: 8,
        hourly: hourly,
        daily: const <DailyWeather>[],
      );
    }

    test('下午 16:12 彻底过滤上午 09:00 历史降雨，下午无异常返回 null', () {
      final DateTime now = DateTime(2026, 9, 7, 16, 12);
      final CampusWeatherSnapshot weather = makeWeather(<HourlyWeather>[
        HourlyWeather(
          time: DateTime(2026, 9, 7, 9, 0),
          temperatureC: 19,
          precipitationProbability: 90,
          precipitationMm: 3.2,
          weatherCode: 63,
          windSpeedKmh: 12,
        ),
        HourlyWeather(
          time: DateTime(2026, 9, 7, 19, 0),
          temperatureC: 21,
          precipitationProbability: 5,
          precipitationMm: 0,
          weatherCode: 1,
          windSpeedKmh: 8,
        ),
      ]);

      final WeatherTravelTip? tip = buildTimetableWeatherTip(
        weather: weather,
        now: now,
        windows: <({DateTime start, DateTime end})>[
          (start: DateTime(2026, 9, 7, 8, 0), end: DateTime(2026, 9, 7, 9, 35)),
          (start: DateTime(2026, 9, 7, 19, 0), end: DateTime(2026, 9, 7, 20, 35)),
        ],
        isTomorrow: false,
      );
      expect(tip, isNull);
    });

    test('准确命中下一节课前 30 分钟降水窗口与明显降温检测', () {
      final DateTime now = DateTime(2026, 9, 7, 13, 30);
      final ({DateTime start, DateTime end}) nextClass = (
        start: DateTime(2026, 9, 7, 14, 30),
        end: DateTime(2026, 9, 7, 16, 5),
      );
      final CampusWeatherSnapshot rainy = makeWeather(<HourlyWeather>[
        HourlyWeather(
          time: DateTime(2026, 9, 7, 14, 0),
          temperatureC: 20,
          precipitationProbability: 80,
          precipitationMm: 1.4,
          weatherCode: 61,
          windSpeedKmh: 10,
        ),
      ]);
      final WeatherTravelTip? rainTip = buildTimetableWeatherTip(
        weather: rainy,
        now: now,
        windows: <({DateTime start, DateTime end})>[nextClass],
        isTomorrow: false,
        nextClassWindow: nextClass,
      );
      expect(rainTip, isNotNull);
      expect(rainTip!.message, contains('14:30 上课前'));
      expect(rainTip.message, contains('80%'));
      expect(rainTip.message, contains('带伞'));

      final CampusWeatherSnapshot cooling = makeWeather(
        <HourlyWeather>[
          HourlyWeather(
            time: DateTime(2026, 9, 7, 15, 0),
            temperatureC: 16,
            precipitationProbability: 0,
            precipitationMm: 0,
            weatherCode: 1,
            windSpeedKmh: 10,
          ),
        ],
        cur: 22,
      );
      final WeatherTravelTip? coolTip = buildTimetableWeatherTip(
        weather: cooling,
        now: now,
        windows: <({DateTime start, DateTime end})>[nextClass],
        isTomorrow: false,
        nextClassWindow: nextClass,
      );
      expect(coolTip, isNotNull);
      expect(coolTip!.message, contains('降温'));
    });

    test('中央气象台混合源正确解析实况/9999占位符/AQI 并平滑校准逐小时气温与滤除幽灵毛毛雨', () {
      final DateTime now = DateTime(2026, 12, 20, 16, 45);
      final Map<String, dynamic> nmcJson = <String, dynamic>{
        'data': <String, dynamic>{
          'real': <String, dynamic>{
            'publish_time': '2026-12-20 16:20',
            'weather': <String, dynamic>{
              'temperature': 3.1,
              'feelst': -0.1,
              'humidity': 50.0,
              'rain': 0.0,
              'info': '-',
            },
            'wind': <String, dynamic>{
              'direct': '西北风',
              'power': '微风',
              'speed': 2.3,
            },
            'warn': <String, dynamic>{'alert': '9999'},
          },
          'air': <String, dynamic>{'aqi': 48, 'text': '优'},
          'tempchart': <Map<String, dynamic>>[
            <String, dynamic>{
              'time': '2026/12/20',
              'max_temp': 6.0,
              'min_temp': -2.0,
            },
          ],
          'predict': <String, dynamic>{
            'detail': <Map<String, dynamic>>[
              <String, dynamic>{
                'date': '2026-12-20',
                'day': <String, dynamic>{
                  'weather': <String, dynamic>{
                    'info': '9999',
                    'temperature': '9999',
                  },
                },
                'night': <String, dynamic>{
                  'weather': <String, dynamic>{
                    'info': '晴',
                    'temperature': '-2',
                  },
                },
              },
              <String, dynamic>{
                'date': '2026-12-21',
                'day': <String, dynamic>{
                  'weather': <String, dynamic>{
                    'info': '多云',
                    'temperature': '6',
                  },
                },
                'night': <String, dynamic>{
                  'weather': <String, dynamic>{
                    'info': '晴',
                    'temperature': '-1',
                  },
                },
              },
            ],
          },
        },
      };

      final Map<String, dynamic> omJson = <String, dynamic>{
        'current': <String, dynamic>{
          'temperature_2m': 1.5,
          'apparent_temperature': -2.4,
          'weather_code': 51,
          'wind_speed_10m': 7.1,
        },
        'hourly': <String, dynamic>{
          'time': <String>[
            '2026-12-20T17:00',
            '2026-12-20T20:00',
            '2026-12-21T00:00',
          ],
          'temperature_2m': <double>[1.5, 0.5, -1.0],
          'precipitation_probability': <int>[15, 70, 5],
          'precipitation': <double>[0.0, 1.2, 0.0],
          'weather_code': <int>[51, 61, 0],
          'wind_speed_10m': <double>[7.0, 8.0, 6.0],
        },
        'daily': <String, dynamic>{
          'time': <String>['2026-12-20', '2026-12-21'],
          'weather_code': <int>[1, 2],
          'temperature_2m_max': <double>[5.0, 6.5],
          'temperature_2m_min': <double>[-2.5, -1.0],
          'precipitation_probability_max': <int>[10, 20],
          'wind_speed_10m_max': <double>[12.0, 14.0],
        },
      };

      final CampusWeatherSnapshot snap = CampusWeatherSnapshot.fromHybrid(
        nmcJson: nmcJson,
        openMeteoJson: omJson,
        campus: CampusZone.iec,
        fetchedAt: now,
      );

      expect(snap.currentTempC, closeTo(3.1, 0.01));
      expect(snap.apparentTempC, closeTo(-0.1, 0.01));
      expect(snap.humidityPercent, 50);
      expect(snap.windDirection, '西北风');
      expect(snap.windPower, '微风');
      expect(snap.currentWindSpeedKmh, closeTo(8.28, 0.05));
      expect(snap.aqi, 48);
      expect(snap.aqiText, '优');
      expect(snap.warningText, isNull);
      expect(snap.observedAtText, '16:20');
      expect(snap.sourceLabel, contains('中央气象台'));
      // 今日白天 9999 时自动回退到 tempchart 最高温 6.0
      expect(snap.daily.first.tempMaxC, 6.0);
      expect(snap.daily.first.tempMinC, -2.0);
      // 17:00 幽灵毛毛雨 (code 51, 0mm, 15%) 自动降级为 阴 (code 3)
      expect(snap.hourly.first.weatherCode, 3);
      // 17:00 气温经实况温差校准后接近 3.1°C（高于原始 1.5°C）
      expect(snap.hourly.first.temperatureC, greaterThan(2.9));
      // 20:00 真实降水 (code 61, 1.2mm, 70%) 完整保留
      expect(snap.hourly[1].weatherCode, 61);
      // 过期判定
      expect(snap.isStaleAt(now.add(const Duration(hours: 2))), isFalse);
      expect(snap.isStaleAt(now.add(const Duration(hours: 7))), isTrue);
    });
  });

  group('手动添加课程弹窗 320dp 窄屏防溢出回归', () {
    testWidgets('320dp + 1.3x 字体缩放打开手动添课弹窗无 RenderFlex 溢出', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final HotCache cache = HotCache.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: SecureVault.inMemory());
      final TimetableController controller = TimetableController(
        auth: auth,
        cache: cache,
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 680),
            textScaler: TextScaler.linear(1.3),
          ),
          child: MaterialApp(
            theme: PrismTheme.build(brightness: Brightness.light),
            home: Builder(
              builder: (BuildContext context) {
                return Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: () => showTimetableCourseFormSheet(
                        context,
                        controller: controller,
                      ),
                      child: const Text('打开添课'),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开添课'));
      await tester.pumpAndSettle();

      expect(find.text('手动添加课程'), findsOneWidget);
      expect(find.text('星期'), findsOneWidget);
      expect(find.text('起始节'), findsOneWidget);
      expect(find.text('结束节'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('320dp + 1.3x 字体缩放下课表快捷切周条与 4 列周历弹窗交互正常且无溢出', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(
        DateTime(2026, 9, 14),
      );
      final List<DateTime> week5Dates = sem.datesOfWeek(5);
      final TimetableSnapshot snap = TimetableSnapshot(
        termCode: sem.termCode,
        fetchedAt: DateTime(2026, 9, 14),
        courses: const <CourseItem>[
          CourseItem(
            id: 'c_week',
            name: '机器人学',
            slots: <CourseSlot>[
              CourseSlot(
                dayOfWeek: 2,
                startNode: 3,
                endNode: 4,
                weeks: <int>[1, 2, 3, 4, 5],
                teacher: '王老师',
                room: 'X512',
              ),
            ],
          ),
        ],
        exams: <ExamItem>[
          ExamItem(
            id: 'ex_week5_1',
            courseName: '机器人学',
            date: week5Dates[2],
            timeRange: '14:30-16:30',
            room: '5教102',
            seat: '12',
          ),
        ],
        unscheduledExams: const <UnscheduledExam>[],
      );

      final HotCache cache = HotCache.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: SecureVault.inMemory());
      final TimetableController controller = TimetableController(
        auth: auth,
        cache: cache,
      );
      await cache.put('timetable', 'snapshot_v1', snap.toJson());
      controller.hydrateSync();

      int? pickedWeek;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 680),
            textScaler: TextScaler.linear(1.3),
          ),
          child: MaterialApp(
            theme: PrismTheme.build(brightness: Brightness.light),
            home: Builder(
              builder: (BuildContext context) {
                return Scaffold(
                  body: Column(
                    children: <Widget>[
                      Expanded(child: TimetablePage(controller: controller)),
                      TextButton(
                        onPressed: () => showTimetableWeekPickerSheet(
                          context,
                          sem: sem,
                          snapshot: snap,
                          selectedWeek: 1,
                          onWeekSelected: (int w) => pickedWeek = w,
                        ),
                        child: const Text('打开周历'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 验证快捷上一周/下一周按钮存在且可点击
      expect(find.byTooltip('上一周'), findsOneWidget);
      expect(find.byTooltip('下一周'), findsOneWidget);
      await tester.tap(find.byTooltip('上一周'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 打开 4 列周历网格弹窗并验证考试周角标与跳转回调
      await tester.tap(find.text('打开周历'));
      await tester.pumpAndSettle();

      expect(find.text('切换教学周'), findsOneWidget);
      expect(find.text('第5周'), findsOneWidget);
      expect(find.text('考'), findsOneWidget);

      await tester.tap(find.text('第5周'));
      await tester.pumpAndSettle();
      expect(pickedWeek, 5);
      expect(tester.takeException(), isNull);
    });
  });

  group('Stage 2 P1 回归：考试结束时间判定与全角波浪号兼容', () {
    test('ExamItem.isFinishedAt respects parsed end time including full-width ～', () {
      final ExamItem ex = ExamItem(
        id: 'exam_1',
        courseName: '高等数学',
        date: DateTime(2026, 12, 22),
        timeRange: '09:00～11:00',
      );
      expect(ex.isFinishedAt(DateTime(2026, 12, 22, 10, 59)), isFalse);
      expect(ex.isFinishedAt(DateTime(2026, 12, 22, 11, 00)), isFalse);
      expect(ex.isFinishedAt(DateTime(2026, 12, 22, 11, 01)), isTrue);

      final ExamItem unparseable = ExamItem(
        id: 'exam_2',
        courseName: '未知时段课程',
        date: DateTime(2026, 12, 22),
        timeRange: '待定',
      );
      expect(unparseable.isFinishedAt(DateTime(2026, 12, 22, 23, 58)), isFalse);
      expect(unparseable.isFinishedAt(DateTime(2026, 12, 23, 0, 1)), isTrue);

      final win = TimetableScheduleEngine.examWindowFor(ex);
      expect(win.start, DateTime(2026, 12, 22, 9, 0));
      expect(win.end, DateTime(2026, 12, 22, 11, 0));
    });
  });
}
