import 'package:flutter/material.dart';

import '../../core/design/prism.dart';
import 'second_class_models.dart';

/// 将二课接口常见的 `YYYY-MM-DD HH:mm:ss` 精简为紧凑可读的 `MM-DD HH:mm` 或 `MM-DD`。
String formatCompactSecondClassTime(String raw, {bool dateOnly = false}) {
  final String text = raw.trim();
  if (text.isEmpty) return '';
  final RegExpMatch? m = RegExp(
    r'^(\d{4})[-/](\d{2})[-/](\d{2})(?:[ T](\d{2}:\d{2})(?::\d{2})?)?',
  ).firstMatch(text);
  if (m == null) {
    return text.endsWith(':00') && text.length > 6
        ? text.substring(0, text.length - 3)
        : text;
  }
  final String md = '${m.group(2)}-${m.group(3)}';
  final String? hm = m.group(4);
  if (dateOnly || hm == null || hm == '00:00') return md;
  return '$md $hm';
}

/// 顶部分段胶囊切换栏（随 `TabController.animation` 实时跟进左右滑动）。
class SecondClassPillTabBar extends StatelessWidget {
  const SecondClassPillTabBar({
    super.key,
    required this.controller,
    required this.labels,
  });

  final TabController controller;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return AnimatedBuilder(
      animation: controller.animation ?? controller,
      builder: (BuildContext context, _) {
        final double rawVal =
            controller.animation?.value ?? controller.index.toDouble();
        final int activeIdx = rawVal.round().clamp(0, labels.length - 1);
        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: p.surfaceBlock,
            borderRadius: BorderRadius.circular(PrismRadius.full),
          ),
          child: Row(
            children: <Widget>[
              for (int i = 0; i < labels.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => controller.animateTo(i),
                    child: AnimatedContainer(
                      duration: PrismDurations.fast,
                      curve: PrismCurves.snappy,
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 6,
                      ),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: activeIdx == i ? p.accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(PrismRadius.full),
                      ),
                      child: Text(
                        labels[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTypography.footnote.copyWith(
                          color: activeIdx == i ? p.onAccent : p.textSecondary,
                          fontWeight: activeIdx == i
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 学分总览合并核心 Bento 仪表卡（累计学时 + 项目/组织 + 毕业进度 + 本学年进度 + 缺口快捷寻课）。
class SecondClassHeroDashboardCard extends StatelessWidget {
  const SecondClassHeroDashboardCard({
    super.key,
    required this.overview,
    required this.config,
    required this.recounting,
    required this.onRecount,
    required this.onTapOrgs,
    required this.onTapWarningDetail,
    required this.onEditConfig,
    required this.onTapGapCategory,
  });

  final SecondClassOverview? overview;
  final SecondClassWarningConfig config;
  final bool recounting;
  final VoidCallback onRecount;
  final VoidCallback? onTapOrgs;
  final VoidCallback onTapWarningDetail;
  final VoidCallback onEditConfig;
  final ValueChanged<FiveEduCategory> onTapGapCategory;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final SecondClassOverview? ov = overview;
    final Map<FiveEduCategory, double> gaps = ov?.gapsFor(config) ?? const {};
    final bool hasWarn = ov != null && ov.hasWarning(config);
    final progress = ov?.profile.academicProgressAt();
    final SecondClassStageWarning? yearWarn = ov?.currentYearStageWarning;

    final String statusLabel;
    final Color statusBg;
    final Color statusFg;
    if (ov == null) {
      statusLabel = '等待同步';
      statusBg = p.surfaceBlock;
      statusFg = p.textSecondary;
    } else if (hasWarn) {
      statusLabel = ov.remainingFor(config) <= 0 ? '五育待补全' : '学时预警';
      statusBg = p.warningContainer;
      statusFg = p.onWarningContainer;
    } else {
      statusLabel = '已达毕业标准';
      statusBg = p.successContainer;
      statusFg = p.onSuccessContainer;
    }

    final String metaLine = <String>[
      if (ov != null && ov.profile.subtitle.isNotEmpty) ov.profile.subtitle,
      if (ov?.profile.enrollmentYear != null) '${ov!.profile.enrollmentYear}级',
      if (progress != null) '距毕业约 ${progress.remainingTerms} 学期',
    ].join(' · ');

    final double gradRatio = ov?.progressFor(config) ?? 0.0;
    final int gradPct = (gradRatio * 100).round();
    final PrismThemeSkin skin = PrismThemeSkin.of(context);
    final Widget? scSticker = skin.buildCardSticker(
      context,
      PrismCardStickerSlot.secondClass,
    );

    return PrismCard(
      padding: const EdgeInsets.all(16),
      cornerSticker: scSticker,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // 左侧：主学时指标 + 状态徽章 + 专业年级信息
              Expanded(
                flex: 11,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: <Widget>[
                            Text(
                              ov == null
                                  ? '--'
                                  : formatSecondClassHours(ov.totalHours),
                              style: PrismTypography.metric(
                                32,
                                color: p.accent,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '学时',
                              style: PrismTypography.footnote.copyWith(
                                color: p.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        PrismStatusChip(
                          label: statusLabel,
                          backgroundColor: statusBg,
                          foregroundColor: statusFg,
                        ),
                      ],
                    ),
                    if (metaLine.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        metaLine,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTypography.caption1.copyWith(
                          color: p.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // 右侧：双层微染计数磁贴 + 重算学分
              Expanded(
                flex: 9,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _MiniStatPill(
                      value: ov == null ? '--' : '${ov.items.length}',
                      label: '已获项目',
                    ),
                    const SizedBox(height: 6),
                    _MiniStatPill(
                      value: '${ov?.profile.orgs.length ?? 0}',
                      label: onTapOrgs != null ? '加入组织 ›' : '加入组织',
                      accentLabel: onTapOrgs != null,
                      onTap: onTapOrgs,
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(PrismRadius.full),
                        onTap: recounting ? null : onRecount,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (recounting)
                                const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.8,
                                  ),
                                )
                              else
                                Icon(
                                  Icons.sync_rounded,
                                  size: 13,
                                  color: p.textSecondary,
                                ),
                              const SizedBox(width: 4),
                              Text(
                                '重算',
                                style: PrismTypography.caption2.copyWith(
                                  color: p.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          if (ov != null) ...<Widget>[
            const SizedBox(height: 12),
            // 毕业总学时单行进度条
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '毕业总学时 ${formatSecondClassHours(ov.totalHours)} / ${formatSecondClassHours(config.totalTarget)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PrismTypography.caption1.copyWith(
                      color: p.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$gradPct%',
                  style: PrismTypography.caption1.copyWith(
                    color: hasWarn ? p.warning : p.accent,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: gradRatio,
                minHeight: 7,
                color: hasWarn && ov.remainingFor(config) > 0
                    ? p.danger
                    : p.accent,
                backgroundColor: p.surfaceBlock,
              ),
            ),

            // 本学年进度内嵌条
            if (yearWarn != null) ...<Widget>[
              const SizedBox(height: 10),
              Builder(
                builder: (BuildContext context) {
                  final double effTarget = yearWarn.targetHours > 0
                      ? yearWarn.targetHours
                      : config.termTarget;
                  final double yearGap = (effTarget - yearWarn.totalHours)
                      .clamp(0, 999);
                  return InkWell(
                    borderRadius: BorderRadius.circular(PrismRadius.md),
                    onTap: onTapWarningDetail,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceBlock,
                        borderRadius: BorderRadius.circular(PrismRadius.md),
                      ),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: yearWarn.qualified ? p.success : p.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                children: <InlineSpan>[
                                  TextSpan(
                                    text:
                                        '本学年${progress != null ? '（${progress.termLabel}）' : ''}：'
                                        '${formatSecondClassHours(yearWarn.totalHours)} / '
                                        '${formatSecondClassHours(effTarget)} 学时',
                                    style: PrismTypography.caption1.copyWith(
                                      color: p.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (!yearWarn.qualified && yearGap > 0)
                                    TextSpan(
                                      text:
                                          ' · 差 ${formatSecondClassHours(yearGap)} 学时',
                                      style: PrismTypography.caption1.copyWith(
                                        color: p.warning,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    )
                                  else
                                    TextSpan(
                                      text: yearWarn.qualified
                                          ? ' · 已达标'
                                          : ' · 预警中',
                                      style: PrismTypography.caption1.copyWith(
                                        color: yearWarn.qualified
                                            ? p.success
                                            : p.warning,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                ],
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: p.textTertiary,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],

            // 缺口一键寻课 + 设置标准（Wrap 防窄屏裁切，不重复堆叠文案）
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                ...gaps.entries.map((MapEntry<FiveEduCategory, double> e) {
                  return PrismStatusChip(
                    label:
                        '${e.key.label}差 ${formatSecondClassHours(e.value)} · 去找活动 ›',
                    backgroundColor: p.warningContainer,
                    foregroundColor: p.onWarningContainer,
                    onTap: () => onTapGapCategory(e.key),
                  );
                }),
                if (gaps.isEmpty && ov.remainingFor(config) <= 0)
                  PrismStatusChip(
                    label: '总学时与五育分项均已达标',
                    backgroundColor: p.successContainer,
                    foregroundColor: p.onSuccessContainer,
                  ),
                PrismStatusChip(
                  label: '设置标准',
                  icon: Icons.tune_rounded,
                  backgroundColor: p.surfaceBlock,
                  foregroundColor: p.textSecondary,
                  onTap: onEditConfig,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniStatPill extends StatelessWidget {
  const _MiniStatPill({
    required this.value,
    required this.label,
    this.accentLabel = false,
    this.onTap,
  });

  final String value;
  final String label;
  final bool accentLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(PrismRadius.md),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: p.surfaceBlock,
          borderRadius: BorderRadius.circular(PrismRadius.md),
        ),
        child: Row(
          children: <Widget>[
            Text(
              value,
              style: PrismTypography.metric(16, color: p.textPrimary),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: PrismTypography.caption2.copyWith(
                  color: accentLabel ? p.accent : p.textSecondary,
                  fontWeight: accentLabel ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 紧凑三栏快捷工具条（二课成绩单 / 审批中心 / 预警详情）。
class SecondClassUtilityStrip extends StatelessWidget {
  const SecondClassUtilityStrip({
    super.key,
    required this.pendingApprovals,
    required this.hasWarning,
    required this.onOpenTranscript,
    required this.onOpenApprovals,
    required this.onOpenWarningDetail,
  });

  final int pendingApprovals;
  final bool hasWarning;
  final VoidCallback onOpenTranscript;
  final VoidCallback onOpenApprovals;
  final VoidCallback onOpenWarningDetail;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: _UtilityTile(
            icon: Icons.description_outlined,
            tint: p.accent,
            label: '二课成绩单',
            onTap: onOpenTranscript,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _UtilityTile(
            icon: Icons.fact_check_outlined,
            tint: p.info,
            label: '审批中心',
            badgeCount: pendingApprovals,
            onTap: onOpenApprovals,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _UtilityTile(
            icon: hasWarning
                ? Icons.warning_amber_rounded
                : Icons.verified_user_outlined,
            tint: hasWarning ? p.warning : p.success,
            label: '预警详情',
            showDot: hasWarning,
            onTap: onOpenWarningDetail,
          ),
        ),
      ],
    );
  }
}

class _UtilityTile extends StatelessWidget {
  const _UtilityTile({
    required this.icon,
    required this.tint,
    required this.label,
    required this.onTap,
    this.badgeCount = 0,
    this.showDot = false,
  });

  final IconData icon;
  final Color tint;
  final String label;
  final VoidCallback onTap;
  final int badgeCount;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismCard(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tint.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, size: 19, color: tint),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.caption1.copyWith(
                    color: p.textPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          if (badgeCount > 0 || showDot)
            Positioned(
              right: 4,
              top: 0,
              child: Container(
                padding: badgeCount > 0
                    ? const EdgeInsets.symmetric(horizontal: 5, vertical: 1)
                    : EdgeInsets.zero,
                constraints: BoxConstraints(
                  minWidth: badgeCount > 0 ? 16 : 8,
                  minHeight: badgeCount > 0 ? 16 : 8,
                ),
                decoration: BoxDecoration(
                  color: p.danger,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: badgeCount > 0
                    ? Text(
                        '$badgeCount',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 9.5,
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}

/// 交互式五育分项卡（达标/缺口胶囊 + 进度条 + 点击筛选明细）。
class SecondClassFiveEduCard extends StatelessWidget {
  const SecondClassFiveEduCard({
    super.key,
    required this.hoursByCategory,
    required this.config,
    required this.selectedCategory,
    required this.onSelectCategory,
  });

  final Map<FiveEduCategory, double> hoursByCategory;
  final SecondClassWarningConfig config;
  final FiveEduCategory? selectedCategory;
  final ValueChanged<FiveEduCategory?> onSelectCategory;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '五育分项',
                  style: PrismTypography.headline.copyWith(
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (selectedCategory != null)
                GestureDetector(
                  onTap: () => onSelectCategory(null),
                  child: Text(
                    '显示全部',
                    style: PrismTypography.caption1.copyWith(
                      color: p.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              else
                Text(
                  '点选筛选明细',
                  style: PrismTypography.caption2.copyWith(
                    color: p.textTertiary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ...FiveEduCategory.values.map((FiveEduCategory c) {
            final double earned = hoursByCategory[c] ?? 0;
            final double target = config.categoryTargets[c] ?? 30;
            final double ratio = target <= 0
                ? 1
                : (earned / target).clamp(0.0, 1.0);
            final bool selected = selectedCategory == c;
            final bool lacking = earned < target;
            final double gap = (target - earned).clamp(0, 999);
            final Color barColor = lacking ? p.warning : p.accent;

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onSelectCategory(selected ? null : c),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? c.color.withValues(alpha: 0.10)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: c.color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          c.shortLabel,
                          style: PrismTypography.footnote.copyWith(
                            color: c.color,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Text(
                                  c.label,
                                  style: PrismTypography.footnote.copyWith(
                                    color: p.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: lacking
                                        ? p.warningContainer
                                        : p.accentContainer,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    lacking
                                        ? '差${formatSecondClassHours(gap)}'
                                        : '✓ 达标',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: lacking
                                          ? p.onWarningContainer
                                          : p.onAccentContainer,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '${formatSecondClassHours(earned)} / ${formatSecondClassHours(target)}',
                                  style: PrismTypography.caption1.copyWith(
                                    color: p.textPrimary,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const <FontFeature>[
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: ratio,
                                minHeight: 5.5,
                                color: barColor,
                                backgroundColor: p.surfaceBlock,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

/// 精简单行可折叠系统通知条。
class SecondClassNoticeStrip extends StatelessWidget {
  const SecondClassNoticeStrip({
    super.key,
    required this.notices,
    required this.expanded,
    required this.onToggle,
    required this.onOpenNotice,
  });

  final List<SecondClassNotice> notices;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<SecondClassNotice> onOpenNotice;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: <Widget>[
          InkWell(
            borderRadius: BorderRadius.circular(PrismRadius.card),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: <Widget>[
                  Icon(Icons.campaign_outlined, size: 17, color: p.accent),
                  const SizedBox(width: 8),
                  Text(
                    '系统通知（${notices.length}）',
                    style: PrismTypography.footnote.copyWith(
                      color: p.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: expanded
                        ? const SizedBox.shrink()
                        : Text(
                            notices.first.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTypography.caption1.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                  ),
                  Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 19,
                    color: p.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            ...notices.take(6).map((SecondClassNotice n) {
              return Column(
                children: <Widget>[
                  Divider(height: 1, indent: 14, endIndent: 14, color: p.divider),
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 2,
                    ),
                    title: Text(
                      n.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTypography.footnote.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      <String>[
                        if (n.sender.isNotEmpty) n.sender,
                        if (n.time.isNotEmpty)
                          formatCompactSecondClassTime(n.time),
                      ].join(' · '),
                      style: PrismTypography.caption2.copyWith(
                        color: p.textTertiary,
                      ),
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: p.textTertiary,
                    ),
                    onTap: () => onOpenNotice(n),
                  ),
                ],
              );
            }),
        ],
      ),
    );
  }
}

/// 统一分组学时明细卡片（替代原 54 张离散浮空卡片，发丝分割线收拢视觉噪音）。
class SecondClassCreditLedgerCard extends StatelessWidget {
  const SecondClassCreditLedgerCard({super.key, required this.items});

  final List<SecondClassCreditItem> items;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: <Widget>[
          for (int i = 0; i < items.length; i++) ...<Widget>[
            _CreditLedgerRow(item: items[i]),
            if (i < items.length - 1)
              Divider(height: 1, indent: 56, endIndent: 14, color: p.divider),
          ],
        ],
      ),
    );
  }
}

class _CreditLedgerRow extends StatelessWidget {
  const _CreditLedgerRow({required this.item});

  final SecondClassCreditItem item;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final FiveEduCategory? cat = item.category;
    final String compactDate = formatCompactSecondClassTime(
      item.date,
      dateOnly: true,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (cat != null)
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              margin: const EdgeInsets.only(right: 10, top: 1),
              decoration: BoxDecoration(
                color: cat.color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                cat.shortLabel,
                style: PrismTypography.footnote.copyWith(
                  color: cat.color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.subheadline.copyWith(
                    color: p.textPrimary,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  <String>[
                    if (item.term.isNotEmpty) item.term,
                    if (item.organizer.isNotEmpty) item.organizer,
                    if (compactDate.isNotEmpty) compactDate,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.caption2.copyWith(
                    color: p.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                '+${formatSecondClassHours(item.hours)}',
                style: PrismTypography.metric(16, color: p.accent),
              ),
              if (item.developmentHours > 0) ...<Widget>[
                const SizedBox(height: 3),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: p.surfaceBlock,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '含发展${formatSecondClassHours(item.developmentHours)}',
                    style: PrismTypography.caption2.copyWith(
                      color: p.textSecondary,
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// 精简紧凑的「我的活动」课表同步开关条（替代笨重占位大卡片）。
class SecondClassMineSyncBanner extends StatelessWidget {
  const SecondClassMineSyncBanner({
    super.key,
    required this.enabled,
    required this.pinnedCount,
    required this.onChanged,
  });

  final bool enabled;
  final int pinnedCount;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: p.accentContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.event_note_outlined,
              size: 17,
              color: p.onAccentContainer,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        '课表轻量显示二课活动',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTypography.footnote.copyWith(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceBlock,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '已钉选 $pinnedCount 项',
                        style: PrismTypography.caption2.copyWith(
                          color: p.textSecondary,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  '长跨度活动仅表头圆点提示，不占正课格',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.caption2.copyWith(
                    color: p.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Switch.adaptive(value: enabled, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// 活动广场与我的活动统一 Bento 活动卡片（去重状态标签、图标化紧凑时间/地点、容量胶囊）。
class SecondClassActivityCard extends StatelessWidget {
  const SecondClassActivityCard({
    super.key,
    required this.activity,
    required this.pinned,
    required this.onTap,
    required this.onTogglePin,
    this.isMineTab = false,
  });

  final SecondClassActivity activity;
  final bool pinned;
  final VoidCallback onTap;
  final VoidCallback onTogglePin;
  final bool isMineTab;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final SecondClassActivityStatus st = activity.statusAt();
    final bool ended = st == SecondClassActivityStatus.ended;
    final FiveEduCategory? cat = activity.category;

    final bool rejected = activity.isEnrollmentRejected;
    final String statusLabel = activity.isEnrolled
        ? (activity.enrolStatusText.isNotEmpty
              ? activity.enrolStatusText
              : '已报名')
        : (rejected ? activity.enrolStatusText : st.label);
    final Color statusBg = rejected
        ? p.dangerContainer
        : (ended
              ? p.surfaceBlock
              : (activity.isEnrolled ? p.successContainer : p.accentContainer));
    final Color statusFg = rejected
        ? p.onDangerContainer
        : (ended
              ? p.textSecondary
              : (activity.isEnrolled
                    ? p.onSuccessContainer
                    : p.onAccentContainer));

    final String creditBadge = activity.creditSummaryBadge;
    final bool isNumericHoursBadge =
        !creditBadge.contains('档认定') &&
        RegExp(r'^\d+(?:\.\d+)?\s*学时$').hasMatch(creditBadge);
    final String creditLabel =
        isNumericHoursBadge && !creditBadge.startsWith('+')
        ? '+$creditBadge'
        : creditBadge;

    final String compactTime = formatCompactSecondClassTime(activity.startTime);

    String trailingPill = '';
    bool trailingIsCapacity = false;
    if (activity.capacity > 0) {
      trailingPill = '${activity.enrolledCount} / ${activity.capacity} 人';
      trailingIsCapacity = true;
    } else if (activity.enrolledCount > 0) {
      trailingPill = '已报 ${activity.enrolledCount} 人';
      trailingIsCapacity = true;
    } else if (isMineTab && pinned) {
      trailingPill = '已入课表';
    } else if (!isMineTab && activity.level.isNotEmpty) {
      trailingPill = activity.level;
    }

    return PrismCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: <Widget>[
                    PrismStatusChip(
                      label: statusLabel,
                      backgroundColor: statusBg,
                      foregroundColor: statusFg,
                    ),
                    if (cat != null)
                      PrismStatusChip(
                        label: cat.label,
                        backgroundColor: cat.color.withValues(alpha: 0.14),
                        foregroundColor: cat.color,
                      ),
                    if (creditLabel.isNotEmpty)
                      PrismStatusChip(
                        label: creditLabel,
                        backgroundColor: p.surfaceBlock,
                        foregroundColor: p.textPrimary,
                      ),
                    if (isMineTab &&
                        activity.level.isNotEmpty &&
                        activity.creditSummaryBadge.isEmpty)
                      PrismStatusChip(
                        label: activity.level,
                        backgroundColor: p.surfaceBlock,
                        foregroundColor: p.textSecondary,
                      ),
                  ],
                ),
              ),
              if (!ended && activity.startTime.isNotEmpty)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 28,
                  ),
                  tooltip: pinned ? '移出课表' : '加入课表',
                  onPressed: onTogglePin,
                  icon: Icon(
                    pinned
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                    size: 20,
                    color: pinned ? p.accent : p.textTertiary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            activity.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: PrismTypography.headline.copyWith(
              color: p.textPrimary,
              height: 1.3,
            ),
          ),
          if (compactTime.isNotEmpty || activity.location.isNotEmpty) ...<Widget>[
            const SizedBox(height: 7),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (compactTime.isNotEmpty)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.schedule_rounded,
                        size: 13.5,
                        color: p.textTertiary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        compactTime,
                        style: PrismTypography.caption1.copyWith(
                          color: p.textSecondary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                if (activity.location.isNotEmpty)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.location_on_outlined,
                        size: 13.5,
                        color: p.textTertiary,
                      ),
                      const SizedBox(width: 3),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 190),
                        child: Text(
                          activity.location,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTypography.caption1.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
          if (activity.organizer.isNotEmpty ||
              trailingPill.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    activity.organizer,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PrismTypography.caption2.copyWith(
                      color: p.textTertiary,
                    ),
                  ),
                ),
                if (trailingPill.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: trailingIsCapacity
                          ? p.accentContainer
                          : p.surfaceBlock,
                      borderRadius: BorderRadius.circular(PrismRadius.full),
                    ),
                    child: Text(
                      trailingPill,
                      style: PrismTypography.caption2.copyWith(
                        color: trailingIsCapacity
                            ? p.onAccentContainer
                            : p.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
