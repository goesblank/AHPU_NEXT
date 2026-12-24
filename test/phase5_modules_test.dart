import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ahpu_next/app/pages/info_pages.dart';
import 'package:ahpu_next/app/tabs/home_tab.dart';
import 'package:ahpu_next/app/tabs/profile_tab.dart';
import 'package:ahpu_next/app/widget_sync.dart';
import 'package:ahpu_next/app/widgets/update_dialog.dart';
import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/calendar/ahpu_calendar.dart';
import 'package:ahpu_next/core/config/app_meta.dart';
import 'package:ahpu_next/core/config/campus_config.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/logging/app_log.dart';
import 'package:ahpu_next/core/native/native_bridge.dart';
import 'package:ahpu_next/core/net/campus_net.dart';
import 'package:ahpu_next/core/net/webvpn_codec.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/core/update/app_update_service.dart';
import 'package:ahpu_next/features/academic/academic_controller.dart';
import 'package:ahpu_next/features/academic/academic_models.dart';
import 'package:ahpu_next/features/academic/academic_page.dart';
import 'package:ahpu_next/features/bulletin/bulletin_controller.dart';
import 'package:ahpu_next/features/bulletin/bulletin_page.dart';
import 'package:ahpu_next/features/calendar/calendar_page.dart';
import 'package:ahpu_next/features/campus_map/campus_map_data.dart';
import 'package:ahpu_next/features/campus_map/campus_map_page.dart';
import 'package:ahpu_next/features/electricity/electricity_controller.dart';
import 'package:ahpu_next/features/electricity/electricity_models.dart';
import 'package:ahpu_next/features/library/library_controller.dart';
import 'package:ahpu_next/features/pe_test/pe_test_page.dart';
import 'package:ahpu_next/features/second_class/second_class_controller.dart';
import 'package:ahpu_next/features/second_class/second_class_detail_page.dart';
import 'package:ahpu_next/features/second_class/second_class_models.dart';
import 'package:ahpu_next/features/second_class/second_class_page.dart';
import 'package:ahpu_next/features/second_class/second_class_widgets.dart';
import 'package:ahpu_next/features/services/campus_webview_page.dart';
import 'package:ahpu_next/features/timetable/timetable_controller.dart';
import 'package:ahpu_next/features/timetable/timetable_models.dart';
import 'package:ahpu_next/features/timetable/timetable_page.dart';
import 'package:ahpu_next/features/timetable/timetable_schedule_engine.dart';
import 'package:ahpu_next/features/timetable/timetable_settings_page.dart';
import 'package:ahpu_next/features/weather/weather_controller.dart';
import 'package:ahpu_next/features/weather/weather_models.dart';
import 'package:ahpu_next/features/weather/weather_sheet.dart';
import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Bulletin Webplus parser', () {
    test('extracts article links, titles, and dates cleanly', () {
      const String html = '''
      <ul>
        <li><a href="/2026/1210/c102a55890/page.htm">关于2026-2027学年第一学期期末考试安排的通知</a><span>2026-12-10</span></li>
      </ul>
      ''';
      final List<BulletinItem> items = BulletinController.parseWebplusListHtml(
        html,
        baseUri: Uri.parse('https://example.org/'),
        source: BulletinSource.jwc,
      );
      expect(items.length, 1);
      expect(items.first.title, contains('期末考试安排'));
      expect(items.first.date, '2026-12-10');
      expect(items.first.url, 'https://example.org/2026/1210/c102a55890/page.htm');
    });
  });

  group('Library Chaoxing OPAC parser', () {
    test('parses books and shelf availability counts', () {
      final parsed = LibraryController.parseChaoxingSearch(<String, Object?>{
        'success': true,
        'data': <String, Object?>{
          'numFound': 1,
          'searchResult': <Map<String, Object?>>[
            <String, Object?>{
              'recordId': 'R100',
              'title': '机器人学导论',
              'author': 'John Craig',
              'publisher': '机械工业出版社',
              'publishYear': '2023',
              'callNoOne': 'TP242/C88',
              'onShelfCountI': 3,
              'physicalCount': 5,
            },
          ],
        },
      });
      expect(parsed.total, 1);
      expect(parsed.books.single.title, '机器人学导论');
      expect(parsed.books.single.availableCount, 3);
      expect(parsed.books.single.callNo, 'TP242/C88');
    });
  });

  group('CampusMap illustrated-only viewer', () {
    test('provides main and iec illustrated map specs', () {
      expect(IllustratedCampusSpec.all.length, 2);
      expect(
        IllustratedCampusSpec.forCampus('main').assetPath,
        'assets/map/ahpu_main_illustrated.jpg',
      );
      expect(
        IllustratedCampusSpec.forCampus('iec').assetPath,
        'assets/map/ahpu_iec_illustrated.jpg',
      );
    });

    testWidgets('renders clean illustrated map without vector toggle or search bar', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: CampusMapPage()));
      await tester.pump();

      expect(find.text('校园地图'), findsOneWidget);
      expect(find.text('校本部'), findsOneWidget);
      expect(find.text('国际工程师学院'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('切矢量'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('食堂餐饮'), findsNothing);

      await tester.tap(find.text('国际工程师学院'));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('SecondClass real-server parsers, warnings & web detail URI', () {
    test('parses real getXf, ActivityForStu, and uppercase messageList payloads', () {
      final SecondClassCreditItem credit = SecondClassCreditItem.fromJson(
        const <String, dynamic>{
          'hdmc': '主题健步打卡活动',
          'score': '2.00',
          'allxs': 2.0,
          'ekey': '壮',
          'submk': '体',
          'xnxq': '2026-2027-1',
          'czsj': '2026-10-28 16:56',
          'name': '完成要求2次',
        },
      );
      expect(credit.title, '主题健步打卡活动');
      expect(credit.category, FiveEduCategory.ti);
      expect(credit.hours, 2.0);
      expect(credit.term, '2026-2027-1');

      final SecondClassActivity act = SecondClassActivity.fromServerJson(
        const <String, dynamic>{
          'acid': 'ACT_1001',
          'name': '强化宿舍安全团日活动',
          'body': '安全用电科普',
          'YJCG': '提升宿舍消防意识',
          'startdatetime': '2026-12-21 18:30:00',
          'enddatetime': '2026-12-21 20:00:00',
          'location': '5j102',
          'ekey': '正 德',
          'XFXS': '4',
          'bmcount': 22,
          'hdjbmc': '班级',
          'zzmc': '车辆264',
          'acstatus': 5,
          'credit': <Map<String, dynamic>>[
            <String, dynamic>{'NAME': '参与8小时', 'XS': 8, 'FZXS': 0},
            <String, dynamic>{'NAME': '参与2小时', 'XS': 2, 'FZXS': 1},
          ],
        },
      );
      expect(act.id, 'ACT_1001');
      expect(act.title, '强化宿舍安全团日活动');
      expect(act.category, FiveEduCategory.de);
      expect(act.hoursText, '4');
      expect(act.expectedOutcome, '提升宿舍消防意识');
      expect(act.creditTiers, hasLength(2));
      expect(act.creditTiers.first.name, '参与8小时');
      expect(act.creditTiers.first.baseHours, 8);
      expect(act.creditSummaryBadge, '2 档认定 · 最高 8 学时');
      expect(act.enrolledCount, 22);
      expect(act.statusText, '报名中');

      final SecondClassNotice notice = SecondClassNotice.fromServerJson(
        const <String, dynamic>{
          'ID': 'N_01',
          'TITLE': '关于第二课堂共性问题与解决办法',
          'NEWSDATE': '2025-11-22 04:33:35',
          'ZZMC': '校第二课堂运营中心',
        },
      );
      expect(notice.id, 'N_01');
      expect(notice.title, contains('共性问题'));
      expect(notice.sender, '校第二课堂运营中心');
    });

    test('detects five-education gaps even when total hours exceed target', () {
      final SecondClassOverview ov = SecondClassOverview(
        profile: const SecondClassProfile(major: '机器人工程', className: '机器人241'),
        items: const <SecondClassCreditItem>[
          SecondClassCreditItem(title: '德育项目', categoryName: '德', hours: 18),
          SecondClassCreditItem(title: '智育项目', categoryName: '智', hours: 60),
          SecondClassCreditItem(title: '体育项目', categoryName: '体', hours: 40),
          SecondClassCreditItem(title: '美育项目', categoryName: '美', hours: 40),
          SecondClassCreditItem(title: '劳育项目', categoryName: '劳', hours: 22),
        ],
        notices: const <SecondClassNotice>[],
        pendingApprovals: 0,
        fetchedAt: DateTime(2026, 12, 17),
      );
      final warn = ov.evaluateWarning(const SecondClassWarningConfig());
      expect(warn.isWarning, isTrue);
      expect(warn.totalHours, 180);
      expect(warn.categoryGaps[FiveEduCategory.de], 22);
      expect(warn.categoryGaps[FiveEduCategory.lao], 3);
    });

    test('builds valid official web detail URI with JSON info parameter', () {
      const SecondClassActivity act = SecondClassActivity(
        id: 'ACT_9981',
        title: '共享书香',
        orgCode: 'ORG_01',
      );
      final String url = act.officialWebDetailUri.toString();
      expect(url, contains('/yb/#/page_hd/detail/detail?info='));
      expect(url, contains('ACT_9981'));
    });
  });

  group('WebView SSO normalization & back-stack tracker', () {
    test('unwraps WebVPN-proxied CAS authserver login back to direct HTTPS', () {
      final Uri casLogin = Uri.parse(
        'https://${CampusHosts.authserver}/authserver/login?service=http://yd.xjwxt.example/cas',
      );
      final Uri proxied = WebVpnCodec.instance.rewriteUri(casLogin);
      final String? normalized = CampusWebViewPage.normalizeNavigationUrl(
        proxied.toString(),
        useWebVpn: true,
      );
      expect(normalized, isNotNull);
      expect(Uri.parse(normalized!).host, CampusHosts.authserver);
      expect(Uri.parse(normalized).scheme, 'https');
      expect(Uri.parse(normalized).path, '/authserver/login');
    });

    test('rewrites bare off-campus internal hosts back to WebVPN :10443', () {
      final String raw = 'http://${CampusHosts.jwxt}/ahpu/homeExt.action';
      final String? rewritten = CampusWebViewPage.normalizeNavigationUrl(
        raw,
        useWebVpn: true,
      );
      expect(rewritten, isNotNull);
      expect(WebVpnCodec.instance.isWebVpnUri(Uri.parse(rewritten!)), isTrue);
    });

    test('absorbs entry redirect and breaks goBack bounce loops', () {
      final WebViewBackStackTracker tracker = WebViewBackStackTracker();
      final DateTime t0 = DateTime(2026, 12, 18, 10, 0, 0);
      tracker.resetForEntry('https://seat.local/index');
      tracker.onPageFinished('https://seat.local/index', at: t0);
      tracker.onNavigated(
        'https://seat.local/notice',
        at: t0.add(const Duration(milliseconds: 300)),
      );
      // 入口自动跳转不应形成虚假可回退层
      expect(tracker.canGoBack, isFalse);

      tracker.onPageFinished(
        'https://seat.local/notice',
        at: t0.add(const Duration(seconds: 1)),
      );
      tracker.onNavigated(
        'https://seat.local/floor',
        at: t0.add(const Duration(seconds: 5)),
      );
      expect(tracker.canGoBack, isTrue);

      // 模拟两次极速返回反弹
      expect(
        tracker.recordBackAttempt(at: t0.add(const Duration(seconds: 6))),
        isFalse,
      );
      expect(
        tracker.recordBackAttempt(at: t0.add(const Duration(seconds: 7))),
        isTrue,
      );
      expect(tracker.canGoBack, isFalse);
    });
  });

  group('Timetable day-swap, single-week delete & settings', () {
    test('applies day swap and single-week removal accurately', () async {
      final HotCache cache = HotCache.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: SecureVault.inMemory());
      final TimetableController ctrl = TimetableController(
        auth: auth,
        cache: cache,
      );
      await ctrl.addManualCourse(
        const CourseItem(
          id: 'c_swap',
          name: '自动控制原理',
          isManual: true,
          slots: <CourseSlot>[
            CourseSlot(
              dayOfWeek: 1,
              startNode: 1,
              endNode: 2,
              weeks: <int>[2, 3],
              room: 'A201',
            ),
          ],
        ),
      );

      // 2026-09-07 为第 2 周周一，2026-09-09 为第 2 周周三
      final DateTime mon = DateTime(2026, 9, 7);
      final DateTime wed = DateTime(2026, 9, 9);
      expect(ctrl.classesForDate(mon), hasLength(1));
      expect(ctrl.classesForDate(wed), isEmpty);

      await ctrl.addDaySwap(fromDate: mon, toDate: wed, note: '调休');
      expect(ctrl.classesForDate(mon), isEmpty);
      expect(ctrl.classesForDate(wed), hasLength(1));
      expect(ctrl.classesForDate(wed).first.course.name, '自动控制原理');

      await ctrl.removeDaySwap(ctrl.daySwaps.first.id);
      expect(ctrl.classesForDate(mon), hasLength(1));

      // 仅删除第 2 周，保留第 3 周
      await ctrl.removeSlotInWeek(
        courseId: 'c_swap',
        targetSlot: ctrl.snapshot!.courses.first.slots.first,
        week: 2,
      );
      expect(ctrl.classesForDate(mon), isEmpty);
      expect(ctrl.classesForDate(DateTime(2026, 9, 14)), hasLength(1));

      // 设置序列化往返
      final TimetableSettings updated = ctrl.settings.copyWith(
        homeMaxItems: 4,
        widgetDualColumn: false,
        classReminderEnabled: true,
        classReminderLeadMinutes: 20,
      );
      await ctrl.updateSettings(updated);
      expect(
        TimetableSettings.fromJson(ctrl.settings.toJson()).homeMaxItems,
        4,
      );
      expect(
        TimetableSettings.fromJson(ctrl.settings.toJson()).widgetDualColumn,
        isFalse,
      );
    });

    test('compacts redundant campus suffixes and computes section break offsets', () {
      expect(TimetablePage.compactRoomLabel('X512(国际工程师学院)'), 'X512');
      expect(TimetablePage.compactRoomLabel('六教303（校本部）'), '六教303');
      expect(TimetablePage.compactRoomLabel('@A201'), 'A201');
      expect(TimetablePage.nodeTopOffset(1, 56, breakGap: 10), 0);
      expect(TimetablePage.nodeTopOffset(6, 56, breakGap: 10), 5 * 56 + 10);
      expect(TimetablePage.nodeTopOffset(10, 56, breakGap: 10), 9 * 56 + 20);
      expect(TimetablePage.nodeSpanHeight(5, 6, 56, breakGap: 10), 2 * 56 + 10);
    });

    testWidgets('TimetablePage renders without overflow at 320dp narrow width', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final HotCache cache = HotCache.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: SecureVault.inMemory());
      final TimetableController ctrl = TimetableController(
        auth: auth,
        cache: cache,
      );
      await ctrl.addManualCourse(
        const CourseItem(
          id: 'c_narrow',
          name: '机器人学基础与机电控制技术',
          isManual: true,
          slots: <CourseSlot>[
            CourseSlot(
              dayOfWeek: 2,
              startNode: 3,
              endNode: 5,
              weeks: <int>[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20],
              room: 'X512(国际工程师学院)',
              teacher: '王老师',
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: TimetablePage(controller: ctrl)),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('X512', findRichText: true), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TimetableWidgetSettingsPage switches all 4 sizes cleanly', (
      WidgetTester tester,
    ) async {
      final HotCache cache = HotCache.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: SecureVault.inMemory());
      final TimetableController ctrl = TimetableController(
        auth: auth,
        cache: cache,
      );

      await tester.pumpWidget(
        MaterialApp(home: TimetableWidgetSettingsPage(controller: ctrl)),
      );
      await tester.pumpAndSettle();

      for (final String label in const <String>['2×2', '4×2', '4×4', '4×6']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('Weather sheet hourly layout regression', () {
    testWidgets('renders 12-hour forecast strip without infinite width error', (
      WidgetTester tester,
    ) async {
      final HotCache cache = HotCache.inMemory();
      final DateTime now = DateTime.now();
      final CampusWeatherSnapshot snap = CampusWeatherSnapshot(
        campus: CampusZone.main,
        fetchedAt: now,
        currentTempC: 3,
        apparentTempC: -1,
        currentWeatherCode: 51,
        currentWindSpeedKmh: 15,
        hourly: List<HourlyWeather>.generate(
          14,
          (int i) => HourlyWeather(
            time: DateTime(now.year, now.month, now.day, now.hour).add(
              Duration(hours: i),
            ),
            temperatureC: 3.0 + (i % 4),
            precipitationProbability: i.isEven ? 60 : 10,
            precipitationMm: 0.4,
            weatherCode: 51,
            windSpeedKmh: 12,
          ),
        ),
        daily: <DailyWeather>[
          DailyWeather(
            date: DateTime(now.year, now.month, now.day),
            weatherCode: 71,
            tempMaxC: 4,
            tempMinC: 1,
            precipitationProbabilityMax: 100,
            windSpeedMaxKmh: 18,
          ),
        ],
      );
      await cache.put('weather', 'snap_main', snap.toJson());
      final WeatherController weatherCtrl = WeatherController(cache: cache);
      weatherCtrl.hydrateSync();

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (BuildContext context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => showCampusWeatherSheet(
                    context,
                    controller: weatherCtrl,
                  ),
                  child: const Text('打开天气'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开天气'));
      await tester.pumpAndSettle();

      expect(find.text('未来 12 小时'), findsOneWidget);
      expect(find.text('现在'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('SecondClass warnings, personal cards & record search', () {
    test('distinguishes graduation, grade-year, and cumulative realtime warnings', () {
      final SecondClassStageWarning grad = SecondClassStageWarning.fromJson(
        const <String, dynamic>{
          'ksxq': 1,
          'jsxq': 8,
          'sjxs': 123,
          'sjfzxs': 82,
          'sjzxs': 205,
          'zxs': 160,
          'isDB': 1,
        },
        parentRuleName: '毕业实时预警',
        parentRuleType: 4,
      );
      final SecondClassStageWarning junior = SecondClassStageWarning.fromJson(
        const <String, dynamic>{
          'ksxq': 5,
          'jsxq': 6,
          'sjxs': 7,
          'sjfzxs': 0,
          'sjzxs': 7,
          'zxs': 32,
          'isDB': 0,
        },
        parentRuleName: '毕业实时预警',
        parentRuleType: 4,
      );
      final SecondClassStageWarning realtimeCum =
          SecondClassStageWarning.fromJson(
            const <String, dynamic>{
              'sjxs': 123,
              'sjfzxs': 82,
              'sjzxs': 205,
              'zxs': 48,
              'isDB': 1,
            },
            parentRuleName: '实时预警',
            parentRuleType: 3,
          );

      expect(grad.isGraduationRule, isTrue);
      expect(grad.displayTitle, '毕业总要求（第1-8学期）');
      expect(junior.isGraduationRule, isFalse);
      expect(junior.displayTitle, '大三学年要求（第5-6学期）');
      expect(realtimeCum.isGraduationRule, isFalse);
      expect(realtimeCum.hasExplicitTermRange, isFalse);
      expect(realtimeCum.isFreshmanRealtimeRule, isTrue);
      expect(realtimeCum.displayTitle, '大一学年要求（第1-2学期）');

      final SecondClassOverview ov = SecondClassOverview(
        items: const <SecondClassCreditItem>[],
        stageWarnings: <SecondClassStageWarning>[junior, realtimeCum, grad],
        fetchedAt: DateTime(2026, 12, 18),
      );
      expect(ov.currentYearStageWarning, same(junior));
      expect(ov.sortedStageWarnings, <SecondClassStageWarning>[
        grad,
        realtimeCum,
        junior,
      ]);
    });

    test('parses MyActivity personal status cleanly without fake 0 count', () {
      final SecondClassActivity act = SecondClassActivity.fromServerJson(
        const <String, dynamic>{
          'hdbh': 'act_001',
          'hdbmbh': 'bm_001',
          'spzt': '1',
          'name': '秋季消防疏散演练',
          'zzmc': '人工智能与机器人学院',
          'ekey': '壮 体',
          'xs': '4.0',
          'acstatus': 8,
        },
      );
      expect(act.isEnrolled, isTrue);
      expect(act.enrolStatusText, '报名已通过');
      expect(act.enrolledCount, 0);
      expect(act.capacity, 0);
    });

    test('matches record search queries by name and raw student ID', () {
      final SecondClassRecordsPage page =
          SecondClassController.parseSignInRecords(<String, dynamic>{
            'qdcs': 1,
            'qddata': <Map<String, dynamic>>[
              <String, dynamic>{
                'CYRXM': '林默',
                'CYSJ': '2026-12-01 18:05:04',
                'CYR': '202512340001',
              },
            ],
          });
      expect(page.records.first.matchesQuery('林默'), isTrue);
      expect(page.records.first.matchesQuery('202512340001'), isTrue);
      expect(page.records.first.matchesQuery('不存在'), isFalse);
    });
  });

  group('SecondClass records parsing & pagination', () {
    test('parses real getPersonQdJl fields (CYRXM/CYSJ/QTSJ/CYR/qdcs)', () {
      final SecondClassRecordsPage page =
          SecondClassController.parseSignInRecords(<String, dynamic>{
            'qdcs': 2,
            'qddata': <Map<String, dynamic>>[
              <String, dynamic>{
                'CYRXM': '测试同学',
                'CYSJ': '2026-12-01 18:05:04',
                'QTSJ': '2026-12-01 19:10:00',
                'CYR': '202512340001',
                'REMARK': '主会场',
              },
            ],
          });
      expect(page.mySignInCount, 2);
      expect(page.hasMore, isFalse);
      expect(page.records, hasLength(1));
      expect(page.records.first.title, '测试同学');
      expect(page.records.first.studentIdMasked, '2025****001');
      expect(page.records.first.subtitle, contains('18:05:04'));
      expect(page.records.first.subtitle, contains('19:10:00'));
      expect(page.records.first.extraMeta, '主会场');
    });

    test('sets hasMore true when enrol page hits server page size', () {
      final List<Map<String, dynamic>> fullPage = List<Map<String, dynamic>>.generate(
        20,
        (int i) => <String, dynamic>{
          'VALUE': '同学$i',
          'SPZT': '同意',
          'INLINEDESC': null,
        },
      );
      final SecondClassRecordsPage page =
          SecondClassController.parseEnrolRecords(fullPage, pageSize: 20);
      expect(page.records, hasLength(20));
      expect(page.hasMore, isTrue);
      expect(page.records.first.title, '同学0');
      expect(page.records.first.badge, '同意');
    });
  });

  group('SecondClass eligibility, web hash script, update check, calendar & bulletin search', () {
    test('evaluates server show=1/0 eligibility accurately', () {
      final DateTime now = DateTime(2026, 12, 18, 14, 0);
      final SecondClassActivity eligible = SecondClassActivity.fromServerJson(
        const <String, dynamic>{
          'acid': 'a1',
          'name': '全校讲座',
          'show': 1,
          'acstatus': 5,
          'bmcount': 10,
          'bmrs': 50,
          'enrolenddatetime': '2026-12-20 18:00:00',
        },
      );
      final SecondClassActivity internalBlocked =
          SecondClassActivity.fromServerJson(const <String, dynamic>{
            'acid': 'a2',
            'name': '其他班内部团日',
            'show': 0,
            'mxdx': '内部成员',
            'acstatus': 5,
            'bmcount': 5,
            'bmrs': 40,
            'enrolenddatetime': '2026-12-20 18:00:00',
          });
      final SecondClassActivity full = SecondClassActivity.fromServerJson(
        const <String, dynamic>{
          'acid': 'a3',
          'name': '已满活动',
          'show': 1,
          'acstatus': 5,
          'bmcount': 30,
          'bmrs': 30,
          'enrolenddatetime': '2026-12-20 18:00:00',
        },
      );

      expect(eligible.isEligibleAt(now), isTrue);
      expect(internalBlocked.isEligibleAt(now), isFalse);
      expect(full.isEligibleAt(now), isFalse);
    });

    test('builds session-ready post-login hash navigation script', () {
      final String script = SecondClassWebPage.buildPostLoginHashScript(
        '/page_hd/detail/detail?info=%7B%22acid%22%3A%22abc%22%7D',
      );
      expect(script, contains('localStorage.getItem(\'userId\')'));
      expect(script, contains('localStorage.getItem(\'userInfo\')'));
      expect(script, contains('#/page_hd/detail/detail'));
      expect(script, contains('__ahpuPostLoginNavToken'));
    });

    test('compares GitHub release semver tags accurately', () {
      expect(AboutPage.compareSemver('v2.3.0', '1.0.0'), greaterThan(0));
      expect(AboutPage.compareSemver('v1.0.0', '1.0.0'), 0);
      expect(AboutPage.compareSemver('v1.0.0-beta.1', '1.0.0'), lessThan(0));
      expect(AboutPage.compareSemver('v0.9.9', '1.0.0'), lessThan(0));
      expect(AboutPage.compareSemver('1.0.1', '1.0.0'), greaterThan(0));
    });

    testWidgets('BulletinPage filters announcements in real time by search query', (
      WidgetTester tester,
    ) async {
      final HotCache cache = HotCache.inMemory();
      await cache.put('bulletin', 'items', <Map<String, dynamic>>[
        const BulletinItem(
          title: '关于2026-2027学年第一学期期末考试安排的通知',
          url: 'https://example.org/1',
          source: BulletinSource.jwc,
          date: '2026-12-10',
        ).toJson(),
        const BulletinItem(
          title: '2027年寒假放假及值班安排通知',
          url: 'https://example.org/2',
          source: BulletinSource.www,
          date: '2026-12-15',
        ).toJson(),
      ]);
      final BulletinController ctrl = BulletinController(cache: cache)
        ..hydrateSync();

      await tester.pumpWidget(MaterialApp(home: BulletinPage(controller: ctrl)));
      await tester.pumpAndSettle();

      expect(find.textContaining('期末考试安排'), findsOneWidget);
      expect(find.textContaining('寒假放假'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '寒假');
      await tester.pumpAndSettle();

      expect(find.textContaining('寒假放假'), findsOneWidget);
      expect(find.textContaining('期末考试安排'), findsNothing);
      expect(find.text('共找到 1 条相关公告'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CalendarPage renders 2026-2027-1 official weeks and winter vacation cleanly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: CalendarPage()));
      await tester.pumpAndSettle();

      expect(find.text('2026-2027学年第一学期'), findsOneWidget);
      expect(find.text('今天'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Chaoxing mobile correction, PE test routing & domestic update service', () {
    test('corrects desktop Chaoxing space landing back to mobile homework page', () {
      const String mobileUrl = 'https://mooc1-api.chaoxing.com/work/stu-work';
      expect(
        CampusWebViewPage.resolveMobileDesktopCorrection(
          'https://i.chaoxing.com/base',
          desktopHosts: const <String>{'i.chaoxing.com'},
          mobileLandingUrl: mobileUrl,
        ),
        mobileUrl,
      );
      expect(
        CampusWebViewPage.resolveMobileDesktopCorrection(
          'https://i.chaoxing.com/',
          desktopHosts: const <String>{'i.chaoxing.com'},
          mobileLandingUrl: mobileUrl,
        ),
        mobileUrl,
      );
      expect(
        CampusWebViewPage.resolveMobileDesktopCorrection(
          'https://mooc1-api.chaoxing.com/work/stu-work',
          desktopHosts: const <String>{'i.chaoxing.com'},
          mobileLandingUrl: mobileUrl,
        ),
        isNull,
      );
      expect(
        CampusWebViewPage.normalizeNavigationUrl(
          'http://i.chaoxing.com/base?ws=1',
          useWebVpn: false,
        ),
        'https://i.chaoxing.com/base?ws=1',
      );
      expect(
        kCampusCleartextHosts,
        contains('seat.$kCampusRootDomain'),
      );

      final String cxScript = CampusWebViewPage.buildInteractionCompatScript(
        isChaoxing: true,
      );
      expect(cxScript, contains('var IS_CHAOXING = true;'));
      expect(cxScript, contains('window.open = function'));
      expect(cxScript, contains('postNotification'));
      expect(cxScript, contains('AppUtils.openUrl'));
      expect(cxScript, contains('data-url'));

      final String genericScript =
          CampusWebViewPage.buildInteractionCompatScript(isChaoxing: false);
      expect(genericScript, contains('var IS_CHAOXING = false;'));
      expect(genericScript, contains('window.open = function'));

      expect(
        AppUpdateService.manifestSources.any(
          (s) => s.url.contains('ghfast.top'),
        ),
        isFalse,
      );
      expect(
        AppUpdateService.defaultMirrorPrefixes.any(
          (String m) => m.contains('ghfast.top'),
        ),
        isFalse,
      );
    });

    test('absorbs automated navigation in back stack tracker and supports uni.navigateTo', () {
      final WebViewBackStackTracker tracker = WebViewBackStackTracker();
      final DateTime t0 = DateTime(2026, 12, 18, 15, 0);
      tracker.resetForEntry('http://2ndc.local/login_ahpu.jsp');
      tracker.onPageFinished('http://2ndc.local/yb/#/', at: t0);
      tracker.absorbNextNavigation();
      tracker.onNavigated(
        'http://2ndc.local/yb/#/page_hd/detail/detail?info=1',
        at: t0.add(const Duration(seconds: 4)),
      );
      expect(tracker.canGoBack, isFalse);

      final String script = SecondClassWebPage.buildPostLoginHashScript(
        '/page_hd/detail/detail?info=%7B%22acid%22%3A%22x1%22%7D',
      );
      expect(script, contains('uni.navigateTo'));
      expect(script, contains('scheduleRecheck'));
      expect(
        SecondClassWebPage.extractRoutePath(
          '#/page_hd/detail/detail?info=abc',
        ),
        '/page_hd/detail/detail',
      );
    });

    test('decodes PE test host in cleartext list and rewrites port via WebVPN', () {
      expect(CampusHosts.peTest, isNotEmpty);
      expect(kCampusCleartextHosts, contains(CampusHosts.peTest));
      final Uri direct = PeTestPage.resolveEntryUri(useWebVpn: false);
      expect(direct.scheme, 'http');
      expect(direct.port, 8003);
      expect(direct.path, '/Account/Login');

      final Uri proxied = PeTestPage.resolveEntryUri(useWebVpn: true);
      expect(WebVpnCodec.instance.isWebVpnUri(proxied), isTrue);
      final Uri restored = WebVpnCodec.instance.restoreUri(proxied);
      expect(restored.host, CampusHosts.peTest);
      expect(restored.port, 8003);
      expect(restored.path, '/Account/Login');

      final Uri fallbackHome = PeTestPage.resolveFallbackHomeUri(
        useWebVpn: false,
      );
      expect(fallbackHome.port, 8003);
      expect(fallbackHome.path, '/Home/');

      // 子资源 404（favicon / css / png）不应误杀主页面，仅主文档命中致命状态才拦截
      expect(
        PeTestPage.isFatalMainFrameHttpError(
          statusCode: 404,
          errorUrl: '${proxied.origin}/favicon.ico',
          currentMainUrl: proxied.toString(),
          useWebVpn: true,
        ),
        isFalse,
      );
      expect(
        PeTestPage.isFatalMainFrameHttpError(
          statusCode: 404,
          errorUrl: '${proxied.origin}/static/logo.png',
          currentMainUrl: proxied.toString(),
          useWebVpn: true,
        ),
        isFalse,
      );
      expect(
        PeTestPage.isFatalMainFrameHttpError(
          statusCode: 404,
          errorUrl: proxied.toString(),
          currentMainUrl: proxied.toString(),
          useWebVpn: true,
        ),
        isTrue,
      );
    });

    test('skips third-party mirrors when sha256 is missing and enforces sha256 with mirror failover', () async {
      const AppReleaseInfo noShaRelease = AppReleaseInfo(
        tag: 'v1.2.0',
        name: 'v1.2.0',
        body: '',
        htmlUrl: 'https://github.com/goesblank/AHPU_NEXT/releases/tag/v1.2.0',
        apkUrl:
            'https://github.com/goesblank/AHPU_NEXT/releases/download/v1.2.0/app-release.apk',
        mirrors: <String>['https://mirror1.example/'],
      );
      final List<ApkDownloadCandidate> noShaCands =
          AppUpdateService.buildDownloadCandidates(noShaRelease);
      expect(noShaCands, hasLength(1));
      expect(noShaCands.single.isThirdPartyMirror, isFalse);

      // 构造合法 ZIP 头假 APK 并计算其真实 SHA-256，以及被篡改的镜像返回体
      final Uint8List validApkBytes = Uint8List.fromList(<int>[
        0x50,
        0x4B,
        0x03,
        0x04,
        ...List<int>.filled(128, 0x41),
      ]);
      final Uint8List tamperedApkBytes = Uint8List.fromList(<int>[
        0x50,
        0x4B,
        0x03,
        0x04,
        ...List<int>.filled(128, 0x42),
      ]);
      final Directory tmpDir = await Directory.systemTemp.createTemp(
        'ahpu_update_test_',
      );
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });
      final File refFile = File('${tmpDir.path}/ref.apk')
        ..writeAsBytesSync(validApkBytes);
      final String expectedSha = await AppUpdateService.computeFileSha256(
        refFile,
      );

      final List<String> requestedUrls = <String>[];
      final Dio fakeDio = Dio()
        ..httpClientAdapter = _FakeUpdateAdapter((RequestOptions opt) async {
          requestedUrls.add(opt.uri.toString());
          if (opt.uri.toString().startsWith('https://bad-mirror.example/')) {
            return ResponseBody.fromBytes(tamperedApkBytes, 200);
          }
          return ResponseBody.fromBytes(validApkBytes, 200);
        });

      final AppUpdateService svc = AppUpdateService(
        dio: fakeDio,
        cache: HotCache.inMemory(),
        versionProvider: () async => '1.0.0',
        tempDirProvider: () async => tmpDir,
      );

      final AppReleaseInfo verifiedRel = AppReleaseInfo(
        tag: 'v1.2.0',
        name: 'v1.2.0',
        body: '修复问题',
        htmlUrl: 'https://github.com/goesblank/AHPU_NEXT/releases/tag/v1.2.0',
        apkUrl:
            'https://github.com/goesblank/AHPU_NEXT/releases/download/v1.2.0/app-release.apk',
        sha256: expectedSha,
        mirrors: const <String>[
          'https://bad-mirror.example/',
          'https://good-mirror.example/',
        ],
      );

      final String savedPath = await svc.downloadAndVerifyApk(verifiedRel);
      expect(File(savedPath).existsSync(), isTrue);
      expect(requestedUrls.first, startsWith('https://bad-mirror.example/'));
      expect(requestedUrls[1], startsWith('https://good-mirror.example/'));
      expect(await AppUpdateService.computeFileSha256(File(savedPath)), expectedSha);
    });

    test('races domestic manifest sources and enforces one-time popup per release tag', () async {
      final HotCache cache = HotCache.inMemory();
      final String manifestJson = jsonEncode(<String, Object?>{
        'tag': 'v1.3.0',
        'version': '1.3.0',
        'name': 'AHPU Next v1.3.0',
        'body': '- 国内加速更新',
        'publishedAt': '2026-12-18T12:00:00Z',
        'apkUrl':
            'https://github.com/goesblank/AHPU_NEXT/releases/download/v1.3.0/app-release.apk',
        'htmlUrl': 'https://github.com/goesblank/AHPU_NEXT/releases/tag/v1.3.0',
        'sha256':
            '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
      });

      final Dio raceDio = Dio()
        ..httpClientAdapter = _FakeUpdateAdapter((RequestOptions opt) async {
          if (opt.uri.host == 'slow.example') {
            await Future<void>.delayed(const Duration(seconds: 3));
            return ResponseBody.fromString('not-json', 500);
          }
          return ResponseBody.fromString(manifestJson, 200);
        });

      final AppUpdateService svc = AppUpdateService(
        dio: raceDio,
        cache: cache,
        versionProvider: () async => '1.0.0',
        manifestTimeout: const Duration(milliseconds: 800),
      );

      final Stopwatch sw = Stopwatch()..start();
      final UpdateCheckResult res = await svc.checkLatest(
        overrideManifestSources: const <({String label, String url})>[
          (label: 'SlowNode', url: 'https://slow.example/latest.json'),
          (label: 'FastNode', url: 'https://fast.example/latest.json'),
        ],
      );
      sw.stop();

      expect(res.isNewer, isTrue);
      expect(res.release?.tag, 'v1.3.0');
      expect(res.release?.sourceLabel, 'FastNode');
      expect(sw.elapsedMilliseconds, lessThan(700));

      // 一次性弹窗去重校验：首次弹出后标记，再次检查不再重复提示
      await svc.markVersionPrompted('v1.3.0');
      expect(
        await cache.get<String>('settings', 'update_last_prompted_tag'),
        'v1.3.0',
      );
    });

    test('supports background download state machine and native progress notifications', () async {
      final Directory tmpDir = await Directory.systemTemp.createTemp(
        'ahpu_bg_dl_test_',
      );
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final Uint8List validApkBytes = Uint8List.fromList(<int>[
        0x50,
        0x4B,
        0x03,
        0x04,
        ...List<int>.filled(256, 0x2A),
      ]);
      final File seedFile = File('${tmpDir.path}/seed_bg.apk');
      await seedFile.writeAsBytes(validApkBytes, flush: true);
      final String expectedSha = await AppUpdateService.computeFileSha256(
        seedFile,
      );

      final List<String> notifiedStates = <String>[];
      String completedApkPath = '';

      final Dio fakeDio = Dio()
        ..httpClientAdapter = _FakeUpdateAdapter((RequestOptions opt) async {
          return ResponseBody.fromBytes(validApkBytes, 200);
        });

      final AppUpdateService svc = AppUpdateService(
        dio: fakeDio,
        cache: HotCache.inMemory(),
        tempDirProvider: () async => tmpDir,
        downloadNotifier: ({
          required String state,
          String title = '',
          String body = '',
          int progress = 0,
          int maxProgress = 100,
          bool indeterminate = true,
          String apkPath = '',
        }) async {
          notifiedStates.add(state);
          if (state == 'completed') {
            completedApkPath = apkPath;
          }
        },
      );

      final AppReleaseInfo rel = AppReleaseInfo(
        tag: 'v0.1.3',
        name: 'AHPU Next v0.1.3',
        body: '- 后台下载',
        htmlUrl: 'https://github.com/goesblank/AHPU_NEXT/releases/tag/v0.1.3',
        apkUrl:
            'https://github.com/goesblank/AHPU_NEXT/releases/download/v0.1.3/app-release.apk',
        sha256: expectedSha,
        sizeBytes: validApkBytes.length,
        mirrors: const <String>['https://mirror.example/'],
      );

      final String? saved = await svc.startDownload(rel, inBackground: true);
      expect(saved, isNotNull);
      expect(
        svc.downloadState.value.status,
        AppUpdateDownloadStatus.readyToInstall,
      );
      expect(svc.downloadState.value.inBackground, isTrue);
      expect(svc.downloadState.value.downloadedPath, saved);
      expect(notifiedStates, contains('downloading'));
      expect(notifiedStates, contains('completed'));
      expect(completedApkPath, saved);
    });

    testWidgets('update sheet renders buttons without clipping at 320dp + 1.3x', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final AppUpdateService svc = AppUpdateService(cache: HotCache.inMemory());
      const AppReleaseInfo rel = AppReleaseInfo(
        tag: 'v0.1.3',
        name: 'AHPU Next v0.1.3',
        body: '- 后台下载与按钮修复',
        htmlUrl: 'https://github.com/goesblank/AHPU_NEXT/releases/tag/v0.1.3',
        apkUrl:
            'https://github.com/goesblank/AHPU_NEXT/releases/download/v0.1.3/app-release.apk',
        sha256:
            '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        sizeBytes: 34475896,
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
              builder: (BuildContext ctx) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => showAppUpdateSheet(
                      ctx,
                      release: rel,
                      currentVersion: '0.1.2',
                      isNewer: true,
                      service: svc,
                    ),
                    child: const Text('打开更新'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开更新'));
      await tester.pumpAndSettle();
      expect(find.text('发现新版本 v0.1.3'), findsOneWidget);
      expect(find.text('国内加速下载并安装'), findsOneWidget);
      expect(find.text('浏览器查看'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('诊断日志默认关闭与版本号 5 连击开关', () {
    test('AppLog defaults to disabled and skips recording until enabled', () async {
      await AppLog.instance.clear();
      AppLog.instance.loadEnabledState(false);
      addTearDown(() async {
        AppLog.instance.loadEnabledState(false);
        await AppLog.instance.clear();
      });

      expect(AppLog.instance.isEnabled, isFalse);
      AppLog.logger('test.gate').info('should.drop');
      expect(AppLog.instance.entries, isEmpty);

      AppLog.instance.setDiagnosticsEnabled(true);
      expect(AppLog.instance.isEnabled, isTrue);
      AppLog.logger('test.gate').info('should.record');
      expect(
        AppLog.instance.entries.any((LogEntry e) => e.event == 'should.record'),
        isTrue,
      );
    });

    testWidgets('AboutPage toggles diagnostics after 5 version taps and ProfileTab reflects visibility & tomorrow preview switch', (
      WidgetTester tester,
    ) async {
      AppLog.instance.loadEnabledState(false);
      addTearDown(() => AppLog.instance.loadEnabledState(false));

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.light),
          home: const AboutPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('诊断与本地日志'), findsNothing);
      final Finder verFinder = find.textContaining('版本 ');
      expect(verFinder, findsOneWidget);

      for (int i = 0; i < 5; i++) {
        await tester.tap(verFinder);
        await tester.pump(const Duration(milliseconds: 80));
      }
      await tester.pumpAndSettle();

      expect(AppLog.instance.isEnabled, isTrue);
      expect(find.text('诊断与本地日志'), findsOneWidget);

      // 验证 ProfileTab 同步展示诊断入口与「今日已上完与明日预览」默认开启开关
      final HotCache cache = HotCache.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: SecureVault.inMemory());
      final TimetableController ttCtrl = TimetableController(
        auth: auth,
        cache: cache,
      );
      final PrismThemeController themeCtrl = PrismThemeController();
      addTearDown(themeCtrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: ProfileTab(
              themeController: themeCtrl,
              authEngine: auth,
              netDetector: CampusNetDetector(
                cache: cache,
                probe: () async => true,
              ),
              weatherController: WeatherController(cache: cache),
              timetableController: ttCtrl,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('今日已上完与明日预览'), findsOneWidget);
      expect(ttCtrl.settings.showTomorrowOnHome, isTrue);

      await tester.scrollUntilVisible(
        find.text('诊断与本地日志'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('诊断与本地日志'), findsOneWidget);

      AppLog.instance.setDiagnosticsEnabled(false);
      await tester.pumpAndSettle();
      expect(find.text('诊断与本地日志'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('v0.1.5 VPN update fallback, secondary swipe & Stitch Bento widgets', () {
    test('prefers higher semver over fast stale CDN and falls back to Android native HTTP on VPN handshake error', () async {
      expect(
        AppUpdateService.manifestSources.any(
          (s) => s.url.contains('raw.githubusercontent.com'),
        ),
        isTrue,
      );
      expect(
        AppUpdateService.manifestSources.any(
          (s) => s.url.contains('gcore.jsdelivr.net'),
        ),
        isFalse,
      );

      // 场景 1：CDN 抢先返回旧版 v0.1.2，直连源稍后返回 v0.1.5 -> 应择优返回 v0.1.5
      final Dio staleRaceDio = Dio();
      staleRaceDio.httpClientAdapter = _FakeUpdateAdapter((
        RequestOptions opts,
      ) async {
        final String u = opts.uri.toString();
        if (u.contains('cdn.jsdelivr.net')) {
          return ResponseBody.fromString(
            jsonEncode(<String, Object?>{
              'tag': 'v0.1.2',
              'name': 'AHPU Next v0.1.2',
              'apkUrl': 'https://example.com/old.apk',
            }),
            200,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 120));
        return ResponseBody.fromString(
          jsonEncode(<String, Object?>{
            'tag': 'v0.1.5',
            'name': 'AHPU Next v0.1.5',
            'apkUrl': 'https://example.com/new.apk',
          }),
          200,
        );
      });

      final AppUpdateService quorumSvc = AppUpdateService(
        dio: staleRaceDio,
        cache: HotCache.inMemory(),
        versionProvider: () async => '0.1.4',
        manifestTimeout: const Duration(seconds: 3),
        nativeHttpGet: (_, {headers = const <String, String>{}, timeout = const Duration(seconds: 4)}) async => null,
      );
      final UpdateCheckResult quorumRes = await quorumSvc.checkLatest(
        overrideManifestSources: const <({String label, String url})>[
          (
            label: 'jsDelivr',
            url: 'https://cdn.jsdelivr.net/gh/test/repo@release-meta/latest.json',
          ),
          (
            label: 'GitHub Raw',
            url: 'https://raw.githubusercontent.com/test/repo/release-meta/latest.json',
          ),
        ],
      );
      expect(quorumRes.isNewer, isTrue);
      expect(quorumRes.release?.tag, 'v0.1.5');

      // 场景 1b（跨版本跳升防截胡）：当前 v0.1.10，CDN 15ms 返回旧缓存 v0.1.11（> 当前版本），
      // 权威源 550ms 返回真正最新版 v0.1.12 -> 严禁 CDN 在 350ms 截胡，必须一步直达 v0.1.12
      final Dio skipVersionDio = Dio();
      skipVersionDio.httpClientAdapter = _FakeUpdateAdapter((
        RequestOptions opts,
      ) async {
        final String u = opts.uri.toString();
        if (u.contains('cdn.jsdelivr.net')) {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          return ResponseBody.fromString(
            jsonEncode(<String, Object?>{
              'tag': 'v0.1.11',
              'name': 'AHPU Next v0.1.11',
              'apkUrl':
                  'https://github.com/goesblank/AHPU_NEXT/releases/download/v0.1.11/app-release.apk',
            }),
            200,
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 550));
        return ResponseBody.fromString(
          jsonEncode(<String, Object?>{
            'tag': 'v0.1.12',
            'name': 'AHPU Next v0.1.12',
            'apkUrl':
                'https://github.com/goesblank/AHPU_NEXT/releases/download/v0.1.12/app-release.apk',
          }),
          200,
        );
      });
      final AppUpdateService skipSvc = AppUpdateService(
        dio: skipVersionDio,
        cache: HotCache.inMemory(),
        versionProvider: () async => '0.1.10',
        manifestTimeout: const Duration(seconds: 4),
        nativeHttpGet: (_, {headers = const <String, String>{}, timeout = const Duration(seconds: 4)}) async => null,
      );
      final UpdateCheckResult skipRes = await skipSvc.checkLatest(
        overrideManifestSources: const <({String label, String url})>[
          (
            label: 'jsDelivr',
            url: 'https://cdn.jsdelivr.net/gh/test/repo@release-meta/latest.json',
          ),
          (
            label: 'GitHub Raw',
            url: 'https://raw.githubusercontent.com/test/repo/release-meta/latest.json',
          ),
        ],
      );
      expect(skipRes.isNewer, isTrue);
      expect(skipRes.release?.tag, 'v0.1.12');

      // 场景 2：开 VPN 导致 Dart 层全部抛出 HandshakeException -> 自动切 Android 原生通道检出新版
      final Dio brokenVpnDio = Dio();
      brokenVpnDio.httpClientAdapter = _FakeUpdateAdapter((
        RequestOptions opts,
      ) async {
        throw const HandshakeException(
          'Connection terminated during handshake',
        );
      });
      final AppUpdateService vpnFallbackSvc = AppUpdateService(
        dio: brokenVpnDio,
        cache: HotCache.inMemory(),
        versionProvider: () async => '0.1.4',
        manifestTimeout: const Duration(milliseconds: 600),
        nativeHttpGet: (
          String url, {
          Map<String, String> headers = const <String, String>{},
          Duration timeout = const Duration(seconds: 4),
        }) async {
          if (url.contains('raw.githubusercontent.com')) {
            return NativeHttpResponse(
              statusCode: 200,
              body: jsonEncode(<String, Object?>{
                'tag': 'v0.1.5',
                'name': 'AHPU Next v0.1.5',
                'apkUrl': 'https://github.com/goesblank/AHPU_NEXT/releases/download/v0.1.5/app-release.apk',
              }),
            );
          }
          return const NativeHttpResponse(statusCode: 502, body: '');
        },
      );
      final UpdateCheckResult vpnRes = await vpnFallbackSvc.checkLatest(
        overrideManifestSources: const <({String label, String url})>[
          (
            label: 'GitHub Raw',
            url: 'https://raw.githubusercontent.com/goesblank/AHPU_NEXT/release-meta/latest.json',
          ),
        ],
      );
      expect(vpnRes.errorMessage, isNull);
      expect(vpnRes.isNewer, isTrue);
      expect(vpnRes.release?.tag, 'v0.1.5');
      expect(vpnRes.release?.sourceLabel, contains('系统通道'));
    });

    test('persists extended Bento widget settings and builds enriched sync payload', () async {
      final HotCache cache = HotCache.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: SecureVault.inMemory());
      final TimetableController ttCtrl = TimetableController(
        auth: auth,
        cache: cache,
      );
      final WeatherController weatherCtrl = WeatherController(cache: cache);

      final TimetableSettings custom = ttCtrl.settings.copyWith(
        widgetLayoutMode: TimetableSettings.layoutDualColumn,
        widgetCompactStyle: TimetableSettings.compactDualStack,
        widgetWeekStyle: TimetableSettings.weekColorGrid,
        widgetThemeMode: TimetableSettings.themeDark,
        widgetOpacity: 0.72,
        widgetSyncPalette: true,
        widgetShowWeather: false,
        showTomorrowOnHome: false,
        paletteIndex: 1,
      );
      await ttCtrl.updateSettings(custom);

      final TimetableSettings restored = TimetableSettings.fromJson(
        ttCtrl.settings.toJson(),
      );
      expect(restored.widgetLayoutMode, TimetableSettings.layoutDualColumn);
      expect(restored.widgetDualColumn, isTrue);
      expect(restored.widgetCompactStyle, TimetableSettings.compactDualStack);
      expect(restored.widgetWeekStyle, TimetableSettings.weekColorGrid);
      expect(restored.widgetThemeMode, TimetableSettings.themeDark);
      expect(restored.widgetOpacity, closeTo(0.72, 0.001));
      expect(restored.widgetShowWeather, isFalse);
      expect(restored.showTomorrowOnHome, isFalse);

      final Map<String, dynamic> payload = buildWidgetSyncPayload(
        timetable: ttCtrl,
        weather: weatherCtrl,
        themeConfig: const PrismThemeConfig(),
        now: DateTime(2026, 12, 18, 9, 0),
      );
      final Map<String, dynamic> prefs =
          payload['prefs'] as Map<String, dynamic>;
      expect(prefs['layoutMode'], TimetableSettings.layoutDualColumn);
      expect(prefs['dualColumn'], isTrue);
      expect(prefs['compactStyle'], TimetableSettings.compactDualStack);
      expect(prefs['weekStyle'], TimetableSettings.weekColorGrid);
      expect(prefs['themeMode'], TimetableSettings.themeDark);
      expect(prefs['opacity'], closeTo(0.72, 0.001));
      expect(prefs['showTomorrow'], isFalse);
      expect(prefs['showWeather'], isFalse);
      expect((payload['paletteArgbs'] as List<dynamic>).length, 8);
      expect(payload['todayShortTitle'], '12月18日 周五');
      expect(payload['todayCompactDate'], '12.18');
      expect((payload['weather'] as Map<String, dynamic>)['enabled'], isFalse);
    });

    testWidgets('secondary pages support horizontal swipe and Android Cupertino slide-back', (
      WidgetTester tester,
    ) async {
      final ThemeData lightTheme = PrismTheme.build(
        brightness: Brightness.light,
      );
      expect(
        lightTheme.pageTransitionsTheme.builders[TargetPlatform.android],
        isA<CupertinoPageTransitionsBuilder>(),
      );

      // 校历页左右滑动切换「校历总览 <-> 作息表」
      await tester.pumpWidget(
        MaterialApp(theme: lightTheme, home: const CalendarPage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('周次'), findsOneWidget);
      await tester.fling(
        find.byType(PageView),
        const Offset(-280, 0),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('上午作息'), findsOneWidget);

      // 公告页左右滑动切换「全部 -> 教务处」
      final BulletinController bCtrl = BulletinController(
        cache: HotCache.inMemory(),
      );
      await tester.pumpWidget(
        MaterialApp(theme: lightTheme, home: BulletinPage(controller: bCtrl)),
      );
      await tester.pump();
      await tester.fling(
        find.byType(PageView),
        const Offset(-280, 0),
        1000,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 桌面小组件工坊页：支持左右滑动切尺寸 + 切换「今明双栏 / 极简清单 / 焦点时间轴」无溢出
      final HotCache cache = HotCache.inMemory();
      final TimetableController ttCtrl = TimetableController(
        auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
        cache: cache,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: lightTheme,
          home: TimetableWidgetSettingsPage(controller: ttCtrl),
        ),
      );
      await tester.pumpAndSettle();
      await tester.fling(
        find.byType(PageView),
        const Offset(-240, 0),
        900,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('今明双栏'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('今明双栏'));
      await tester.pumpAndSettle();
      expect(ttCtrl.settings.widgetLayoutMode, TimetableSettings.layoutDualColumn);
      expect(ttCtrl.settings.widgetDualColumn, isTrue);

      await tester.tap(find.text('极简清单'));
      await tester.pumpAndSettle();
      expect(ttCtrl.settings.widgetLayoutMode, TimetableSettings.layoutAgendaList);
      expect(tester.takeException(), isNull);
    });
  });

  group('v0.1.6 VPN native download fallback, live schedule tracker & Stitch academic/scores sync', () {
    test('falls back to Android nativeDownloadFile and enforces SHA-256 when Dart download fails under VPN', () async {
      final Directory tmpDir = await Directory.systemTemp.createTemp(
        'ahpu_native_dl_test_',
      );
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final Uint8List validApkBytes = Uint8List.fromList(<int>[
        0x50,
        0x4B,
        0x03,
        0x04,
        ...List<int>.filled(256, 0x33),
      ]);
      final File seed = File('${tmpDir.path}/seed_native.apk')
        ..writeAsBytesSync(validApkBytes);
      final String expectedSha = await AppUpdateService.computeFileSha256(seed);

      final Dio brokenDio = Dio()
        ..httpClientAdapter = _FakeUpdateAdapter((RequestOptions _) async {
          throw const HandshakeException(
            'Connection terminated during handshake',
          );
        });

      int nativeCalls = 0;
      final AppUpdateService svc = AppUpdateService(
        dio: brokenDio,
        cache: HotCache.inMemory(),
        tempDirProvider: () async => tmpDir,
        nativeDownloadFile: (
          String url,
          String savePath, {
          Map<String, String> headers = const <String, String>{},
          Duration timeout = const Duration(minutes: 2),
        }) async {
          nativeCalls++;
          await File(savePath).writeAsBytes(validApkBytes, flush: true);
          return NativeDownloadResult(
            ok: true,
            bytes: validApkBytes.length,
            route: 'direct',
          );
        },
      );

      final AppReleaseInfo rel = AppReleaseInfo(
        tag: 'v0.1.6',
        name: 'AHPU Next v0.1.6',
        body: '- VPN 原生下载兜底',
        htmlUrl: 'https://github.com/goesblank/AHPU_NEXT/releases/tag/v0.1.6',
        apkUrl:
            'https://github.com/goesblank/AHPU_NEXT/releases/download/v0.1.6/app-release.apk',
        sha256: expectedSha,
        mirrors: const <String>['https://mirror.example/'],
      );

      final String savedPath = await svc.downloadAndVerifyApk(rel);
      expect(nativeCalls, 1);
      expect(File(savedPath).existsSync(), isTrue);
      expect(
        await AppUpdateService.computeFileSha256(File(savedPath)),
        expectedSha,
      );
      expect(
        AppUpdateService.manifestSources.any(
          (s) => s.url.contains('ghproxy.net'),
        ),
        isTrue,
      );
    });

    test('computes AhpuCalendar live schedule phases accurately across the day', () {
      final AhpuScheduleLiveStatus inClass = AhpuCalendar.liveScheduleStatusAt(
        DateTime(2026, 12, 18, 10, 10),
      );
      expect(inClass.phase, AhpuBellPhase.inClass);
      expect(inClass.currentPeriod?.node, 3);
      expect(inClass.nextPeriod?.node, 4);
      expect(inClass.segmentProgress, closeTo(15 / 45, 0.01));

      final AhpuScheduleLiveStatus bigBreak = AhpuCalendar.liveScheduleStatusAt(
        DateTime(2026, 12, 18, 9, 45),
      );
      expect(bigBreak.phase, AhpuBellPhase.inBreak);
      expect(bigBreak.title, '上午大课间');
      expect(bigBreak.afterPeriodNode, 2);
      expect(bigBreak.nextPeriod?.node, 3);

      final AhpuScheduleLiveStatus lunch = AhpuCalendar.liveScheduleStatusAt(
        DateTime(2026, 12, 18, 13, 0),
      );
      expect(lunch.phase, AhpuBellPhase.inBreak);
      expect(lunch.title, '午休时间');
      expect(lunch.afterPeriodNode, 5);
      expect(lunch.activePrepSection, '下午');

      final AhpuScheduleLiveStatus prep = AhpuCalendar.liveScheduleStatusAt(
        DateTime(2026, 12, 18, 14, 24),
      );
      expect(prep.phase, AhpuBellPhase.prepBell);
      expect(prep.activePrepSection, '下午');
      expect(prep.nextPeriod?.node, 6);

      final AhpuScheduleLiveStatus ended = AhpuCalendar.liveScheduleStatusAt(
        DateTime(2026, 12, 18, 22, 0),
      );
      expect(ended.phase, AhpuBellPhase.afterDay);
      expect(ended.dayProgress, 1.0);
    });

    testWidgets('CalendarPage schedule tab displays live period progress and break timeline', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.light),
          home: CalendarPage(
            nowProvider: () => DateTime(2026, 12, 18, 9, 45),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('作息表'));
      await tester.pumpAndSettle();

      expect(find.text('上午大课间'), findsOneWidget);
      expect(find.text('09:45'), findsWidgets);
      expect(find.text('下一节'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AcademicPage and ScoresPage render Stitch Bento layouts and sync horizontal semester rail on swipe', (
      WidgetTester tester,
    ) async {
      final HotCache cache = HotCache.inMemory();
      final AcademicSnapshot snap = AcademicSnapshot(
        overallGpa: '3.74',
        weightedAvg: '88.64',
        arithmeticAvg: '87.92',
        requiredCredits: '168',
        earnedCredits: '105',
        gradedCredits: '98.5',
        courseCount: 4,
        passedCount: 4,
        termStats: const <TermAcademicStats>[
          TermAcademicStats(
            term: '2026-2027-1',
            gpa: '3.88',
            weightedAvg: '90.2',
            arithmeticAvg: '89.5',
            courseCount: 2,
            passedCount: 2,
            credits: '7.5',
          ),
          TermAcademicStats(
            term: '2025-2026-2',
            gpa: '3.62',
            weightedAvg: '87.1',
            arithmeticAvg: '86.4',
            courseCount: 2,
            passedCount: 2,
            credits: '6.5',
          ),
          TermAcademicStats(
            term: '2025-2026-1',
            gpa: '3.55',
            weightedAvg: '85.8',
            arithmeticAvg: '85.0',
            courseCount: 0,
            passedCount: 0,
            credits: '20',
          ),
          TermAcademicStats(
            term: '2024-2025-2',
            gpa: '3.48',
            weightedAvg: '84.9',
            arithmeticAvg: '84.2',
            courseCount: 0,
            passedCount: 0,
            credits: '19',
          ),
        ],
        scores: const <ScoreRecord>[
          ScoreRecord(
            term: '2026-2027-1',
            courseName: '数据结构与算法',
            courseCode: 'CS201',
            score: '94',
            credit: '4.0',
            gradePoint: '4.4',
            usualScore: '96',
            finalScore: '93',
            category: '专业必修',
            passed: true,
          ),
          ScoreRecord(
            term: '2026-2027-1',
            courseName: '概率论与数理统计',
            courseCode: 'MA204',
            score: '86',
            credit: '3.5',
            gradePoint: '3.6',
            usualScore: '88',
            finalScore: '85',
            category: '公共必修',
            passed: true,
          ),
          ScoreRecord(
            term: '2025-2026-2',
            courseName: '大学物理 A',
            courseCode: 'PH102',
            score: '91',
            credit: '4.0',
            gradePoint: '4.1',
            usualScore: '90',
            finalScore: '92',
            category: '公共必修',
            passed: true,
          ),
          ScoreRecord(
            term: '2025-2026-2',
            courseName: '工程伦理',
            courseCode: 'GE110',
            score: '82',
            credit: '2.5',
            gradePoint: '3.2',
            category: '通识选修',
            passed: true,
          ),
        ],
        fetchedAt: DateTime(2026, 12, 18),
        hasGradeDetails: true,
      );
      await cache.put('academic', 'snapshot', snap.toJson());
      final AcademicController ctrl = AcademicController(
        auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
        cache: cache,
      )..hydrateSync();

      final ThemeData lightTheme = PrismTheme.build(
        brightness: Brightness.light,
      );

      // 1) AcademicPage: 验证 4 大 Bento 模块与左右滑动联动切期
      await tester.pumpWidget(
        MaterialApp(theme: lightTheme, home: AcademicPage(controller: ctrl)),
      );
      await tester.pumpAndSettle();
      expect(find.text('总绩点 (GPA)'), findsOneWidget);
      expect(find.text('各学期绩点趋势'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('高分课程亮点'),
        220,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('全学期成绩档位分布'), findsOneWidget);
      expect(find.text('高分课程亮点'), findsOneWidget);

      await tester.fling(
        find.byType(PageView),
        const Offset(-300, 0),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('2026-2027-1 绩点'), findsOneWidget);
      expect(find.text('较上期 +0.26'), findsOneWidget);

      // 2) ScoresPage: 验证搜索筛选、排序、详情弹层与左右滑动切期
      await tester.pumpWidget(
        MaterialApp(theme: lightTheme, home: ScoresPage(controller: ctrl)),
      );
      await tester.pumpAndSettle();
      expect(find.text('2026-2027-1 课程成绩'), findsOneWidget);
      expect(find.text('数据结构与算法'), findsOneWidget);
      expect(find.text('概率论与数理统计'), findsOneWidget);

      await tester.tap(find.text('90+ 优秀'));
      await tester.pumpAndSettle();
      expect(find.text('数据结构与算法'), findsOneWidget);
      expect(find.text('概率论与数理统计'), findsNothing);

      // 取消筛选后左滑切至 2025-2026-2
      await tester.tap(find.text('90+ 优秀'));
      await tester.pumpAndSettle();
      await tester.fling(
        find.byType(PageView),
        const Offset(-300, 0),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('2025-2026-2 课程成绩'), findsOneWidget);
      expect(find.text('大学物理 A'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('v0.1.7 OSS compliance, Bell Hub & Full Exam Linkage', () {
    test('ScheduleEngine activates tomorrow view & weather window for tomorrow exam without classes', () {
      final DateTime now = DateTime(2026, 12, 18, 21, 0); // 周五晚，今日无课，明日周六有考试
      final ExamItem satExam = ExamItem(
        id: 'exam_sat_1',
        courseName: '计算机网络',
        date: DateTime(2026, 12, 19),
        timeRange: '09:00-11:00',
        room: '5J201',
        seat: '18',
        batchName: '期末考试',
      );
      final HomeSchedulePlan plan = TimetableScheduleEngine.buildPlanFromLookup(
        now: now,
        classesForDate: (_) => const <ScheduledClass>[],
        exams: <ExamItem>[satExam],
      );

      expect(plan.showingTomorrow, isTrue);
      expect(plan.tomorrowExams.length, 1);
      expect(plan.tomorrowExams.first.exam.courseName, '计算机网络');
      expect(plan.nextUpcomingExam?.id, 'exam_sat_1');
      expect(plan.isTomorrowWeekendNoClass, isFalse);
      expect(plan.nextWeatherWindow, isNotNull);
      expect(plan.nextWeatherWindow!.start, DateTime(2026, 12, 19, 9, 0));
      expect(plan.weatherWindowIsTomorrow, isTrue);
    });

    test('Widget sync payload, reminder alarms, ICS export & manual exam add/remove all include exams', () async {
      final HotCache cache = HotCache.inMemory();
      final TimetableController tt = TimetableController(
        auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
        cache: cache,
      );
      final DateTime now = DateTime(2026, 12, 18, 10, 0); // 周五
      final ExamItem todayEx = ExamItem(
        id: 'exam_today',
        courseName: '操作系统',
        date: DateTime(2026, 12, 18),
        timeRange: '15:00-17:00',
        room: 'X512(国际工程师学院)',
        seat: '09',
        batchName: '期末考试',
      );
      final ExamItem tmrEx = ExamItem(
        id: 'exam_tmr',
        courseName: '编译原理',
        date: DateTime(2026, 12, 19),
        timeRange: '09:00-11:00',
        room: 'A101',
        seat: '22',
        batchName: '手动添加',
      );
      await tt.addManualExam(todayEx);
      await tt.addManualExam(tmrEx);

      // 1) Widget payload includes todayExams, tomorrowExams, upcomingExams & weekDays[].exams
      final WeatherController weather = WeatherController(cache: cache);
      final Map<String, dynamic> payload = buildWidgetSyncPayload(
        timetable: tt,
        weather: weather,
        themeConfig: const PrismThemeConfig(),
        now: now,
      );
      final List<dynamic> todayExams = payload['todayExams'] as List<dynamic>;
      final List<dynamic> tomorrowExams = payload['tomorrowExams'] as List<dynamic>;
      final List<dynamic> upcomingExams = payload['upcomingExams'] as List<dynamic>;
      final List<dynamic> weekDays = payload['weekDays'] as List<dynamic>;
      expect(todayExams.length, 1);
      expect((todayExams.first as Map<String, dynamic>)['room'], 'X512');
      expect(tomorrowExams.length, 1);
      expect((tomorrowExams.first as Map<String, dynamic>)['courseName'], '编译原理');
      expect(upcomingExams.length, 2);
      final Map<String, dynamic> satDay = weekDays[5] as Map<String, dynamic>;
      expect((satDay['exams'] as List<dynamic>).length, 1);

      // 2) Reminder alarms include pre-exam reminder & next-day exam summary
      await tt.updateSettings(
        tt.settings.copyWith(
          classReminderEnabled: true,
          nextDayReminderEnabled: true,
        ),
      );
      final List<Map<String, dynamic>> alarms = tt.buildReminderAlarms(now: now);
      expect(
        alarms.any((Map<String, dynamic> a) => '${a['title']}'.contains('考试提醒 · 操作系统')),
        isTrue,
      );
      expect(
        alarms.any(
          (Map<String, dynamic> a) =>
              '${a['title']}'.contains('明日考试与课表提醒') &&
              '${a['body']}'.contains('编译原理'),
        ),
        isTrue,
      );

      // 3) ICS export includes exam VEVENT
      final String ics = tt.buildIcsContent();
      expect(ics, contains('SUMMARY:[考试] 操作系统'));
      expect(ics, contains('SUMMARY:[考试] 编译原理'));

      // 4) Remove manual exam cleans snapshot cleanly
      await tt.removeManualExam('exam_tmr');
      expect(tt.snapshot!.exams.length, 1);
      expect(tt.snapshot!.exams.first.id, 'exam_today');
    });

    testWidgets('AboutPage renders GPL-3.0 OSS compliance, disclaimer, privacy and licenses entries', (
      WidgetTester tester,
    ) async {
      final ThemeData lightTheme = PrismTheme.build(brightness: Brightness.light);
      await tester.pumpWidget(
        MaterialApp(theme: lightTheme, home: const AboutPage()),
      );
      await tester.pumpAndSettle();

      expect(find.text('$kAppLicenseName 开源'), findsOneWidget);
      expect(find.text('非学校官方 · 零中转'), findsOneWidget);
      expect(find.text('开源与素材版权声明'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('开源许可与第三方依赖'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('隐私说明'), findsOneWidget);
      expect(find.text('开源许可与第三方依赖'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('HomeTab bell opens dynamic hub with exam countdown & no duplicate weekend copy', (
      WidgetTester tester,
    ) async {
      final HotCache cache = HotCache.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(vault: SecureVault.inMemory());
      final TimetableController tt = TimetableController(auth: auth, cache: cache);
      final DateTime now = DateTime.now();
      final DateTime soon = DateTime(now.year, now.month, now.day).add(
        const Duration(days: 2),
      );
      await tt.addManualExam(
        ExamItem(
          id: 'exam_bell_1',
          courseName: '信号与系统',
          date: soon,
          timeRange: '14:00-16:00',
          room: '4J102',
          seat: '12',
          batchName: '期末考试',
        ),
      );
      final WeatherController weather = WeatherController(cache: cache);
      final ElectricityController elec = ElectricityController(cache: cache);
      final BulletinController bulletin = BulletinController(cache: cache);

      final ThemeData lightTheme = PrismTheme.build(brightness: Brightness.light);
      await tester.pumpWidget(
        MaterialApp(
          theme: lightTheme,
          home: Scaffold(
            body: HomeTab(
              weatherController: weather,
              electricityController: elec,
              timetableController: tt,
              bulletinController: bulletin,
              authEngine: auth,
              useFloatingDock: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 周末无课不会出现两行重复文本
      expect(
        find.text('周末无课，好好休息').evaluate().length,
        lessThanOrEqualTo(1),
      );

      // 点击铃铛弹出动态速报中心
      await tester.tap(find.byTooltip('应用动态与校园速报'));
      await tester.pumpAndSettle();
      expect(find.text('应用动态与校园速报'), findsOneWidget);
      expect(find.textContaining('信号与系统'), findsWidgets);
      expect(find.textContaining(kAppLicenseName), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ExamsPage shows countdown Bento & detail sheet with manual delete', (
      WidgetTester tester,
    ) async {
      final HotCache cache = HotCache.inMemory();
      final TimetableController tt = TimetableController(
        auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
        cache: cache,
      );
      final DateTime now = DateTime.now();
      final DateTime target = DateTime(now.year, now.month, now.day).add(
        const Duration(days: 3),
      );
      await tt.addManualExam(
        ExamItem(
          id: 'exam_manual_del',
          courseName: '自动控制原理',
          date: target,
          timeRange: '09:00-11:00',
          room: '3J205',
          seat: '07',
          batchName: '手动添加',
        ),
      );

      final ThemeData lightTheme = PrismTheme.build(brightness: Brightness.light);
      await tester.pumpWidget(
        MaterialApp(theme: lightTheme, home: ExamsPage(controller: tt)),
      );
      await tester.pumpAndSettle();

      expect(find.text('距最近一场考试'), findsOneWidget);
      expect(find.text('自动控制原理'), findsWidgets);

      await tester.tap(find.text('自动控制原理').last);
      await tester.pumpAndSettle();
      expect(find.text('删除考试'), findsOneWidget);

      await tester.tap(find.text('删除考试'));
      await tester.pumpAndSettle();
      expect(tt.snapshot!.exams, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CalendarPage marks exam date on grid and displays exam details when selected', (
      WidgetTester tester,
    ) async {
      final DateTime fixedToday = DateTime(2026, 12, 18, 10, 0);
      final ThemeData lightTheme = PrismTheme.build(brightness: Brightness.light);
      await tester.pumpWidget(
        MaterialApp(
          theme: lightTheme,
          home: CalendarPage(
            nowProvider: () => fixedToday,
            exams: <CalendarExamItem>[
              CalendarExamItem(
                id: 'cal_ex_1',
                courseName: '数字信号处理',
                date: DateTime(2026, 12, 18),
                timeRange: '14:30-16:30',
                room: '5J301',
                seat: '21',
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('当日 1 场考试'), findsOneWidget);
      expect(find.text('数字信号处理'), findsOneWidget);
      expect(find.text('14:30-16:30 · 5J301 · 21号座'), findsOneWidget);
      expect(find.text('考'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ScoresPage five-tier Chinese grade badge shows 等级制 instead of repeating 优秀', (
      WidgetTester tester,
    ) async {
      final HotCache cache = HotCache.inMemory();
      final AcademicSnapshot snap = AcademicSnapshot(
        overallGpa: '4.00',
        weightedAvg: '95.00',
        arithmeticAvg: '95.00',
        earnedCredits: '1',
        requiredCredits: '171',
        gradedCredits: '1',
        courseCount: 1,
        passedCount: 1,
        termStats: const <TermAcademicStats>[
          TermAcademicStats(
            term: '2026-2027-1',
            gpa: '4.00',
            weightedAvg: '95.00',
            arithmeticAvg: '95.00',
            credits: '1',
            courseCount: 1,
            passedCount: 1,
          ),
        ],
        scores: const <ScoreRecord>[
          ScoreRecord(
            term: '2026-2027-1',
            courseName: '美育实践—第二课堂（认定）',
            courseCode: '47310010',
            score: '优秀',
            credit: '1',
            gradePoint: '4',
            finalScore: '优秀',
            category: '通识选修课',
            passed: true,
          ),
        ],
        fetchedAt: DateTime(2026, 12, 18),
        hasGradeDetails: true,
      );
      await cache.put('academic', 'snapshot', snap.toJson());
      final AcademicController ctrl = AcademicController(
        auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
        cache: cache,
      )..hydrateSync();

      final ThemeData lightTheme = PrismTheme.build(brightness: Brightness.light);
      await tester.pumpWidget(
        MaterialApp(theme: lightTheme, home: ScoresPage(controller: ctrl)),
      );
      await tester.pumpAndSettle();

      expect(find.text('优秀'), findsOneWidget);
      expect(find.text('等级制'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('v0.1.8 课表实况通知与低电费联动', () {
    test('TimetableSettings persists live update and custom electricity threshold fields with clamping', () {
      const TimetableSettings defaults = TimetableSettings();
      expect(defaults.liveUpdatesEnabled, isFalse);
      expect(defaults.liveUpdatesLeadMinutes, 20);
      expect(defaults.liveUpdatesShowExam, isTrue);
      expect(defaults.liveElectricityEnabled, isTrue);
      expect(defaults.liveElectricityThresholdYuan, 20.0);
      expect(defaults.liveUpdatesSummaryLabel, contains('未开启'));

      final TimetableSettings updated = defaults.copyWith(
        liveUpdatesEnabled: true,
        liveUpdatesLeadMinutes: 15,
        liveUpdatesShowExam: true,
        liveElectricityEnabled: true,
        liveElectricityThresholdYuan: 25.5,
      );
      final TimetableSettings restored = TimetableSettings.fromJson(
        updated.toJson(),
      );
      expect(restored.liveUpdatesEnabled, isTrue);
      expect(restored.liveUpdatesLeadMinutes, 15);
      expect(restored.liveElectricityEnabled, isTrue);
      expect(restored.liveElectricityThresholdYuan, 25.5);
      expect(restored.liveElectricityThresholdLabel, '25.5');
      expect(restored.liveUpdatesSummaryLabel, contains('电费 <25.5 元'));

      final TimetableSettings clamped = defaults.copyWith(
        liveUpdatesLeadMinutes: 999,
        liveElectricityThresholdYuan: 9999,
      );
      expect(clamped.liveUpdatesLeadMinutes, 60);
      expect(clamped.liveElectricityThresholdYuan, 500.0);
    });

    test('buildWidgetSyncPayload forwards live update prefs and electricity balance snapshot', () async {
      final HotCache cache = HotCache.inMemory();
      final TimetableController tt = TimetableController(
        auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
        cache: cache,
      );
      await tt.updateSettings(
        tt.settings.copyWith(
          liveUpdatesEnabled: true,
          liveUpdatesLeadMinutes: 10,
          liveElectricityEnabled: true,
          liveElectricityThresholdYuan: 30.0,
        ),
      );
      const ElecRoom room = ElecRoom(
        campus: AhpuDormCatalog.defaultCampus,
        building: ElecOption(name: '梦溪7-1栋', value: '65'),
        roomNo: '302',
      );
      await cache.put('electricity', 'room', room.toJson());
      await cache.put('electricity', 'history', <Map<String, dynamic>>[
        ElecRecord(
          balanceYuan: 11.21,
          recordedAt: DateTime(2026, 12, 20, 14, 0),
        ).toJson(),
      ]);
      final ElectricityController elec = ElectricityController(cache: cache)
        ..hydrateSync();
      final WeatherController weather = WeatherController(cache: cache);

      final Map<String, dynamic> payload = buildWidgetSyncPayload(
        timetable: tt,
        weather: weather,
        themeConfig: const PrismThemeConfig(),
        electricity: elec,
        now: DateTime(2026, 12, 20, 15, 0),
      );
      final Map<String, dynamic> prefs =
          payload['prefs'] as Map<String, dynamic>;
      expect(prefs['liveUpdatesEnabled'], isTrue);
      expect(prefs['liveUpdatesLeadMinutes'], 10);
      expect(prefs['liveUpdatesShowExam'], isTrue);
      expect(prefs['liveElectricityEnabled'], isTrue);
      expect(prefs['liveElectricityThresholdYuan'], 30.0);

      final Map<String, dynamic> elecMap =
          payload['electricity'] as Map<String, dynamic>;
      expect(elecMap['hasData'], isTrue);
      expect(elecMap['balanceYuan'], 11.21);
      expect(elecMap['buildingName'], '梦溪7-1栋');
    });

    test('NativeBridge live update methods degrade gracefully without platform channel', () async {
      final LiveUpdateCapability cap =
          await NativeBridge.instance.getLiveUpdateCapability();
      expect(cap.supportsPromoted, isFalse);
      expect(cap.canPostPromoted, isFalse);
      expect(await NativeBridge.instance.consumePendingRoute(), isNull);
      expect(
        await NativeBridge.instance.previewLiveUpdate(
          scenario: 'low_electricity',
        ),
        isFalse,
      );
    });

    testWidgets('TimetableLiveUpdateSettingsPage switches 5 preview scenarios and saves custom threshold at 320dp', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final TimetableController tt = TimetableController(
        auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
        cache: HotCache.inMemory(),
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 720),
            textScaler: TextScaler.linear(1.2),
          ),
          child: MaterialApp(
            theme: PrismTheme.build(brightness: Brightness.light),
            home: TimetableLiveUpdateSettingsPage(
              controller: tt,
              electricityBalanceYuan: 11.21,
              electricityBuildingName: '梦溪7-1栋',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('课表实况通知'), findsOneWidget);
      expect(find.text('2教305'), findsOneWidget);
      expect(find.text('2教305 · 高等数学 A'), findsOneWidget);
      expect(find.text('收起本次'), findsOneWidget);
      expect(find.text('发送 30 秒实况预览'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);

      await tester.tap(find.text('低电费'));
      await tester.pumpAndSettle();
      expect(find.text('电11元'), findsOneWidget);
      expect(find.text('宿舍电费剩 11.21 元'), findsOneWidget);

      // 滚动到自定义低电费阈值芯片并保存自定义值 25.5
      await tester.scrollUntilVisible(
        find.text('自定义'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('自定义'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '25.5');
      await tester.tap(find.text('保存阈值'));
      await tester.pumpAndSettle();

      expect(tt.settings.liveElectricityThresholdYuan, 25.5);
      expect(find.text('自定义 (25.5 元)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('v0.1.9 第二课堂 Stitch 三页与活动卡片回归', () {
    test('formatCompactSecondClassTime strips noisy seconds and midnight placeholders', () {
      expect(formatCompactSecondClassTime('2026-12-23 09:45:00'), '12-23 09:45');
      expect(formatCompactSecondClassTime('2026-12-19 00:00:00'), '12-19');
      expect(
        formatCompactSecondClassTime('2026-10-20 14:30:00', dateOnly: true),
        '10-20',
      );
    });

    testWidgets('SecondClassActivityCard deduplicates enrollment badge in Mine tab', (
      WidgetTester tester,
    ) async {
      const SecondClassActivity act = SecondClassActivity(
        id: 'act_mine_1',
        title: '2026年秋季消防疏散演练',
        categoryName: '体育',
        startTime: '2026-11-25 14:00:00',
        location: '新校区图文中心一楼服务大厅',
        organizer: '人工智能与机器人学院',
        hoursText: '4.0',
        isEnrolled: true,
        enrolStatusText: '报名已通过',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: SecondClassActivityCard(
              activity: act,
              pinned: false,
              isMineTab: true,
              onTap: () {},
              onTogglePin: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('报名已通过'), findsOneWidget);
      expect(find.text('11-25 14:00'), findsOneWidget);
      expect(find.textContaining(':00:00'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('SecondClassPage renders all 3 redesigned tabs without overflow at 320dp + 1.2x', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final HotCache cache = HotCache.inMemory();
      final SecondClassOverview ov = SecondClassOverview(
        profile: const SecondClassProfile(
          major: '计算机科学与技术',
          className: '计算机241',
          enrollmentYear: 2024,
          orgs: <SecondClassOrg>[
            SecondClassOrg(id: 'org_1', name: '校学生会', category: '校级组织'),
          ],
        ),
        items: const <SecondClassCreditItem>[
          SecondClassCreditItem(
            title: '校园健康夜跑打卡活动',
            categoryName: '体育',
            hours: 4,
            date: '2026-10-20 00:00:00',
            term: '2026-2027-1',
            organizer: '一站式学生社区',
          ),
          SecondClassCreditItem(
            title: '全国大学英语四级考试',
            categoryName: '智育',
            hours: 20,
            developmentHours: 20,
            date: '2026-09-06 00:00:00',
            term: '2025-2026-2',
            organizer: '教育部',
          ),
        ],
        notices: const <SecondClassNotice>[
          SecondClassNotice(
            id: 'n1',
            title: '关于第二课堂学分认定的系统通知',
            sender: '校团委',
            time: '2026-12-10 09:00:00',
          ),
        ],
        pendingApprovals: 1,
        stageWarnings: const <SecondClassStageWarning>[
          SecondClassStageWarning(
            startTerm: 5,
            endTerm: 6,
            baseHours: 7,
            devHours: 0,
            totalHours: 7,
            targetHours: 32,
            qualified: false,
            ruleName: '大三学年要求',
          ),
        ],
        fetchedAt: DateTime(2026, 12, 20),
      );
      await cache.put('second_class', 'overview', ov.toJson());

      final SecondClassController ctrl = SecondClassController(
        auth: AhpuAuthEngine(vault: SecureVault.inMemory()),
        cache: cache,
      )..hydrateSync();

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 720),
            textScaler: TextScaler.linear(1.2),
          ),
          child: MaterialApp(
            theme: PrismTheme.build(brightness: Brightness.light),
            home: SecondClassPage(controller: ctrl),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tab 1: 学分总览（含滚动校验底部学时明细分组卡无溢出）
      expect(find.text('第二课堂'), findsOneWidget);
      expect(find.text('五育分项'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('学时明细（2）'),
        260,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('学时明细（2）'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 切换至 Tab 2: 活动广场
      await tester.tap(find.text('活动广场'));
      await tester.pumpAndSettle();
      expect(find.text('最新活动'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 切换至 Tab 3: 我的活动
      await tester.tap(find.text('我的活动'));
      await tester.pumpAndSettle();
      expect(find.text('个人活动'), findsOneWidget);
      expect(find.text('课表轻量显示二课活动'), findsOneWidget);
      expect(find.text('去活动广场'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('matchesKeyword, sortActivitiesByNewest & data audit fixes behave accurately', () {
      const SecondClassActivity old2024 = SecondClassActivity(
        id: 'old_2024',
        title: '软件247班主题班会',
        organizer: '软件247',
        startTime: '2024-11-10 18:30:00',
        endTime: '2024-11-10 20:00:00',
        statusCode: 8,
      );
      const SecondClassActivity new2026ByOrg = SecondClassActivity(
        id: 'new_2026',
        title: '冬至主题团日活动',
        organizer: '软件247',
        audience: '内部成员',
        startTime: '2026-12-23 15:00:00',
        endTime: '2026-12-23 17:00:00',
        statusCode: 5,
      );
      const SecondClassActivity unrelated = SecondClassActivity(
        id: 'other',
        title: '图书馆志愿服务',
        organizer: '青年志愿者协会',
        startTime: '2026-12-24 09:00:00',
      );

      // 1) 主办班级/组织匹配（即使活动标题未含「247」也能检索到）
      expect(old2024.matchesKeyword('247'), isTrue);
      expect(new2026ByOrg.matchesKeyword('247'), isTrue);
      expect(unrelated.matchesKeyword('247'), isFalse);

      // 2) 搜索结果严格按最新时间倒序置顶（2026 排在 2024 前）
      final List<SecondClassActivity> sorted =
          SecondClassController.sortActivitiesByNewest(<SecondClassActivity>[
            old2024,
            new2026ByOrg,
          ]);
      expect(sorted.map((SecondClassActivity a) => a.id).toList(), <String>[
        'new_2026',
        'old_2024',
      ]);

      // 3) 五育匹配防误判（「团学活动/新媒体/集体」不再误归智育/体育，「勤工助学」归劳育）
      expect(FiveEduCategory.match('团学活动'), isNull);
      expect(FiveEduCategory.match('新媒体'), isNull);
      expect(FiveEduCategory.match('集体活动'), isNull);
      expect(FiveEduCategory.match('勤工助学'), FiveEduCategory.lao);
      expect(FiveEduCategory.match('正 德'), FiveEduCategory.de);
      expect(FiveEduCategory.match('壮 体'), FiveEduCategory.ti);

      // 4) statusAt 在报名已截止但活动尚未开始时返回 upcoming 而非 enrolling
      final SecondClassActivity enrolClosed = SecondClassActivity.fromServerJson(
        const <String, dynamic>{
          'acid': 'closed_1',
          'name': '待开展讲座',
          'acstatus': 5,
          'enrolstartdatetime': '2026-12-10 08:00:00',
          'enrolenddatetime': '2026-12-15 18:00:00',
          'startdatetime': '2026-12-25 14:00:00',
          'enddatetime': '2026-12-25 16:00:00',
        },
      );
      expect(
        enrolClosed.statusAt(DateTime(2026, 12, 22, 9, 0)),
        SecondClassActivityStatus.upcoming,
      );

      // 5) 浮点人数/零学时/可报名文案/null show 边界解析
      final SecondClassActivity edge = SecondClassActivity.fromServerJson(
        const <String, dynamic>{
          'acid': 'edge_1',
          'name': '边界活动',
          'bmcount': '12.0',
          'bmrs': '30.0',
          'xfxs': '0.00',
          'canEnroll': '可以报名',
          'show': null,
        },
      );
      expect(edge.enrolledCount, 12);
      expect(edge.capacity, 30);
      expect(edge.hoursText, isEmpty);
      expect(edge.canEnrollMessage, isEmpty);
      expect(edge.serverShowEligible, isNull);

      // 6) parseActivityList 兼容 rows/list/records
      expect(
        SecondClassController.parseActivityList(<String, dynamic>{
          'list': <Map<String, dynamic>>[
            <String, dynamic>{'acid': 'l1', 'name': '列表活动'},
          ],
        }),
        hasLength(1),
      );
      expect(
        SecondClassController.parseActivityList(<String, dynamic>{
          'records': <Map<String, dynamic>>[
            <String, dynamic>{'acid': 'r1', 'name': '记录活动'},
          ],
        }),
        hasLength(1),
      );

      // 7) 大一仅有实时预警规则时 currentYearStageWarning 正确回退
      final SecondClassOverview freshmanOv = SecondClassOverview(
        items: const <SecondClassCreditItem>[],
        stageWarnings: const <SecondClassStageWarning>[
          SecondClassStageWarning(
            baseHours: 10,
            devHours: 0,
            totalHours: 10,
            targetHours: 32,
            qualified: false,
            ruleName: '实时预警',
            ruleType: 3,
          ),
        ],
        fetchedAt: DateTime(2026, 12, 22),
      );
      expect(freshmanOv.currentYearStageWarning, isNotNull);
      expect(freshmanOv.currentYearStageWarning!.isFreshmanRealtimeRule, isTrue);
    });

    testWidgets('SecondClassActivityCard does not prefix + to multi-tier credit badge and displays rejection', (
      WidgetTester tester,
    ) async {
      const SecondClassActivity multiTier = SecondClassActivity(
        id: 'mt_1',
        title: '学科竞赛',
        categoryName: '智育',
        creditTiers: <CreditTierInfo>[
          CreditTierInfo(name: '一等奖', baseHours: 4, developmentHours: 4),
          CreditTierInfo(name: '二等奖', baseHours: 2, developmentHours: 2),
        ],
        enrolStatusText: '报名被拒',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: SecondClassActivityCard(
              activity: multiTier,
              pinned: false,
              isMineTab: true,
              onTap: () {},
              onTogglePin: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 档认定 · 最高 8 学时'), findsOneWidget);
      expect(find.text('+2 档认定 · 最高 8 学时'), findsNothing);
      expect(find.text('报名被拒'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Stage 2 P1: SecondClass sanitization & QQ group sheet', () {
    test('SecondClassCreditItem & WarningConfig sanitize zero/negative/NaN', () {
      final SecondClassCreditItem item = SecondClassCreditItem.fromJson(
        <String, dynamic>{
          'title': '测试负学时条目',
          'score': -5,
          'fzxs': 3,
        },
      );
      expect(item.hours, 0.0);
      expect(item.developmentHours, 0.0);

      final SecondClassCreditItem clamped = SecondClassCreditItem.fromJson(
        <String, dynamic>{
          'title': '发展学时上限钳位',
          'allxs': 2,
          'fzxs': 3,
        },
      );
      expect(clamped.hours, 2.0);
      expect(clamped.developmentHours, 2.0);

      final SecondClassWarningConfig cfg = SecondClassWarningConfig.fromJson(
        <String, dynamic>{
          'totalTarget': double.nan,
          'termTarget': -10,
          'categoryTargets': <String, Object?>{
            'de': double.infinity,
            'zhi': -3,
            'ti': 25,
          },
        },
      );
      expect(cfg.totalTarget, 160.0);
      expect(cfg.termTarget, 32.0);
      expect(cfg.categoryTargets[FiveEduCategory.de], 40.0);
      expect(cfg.categoryTargets[FiveEduCategory.zhi], 40.0);
      expect(cfg.categoryTargets[FiveEduCategory.ti], 25.0);
    });

    testWidgets('showQqGroupSheet renders cleanly at 320dp and copies group number', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: PrismTheme.build(brightness: Brightness.light),
          home: Builder(
            builder: (BuildContext context) {
              return Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => showQqGroupSheet(context),
                    child: const Text('打开群聊'),
                  ),
                ),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('打开群聊'));
      await tester.pumpAndSettle();

      expect(find.text(kQqGroupName), findsOneWidget);
      expect(find.text('群号：$kQqGroupNumber'), findsWidgets);
      expect(find.text('复制群号'), findsOneWidget);
      expect(find.text('打开 QQ 加群'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

class _FakeUpdateAdapter implements HttpClientAdapter {
  _FakeUpdateAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}
