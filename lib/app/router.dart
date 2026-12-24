import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/ahpu_auth_engine.dart';
import '../core/auth/wxsmart_hall.dart';
import '../core/design/prism.dart';
import '../core/net/campus_net.dart';
import '../features/academic/academic_controller.dart';
import '../features/academic/academic_page.dart';
import '../features/academic/gpa_simulator_page.dart';
import '../features/bulletin/bulletin_controller.dart';
import '../features/bulletin/bulletin_page.dart';
import '../features/calendar/calendar_page.dart';
import '../features/campus_map/campus_map_page.dart';
import '../features/electricity/electricity_controller.dart';
import '../features/electricity/electricity_page.dart';
import '../features/library/library_controller.dart';
import '../features/library/library_page.dart';
import '../features/pe_test/pe_test_page.dart';
import '../features/second_class/second_class_controller.dart';
import '../features/second_class/second_class_page.dart';
import '../features/services/campus_webview_page.dart';
import '../features/timetable/timetable_controller.dart';
import '../features/timetable/timetable_models.dart';
import '../features/timetable/timetable_page.dart';
import '../features/timetable/timetable_settings_page.dart';
import '../features/weather/weather_controller.dart';
import 'pages/appearance_page.dart';
import 'pages/diagnostics_page.dart';
import 'pages/info_pages.dart';
import 'pages/portal_bind_page.dart';
import 'shell/app_shell.dart';
import 'tabs/home_tab.dart';
import 'tabs/profile_tab.dart';
import 'tabs/study_tab.dart';

