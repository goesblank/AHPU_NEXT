import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import '../../features/academic/academic_controller.dart';
import '../../features/academic/academic_models.dart';
import '../../features/second_class/second_class_controller.dart';
import '../../features/second_class/second_class_models.dart';

/// 学习仪表盘 Tab：本学期波浪进度、总/分学期绩点、成绩与第二课堂五育总览。
class StudyTab extends StatefulWidget {
  const StudyTab({
    super.key,
    required this.academicController,
    required this.secondClassController,
    required this.useFloatingDock,
  });

  final AcademicController academicController;
  final SecondClassController secondClassController;
  final bool useFloatingDock;

  @override
  State<StudyTab> createState() => _StudyTabState();
}

class _StudyTabState extends State<StudyTab> {
  String _gpaScope = 'all';

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final DateTime now = DateTime.now();
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(now);
    final double progress = sem.progressAt(now);

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: <Widget>[
          const SliverToBoxAdapter(
            child: PrismPageHeader(
              title: '学习',
              subtitle: '学期进度、绩点学业与第二课堂',
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              PrismSpacing.pageHorizontal,
              PrismSpacing.xs,
              PrismSpacing.pageHorizontal,
              widget.useFloatingDock ? 104 : PrismSpacing.xl,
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
                          PrismIconTile(
                            icon: Icons.event_note_rounded,
                            tint: p.accent,
                            size: 36,
                            iconSize: 18,
                            radius: PrismRadius.sm,
                          ),
                          const SizedBox(width: 10),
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
                              20,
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

                // 2. 学业概览卡（实时数据，支持总绩点 / 分学期切换）
                ListenableBuilder(
                  listenable: widget.academicController,
                  builder: (BuildContext context, _) {
                    final AcademicSnapshot? snap =
                        widget.academicController.snapshot;
                    final List<TermAcademicStats> terms =
                        snap?.termStats ?? const <TermAcademicStats>[];
                    final String latestTerm =
                        terms.isNotEmpty ? terms.first.term : sem.termCode;
                    final String effectiveScope =
                        (_gpaScope == 'all' ||
                            terms.any((TermAcademicStats t) => t.term == _gpaScope))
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
                              PrismIconTile(
                                icon: Icons.school_rounded,
                                tint: p.accent,
                                size: 36,
                                iconSize: 18,
                                radius: PrismRadius.sm,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '学业概览',
                                  style: PrismTypography.headline.copyWith(
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: p.textTertiary,
                              ),
                            ],
                          ),
                          const SizedBox(height: PrismSpacing.sm),
                          if (terms.length <= 1)
                            PrismSegmentedControl<String>(
                              height: 38,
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
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: <Widget>[
                                  PrismStatusChip(
                                    label: '总绩点',
                                    backgroundColor: effectiveScope == 'all'
                                        ? p.accentContainer
                                        : p.surfaceBlock,
                                    foregroundColor: effectiveScope == 'all'
                                        ? p.onAccentContainer
                                        : p.textSecondary,
                                    onTap: () =>
                                        setState(() => _gpaScope = 'all'),
                                  ),
                                  for (final TermAcademicStats t
                                      in terms) ...<Widget>[
                                    const SizedBox(width: 8),
                                    PrismStatusChip(
                                      label: t.term,
                                      backgroundColor: effectiveScope == t.term
                                          ? p.accentContainer
                                          : p.surfaceBlock,
                                      foregroundColor: effectiveScope == t.term
                                          ? p.onAccentContainer
                                          : p.textSecondary,
                                      onTap: () =>
                                          setState(() => _gpaScope = t.term),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          const SizedBox(height: PrismSpacing.md),
                          PrismBlock(
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: _MetricColumn(
                                    value: activeTerm?.gpa ??
                                        (snap?.overallGpa.isNotEmpty == true
                                            ? snap!.overallGpa
                                            : '--'),
                                    label: activeTerm == null
                                        ? '总绩点 (GPA)'
                                        : '学期绩点',
                                  ),
                                ),
                                Expanded(
                                  child: _MetricColumn(
                                    value: activeTerm?.weightedAvg ??
                                        (snap?.weightedAvg ?? '--'),
                                    label: '加权平均分',
                                  ),
                                ),
                                Expanded(
                                  child: _MetricColumn(
                                    value: snap == null
                                        ? '-- 门'
                                        : '${activeTerm?.courseCount ?? snap.courseCount} 门',
                                    label: '已修门数',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (snap != null &&
                              snap.requiredCredits.isNotEmpty) ...<Widget>[
                            const SizedBox(height: PrismSpacing.sm),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: <Widget>[
                                Flexible(
                                  child: Text(
                                    '学分进度 已获 ${snap.earnedCredits.isEmpty ? '0' : snap.earnedCredits} / 应修 ${snap.requiredCredits}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PrismTypography.caption1.copyWith(
                                      color: p.textSecondary,
                                    ),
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
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: PrismSpacing.cardGap),

                // 3. 成绩查询卡（实时直观展示最近学期均分、通过门数、学分与最新课程成绩）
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
                              PrismIconTile(
                                icon: Icons.bar_chart_rounded,
                                tint: const Color(0xFF7C3AED),
                                size: 36,
                                iconSize: 18,
                                radius: PrismRadius.sm,
                              ),
                              const SizedBox(width: 10),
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
                            Text(
                              '按学期查看课程成绩、绩点与平时/期末明细',
                              style: PrismTypography.footnote.copyWith(
                                color: p.textSecondary,
                              ),
                            )
                          else ...<Widget>[
                            PrismBlock(
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: _MetricColumn(
                                      value: latestStats?.weightedAvg ?? '--',
                                      label: '平均分',
                                    ),
                                  ),
                                  Expanded(
                                    child: _MetricColumn(
                                      value: '$passedCount / ${latestScores.length}',
                                      label: '通过门数',
                                    ),
                                  ),
                                  Expanded(
                                    child: _MetricColumn(
                                      value: earnedCredits
                                          .toStringAsFixed(
                                            earnedCredits % 1 == 0 ? 0 : 1,
                                          ),
                                      label: '学期学分',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: PrismSpacing.sm),
                            for (int i = 0;
                                i < latestScores.length && i < 3;
                                i++) ...<Widget>[
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      latestScores[i].courseName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PrismTypography.footnote.copyWith(
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    latestScores[i].score.isEmpty
                                        ? '--'
                                        : latestScores[i].score,
                                    style: PrismTypography.headline.copyWith(
                                      color: latestScores[i].passed
                                          ? p.success
                                          : p.danger,
                                    ),
                                  ),
                                ],
                              ),
                              if (i < latestScores.length - 1 && i < 2)
                                const SizedBox(height: 4),
                            ],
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
                                (FiveEduCategory c) => PrismProportionSegment(
                                  value: 20,
                                  color: c.color,
                                ),
                              )
                              .toList(growable: false)
                        : FiveEduCategory.values
                              .map(
                                (FiveEduCategory c) => PrismProportionSegment(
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
                              PrismIconTile(
                                icon: Icons.workspace_premium_rounded,
                                tint: p.warning,
                                size: 36,
                                iconSize: 18,
                                radius: PrismRadius.sm,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '第二课堂 · 五育学时',
                                  style: PrismTypography.headline.copyWith(
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              if (ov != null)
                                PrismStatusChip(
                                  label: '${ov.totalHours.toStringAsFixed(0)} 学时',
                                  backgroundColor: p.accentContainer,
                                  foregroundColor: p.onAccentContainer,
                                ),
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
                                : ov.evaluateWarning(
                                    widget.secondClassController.warningConfig,
                                  ).headline,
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricColumn extends StatelessWidget {
  const _MetricColumn({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PrismTypography.metric(22, color: p.textPrimary),
        ),
        const SizedBox(height: 2),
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
