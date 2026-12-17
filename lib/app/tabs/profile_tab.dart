import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/config/app_meta.dart';
import '../../core/design/prism.dart';
import '../../core/net/campus_net.dart';
import '../../features/weather/weather_controller.dart';
import '../../features/weather/weather_models.dart';

/// 「我的」Tab：统一门户 Hero 卡、外观定制、网络模式、天气开关与诊断/关于。
class ProfileTab extends StatelessWidget {
  const ProfileTab({
    super.key,
    required this.themeController,
    required this.authEngine,
    required this.netDetector,
    required this.weatherController,
  });

  final PrismThemeController themeController;
  final AhpuAuthEngine authEngine;
  final CampusNetDetector netDetector;
  final WeatherController weatherController;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final bool useFloatingDock = themeController.config.useFloatingDock;

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: <Widget>[
          const SliverToBoxAdapter(
            child: PrismPageHeader(
              title: '我的',
              subtitle: '统一身份认证、外观定制与诊断工具',
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              PrismSpacing.pageHorizontal,
              PrismSpacing.xs,
              PrismSpacing.pageHorizontal,
              useFloatingDock ? 104 : PrismSpacing.xl,
            ),
            sliver: SliverList.list(
              children: <Widget>[
                // 统一门户 Hero 卡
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
                            size: 54,
                            iconSize: 28,
                            radius: 18,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Flexible(
                                      child: Text(
                                        bound
                                            ? (cred.displayName ?? '安徽工程大学学生')
                                            : '绑定统一身份认证',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PrismTypography.title3.copyWith(
                                          color: p.textPrimary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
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
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  bound
                                      ? '学号 ${cred.maskedStudentId} · 点击管理账号与通行密钥'
                                      : '一次绑定即可免密使用课表、电费、二课与微校园',
                                  style: PrismTypography.footnote.copyWith(
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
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

                // 个性化与体验
                PrismListGroup(
                  header: '个性化与体验',
                  children: <Widget>[
                    ListenableBuilder(
                      listenable: themeController,
                      builder: (BuildContext context, _) {
                        final PrismThemeConfig cfg = themeController.config;
                        return PrismListTile(
                          title: '外观、主题色与图标',
                          subtitle:
                              '${cfg.seedPreset.label} · ${cfg.colorStyle.label} · ${cfg.useFloatingDock ? '悬浮导航坞' : '经典底栏'}',
                          leadingIcon: Icons.palette_outlined,
                          leadingTint: p.accent,
                          onTap: () => context.push('/settings/appearance'),
                        );
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              PrismIconTile(
                                icon: Icons.wifi_tethering_rounded,
                                tint: p.info,
                                size: 36,
                                iconSize: 18,
                                radius: PrismRadius.sm,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      '校园网络接入方式',
                                      style: PrismTypography.body.copyWith(
                                        color: p.textPrimary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    Text(
                                      '默认自动识别校内直连或校外 Enlink WebVPN',
                                      style: PrismTypography.caption1.copyWith(
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          ValueListenableBuilder<CampusNetMode>(
                            valueListenable: netDetector.mode,
                            builder: (BuildContext context, CampusNetMode m, _) {
                              return PrismSegmentedControl<CampusNetMode>(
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
                                  ? '当前默认：${weatherController.campus.label}（固定坐标，零定位权限）'
                                  : '已关闭，首页与课表不再展示天气提示',
                              leadingIcon: Icons.wb_sunny_outlined,
                              leadingTint: p.warning,
                              showChevron: false,
                              trailing: Switch.adaptive(
                                value: weatherController.enabled,
                                activeTrackColor: p.accent,
                                onChanged: weatherController.setEnabled,
                              ),
                            ),
                            if (weatherController.enabled)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(64, 0, 16, 12),
                                child: PrismSegmentedControl<CampusZone>(
                                  height: 36,
                                  selected: weatherController.campus,
                                  onChanged: weatherController.setCampus,
                                  items: const <PrismSegmentItem<CampusZone>>[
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
                  ],
                ),
                const SizedBox(height: PrismSpacing.lg),

                // 诊断、隐私与关于
                PrismListGroup(
                  header: '隐私与支持',
                  children: <Widget>[
                    PrismListTile(
                      title: '诊断与本地日志',
                      subtitle: '脱敏存储在本机，仅由你主动导出或清空',
                      leadingIcon: Icons.bug_report_outlined,
                      leadingTint: p.success,
                      onTap: () => context.push('/settings/diagnostics'),
                    ),
                    PrismListTile(
                      title: '隐私说明',
                      subtitle: '直连学校服务，零第三方服务器与零遥测',
                      leadingIcon: Icons.shield_outlined,
                      leadingTint: p.info,
                      onTap: () => context.push('/settings/privacy'),
                    ),
                    PrismListTile(
                      title: '关于 $kAppName',
                      subtitle: '开发者 $kAppAuthor · 检查版本更新',
                      leadingIcon: Icons.info_outline_rounded,
                      leadingTint: p.textSecondary,
                      onTap: () => context.push('/settings/about'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