/// 构造 AHPU Next 应用路由表（所有二级页面通过 `context.push` 压栈，保留 Android 预测性返回）。
GoRouter buildAppRouter({
  required PrismThemeController themeController,
  required AhpuAuthEngine authEngine,
  required CampusNetDetector netDetector,
  required WeatherController weatherController,
  required ElectricityController electricityController,
  required TimetableController timetableController,
  required AcademicController academicController,
  required SecondClassController secondClassController,
  required BulletinController bulletinController,
  required LibraryController libraryController,
  bool enableAutoUpdateCheck = false,
}) {
  return GoRouter(
    initialLocation: '/',
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (BuildContext context, GoRouterState state) {
          return ListenableBuilder(
            listenable: themeController,
            builder: (BuildContext context, _) {
              final bool dock = themeController.config.useFloatingDock;
              return AppShell(
                useFloatingDock: dock,
                destinations: const <ShellTabDestination>[
                  ShellTabDestination(
                    id: 'home',
                    label: '首页',
                    icon: Icons.home_outlined,
                    activeIcon: Icons.home_rounded,
                  ),
                  ShellTabDestination(
                    id: 'study',
                    label: '学习',
                    icon: Icons.school_outlined,
                    activeIcon: Icons.school_rounded,
                  ),
                  ShellTabDestination(
                    id: 'profile',
                    label: '我的',
                    icon: Icons.person_outline_rounded,
                    activeIcon: Icons.person_rounded,
                  ),
                ],
                pages: <Widget>[
                  HomeTab(
                    weatherController: weatherController,
                    electricityController: electricityController,
                    timetableController: timetableController,
                    bulletinController: bulletinController,
                    authEngine: authEngine,
                    useFloatingDock: dock,
                    enableAutoUpdateCheck: enableAutoUpdateCheck,
                  ),
                  StudyTab(
                    academicController: academicController,
                    secondClassController: secondClassController,
                    authEngine: authEngine,
                    useFloatingDock: dock,
                  ),
                  ProfileTab(
                    themeController: themeController,
                    authEngine: authEngine,
                    netDetector: netDetector,
                    weatherController: weatherController,
                    timetableController: timetableController,
                  ),
                ],
              );
            },
          );
        },
      ),
      GoRoute(
        path: '/settings/portal',
        builder: (BuildContext context, GoRouterState state) => PortalBindPage(
          authEngine: authEngine,
          initialWebTab: state.uri.queryParameters['web'] == '1',
        ),
      ),
      GoRoute(
        path: '/settings/appearance',
        builder: (BuildContext context, GoRouterState state) => AppearancePage(
          themeController: themeController,
          initialImportPath: state.uri.queryParameters['import'],
        ),
      ),
      GoRoute(
        path: '/settings/diagnostics',
        builder: (BuildContext context, GoRouterState state) =>
            const DiagnosticsPage(),
      ),
      GoRoute(
        path: '/settings/privacy',
        builder: (BuildContext context, GoRouterState state) =>
            const PrivacyPage(),
      ),
      GoRoute(
        path: '/settings/about',
        builder: (BuildContext context, GoRouterState state) =>
            const AboutPage(),
      ),
      GoRoute(
        path: '/settings/live-updates',
        builder: (BuildContext context, GoRouterState state) =>
            ListenableBuilder(
              listenable: electricityController,
              builder: (BuildContext context, _) =>
                  TimetableLiveUpdateSettingsPage(
                    controller: timetableController,
                    electricityBalanceYuan:
                        electricityController.latest?.balanceYuan,
                    electricityBuildingName:
                        electricityController.room?.building.name,
                  ),
            ),
      ),
      // Phase 4 完整原生页面
      GoRoute(
        path: '/apps/timetable',
        builder: (BuildContext context, GoRouterState state) {
          final int? initialWeek = int.tryParse(
            state.uri.queryParameters['week'] ?? '',
          );
          return TimetablePage(
            controller: timetableController,
            initialWeek: initialWeek,
          );
        },
      ),
      GoRoute(
        path: '/apps/exams',
        builder: (_, _) => ExamsPage(controller: timetableController),
      ),
      GoRoute(
        path: '/apps/electricity',
        builder: (_, _) => ElectricityPage(
          controller: electricityController,
          lowBalanceThresholdYuan:
              timetableController.settings.liveElectricityThresholdYuan,
        ),
      ),
      GoRoute(
        path: '/apps/academic',
        builder: (_, _) => AcademicPage(controller: academicController),
      ),
      GoRoute(
        path: '/apps/scores',
        builder: (_, _) => ScoresPage(controller: academicController),
      ),
      GoRoute(
        path: '/apps/gpa-simulator',
        builder: (_, _) => GpaSimulatorPage(controller: academicController),
      ),
      // Phase 5 完整原生页面
      GoRoute(
        path: '/apps/second-class',
        builder: (_, _) => SecondClassPage(controller: secondClassController),
      ),
      GoRoute(
        path: '/apps/calendar',
        builder: (_, _) => ListenableBuilder(
          listenable: timetableController,
          builder: (BuildContext context, _) {
            final List<CalendarExamItem> calExams =
                (timetableController.snapshot?.exams ?? const <ExamItem>[])
                    .map(
                      (ExamItem ex) => CalendarExamItem(
                        id: ex.id,
                        courseName: ex.courseName,
                        date: ex.date,
                        timeRange: ex.timeRange,
                        room: ex.room,
                        seat: ex.seat,
                        batchName: ex.batchName,
                      ),
                    )
                    .toList(growable: false);
            return CalendarPage(exams: calExams);
          },
        ),
      ),
      GoRoute(
        path: '/apps/campus-map',
        builder: (_, _) => const CampusMapPage(),
      ),
      GoRoute(
        path: '/apps/bulletin',
        builder: (_, _) => BulletinPage(controller: bulletinController),
      ),
      GoRoute(
        path: '/apps/library',
        builder: (_, _) => LibraryPage(controller: libraryController),
      ),
      GoRoute(
        path: '/apps/mobile-jwxt',
        builder: (_, _) => const CampusWebViewPage(
          title: '移动教务',
          wxsmartPreset: WxsmartPreset.mobileJwxt,
        ),
      ),
      GoRoute(
        path: '/apps/library-seat',
        builder: (_, _) => const CampusWebViewPage(
          title: '座位预约',
          wxsmartPreset: WxsmartPreset.librarySeat,
        ),
      ),
      GoRoute(
        path: '/apps/chaoxing',
        builder: (_, _) => const CampusWebViewPage(
          title: '学习通作业',
          directUrl: 'https://mooc1-api.chaoxing.com/work/stu-work',
          redirectDesktopHosts: <String>{'i.chaoxing.com'},
          mobileLandingUrl: 'https://mooc1-api.chaoxing.com/work/stu-work',
        ),
      ),
      GoRoute(
        path: '/apps/pe-test',
        builder: (_, _) => const PeTestPage(),
      ),
    ],
  );
}
