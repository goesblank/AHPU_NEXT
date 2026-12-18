import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/design/prism.dart';
import 'academic_controller.dart';
import 'academic_models.dart';

/// 学业概览详情页（支持总绩点与各学期绩点切换、加权/算术均分与培养计划学分进度）。
class AcademicPage extends StatefulWidget {
  const AcademicPage({super.key, required this.controller});

  final AcademicController controller;

  @override
  State<AcademicPage> createState() => _AcademicPageState();
}

class _AcademicPageState extends State<AcademicPage> {
  String _selectedScope = 'all';

  @override
  void initState() {
    super.initState();
    if (widget.controller.snapshot == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(widget.controller.refresh());
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('学业概览'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新学业数据',
            onPressed: widget.controller.loading
                ? null
                : widget.controller.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, _) {
          final AcademicSnapshot? snap = widget.controller.snapshot;
          final TermAcademicStats? termStats = _selectedScope == 'all'
              ? null
              : snap?.statsForTerm(_selectedScope);

          return RefreshIndicator(
            color: p.accent,
            onRefresh: widget.controller.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                PrismSpacing.pageHorizontal,
                PrismSpacing.xs,
                PrismSpacing.pageHorizontal,
                PrismSpacing.xxl,
              ),
              children: <Widget>[
                if (widget.controller.error != null ||
                    snap?.gradeSyncWarning != null) ...<Widget>[
                  _GradeSyncWarningBanner(
                    message:
                        snap?.gradeSyncWarning ?? widget.controller.error!,
                    loading: widget.controller.loading,
                    onRetry: widget.controller.refresh,
                  ),
                  const SizedBox(height: PrismSpacing.cardGap),
                ],
                if (snap == null)
                  PrismCard(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: widget.controller.loading
                            ? const CircularProgressIndicator()
                            : Text(
                                '下拉同步教务系统学业完成情况与各学期绩点',
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                      ),
                    ),
                  )
                else ...<Widget>[
                  // 总绩点 / 分学期切换胶囊条（右侧柔和渐隐）
                  PrismFadeEdgeScroll(
                    child: Row(
                      children: <Widget>[
                        PrismStatusChip(
                          label: '总绩点',
                          backgroundColor: _selectedScope == 'all'
                              ? p.accent
                              : p.surfaceCard,
                          foregroundColor: _selectedScope == 'all'
                              ? p.onAccent
                              : p.textSecondary,
                          onTap: () => setState(() => _selectedScope = 'all'),
                        ),
                        for (final TermAcademicStats t in snap.termStats) ...<Widget>[
                          const SizedBox(width: 8),
                          PrismStatusChip(
                            label: t.term,
                            backgroundColor: _selectedScope == t.term
                                ? p.accent
                                : p.surfaceCard,
                            foregroundColor: _selectedScope == t.term
                                ? p.onAccent
                                : p.textSecondary,
                            onTap: () =>
                                setState(() => _selectedScope = t.term),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: PrismSpacing.cardGap),
                  PrismCard(
                    radius: PrismRadius.heroCard,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: _BigMetric(
                                value: termStats?.gpa ?? snap.overallGpa,
                                label: termStats == null
                                    ? '总绩点 (GPA)'
                                    : '学期绩点',
                                highlight: true,
                              ),
                            ),
                            Expanded(
                              child: _BigMetric(
                                value: termStats?.weightedAvg ?? snap.weightedAvg,
                                label: '加权平均分',
                              ),
                            ),
                            Expanded(
                              child: _BigMetric(
                                value: (termStats == null &&
                                        snap.showsPendingCourses)
                                    ? '待同步'
                                    : '${termStats?.courseCount ?? snap.courseCount} 门',
                                label: termStats == null ? '已修门数' : '学期门数',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: PrismSpacing.md),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Text(
                              '培养计划学分进度 · 已获 ${snap.earnedCredits.isEmpty ? '--' : snap.earnedCredits} / 应修 ${snap.requiredCredits.isEmpty ? '--' : snap.requiredCredits}',
                              style: PrismTypography.caption1.copyWith(
                                color: p.textSecondary,
                              ),
                            ),
                            Text(
                              '${(snap.creditProgress * 100).toStringAsFixed(1)}%',
                              style: PrismTypography.metric(
                                13,
                                color: p.accent,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        PrismWavyProgress(value: snap.creditProgress),
                        const SizedBox(height: PrismSpacing.md),
                        PrismBlock(
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: _SmallMetric(
                                  label: '算术平均分',
                                  value: termStats?.arithmeticAvg ??
                                      snap.arithmeticAvg,
                                ),
                              ),
                              Expanded(
                                child: _SmallMetric(
                                  label: '通过率',
                                  value: termStats?.passRateText ??
                                      snap.passRateText,
                                ),
                              ),
                              Expanded(
                                child: _SmallMetric(
                                  label: termStats == null ? '待修学分' : '当期学分',
                                  value: termStats?.credits ??
                                      snap.remainingCreditsText,
                                ),
                              ),
                            ],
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
    );
  }
}

/// 成绩查询页（按学期筛选 + 平时/期末/绩点明细）。
class ScoresPage extends StatefulWidget {
  const ScoresPage({super.key, required this.controller});

  final AcademicController controller;

  @override
  State<ScoresPage> createState() => _ScoresPageState();
}

class _ScoresPageState extends State<ScoresPage> {
  String? _selectedTerm;

  @override
  void initState() {
    super.initState();
    if (widget.controller.snapshot == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(widget.controller.refresh());
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('成绩查询'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新成绩',
            onPressed: widget.controller.loading
                ? null
                : widget.controller.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, _) {
          final AcademicSnapshot? snap = widget.controller.snapshot;
          final List<String> terms = snap?.availableTerms ?? const <String>[];
          final String? activeTerm =
              (_selectedTerm != null && terms.contains(_selectedTerm))
              ? _selectedTerm
              : (terms.isNotEmpty ? terms.first : null);
          final List<ScoreRecord> records = (snap != null && activeTerm != null)
              ? snap.scoresForTerm(activeTerm)
              : const <ScoreRecord>[];
          final TermAcademicStats? termStats =
              (snap != null && activeTerm != null)
              ? snap.statsForTerm(activeTerm)
              : null;

          return RefreshIndicator(
            color: p.accent,
            onRefresh: widget.controller.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                PrismSpacing.pageHorizontal,
                PrismSpacing.xs,
                PrismSpacing.pageHorizontal,
                PrismSpacing.xxl,
              ),
              children: <Widget>[
                if (widget.controller.error != null ||
                    snap?.gradeSyncWarning != null) ...<Widget>[
                  _GradeSyncWarningBanner(
                    message:
                        snap?.gradeSyncWarning ?? widget.controller.error!,
                    loading: widget.controller.loading,
                    onRetry: widget.controller.refresh,
                  ),
                  const SizedBox(height: PrismSpacing.cardGap),
                ],
                if (snap == null)
                  PrismCard(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: widget.controller.loading
                            ? const CircularProgressIndicator()
                            : Text(
                                widget.controller.error ?? '下拉同步教务系统全部学期成绩',
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                      ),
                    ),
                  )
                else ...<Widget>[
                  if (terms.isNotEmpty) ...<Widget>[
                    PrismFadeEdgeScroll(
                      child: Row(
                        children: <Widget>[
                          for (int i = 0; i < terms.length; i++) ...<Widget>[
                            if (i > 0) const SizedBox(width: 8),
                            PrismStatusChip(
                              label: terms[i],
                              backgroundColor: terms[i] == activeTerm
                                  ? p.accent
                                  : p.surfaceCard,
                              foregroundColor: terms[i] == activeTerm
                                  ? p.onAccent
                                  : p.textSecondary,
                              onTap: () =>
                                  setState(() => _selectedTerm = terms[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.cardGap),
                  ],
                  if (termStats != null) ...<Widget>[
                    PrismCard(
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: _BigMetric(
                              value: termStats.gpa,
                              label: '学期绩点',
                              highlight: true,
                            ),
                          ),
                          Expanded(
                            child: _BigMetric(
                              value: termStats.weightedAvg,
                              label: '加权均分',
                            ),
                          ),
                          Expanded(
                            child: _BigMetric(
                              value: '${records.length} 门',
                              label: '课程数',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.cardGap),
                  ],
                  PrismListGroup(
                    header: activeTerm == null ? '课程成绩' : '$activeTerm 课程成绩',
                    children: records.isEmpty
                        ? <Widget>[
                            Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                snap.gradeSyncWarning ?? '该学期暂无已发布成绩',
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ]
                        : records.map((ScoreRecord r) {
                            final String detail = <String>[
                              if (r.credit.isNotEmpty) '${r.credit} 学分',
                              if (r.gradePoint.isNotEmpty) '绩点 ${r.gradePoint}',
                              if (r.usualScore.isNotEmpty) '平时 ${r.usualScore}',
                              if (r.finalScore.isNotEmpty) '期末 ${r.finalScore}',
                            ].join(' · ');
                            return PrismListTile(
                              title: r.courseName,
                              subtitle: detail.isEmpty ? r.category : detail,
                              showChevron: false,
                              trailing: Text(
                                r.score.isEmpty ? '--' : r.score,
                                style: PrismTypography.metric(
                                  18,
                                  color: r.passed ? p.success : p.danger,
                                ),
                              ),
                            );
                          }).toList(growable: false),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _GradeSyncWarningBanner extends StatelessWidget {
  const _GradeSyncWarningBanner({
    required this.message,
    required this.loading,
    required this.onRetry,
  });

  final String message;
  final bool loading;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismCard(
      color: p.warningContainer,
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            message,
            style: PrismTypography.footnote.copyWith(
              color: p.onWarningContainer,
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: PrismStatusChip(
              label: loading ? '正在同步…' : '重试同步成绩',
              backgroundColor: p.accent,
              foregroundColor: p.onAccent,
              onTap: loading ? null : onRetry,
            ),
          ),
        ],
      ),
    );
  }
}

class _BigMetric extends StatelessWidget {
  const _BigMetric({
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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          value.isEmpty ? '--' : value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PrismTypography.metric(
            24,
            color: highlight ? p.accent : p.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: PrismTypography.caption2.copyWith(color: p.textSecondary),
        ),
      ],
    );
  }
}

class _SmallMetric extends StatelessWidget {
  const _SmallMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: PrismTypography.caption2.copyWith(color: p.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          value.isEmpty ? '--' : value,
          style: PrismTypography.metric(16, color: p.textPrimary),
        ),
      ],
    );
  }
}
