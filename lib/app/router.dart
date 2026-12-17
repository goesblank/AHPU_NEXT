import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/ahpu_auth_engine.dart';
import '../core/design/prism.dart';
import '../core/net/campus_net.dart';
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
                    label: '首页',
                    icon: Icons.home_outlined,
                    activeIcon: Icons.home_rounded,
                  ),
                  ShellTabDestination(
                    label: '学习',
                    icon: Icons.school_outlined,
                    activeIcon: Icons.school_rounded,
                  ),
                  ShellTabDestination(
                    label: '我的',
                    icon: Icons.person_outline_rounded,
                    activeIcon: Icons.person_rounded,
                  ),
                ],
                pages: <Widget>[
                  HomeTab(
                    weatherController: weatherController,
                    useFloatingDock: dock,
                  ),
                  StudyTab(useFloatingDock: dock),
                  ProfileTab(
                    themeController: themeController,
                    authEngine: authEngine,
                    netDetector: netDetector,
                    weatherController: weatherController,
                  ),
                ],
              );
            },
          );
        },
      ),
      GoRoute(
        path: '/settings/portal',
        builder: (BuildContext context, GoRouterState state) =>
            PortalBindPage(authEngine: authEngine),
      ),
      GoRoute(
        path: '/settings/appearance',
        builder: (BuildContext context, GoRouterState state) =>
            AppearancePage(themeController: themeController),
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
      // 11 大校园功能入口（Phase 4 / Phase 5 逐个替换为完整原生页面）
      GoRoute(
        path: '/apps/timetable',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '课程表',
          phaseHint: 'Phase 4 正在接入 12 节次轻量课表引擎（内置 actTeachers 教师名修复）与多学期/调课/提醒。',
        ),
      ),
      GoRoute(
        path: '/apps/exams',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '考试安排',
          phaseHint: 'Phase 4 正在接入教务考试安排同步与课表红色考试块联动。',
        ),
      ),
      GoRoute(
        path: '/apps/electricity',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '宿舍电费',
          phaseHint: 'Phase 4 正在接入宿舍余额（元）查询、一卡通控电授权与 7/30 日趋势图。',
        ),
      ),
      GoRoute(
        path: '/apps/academic',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '学业概览',
          phaseHint: 'Phase 4 正在接入培养计划学分进度、总绩点与分学期绩点切换。',
        ),
      ),
      GoRoute(
        path: '/apps/scores',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '成绩查询',
          phaseHint: 'Phase 4 正在接入全学期成绩明细、平时/期末分项与绩点统计。',
        ),
      ),
      GoRoute(
        path: '/apps/second-class',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '第二课堂',
          phaseHint: 'Phase 5 正在接入五育学时总览、学期/毕业预警、活动广场、审批中心与成绩单导出。',
        ),
      ),
      GoRoute(
        path: '/apps/calendar',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '校历与作息',
          phaseHint: 'Phase 5 正在接入安工程学年周历、节假日高亮与 12 节分组作息表。',
        ),
      ),
      GoRoute(
        path: '/apps/campus-map',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '校园地图',
          phaseHint: 'Phase 5 正在接入纯 Flutter 高清手绘/矢量双模离线校园地图与寻路。',
        ),
      ),
      GoRoute(
        path: '/apps/bulletin',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '信息公告',
          phaseHint: 'Phase 5 正在接入教务处/新闻网公告抓取、关键词订阅与附件预览。',
        ),
      ),
      GoRoute(
        path: '/apps/library',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '图书馆',
          phaseHint: 'Phase 5 正在接入超星 OPAC 馆藏检索与在架可借状态查询。',
        ),
      ),
      GoRoute(
        path: '/apps/mobile-jwxt',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '移动教务',
          phaseHint: 'Phase 5 正在接入微校园服务大厅免密直达承载页。',
        ),
      ),
      GoRoute(
        path: '/apps/library-seat',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '座位预约',
          phaseHint: 'Phase 5 正在接入图书馆座位预约免密承载页与重定向保护。',
        ),
      ),
      GoRoute(
        path: '/apps/chaoxing',
        builder: (_, _) => const FeaturePlaceholderPage(
          title: '学习通作业',
          phaseHint: 'Phase 5 正在接入学习通免密承载页。',
        ),
      ),
    ],
  );
}
