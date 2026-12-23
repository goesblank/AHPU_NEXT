import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import 'timetable_controller.dart';
import 'timetable_models.dart';
import 'timetable_sheets.dart';

/// 考试安排分组页（待考 / 已结束 / 考试时间待定 + 手动添加考试）。
class ExamsPage extends StatefulWidget {
  const ExamsPage({super.key, required this.controller});

  final TimetableController controller;

  @override
  State<ExamsPage> createState() => _ExamsPageState();
}

class _ExamsPageState extends State<ExamsPage> {
  @override
  void initState() {
    super.initState();
    if (widget.controller.snapshot == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(widget.controller.sync());
      });
    }
  }

  void _showAddExamSheet() {
    DateTime pickedDate = DateTime.now().add(const Duration(days: 7));

    showPrismSheet<void>(
      context: context,
      title: '手动添加考试日程',
      builder: (BuildContext ctx) {
        return PrismDisposableScope<
          ({
            TextEditingController name,
            TextEditingController time,
            TextEditingController room,
            TextEditingController seat,
          })
        >(
          create: () => (
            name: TextEditingController(),
            time: TextEditingController(text: '09:00-11:00'),
            room: TextEditingController(),
            seat: TextEditingController(),
          ),
          onDispose: (ctrls) {
            ctrls.name.dispose();
            ctrls.time.dispose();
            ctrls.room.dispose();
            ctrls.seat.dispose();
          },
          builder: (BuildContext ctx, ctrls) {
            return StatefulBuilder(
              builder: (BuildContext ctx, StateSetter setSheetState) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      TextField(
                        controller: ctrls.name,
                        decoration: const InputDecoration(labelText: '考试科目'),
                      ),
                      const SizedBox(height: 10),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('考试日期'),
                        trailing: Text(
                          '${pickedDate.year}-${pickedDate.month.toString().padLeft(2, '0')}-${pickedDate.day.toString().padLeft(2, '0')}',
                        ),
                        onTap: () async {
                          final DateTime? d = await showDatePicker(
                            context: ctx,
                            initialDate: pickedDate,
                            firstDate: DateTime(2025),
                            lastDate: DateTime(2030),
                          );
                          if (d != null && ctx.mounted) {
                            setSheetState(() => pickedDate = d);
                          }
                        },
                      ),
                      TextField(
                        controller: ctrls.time,
                        decoration: const InputDecoration(
                          labelText: '时间段（如 15:00-17:00）',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: ctrls.room,
                              decoration: const InputDecoration(
                                labelText: '考场',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: ctrls.seat,
                              decoration: const InputDecoration(
                                labelText: '座号',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: PrismSpacing.md),
                      FilledButton(
                        onPressed: () {
                          final String name = ctrls.name.text.trim();
                          if (name.isEmpty) return;
                          final String timeRange = ctrls.time.text.trim();
                          final String room = ctrls.room.text.trim();
                          final String seat = ctrls.seat.text.trim();
                          Navigator.of(ctx).pop();
                          unawaited(
                            widget.controller.addManualExam(
                              ExamItem(
                                id: 'exam_${DateTime.now().millisecondsSinceEpoch}',
                                courseName: name,
                                date: pickedDate,
                                timeRange: timeRange,
                                room: room,
                                seat: seat,
                                batchName: '手动添加',
                              ),
                            ),
                          );
                        },
                        child: const Text('保存到考试安排'),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _openExamDetail(ExamItem exam) {
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(exam.date);
    final int examWeek = sem.weekOf(exam.date);
    final bool canJumpWeek = examWeek >= 1 && examWeek <= sem.maxWeeks;
    final bool isManual =
        exam.batchName == '手动添加' || exam.id.startsWith('exam_');
    showTimetableExamDetailSheet(
      context,
      exam,
      onOpenTimetableWeek: canJumpWeek
          ? () {
              final GoRouter? router = GoRouter.maybeOf(context);
              if (router != null) {
                router.push('/apps/timetable?week=$examWeek');
              }
            }
          : null,
      onDelete: isManual
          ? () {
              unawaited(widget.controller.removeManualExam(exam.id));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('已删除考试「${exam.courseName}」')),
              );
            }
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final DateTime now = DateTime.now();
    final DateTime todayStart = DateTime(now.year, now.month, now.day);

    return PrismPageScaffold(
      skinPage: PrismSkinPage.timetable,
      appBar: AppBar(
        title: const Text('考试安排'),
        actions: <Widget>[
          IconButton(
            tooltip: '手动添加考试',
            onPressed: _showAddExamSheet,
            icon: const Icon(Icons.add_rounded),
          ),
          IconButton(
            tooltip: '刷新考试安排',
            onPressed: widget.controller.loading
                ? null
                : () => widget.controller.sync(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, _) {
          final TimetableSnapshot? snap = widget.controller.snapshot;
          final List<ExamItem> all = snap?.exams ?? const <ExamItem>[];
          final List<ExamItem> upcoming = all
              .where((ExamItem e) => !e.isFinishedAt(now))
              .toList()
            ..sort((ExamItem a, ExamItem b) => a.date.compareTo(b.date));
          final List<ExamItem> finished = all
              .where((ExamItem e) => e.isFinishedAt(now))
              .toList();
          final List<UnscheduledExam> unscheduled =
              snap?.unscheduledExams ?? const <UnscheduledExam>[];
          final ExamItem? nearest = upcoming.isNotEmpty ? upcoming.first : null;
          final int? nearestDays = nearest == null
              ? null
              : DateTime(
                  nearest.date.year,
                  nearest.date.month,
                  nearest.date.day,
                ).difference(todayStart).inDays;

          return RefreshIndicator(
            color: p.accent,
            onRefresh: () => widget.controller.sync(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                PrismSpacing.pageHorizontal,
                PrismSpacing.xs,
                PrismSpacing.pageHorizontal,
                PrismSpacing.xxl,
              ),
              children: <Widget>[
                if (upcoming.isNotEmpty ||
                    finished.isNotEmpty ||
                    unscheduled.isNotEmpty) ...<Widget>[
                  _ExamOverviewBentoCard(
                    nearest: nearest,
                    nearestDays: nearestDays,
                    upcomingCount: upcoming.length,
                    finishedCount: finished.length,
                    unscheduledCount: unscheduled.length,
                    onTapNearest: nearest == null
                        ? null
                        : () => _openExamDetail(nearest),
                  ),
                  const SizedBox(height: PrismSpacing.cardGap),
                ],
                if (upcoming.isEmpty && finished.isEmpty && unscheduled.isEmpty)
                  PrismCard(
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Text(
                          widget.controller.loading
                              ? '正在同步教务考试安排…'
                              : (widget.controller.error ?? '当前学期暂无考试安排'),
                          style: PrismTypography.footnote.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (upcoming.isNotEmpty) ...<Widget>[
                  PrismListGroup(
                    header: '即将考试（${upcoming.length}）',
                    children: upcoming
                        .map(
                          (ExamItem e) => _ExamTile(
                            exam: e,
                            finished: false,
                            todayStart: todayStart,
                            onTap: () => _openExamDetail(e),
                          ),
                        )
                        .toList(growable: false),
                  ),
                  const SizedBox(height: PrismSpacing.lg),
                ],
                if (finished.isNotEmpty) ...<Widget>[
                  PrismListGroup(
                    header: '已结束（${finished.length}）',
                    children: finished
                        .map(
                          (ExamItem e) => _ExamTile(
                            exam: e,
                            finished: true,
                            todayStart: todayStart,
                            onTap: () => _openExamDetail(e),
                          ),
                        )
                        .toList(growable: false),
                  ),
                  const SizedBox(height: PrismSpacing.lg),
                ],
                if (unscheduled.isNotEmpty)
                  PrismListGroup(
                    header: '考试时间待定（${unscheduled.length}）',
                    children: unscheduled
                        .map(
                          (UnscheduledExam u) => PrismListTile(
                            title: u.courseName,
                            subtitle: u.remark.isEmpty
                                ? '时间地点待教务处发布'
                                : u.remark,
                            showChevron: false,
                          ),
                        )
                        .toList(growable: false),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ExamOverviewBentoCard extends StatelessWidget {
  const _ExamOverviewBentoCard({
    required this.nearest,
    required this.nearestDays,
    required this.upcomingCount,
    required this.finishedCount,
    required this.unscheduledCount,
    this.onTapNearest,
  });

  final ExamItem? nearest;
  final int? nearestDays;
  final int upcomingCount;
  final int finishedCount;
  final int unscheduledCount;
  final VoidCallback? onTapNearest;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final String badgeText = nearest == null
        ? '全部考完'
        : (nearestDays! <= 0
              ? '今天开考'
              : (nearestDays == 1 ? '明天开考' : '还有 $nearestDays 天'));
    final bool urgent = nearest != null && (nearestDays ?? 99) <= 3;

    return PrismCard(
      radius: PrismRadius.heroCard,
      onTap: onTapNearest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.assignment_turned_in_rounded,
                size: 18,
                color: nearest != null ? p.danger : p.success,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  nearest != null ? '距最近一场考试' : '考试进度总览',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.subheadline.copyWith(
                    color: p.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              PrismStatusChip(
                label: badgeText,
                backgroundColor: nearest == null
                    ? p.successContainer
                    : (urgent ? p.dangerContainer : p.warningContainer),
                foregroundColor: nearest == null
                    ? p.onSuccessContainer
                    : (urgent ? p.onDangerContainer : p.onWarningContainer),
              ),
            ],
          ),
          if (nearest != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              nearest!.courseName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTypography.title3.copyWith(color: p.textPrimary),
            ),
            const SizedBox(height: 3),
            Text(
              <String>[
                '${nearest!.date.month}月${nearest!.date.day}日 ${nearest!.timeRange}',
                if (nearest!.room.isNotEmpty) nearest!.room,
                if (nearest!.seat.isNotEmpty)
                  (nearest!.seat.contains('座')
                      ? nearest!.seat
                      : '${nearest!.seat}号座'),
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTypography.footnote.copyWith(color: p.textSecondary),
            ),
          ],
          const SizedBox(height: PrismSpacing.sm),
          PrismBlock(
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _ExamCountCol(
                    label: '待考',
                    value: '$upcomingCount',
                    color: upcomingCount > 0 ? p.danger : p.textPrimary,
                  ),
                ),
                Expanded(
                  child: _ExamCountCol(
                    label: '已结束',
                    value: '$finishedCount',
                    color: p.textSecondary,
                  ),
                ),
                Expanded(
                  child: _ExamCountCol(
                    label: '待定',
                    value: '$unscheduledCount',
                    color: unscheduledCount > 0 ? p.warning : p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExamCountCol extends StatelessWidget {
  const _ExamCountCol({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Column(
      children: <Widget>[
        Text(value, style: PrismTypography.metric(20, color: color)),
        const SizedBox(height: 2),
        Text(
          label,
          style: PrismTypography.caption2.copyWith(color: p.textSecondary),
        ),
      ],
    );
  }
}

class _ExamTile extends StatelessWidget {
  const _ExamTile({
    required this.exam,
    required this.finished,
    required this.todayStart,
    required this.onTap,
  });

  final ExamItem exam;
  final bool finished;
  final DateTime todayStart;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final DateTime exDay = DateTime(
      exam.date.year,
      exam.date.month,
      exam.date.day,
    );
    final int diffDays = exDay.difference(todayStart).inDays;
    final String chipLabel = finished
        ? '已结束'
        : (diffDays <= 0
              ? '今天'
              : (diffDays == 1 ? '明天' : '$diffDays天后'));
    final Color chipBg = finished
        ? p.surfaceBlock
        : (diffDays <= 3
              ? p.dangerContainer
              : (diffDays <= 7 ? p.warningContainer : p.accentContainer));
    final Color chipFg = finished
        ? p.textSecondary
        : (diffDays <= 3
              ? p.onDangerContainer
              : (diffDays <= 7 ? p.onWarningContainer : p.onAccentContainer));

    final String detail = <String>[
      '${exam.date.month}月${exam.date.day}日 ${exam.timeRange}',
      if (exam.room.isNotEmpty) exam.room,
      if (exam.seat.isNotEmpty)
        (exam.seat.contains('座') ? exam.seat : '${exam.seat}号座'),
    ].join(' · ');
    return PrismListTile(
      title: exam.courseName,
      subtitle: detail,
      leadingIcon: Icons.assignment_turned_in_rounded,
      leadingTint: finished ? p.textTertiary : p.danger,
      onTap: onTap,
      trailing: PrismStatusChip(
        label: chipLabel,
        backgroundColor: chipBg,
        foregroundColor: chipFg,
      ),
    );
  }
}
