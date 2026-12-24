import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/config/app_meta.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../core/net/campus_net.dart';
import '../../features/academic/academic_controller.dart';
import '../../features/electricity/electricity_controller.dart';
import '../../features/second_class/second_class_controller.dart';
import '../../features/timetable/timetable_controller.dart';
import '../../features/timetable/timetable_models.dart';
import '../../features/weather/weather_controller.dart';
import '../../features/weather/weather_models.dart';
import '../pages/info_pages.dart';
import '../pages/semester_report_page.dart';

/// 「我的」Tab：统一门户 Hero 卡、外观定制、网络模式、天气与明日预览开关与隐私/关于。
class ProfileTab extends StatelessWidget {
  const ProfileTab({
    super.key,
    required this.themeController,
    required this.authEngine,
    required this.netDetector,
    required this.weatherController,
    this.timetableController,
    this.academicController,
    this.secondClassController,
    this.electricityController,
  });

  final PrismThemeController themeController;
  final AhpuAuthEngine authEngine;
  final CampusNetDetector netDetector;
  final WeatherController weatherController;
  final TimetableController? timetableController;
  final AcademicController? academicController;
  final SecondClassController? secondClassController;
  final ElectricityController? electricityController;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final bool useFloatingDock = themeController.config.useFloatingDock;
    final double topInset = MediaQuery.paddingOf(context).top;
    final TimetableController ttCtrl =
        timetableController ?? TimetableController.instance;

