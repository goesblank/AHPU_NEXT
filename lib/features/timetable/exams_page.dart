import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/design/prism.dart';
import 'timetable_controller.dart';
import 'timetable_models.dart';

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
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController timeCtrl = TextEditingController(
      text: '09:00-11:00',
    );
    final TextEditingController roomCtrl = TextEditingController();
    final TextEditingController seatCtrl = TextEditingController();
    DateTime pickedDate = DateTime.now().add(const Duration(days: 7));

    showPrismSheet<void>(
      context: context,
      title: '手动添加考试日程',
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setSheetState) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    controller: nameCtrl,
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
                      if (d != null) setSheetState(() => pickedDate = d);
                    },
                  ),
                  TextField(
                    controller: timeCtrl,
                    decoration: const InputDecoration(
                      labelText: '时间段（如 15:00-17:00）',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: roomCtrl,
                          decoration: const InputDecoration(labelText: '考场'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: seatCtrl,
                          decoration: const InputDecoration(labelText: '座号'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: PrismSpacing.md),
                  FilledButton(
                    onPressed: () {
                      final String name = nameCtrl.text.trim();
                      if (name.isEmpty) return;
                      Navigator.of(ctx).pop();
                      unawaited(
                        widget.controller.addManualExam(
                          ExamItem(
                            id: 'exam_${DateTime.now().millisecondsSinceEpoch}',
                            courseName: name,
                            date: pickedDate,
                            timeRange: timeCtrl.text.trim(),
                            room: roomCtrl.text.trim(),
                            seat: seatCtrl.text.trim(),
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
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final DateTime now = DateTime.now();

    return Scaffold(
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
              .toList();
          final List<ExamItem> finished = all
              .where((ExamItem e) => e.isFinishedAt(now))
              .toList();
          final List<UnscheduledExam> unscheduled =
              snap?.unscheduledExams ?? const <UnscheduledExam>[];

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
                        .map((ExamItem e) => _ExamTile(exam: e, finished: false))
                        .toList(growable: false),
                  ),
                  const SizedBox(height: PrismSpacing.lg),
                ],
                if (finished.isNotEmpty) ...<Widget>[
                  PrismListGroup(
                    header: '已结束（${finished.length}）',
                    children: finished
                        .map((ExamItem e) => _ExamTile(exam: e, finished: true))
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

class _ExamTile extends StatelessWidget {
  const _ExamTile({required this.exam, required this.finished});

  final ExamItem exam;
  final bool finished;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final String detail = <String>[
      '${exam.date.month}月${exam.date.day}日 ${exam.timeRange}',
      if (exam.room.isNotEmpty) exam.room,
      if (exam.seat.isNotEmpty) '${exam.seat}号座',
    ].join(' · ');
    return PrismListTile(
      title: exam.courseName,
      subtitle: detail,
      leadingIcon: Icons.assignment_turned_in_rounded,
      leadingTint: finished ? p.textTertiary : p.danger,
      showChevron: false,
      trailing: PrismStatusChip(
        label: finished ? '已结束' : '待考',
        backgroundColor: finished ? p.surfaceBlock : p.dangerContainer,
        foregroundColor: finished ? p.textSecondary : p.onDangerContainer,
      ),
    );
  }
}
