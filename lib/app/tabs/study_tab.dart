import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import '../../features/academic/academic_controller.dart';
import '../../features/academic/academic_models.dart';
import '../../features/electricity/electricity_controller.dart';
import '../../features/second_class/second_class_controller.dart';
import '../../features/second_class/second_class_models.dart';
import '../../features/timetable/timetable_controller.dart';
import '../pages/semester_report_page.dart';

/// 学习仪表盘 Tab：本学期波浪进度、总/分学期绩点、成绩与第二课堂五育总览。
class StudyTab extends StatefulWidget {
  const StudyTab({
    super.key,
    required this.academicController,
    required this.secondClassController,
    required this.useFloatingDock,
    this.authEngine,
    this.timetableController,
    this.electricityController,
  });

  final AcademicController academicController;
  final SecondClassController secondClassController;
  final bool useFloatingDock;
  final AhpuAuthEngine? authEngine;
  final TimetableController? timetableController;
  final ElectricityController? electricityController;

  @override
  State<StudyTab> createState() => _StudyTabState();
}

class _StudyTabState extends State<StudyTab> {
  String _gpaScope = 'all';

  AhpuAuthEngine get _auth => widget.authEngine ?? AhpuAuthEngine.instance;

  @override
  void initState() {
    super.initState();
    _auth.credential.addListener(_maybeAutoSync);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeAutoSync();
    });
  }

  @override
  void dispose() {
    _auth.credential.removeListener(_maybeAutoSync);
    super.dispose();
  }

  void _maybeAutoSync() {
    if (_auth.credential.value == null) return;
    if (widget.academicController.snapshot == null &&
        !widget.academicController.loading) {
      unawaited(widget.academicController.refresh());
    }
    if (widget.secondClassController.overview == null &&
        !widget.secondClassController.loadingOverview) {
      unawaited(widget.secondClassController.refreshOverview());
    }
  }

  Future<void> _refreshAll() {
    return Future.wait<void>(<Future<void>>[
      widget.academicController.refresh(),
      widget.secondClassController.refreshOverview(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final DateTime now = DateTime.now();
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(now);
    final double progress = sem.progressAt(now);
    final double topInset = MediaQuery.paddingOf(context).top;

    return Stack(
      children: <Widget>[
        RefreshIndicator(
          color: p.accent,
          backgroundColor: p.surfaceCard,
          edgeOffset: topInset,
          onRefresh: _refreshAll,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              SliverToBoxAdapter(child: SizedBox(height: topInset)),
              SliverToBoxAdapter(
                child: ListenableBuilder(
                  listenable: Listenable.merge(<Listenable>[
                    widget.academicController,
                    widget.secondClassController,
                  ]),
                  builder: (BuildContext context, _) {
                    final bool syncing =
                        widget.academicController.loading ||
                        widget.secondClassController.loadingOverview;
                    return PrismPageHeader(
                      title: '学习',
                      subtitle: '学期进度、绩点学业与第二课堂',
                      actions: <Widget>[
                        PrismFloatingIconButton(
                          icon: Icons.refresh_rounded,
                          tooltip: '同步学业与二课数据',
                          loading: syncing,
                          onTap: _refreshAll,
                        ),
                      ],
                    );
                  },
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  PrismSpacing.pageHorizontal,
                  PrismSpacing.xs,
                  PrismSpacing.pageHorizontal,
                  widget.useFloatingDock ? 112 : PrismSpacing.xl,
                ),
                sliver: SliverList.list(
                  children: <Widget>[
                    // 1. 本学期波浪进度卡
                    PrismCard(
                      onTap: () => context.push('/apps/calendar'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Icon(
                                Icons.event_note_outlined,
                                size: 20,
                                color: p.textSecondary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '本学期',
                                  style: PrismTypography.headline.copyWith(
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              PrismStatusChip(
                                label: sem.statusLabelAt(now),
                                dotColor: p.accent,
                              ),
                            ],
                          ),
                          const SizedBox(height: PrismSpacing.sm),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: <Widget>[
                              Text(
                                sem.termCode,
                                style: PrismTypography.metric(
                                  22,
                                  color: p.textPrimary,
                                ),
                              ),
                              Text(
                                '共 ${sem.maxWeeks} 周',
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: PrismSpacing.sm),
                          PrismWavyProgress(value: progress),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              Flexible(
                                child: Text(
                                  '${sem.start.month.toString().padLeft(2, '0')}-${sem.start.day.toString().padLeft(2, '0')} 开学',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PrismTypography.caption1.copyWith(
                                    color: p.textTertiary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  '${sem.end.month.toString().padLeft(2, '0')}-${sem.end.day.toString().padLeft(2, '0')} 结束',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.end,
                                  style: PrismTypography.caption1.copyWith(
                                    color: p.textTertiary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.cardGap),

                    // 1.5 本学期学业与生活报告入口横幅
                    PrismCard(
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => SemesterReportPage(
                            timetableController:
                                widget.timetableController ??
                                TimetableController.instance,
                            academicController: widget.academicController,
                            secondClassController: widget.secondClassController,
                            electricityController:
                                widget.electricityController ??
                                ElectricityController.instance,
                          ),
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          PrismIconTile(
                            icon: Icons.auto_awesome_rounded,
                            tint: p.accent,
                            size: 42,
                            iconSize: 22,
                            radius: PrismRadius.md,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '本学期学业与生活报告',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PrismTypography.headline.copyWith(
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '早八战绩 · 教学楼足迹 · 绩点五育画像 · 导出长图',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PrismTypography.caption1.copyWith(
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          PrismStatusChip(
                            label: '查看',
                            backgroundColor: p.accentContainer,
                            foregroundColor: p.onAccentContainer,
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: p.textTertiary,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.cardGap),

                    // 2. 学业概览卡（实时同步即显，支持总绩点 / 分学期切换 + 右侧渐隐）
                    ListenableBuilder(
                      listenable: widget.academicController,
                      builder: (BuildContext context, _) {
                        final AcademicSnapshot? snap =
                            widget.academicController.snapshot;
                        final bool isLoading =
                            widget.academicController.loading;
                        final List<TermAcademicStats> terms =
                            snap?.termStats ?? const <TermAcademicStats>[];
                        final String latestTerm =
                            terms.isNotEmpty ? terms.first.term : '';
                        final String effectiveScope =
                            (_gpaScope == 'all' ||
                                terms.any(
                                  (TermAcademicStats t) => t.term == _gpaScope,
                                ))
                            ? _gpaScope
                            : 'all';
                        final TermAcademicStats? activeTerm =
                            effectiveScope == 'all'
                            ? null
                            : snap?.statsForTerm(effectiveScope);

                        return PrismCard(
                          onTap: () => context.push('/apps/academic'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Icon(
                                    Icons.menu_book_outlined,
                                    size: 20,
                                    color: p.textSecondary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '学业概览',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PrismTypography.headline.copyWith(
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (isLoading && snap == null) ...<Widget>[
                                    SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: p.accent,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    color: p.textTertiary,
                                  ),
                                ],
                              ),
                              const SizedBox(height: PrismSpacing.sm),
                              if (terms.isEmpty)
                                PrismStatusChip(
                                  label: '总绩点',
                                  backgroundColor: p.accent,
                                  foregroundColor: p.onAccent,
                                )
                              else if (terms.length == 1)
                                PrismMorphingSegmentedControl<String>(
                                  height: 36,
                                  selected: effectiveScope,
                                  onChanged: (String v) =>
                                      setState(() => _gpaScope = v),
                                  items: <PrismSegmentItem<String>>[
                                    const PrismSegmentItem<String>(
                                      value: 'all',
                                      label: '总绩点',
                                    ),
                                    PrismSegmentItem<String>(
                                      value: latestTerm,
                                      label: latestTerm,
                                    ),
                                  ],
                                )
                              else
                                PrismFadeEdgeScroll(
                                  child: Row(
                                    children: <Widget>[
                                      PrismStatusChip(
                                        label: '总绩点',
                                        backgroundColor:
                                            effectiveScope == 'all'
                                            ? p.accent
                                            : p.surfaceBlock,
                                        foregroundColor:
                                            effectiveScope == 'all'
                                            ? p.onAccent
                                            : p.textSecondary,
                                        onTap: () =>
                                            setState(() => _gpaScope = 'all'),
                                      ),
                                      for (final TermAcademicStats t
                                          in terms) ...<Widget>[
                                        const SizedBox(width: 8),
                                        PrismStatusChip(
                                          label: t.term,
                                          backgroundColor:
                                              effectiveScope == t.term
                                              ? p.accent
                                              : p.surfaceBlock,
                                          foregroundColor:
                                              effectiveScope == t.term
                                              ? p.onAccent
                                              : p.textSecondary,
                                          onTap: () => setState(
                                            () => _gpaScope = t.term,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              const SizedBox(height: PrismSpacing.sm),
                              PrismBlock(
                                child: Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: _MetricColumn(
                                        value:
                                            activeTerm?.gpa ??
                                            (snap?.overallGpa.isNotEmpty == true
                                                ? snap!.overallGpa
                                                : '--'),
                                        label: activeTerm == null
                                            ? '总绩点 (GPA)'
                                            : '学期绩点',
                                        highlight: true,
                                      ),
                                    ),
                                    Expanded(
                                      child: _MetricColumn(
                                        value:
                                            activeTerm?.weightedAvg ??
                                            (snap?.weightedAvg ?? '--'),
                                        label: '加权平均分',
                                      ),
                                    ),
                                    Expanded(
                                      child: _MetricColumn(
                                        value: snap == null
                                            ? '--'
                                            : (activeTerm == null &&
                                                  snap.showsPendingCourses)
                                            ? '待同步'
                                            : '${activeTerm?.courseCount ?? snap.courseCount} 门',
                                        label: '已修门数',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (snap == null &&
                                  widget.academicController.error !=
                                      null) ...<Widget>[
                                const SizedBox(height: 8),
                                Text(
                                  widget.academicController.error!,
                                  style: PrismTypography.caption1.copyWith(
                                    color: p.warning,
                                  ),
                                ),
                              ] else if (snap == null) ...<Widget>[
                                const SizedBox(height: 8),
                                Text(
                                  isLoading
                                      ? '正在同步教务系统学业概览与绩点…'
                                      : '下拉或点击右上角刷新同步各学期绩点',
                                  style: PrismTypography.caption1.copyWith(
                                    color: p.textSecondary,
                                  ),
                                ),
                              ] else if (snap
                                  .requiredCredits
                                  .isNotEmpty) ...<Widget>[
                                const SizedBox(height: PrismSpacing.sm),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: <Widget>[
                                    Flexible(
                                      child: Text(
                                        '学分进度 · 已获 ${snap.earnedCredits.isEmpty ? '0' : snap.earnedCredits} / 应修 ${snap.requiredCredits}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PrismTypography.caption1
                                            .copyWith(color: p.textSecondary),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${(snap.creditProgress * 100).toStringAsFixed(1)}%',
                                      style: PrismTypography.caption1.copyWith(
                                        color: p.accent,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(99),
                                  child: LinearProgressIndicator(
                                    value: snap.creditProgress,
                                    minHeight: 6,
                                    backgroundColor: p.surfaceBlock,
                                    color: p.accent,
                                  ),
                                ),
                              ],
                              if (snap != null &&
                                  snap.isGradeSyncIncomplete) ...<Widget>[
                                const SizedBox(height: PrismSpacing.sm),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: ShapeDecoration(
                                    color: p.warningContainer,
                                    shape: PrismShape.rounded(PrismRadius.md),
                                  ),
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: <Widget>[
                                      Text(
                                        snap.gradeSyncWarning!,
                                        style: PrismTypography.caption1
                                            .copyWith(
                                              color: p.onWarningContainer,
                                            ),
                                      ),
                                      PrismStatusChip(
                                        label: isLoading
                                            ? '同步中…'
                                            : '重试同步成绩',
                                        backgroundColor: p.accent,
                                        foregroundColor: p.onAccent,
                                        onTap: isLoading
                                            ? null
                                            : () => unawaited(
                                                widget.academicController
                                                    .refresh(),
                                              ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: PrismSpacing.cardGap),

                    // 3. 成绩查询卡（居中三列汇总 + 最近课程成绩预览）
                    ListenableBuilder(
                      listenable: widget.academicController,
                      builder: (BuildContext context, _) {
                        final AcademicSnapshot? snap =
                            widget.academicController.snapshot;
                        final List<String> availTerms =
                            snap?.availableTerms ?? const <String>[];
                        final String? latestTerm =
                            availTerms.isNotEmpty ? availTerms.first : null;
                        final List<ScoreRecord> latestScores =
                            (snap != null && latestTerm != null)
                            ? snap.scoresForTerm(latestTerm)
                            : const <ScoreRecord>[];
                        final TermAcademicStats? latestStats =
                            (snap != null && latestTerm != null)
                            ? snap.statsForTerm(latestTerm)
                            : null;
                        final int passedCount = latestScores
                            .where((ScoreRecord s) => s.passed)
                            .length;
                        final double earnedCredits = latestScores.fold<double>(
                          0.0,
                          (double sum, ScoreRecord r) =>
                              sum + (double.tryParse(r.credit) ?? 0.0),
                        );

                        return PrismCard(
                          onTap: () => context.push('/apps/scores'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Icon(
                                    Icons.bar_chart_rounded,
                                    size: 20,
                                    color: p.textSecondary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '成绩查询',
                                      style: PrismTypography.headline.copyWith(
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (latestTerm != null)
                                    PrismStatusChip(label: latestTerm),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    color: p.textTertiary,
                                  ),
                                ],
                              ),
                              const SizedBox(height: PrismSpacing.sm),
                              if (latestScores.isEmpty)
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      snap?.gradeSyncWarning ??
                                          '按学期查看课程成绩、绩点与平时/期末明细',
                                      style: PrismTypography.footnote.copyWith(
                                        color: snap?.isGradeSyncIncomplete == true
                                            ? p.warning
                                            : p.textSecondary,
                                      ),
                                    ),
                                    if (snap?.isGradeSyncIncomplete ==
                                        true) ...<Widget>[
                                      const SizedBox(height: 8),
                                      PrismStatusChip(
                                        label: widget.academicController.loading
                                            ? '同步中…'
                                            : '重试同步成绩',
                                        backgroundColor: p.accent,
                                        foregroundColor: p.onAccent,
                                        onTap: widget.academicController.loading
                                            ? null
                                            : () => unawaited(
                                                widget.academicController
                                                    .refresh(),
                                              ),
                                      ),
                                    ],
                                  ],
                                )
                              else ...<Widget>[
                                PrismBlock(
                                  child: Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: _MetricColumn(
                                          value:
                                              latestStats?.weightedAvg ?? '--',
                                          label: '平均分',
                                        ),
                                      ),
                                      Expanded(
                                        child: _MetricColumn(
                                          value:
                                              '$passedCount / ${latestScores.length}',
                                          label: '通过门数',
                                        ),
                                      ),
                                      Expanded(
                                        child: _MetricColumn(
                                          value: earnedCredits.toStringAsFixed(
                                            earnedCredits % 1 == 0 ? 0 : 1,
                                          ),
                                          label: '学期学分',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: PrismSpacing.sm),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: <Widget>[
                                    Text(
                                      '查看全部成绩',
                                      style: PrismTypography.footnote.copyWith(
                                        color: p.accent,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 16,
                                      color: p.accent,
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: PrismSpacing.cardGap),

                    // 4. 第二课堂五育总览卡（实时同步）
                    ListenableBuilder(
                      listenable: widget.secondClassController,
                      builder: (BuildContext context, _) {
                        final SecondClassOverview? ov =
                            widget.secondClassController.overview;
                        final List<PrismProportionSegment> segs = ov == null
                            ? FiveEduCategory.values
                                  .map(
                                    (FiveEduCategory c) =>
                                        PrismProportionSegment(
                                          value: 20,
                                          color: c.color,
                                        ),
                                  )
                                  .toList(growable: false)
                            : FiveEduCategory.values
                                  .map(
                                    (FiveEduCategory c) =>
                                        PrismProportionSegment(
                                          value: ov.byCategory[c] ?? 0,
                                          color: c.color,
                                        ),
                                  )
                                  .toList(growable: false);

                        return PrismCard(
                          onTap: () => context.push('/apps/second-class'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Icon(
                                    Icons.workspace_premium_outlined,
                                    size: 20,
                                    color: p.textSecondary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '第二课堂 · 五育学时',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PrismTypography.headline.copyWith(
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (ov != null)
                                    PrismStatusChip(
                                      label:
                                          '${ov.totalHours.toStringAsFixed(0)} 学时',
                                      backgroundColor: p.accentContainer,
                                      foregroundColor: p.onAccentContainer,
                                    ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    color: p.textTertiary,
                                  ),
                                ],
                              ),
                              const SizedBox(height: PrismSpacing.sm),
                              Text(
                                ov == null
                                    ? '绑定统一门户后自动同步德智体美劳五育进度与毕业预警'
                                    : ov
                                          .evaluateWarning(
                                            widget
                                                .secondClassController
                                                .warningConfig,
                                          )
                                          .headline,
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(height: PrismSpacing.sm),
                              PrismProportionBar(segments: segs),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: PrismSpacing.cardGap),

                    // 5. 体质测试成绩入口卡（校园网直连 + 校外 WebVPN 自动转发）
                    PrismCard(
                      onTap: () => context.push('/apps/pe-test'),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 40,
                            height: 40,
                            decoration: ShapeDecoration(
                              color: p.successContainer,
                              shape: PrismShape.rounded(PrismRadius.md),
                            ),
                            child: Icon(
                              Icons.directions_run_rounded,
                              size: 21,
                              color: p.onSuccessContainer,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '体质测试成绩',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PrismTypography.headline.copyWith(
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '校内体测系统 · 校园网直连，校外自动走 WebVPN',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PrismTypography.caption1.copyWith(
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: p.textTertiary,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Positioned(top: 0, left: 0, right: 0, child: PrismTopFadeScrim()),
      ],
    );
  }
}

class _MetricColumn extends StatelessWidget {
  const _MetricColumn({
    required this.value,
    required this.label,
    this.highlight = false,
  });

  final String value;
  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PrismTypography.metric(
            22,
            color: highlight ? p.accent : p.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PrismTypography.caption2.copyWith(color: p.textSecondary),
        ),
      ],
    );
  }
}