    return Stack(
      children: <Widget>[
        CustomScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(child: SizedBox(height: topInset)),
            const SliverToBoxAdapter(
              child: PrismPageHeader(
                title: '我的',
                subtitle: '统一身份认证、外观定制与课表偏好',
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                PrismSpacing.pageHorizontal,
                PrismSpacing.xs,
                PrismSpacing.pageHorizontal,
                useFloatingDock ? 112 : PrismSpacing.xl,
              ),
              sliver: SliverList.list(
                children: <Widget>[
                  // 统一门户 Hero 卡（校名独立成行防截断，状态胶囊置底清爽对齐）
                  ValueListenableBuilder<PortalCredential?>(
                    valueListenable: authEngine.credential,
                    builder: (BuildContext context, PortalCredential? cred, _) {
                      final bool bound = cred != null;
                      return PrismCard(
                        radius: PrismRadius.heroCard,
                        onTap: () => context.push('/settings/portal'),
                        child: Row(
                          children: <Widget>[
                            PrismIconTile(
                              icon: bound
                                  ? Icons.verified_user_rounded
                                  : Icons.person_outline_rounded,
                              tint: bound ? p.success : p.accent,
                              size: 52,
                              iconSize: 26,
                              radius: 16,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    bound
                                        ? (cred.displayName ?? '安徽工程大学学生')
                                        : '绑定统一身份认证',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PrismTypography.title3.copyWith(
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Row(
                                    children: <Widget>[
                                      PrismStatusChip(
                                        label: bound ? '已绑定' : '未绑定',
                                        dotColor: bound ? p.success : p.warning,
                                        backgroundColor: bound
                                            ? p.successContainer
                                            : p.warningContainer,
                                        foregroundColor: bound
                                            ? p.onSuccessContainer
                                            : p.onWarningContainer,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          bound
                                              ? '学号 ${cred.maskedStudentId}'
                                              : '一次绑定，畅享全站校园服务',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PrismTypography.caption1
                                              .copyWith(color: p.textSecondary),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: p.textTertiary,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: PrismSpacing.lg),

                  // 个性化与体验（极简线性图标 + 两个分段器全宽左齐）
                  PrismListGroup(
                    header: '个性化与体验',
                    children: <Widget>[
                      ListenableBuilder(
                        listenable: themeController,
                        builder: (BuildContext context, _) {
                          final PrismThemeConfig cfg = themeController.config;
                          final PrismSkinManifest? skin =
                              PrismSkinRegistry.byId(cfg.activeSkinId);
                          final String primaryLabel = skin != null
                              ? skin.name
                              : (cfg.customSeedArgb != null
                                    ? '自定义色'
                                    : cfg.seedPreset.label);
                          final String oledTag =
                              cfg.pureBlackDark ? ' · 纯黑' : '';
                          return PrismListTile(
                            title: '外观、主题色与图标',
                            subtitle:
                                '$primaryLabel · ${cfg.colorStyle.label}$oledTag · ${cfg.useFloatingDock ? '悬浮导航坞' : '经典底栏'}',
                            leadingIcon: Icons.palette_outlined,
                            minimalIcon: true,
                            onTap: () => context.push('/settings/appearance'),
                          );
                        },
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: Icon(
                                    Icons.wifi_tethering_rounded,
                                    size: 21,
                                    color: p.textSecondary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        '校园网络接入方式',
                                        style: PrismTypography.body.copyWith(
                                          color: p.textPrimary,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      Text(
                                        '自动识别校内直连或校外 WebVPN',
                                        style: PrismTypography.caption1
                                            .copyWith(color: p.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            ValueListenableBuilder<CampusNetMode>(
                              valueListenable: netDetector.mode,
                              builder: (BuildContext context, CampusNetMode m, _) {
                                return PrismMorphingSegmentedControl<
                                  CampusNetMode
                                >(
                                  height: 38,
                                  selected: m,
                                  onChanged: netDetector.setMode,
                                  items: CampusNetMode.values
                                      .map(
                                        (CampusNetMode mode) =>
                                            PrismSegmentItem<CampusNetMode>(
                                              value: mode,
                                              label: mode.label,
                                            ),
                                      )
                                      .toList(growable: false),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      ListenableBuilder(
                        listenable: weatherController,
                        builder: (BuildContext context, _) {
                          return Column(
                            children: <Widget>[
                              PrismListTile(
                                title: '校园天气联动',
                                subtitle: weatherController.enabled
                                    ? '当前校区：${weatherController.campus.label} · 零定位权限'
                                    : '已关闭，首页与小组件不展示天气',
                                leadingIcon: Icons.wb_sunny_outlined,
                                minimalIcon: true,
                                showChevron: false,
                                trailing: Switch.adaptive(
                                  value: weatherController.enabled,
                                  onChanged: weatherController.setEnabled,
                                ),
                              ),
                              if (weatherController.enabled)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    14,
                                  ),
                                  child:
                                      PrismMorphingSegmentedControl<CampusZone>(
                                        height: 36,
                                        selected: weatherController.campus,
                                        onChanged: weatherController.setCampus,
                                        items:
                                            const <
                                              PrismSegmentItem<CampusZone>
                                            >[
                                              PrismSegmentItem<CampusZone>(
                                                value: CampusZone.main,
                                                label: '校本部',
                                              ),
                                              PrismSegmentItem<CampusZone>(
                                                value: CampusZone.iec,
                                                label: '国际工程师学院',
                                              ),
                                            ],
                                      ),
                                ),
                            ],
                          );
                        },
                      ),
                      ListenableBuilder(
                        listenable: ttCtrl,
                        builder: (BuildContext context, _) {
                          final TimetableSettings s = ttCtrl.settings;
                          return Column(
                            children: <Widget>[
                              PrismListTile(
                                title: '今日已上完与明日预览',
                                subtitle: s.showTomorrowOnHome
                                    ? '放学后自动预览明日课表、早八与周末无课提示'
                                    : '已关闭，放学后仅显示今日课程已结束',
                                leadingIcon: Icons.event_repeat_rounded,
                                minimalIcon: true,
                                showChevron: false,
                                trailing: Switch.adaptive(
                                  value: s.showTomorrowOnHome,
                                  onChanged: (bool v) => unawaited(
                                    ttCtrl.updateSettings(
                                      s.copyWith(showTomorrowOnHome: v),
                                    ),
                                  ),
                                ),
                              ),
                              PrismListTile(
                                title: '课表实况通知',
                                subtitle: s.liveUpdatesSummaryLabel,
                                leadingIcon:
                                    Icons.notifications_active_outlined,
                                minimalIcon: true,
                                onTap: () =>
                                    context.push('/settings/live-updates'),
                              ),
                              PrismListTile(
                                title: '本学期学业与生活报告',
                                subtitle: '汇总课表早八、绩点五育与校园人格徽章',
                                leadingIcon: Icons.auto_awesome_outlined,
                                minimalIcon: true,
                                onTap: () => Navigator.of(context).push<void>(
                                  MaterialPageRoute<void>(
                                    builder: (_) => SemesterReportPage(
                                      timetableController: ttCtrl,
                                      academicController:
                                          academicController ??
                                          AcademicController.instance,
                                      secondClassController:
                                          secondClassController ??
                                          SecondClassController.instance,
                                      electricityController:
                                          electricityController ??
                                          ElectricityController.instance,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: PrismSpacing.lg),

                  // 隐私、关于与按需显隐的诊断入口
                  ValueListenableBuilder<bool>(
                    valueListenable: AppLog.instance.diagnosticsEnabled,
                    builder: (BuildContext context, bool diagEnabled, _) {
                      return PrismListGroup(
                        header: '隐私与支持',
                        children: <Widget>[
                          if (diagEnabled)
                            PrismListTile(
                              title: '诊断与本地日志',
                              subtitle: '脱敏保存在本机，可主动导出或清理',
                              leadingIcon: Icons.bug_report_outlined,
                              minimalIcon: true,
                              onTap: () =>
                                  context.push('/settings/diagnostics'),
                            ),
                          PrismListTile(
                            title: '加入 QQ 交流群',
                            subtitle: '群号 $kQqGroupNumber · 反馈、交流与内测',
                            leadingIcon: Icons.forum_outlined,
                            minimalIcon: true,
                            onTap: () => unawaited(showQqGroupSheet(context)),
                          ),
                          PrismListTile(
                            title: '隐私说明',
                            subtitle: '直连学校服务，零第三方服务器与遥测',
                            leadingIcon: Icons.shield_outlined,
                            minimalIcon: true,
                            onTap: () => context.push('/settings/privacy'),
                          ),
                          PrismListTile(
                            title: '关于 $kAppName',
                            subtitle: '开发者 $kAppAuthor · 检查版本更新',
                            leadingIcon: Icons.info_outline_rounded,
                            minimalIcon: true,
                            onTap: () => context.push('/settings/about'),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        const Positioned(top: 0, left: 0, right: 0, child: PrismTopFadeScrim()),
      ],
    );
  }
}
