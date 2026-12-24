import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import 'timetable_addons_models.dart';
import 'timetable_addons_store.dart';
import 'timetable_controller.dart';
import 'timetable_models.dart';

const List<String> _kDayHeaders = <String>['一', '二', '三', '四', '五', '六', '日'];

/// 单节课轻量详情弹窗（供首页「今日课表」单节点击与周课表页复用）。
void showCourseQuickDetailSheet(
  BuildContext context, {
  required ScheduledClass scheduled,
  bool isEndingCourse = false,
  VoidCallback? onEdit,
  VoidCallback? onDelete,
  VoidCallback? onOpenTimetable,
  TimetableAddonsStore? addonsStore,
}) {
  final TimetableAddonsStore effectiveAddons =
      addonsStore ?? TimetableAddonsStore.instance;
  final CourseItem c = scheduled.course;
  final CourseSlot s = scheduled.slot;
  final int sIdx = (s.startNode - 1).clamp(
    0,
    AhpuCalendar.standardPeriods.length - 1,
  );
  final int eIdx = (s.endNode - 1).clamp(
    0,
    AhpuCalendar.standardPeriods.length - 1,
  );
  final String timeRange =
      '${AhpuCalendar.standardPeriods[sIdx].start}–${AhpuCalendar.standardPeriods[eIdx].end}';

  final String parityHint = _describeWeekParity(s.weeks);
  final String weeksText = s.weeksLabel.isEmpty
      ? '全学期'
      : (parityHint.isEmpty ? s.weeksLabel : '${s.weeksLabel}（$parityHint）');

  showPrismSheet<void>(
    context: context,
    title: c.name,
    builder: (BuildContext ctx) {
      final PrismPalette p = PrismPalette.of(ctx);
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (isEndingCourse) ...<Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: ShapeDecoration(
                  color: p.warningContainer,
                  shape: PrismShape.rounded(PrismRadius.md),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.flag_rounded,
                      size: 16,
                      color: p.onWarningContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '本节是该课程本学期最后一次上课（结课）',
                        style: PrismTypography.caption1.copyWith(
                          color: p.onWarningContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            PrismBlock(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  TimetableDetailRow(
                    icon: Icons.person_outline_rounded,
                    label: '任课教师',
                    value: s.teacher.isEmpty ? '教务暂未公布' : s.teacher,
                  ),
                  const SizedBox(height: 10),
                  TimetableDetailRow(
                    icon: Icons.location_on_outlined,
                    label: '上课地点',
                    value: s.room.isEmpty ? '地点待定' : s.room,
                  ),
                  const SizedBox(height: 10),
                  TimetableDetailRow(
                    icon: Icons.schedule_rounded,
                    label: '节次时间',
                    value:
                        '周${_kDayHeaders[(s.dayOfWeek - 1).clamp(0, 6)]} 第 ${s.startNode}-${s.endNode} 节（$timeRange）',
                  ),
                  const SizedBox(height: 10),
                  TimetableDetailRow(
                    icon: Icons.date_range_rounded,
                    label: '上课周次',
                    value: weeksText,
                  ),
                  if (c.code.isNotEmpty || c.credit != null) ...<Widget>[
                    const SizedBox(height: 10),
                    TimetableDetailRow(
                      icon: Icons.tag_rounded,
                      label: '课程信息',
                      value: <String>[
                        if (c.code.isNotEmpty) c.code,
                        if (c.credit != null) '${c.credit} 学分',
                      ].join(' · '),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: PrismSpacing.sm),
            _CourseTodosSection(
              courseName: c.name,
              store: effectiveAddons,
            ),
            if (onEdit != null ||
                onDelete != null ||
                onOpenTimetable != null) ...<Widget>[
              const SizedBox(height: PrismSpacing.md),
              Row(
                children: <Widget>[
                  if (onEdit != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onEdit();
                        },
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('编辑课程'),
                      ),
                    ),
                  if (onEdit != null && onDelete != null)
                    const SizedBox(width: 10),
                  if (onDelete != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.danger,
                        ),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onDelete();
                        },
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                        ),
                        label: const Text('删除课程'),
                      ),
                    ),
                  if (onEdit == null &&
                      onDelete == null &&
                      onOpenTimetable != null)
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onOpenTimetable();
                        },
                        icon: const Icon(
                          Icons.calendar_month_rounded,
                          size: 18,
                        ),
                        label: const Text('查看完整周课表'),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// 考试单场详情弹窗（供周课表叠显考试卡、首页置顶考试行与考试页共用）。
void showTimetableExamDetailSheet(
  BuildContext context,
  ExamItem exam, {
  VoidCallback? onOpenTimetableWeek,
  VoidCallback? onDelete,
}) {
  final DateTime now = DateTime.now();
  final DateTime todayStart = DateTime(now.year, now.month, now.day);
  final DateTime exDay = DateTime(exam.date.year, exam.date.month, exam.date.day);
  final int diffDays = exDay.difference(todayStart).inDays;
  final bool finished = exam.isFinishedAt(now);
  final String statusLabel = finished
      ? '已结束'
      : (diffDays <= 0
            ? '今天考试'
            : (diffDays == 1 ? '明天考试' : '还有 $diffDays 天'));
  final String placeText = <String>[
    if (exam.room.isNotEmpty) exam.room,
    if (exam.seat.isNotEmpty)
      (exam.seat.contains('座') ? exam.seat : '${exam.seat}号座'),
  ].join(' · ');

  showPrismSheet<void>(
    context: context,
    title: '${exam.courseName} · 考试',
    builder: (BuildContext ctx) {
      final PrismPalette p = PrismPalette.of(ctx);
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: PrismStatusChip(
                label: statusLabel,
                backgroundColor: finished
                    ? p.surfaceBlock
                    : (diffDays <= 3 ? p.dangerContainer : p.warningContainer),
                foregroundColor: finished
                    ? p.textSecondary
                    : (diffDays <= 3
                          ? p.onDangerContainer
                          : p.onWarningContainer),
              ),
            ),
            const SizedBox(height: 10),
            PrismBlock(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TimetableDetailRow(
                    icon: Icons.event_rounded,
                    label: '考试日期',
                    value:
                        '${exam.date.year}年${exam.date.month}月${exam.date.day}日 ${exam.timeRange}',
                  ),
                  const SizedBox(height: 10),
                  TimetableDetailRow(
                    icon: Icons.location_on_outlined,
                    label: '考场座位',
                    value: placeText.isEmpty ? '考场待教务公布' : placeText,
                  ),
                  if (exam.batchName.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 10),
                    TimetableDetailRow(
                      icon: Icons.layers_outlined,
                      label: '考试批次',
                      value: exam.batchName,
                    ),
                  ],
                ],
              ),
            ),
            if (onOpenTimetableWeek != null || onDelete != null) ...<Widget>[
              const SizedBox(height: PrismSpacing.md),
              Row(
                children: <Widget>[
                  if (onOpenTimetableWeek != null)
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onOpenTimetableWeek();
                        },
                        icon: const Icon(
                          Icons.calendar_month_rounded,
                          size: 17,
                        ),
                        label: const Text(
                          '查看周课表',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  if (onOpenTimetableWeek != null && onDelete != null)
                    const SizedBox(width: 10),
                  if (onDelete != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.danger,
                        ),
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onDelete();
                        },
                        icon: const Icon(Icons.delete_outline_rounded, size: 17),
                        label: const Text(
                          '删除考试',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// 手动添加或编辑课程弹窗（全部下拉框启用 `isExpanded` 与紧凑内边距，彻底消除 320dp 溢出）。
void showTimetableCourseFormSheet(
  BuildContext context, {
  required TimetableController controller,
  CourseItem? editing,
  CourseSlot? editingSlot,
  int? editingSlotIndex,
}) {
  final CourseSlot? firstSlot =
      editingSlot ??
      (editing != null && editing.slots.isNotEmpty ? editing.slots.first : null);
  final String initialName = editing?.name ?? '';
  final String initialTeacher = firstSlot?.teacher ?? '';
  final String initialRoom = firstSlot?.room ?? '';
  int day = (firstSlot?.dayOfWeek ?? DateTime.now().weekday).clamp(1, 7);
  int startNode = (firstSlot?.startNode ?? 1).clamp(1, 12);
  int endNode = (firstSlot?.endNode ?? 2).clamp(startNode, 12);
  final List<int> initialWeeks = firstSlot != null && firstSlot.weeks.isNotEmpty
      ? List<int>.unmodifiable(firstSlot.weeks)
      : const <int>[];
  final int maxWeekOption = math.max(
    20,
    initialWeeks.isNotEmpty ? initialWeeks.reduce(math.max) : 20,
  );
  int startWeek = (initialWeeks.isNotEmpty ? initialWeeks.first : 1).clamp(
    1,
    maxWeekOption,
  );
  int endWeek = (initialWeeks.isNotEmpty ? initialWeeks.last : 16).clamp(
    startWeek,
    maxWeekOption,
  );
  int weekParity = 0; // 0 全部, 1 单周, 2 双周
  bool weekRangeDirty = false;
  if (initialWeeks.length >= 2) {
    final bool allOdd = initialWeeks.every((int w) => w.isOdd);
    final bool allEven = initialWeeks.every((int w) => w.isEven);
    final int expectedLen = <int>[
      for (int w = startWeek; w <= endWeek; w++)
        if ((!allOdd && !allEven) || (allOdd && w.isOdd) || (allEven && w.isEven))
          w,
    ].length;
    if (expectedLen == initialWeeks.length) {
      weekParity = allOdd ? 1 : (allEven ? 2 : 0);
    }
  }

  InputDecoration compactDropdownDecoration(String label) => InputDecoration(
    labelText: label,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
  );

  showPrismSheet<void>(
    context: context,
    title: editing == null ? '手动添加课程' : '编辑课程',
    builder: (BuildContext ctx) {
      return PrismDisposableScope<
        ({
          TextEditingController name,
          TextEditingController teacher,
          TextEditingController room,
        })
      >(
        create: () => (
          name: TextEditingController(text: initialName),
          teacher: TextEditingController(text: initialTeacher),
          room: TextEditingController(text: initialRoom),
        ),
        onDispose: (ctrls) {
          ctrls.name.dispose();
          ctrls.teacher.dispose();
          ctrls.room.dispose();
        },
        builder: (BuildContext ctx, ctrls) {
          return StatefulBuilder(
            builder: (BuildContext ctx, StateSetter setSheetState) {
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    TextField(
                      controller: ctrls.name,
                      decoration: const InputDecoration(labelText: '课程名称'),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: TextField(
                            controller: ctrls.teacher,
                            decoration: const InputDecoration(labelText: '教师'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: ctrls.room,
                            decoration: const InputDecoration(labelText: '教室'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: day,
                            isExpanded: true,
                            iconSize: 18,
                            decoration: compactDropdownDecoration('星期'),
                            items: List<DropdownMenuItem<int>>.generate(
                              7,
                              (int i) => DropdownMenuItem<int>(
                                value: i + 1,
                                child: Text(
                                  '周${_kDayHeaders[i]}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            onChanged: (int? v) {
                              if (v != null) setSheetState(() => day = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: startNode,
                            isExpanded: true,
                            iconSize: 18,
                            decoration: compactDropdownDecoration('起始节'),
                            items: List<DropdownMenuItem<int>>.generate(
                              12,
                              (int i) => DropdownMenuItem<int>(
                                value: i + 1,
                                child: Text(
                                  '第${i + 1}节',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            onChanged: (int? v) {
                              if (v != null) {
                                setSheetState(() {
                                  startNode = v;
                                  if (endNode < startNode) endNode = startNode;
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            key: ValueKey<int>(endNode),
                            initialValue: endNode,
                            isExpanded: true,
                            iconSize: 18,
                            decoration: compactDropdownDecoration('结束节'),
                            items: List<DropdownMenuItem<int>>.generate(
                              12,
                              (int i) => DropdownMenuItem<int>(
                                value: i + 1,
                                child: Text(
                                  '第${i + 1}节',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            onChanged: (int? v) {
                              if (v != null && v >= startNode) {
                                setSheetState(() => endNode = v);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: startWeek,
                            isExpanded: true,
                            iconSize: 18,
                            decoration: compactDropdownDecoration('起始周'),
                            items: List<DropdownMenuItem<int>>.generate(
                              maxWeekOption,
                              (int i) => DropdownMenuItem<int>(
                                value: i + 1,
                                child: Text(
                                  '第${i + 1}周',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            onChanged: (int? v) {
                              if (v != null) {
                                setSheetState(() {
                                  startWeek = v;
                                  if (endWeek < startWeek) endWeek = startWeek;
                                  weekRangeDirty = true;
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            key: ValueKey<int>(endWeek),
                            initialValue: endWeek,
                            isExpanded: true,
                            iconSize: 18,
                            decoration: compactDropdownDecoration('结束周'),
                            items: List<DropdownMenuItem<int>>.generate(
                              maxWeekOption,
                              (int i) => DropdownMenuItem<int>(
                                value: i + 1,
                                child: Text(
                                  '第${i + 1}周',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            onChanged: (int? v) {
                              if (v != null && v >= startWeek) {
                                setSheetState(() {
                                  endWeek = v;
                                  weekRangeDirty = true;
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    PrismSegmentedControl<int>(
                      height: 36,
                      selected: weekParity,
                      onChanged: (int v) => setSheetState(() {
                        weekParity = v;
                        weekRangeDirty = true;
                      }),
                      items: const <PrismSegmentItem<int>>[
                        PrismSegmentItem<int>(value: 0, label: '全部周'),
                        PrismSegmentItem<int>(value: 1, label: '仅单周'),
                        PrismSegmentItem<int>(value: 2, label: '仅双周'),
                      ],
                    ),
                    const SizedBox(height: PrismSpacing.md),
                    FilledButton(
                      onPressed: () {
                        final String title = ctrls.name.text.trim();
                        if (title.isEmpty) return;
                        final String teacher = ctrls.teacher.text.trim();
                        final String room = ctrls.room.text.trim();
                        final List<int> weeks =
                            (!weekRangeDirty && initialWeeks.isNotEmpty)
                            ? List<int>.from(initialWeeks)
                            : <int>[
                                for (int w = startWeek; w <= endWeek; w++)
                                  if (weekParity == 0 ||
                                      (weekParity == 1 && w.isOdd) ||
                                      (weekParity == 2 && w.isEven))
                                    w,
                              ];
                        final CourseSlot nextSlot = CourseSlot(
                          dayOfWeek: day,
                          startNode: startNode,
                          endNode: endNode,
                          weeks: weeks,
                          teacher: teacher,
                          room: room,
                        );
                        final CourseItem next = CourseItem(
                          id:
                              editing?.id ??
                              'manual_${DateTime.now().millisecondsSinceEpoch}',
                          name: title,
                          code: editing?.code ?? '',
                          credit: editing?.credit,
                          isManual: editing?.isManual ?? true,
                          slots: <CourseSlot>[nextSlot],
                        );
                        Navigator.of(ctx).pop();
                        if (editing == null) {
                          unawaited(controller.addManualCourse(next));
                        } else {
                          unawaited(
                            controller.updateCourse(
                              next,
                              slotIndex: editingSlotIndex,
                              updatedSlot: nextSlot,
                            ),
                          );
                        }
                      },
                      child: Text(editing == null ? '保存到课表' : '保存修改'),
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

/// 删除单周或整门课程确认弹窗。
void showTimetableDeleteScopeSheet(
  BuildContext context, {
  required TimetableController controller,
  required ScheduledClass scheduled,
  required int selectedWeek,
}) {
  showPrismSheet<void>(
    context: context,
    title: '删除「${scheduled.course.name}」',
    builder: (BuildContext ctx) {
      final PrismPalette p = PrismPalette.of(ctx);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        child: PrismListGroup(
          children: <Widget>[
            PrismListTile(
              title: '仅删除第 $selectedWeek 周的这一节',
              subtitle: '保留其他教学周与该课其余上课时间',
              leadingIcon: Icons.event_busy_outlined,
              leadingTint: p.warning,
              onTap: () {
                Navigator.of(ctx).pop();
                unawaited(
                  controller.removeSlotInWeek(
                    courseId: scheduled.course.id,
                    targetSlot: scheduled.slot,
                    week: selectedWeek,
                  ),
                );
              },
            ),
            PrismListTile(
              title: '删除整门课程（全部周次）',
              subtitle: '彻底移除该课程的所有上课时段（可在课表管理恢复教务课程）',
              leadingIcon: Icons.delete_forever_outlined,
              leadingTint: p.danger,
              onTap: () {
                Navigator.of(ctx).pop();
                unawaited(controller.removeCourse(scheduled.course.id));
              },
            ),
          ],
        ),
      );
    },
  );
}

/// 切换教学周弹窗（4 列等宽周历网格：含每周起止日期、课节数、本周与考试周标识及一键回本周）。
void showTimetableWeekPickerSheet(
  BuildContext context, {
  required AhpuSemesterCalendar sem,
  required TimetableSnapshot? snapshot,
  required int selectedWeek,
  required ValueChanged<int> onWeekSelected,
}) {
  showPrismSheet<void>(
    context: context,
    title: '切换教学周',
    builder: (BuildContext ctx) {
      final PrismPalette p = PrismPalette.of(ctx);
      final int curWeek = sem.weekOf(DateTime.now()).clamp(1, sem.maxWeeks);
      final Set<int> examWeeks = <int>{};
      if (snapshot != null) {
        for (final ExamItem ex in snapshot.exams) {
          final int ew = sem.weekOf(ex.date);
          if (ew >= 1 && ew <= sem.maxWeeks) {
            examWeeks.add(ew);
          }
        }
      }

      const int cols = 4;
      final int rowCount = (sem.maxWeeks + cols - 1) ~/ cols;
      final List<DateTime> selectedDates = sem.datesOfWeek(selectedWeek);
      final String selectedRange =
          '${selectedDates.first.month}.${selectedDates.first.day}–${selectedDates.last.month}.${selectedDates.last.day}';

      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: ShapeDecoration(
                color: p.surfaceBlock,
                shape: PrismShape.rounded(PrismRadius.md),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '当前查看：第 $selectedWeek 周（$selectedRange）',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTypography.footnote.copyWith(
                            color: p.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          examWeeks.isEmpty
                              ? '支持点击任一周次跳转，或在课表页左右滑动切周'
                              : '橙色「考」标记表示该教学周有考试安排',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTypography.caption2.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selectedWeek != curWeek) ...<Widget>[
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        onWeekSelected(curWeek);
                      },
                      child: Text('回第$curWeek周'),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            for (int r = 0; r < rowCount; r++) ...<Widget>[
              if (r > 0) const SizedBox(height: 8),
              Row(
                children: List<Widget>.generate(cols, (int c) {
                  final int w = r * cols + c + 1;
                  if (w > sem.maxWeeks) {
                    return const Expanded(child: SizedBox.shrink());
                  }
                  final bool selected = w == selectedWeek;
                  final bool isCur = w == curWeek;
                  final bool hasExam = examWeeks.contains(w);
                  int count = 0;
                  if (snapshot != null) {
                    for (int d = 1; d <= 7; d++) {
                      count += snapshot.classesOn(week: w, dayOfWeek: d).length;
                    }
                  }
                  final List<DateTime> wDates = sem.datesOfWeek(w);
                  final String wRange =
                      '${wDates.first.month}.${wDates.first.day}-${wDates.last.month}.${wDates.last.day}';

                  final Color bg = selected
                      ? p.accent
                      : (isCur ? p.accentContainer : p.surfaceBlock);
                  final Color fg = selected
                      ? p.onAccent
                      : (isCur ? p.onAccentContainer : p.textPrimary);
                  final Color subFg = selected
                      ? p.onAccent.withValues(alpha: 0.85)
                      : (isCur
                            ? p.onAccentContainer.withValues(alpha: 0.8)
                            : p.textSecondary);

                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: c == 0 ? 0 : 4,
                        right: c == cols - 1 ? 0 : 4,
                      ),
                      child: GestureDetector(
                        onTap: () {
                          Navigator.of(ctx).pop();
                          onWeekSelected(w);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 8,
                          ),
                          decoration: ShapeDecoration(
                            color: bg,
                            shape: PrismShape.rounded(
                              PrismRadius.md,
                              side: isCur && !selected
                                  ? BorderSide(color: p.accent, width: 1.2)
                                  : BorderSide.none,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Flexible(
                                    child: Text(
                                      '第$w周',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: fg,
                                      ),
                                    ),
                                  ),
                                  if (hasExam) ...<Widget>[
                                    const SizedBox(width: 2),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 3,
                                        vertical: 0.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? p.onAccent.withValues(alpha: 0.22)
                                            : p.warningContainer,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        '考',
                                        style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w700,
                                          color: selected
                                              ? p.onAccent
                                              : p.onWarningContainer,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                wRange,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  color: subFg,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isCur
                                    ? (count > 0 ? '本周·$count节' : '本周')
                                    : (count > 0 ? '$count节' : '无课'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: isCur
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: subFg,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          ],
        ),
      );
    },
  );
}

/// 切换教务学期弹窗。
void showTimetableTermPickerSheet(
  BuildContext context, {
  required TimetableController controller,
}) {
  final List<EamsTermOption> terms = controller.terms;
  if (terms.isEmpty) {
    unawaited(controller.sync());
    return;
  }
  showPrismSheet<void>(
    context: context,
    title: '切换教务学期',
    builder: (BuildContext ctx) {
      final String? current = controller.snapshot?.termCode;
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: <Widget>[
          PrismListGroup(
            children: terms
                .map(
                  (EamsTermOption t) => PrismListTile(
                    title: t.displayName,
                    subtitle: t.termCode,
                    showChevron: false,
                    trailing: t.termCode == current
                        ? const Icon(Icons.check_rounded, size: 18)
                        : null,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(controller.sync(termCode: t.termCode));
                    },
                  ),
                )
                .toList(growable: false),
          ),
        ],
      );
    },
  );
}

/// 某日二课钉选活动日程弹窗。
void showTimetablePinnedEventsSheet(
  BuildContext context, {
  required DateTime date,
  required List<TimetablePinnedEvent> events,
}) {
  showPrismSheet<void>(
    context: context,
    title: '${date.month}月${date.day}日 · 二课活动日程',
    builder: (BuildContext ctx) {
      final PrismPalette p = PrismPalette.of(ctx);
      return ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        itemCount: events.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, int i) {
          final TimetablePinnedEvent e = events[i];
          return PrismCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    if (e.category.isNotEmpty) ...<Widget>[
                      PrismStatusChip(
                        label: e.category,
                        backgroundColor: p.accentContainer,
                        foregroundColor: p.onAccentContainer,
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (e.isLongTerm)
                      PrismStatusChip(
                        label: '长期活动',
                        backgroundColor: p.surfaceBlock,
                        foregroundColor: p.textSecondary,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  e.title,
                  style: PrismTypography.headline.copyWith(
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${e.startTime}${e.endTime.isEmpty ? '' : ' ～ ${e.endTime}'}'
                  '${e.location.isEmpty ? '' : '\n地点：${e.location}'}',
                  style: PrismTypography.caption1.copyWith(
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

/// 添加课程作业 DDL 或课堂随手记弹窗（使用 PrismDisposableScope 托管输入框）。
void showCourseTodoFormSheet(
  BuildContext context, {
  String courseName = '',
  TimetableAddonsStore? store,
}) {
  final TimetableAddonsStore effectiveStore =
      store ?? TimetableAddonsStore.instance;
  final bool hasCourse = courseName.trim().isNotEmpty;
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);
  int presetIndex = 0; // 0: 不设截止, 1: 今天, 2: 明天, 3: 3天后, 4: 自定义日期
  DateTime? pickedDue;

  showPrismSheet<void>(
    context: context,
    title: hasCourse ? '${courseName.trim()} · 添加待办 / 笔记' : '添加课程待办 / 笔记',
    builder: (BuildContext ctx) {
      return PrismDisposableScope<
        ({
          TextEditingController course,
          TextEditingController title,
          TextEditingController note,
        })
      >(
        create: () => (
          course: TextEditingController(text: courseName.trim()),
          title: TextEditingController(),
          note: TextEditingController(),
        ),
        onDispose: (ctrls) {
          ctrls.course.dispose();
          ctrls.title.dispose();
          ctrls.note.dispose();
        },
        builder: (BuildContext ctx, ctrls) {
          return StatefulBuilder(
            builder: (BuildContext ctx, StateSetter setSheetState) {
              final PrismPalette p = PrismPalette.of(ctx);

              Widget dueChip({
                required String label,
                required bool selected,
                required VoidCallback onTap,
              }) {
                return PrismStatusChip(
                  label: label,
                  backgroundColor: selected ? p.accent : p.surfaceBlock,
                  foregroundColor: selected ? p.onAccent : p.textSecondary,
                  onTap: onTap,
                );
              }

              final String customLabel =
                  presetIndex == 4 && pickedDue != null
                  ? '${pickedDue!.month}月${pickedDue!.day}日'
                  : '自定义日期';

              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (!hasCourse) ...<Widget>[
                      TextField(
                        controller: ctrls.course,
                        decoration: const InputDecoration(
                          labelText: '所属课程（选填）',
                          hintText: '留空默认归入「通用课程」',
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: ctrls.title,
                      decoration: const InputDecoration(
                        labelText: '待办事项 / 作业标题',
                        hintText: '例如：完成第 3 章课后习题',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: ctrls.note,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: '课堂随手记（选填）',
                        hintText: '记录重点、提交方式或老师要求',
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '截止日期（DDL）',
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        dueChip(
                          label: '不设截止',
                          selected: presetIndex == 0,
                          onTap: () => setSheetState(() {
                            presetIndex = 0;
                            pickedDue = null;
                          }),
                        ),
                        dueChip(
                          label: '今天',
                          selected: presetIndex == 1,
                          onTap: () => setSheetState(() {
                            presetIndex = 1;
                            pickedDue = today;
                          }),
                        ),
                        dueChip(
                          label: '明天',
                          selected: presetIndex == 2,
                          onTap: () => setSheetState(() {
                            presetIndex = 2;
                            pickedDue = today.add(const Duration(days: 1));
                          }),
                        ),
                        dueChip(
                          label: '3天后',
                          selected: presetIndex == 3,
                          onTap: () => setSheetState(() {
                            presetIndex = 3;
                            pickedDue = today.add(const Duration(days: 3));
                          }),
                        ),
                        dueChip(
                          label: customLabel,
                          selected: presetIndex == 4,
                          onTap: () async {
                            final DateTime initial = pickedDue ?? today;
                            final DateTime? picked = await showDatePicker(
                              context: ctx,
                              initialDate: initial,
                              firstDate: DateTime(2024),
                              lastDate: DateTime(2035),
                            );
                            if (picked != null && ctx.mounted) {
                              setSheetState(() {
                                presetIndex = 4;
                                pickedDue = DateTime(
                                  picked.year,
                                  picked.month,
                                  picked.day,
                                );
                              });
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: PrismSpacing.md),
                    FilledButton(
                      onPressed: () {
                        final String title = ctrls.title.text.trim();
                        if (title.isEmpty) return;
                        final String targetCourse = hasCourse
                            ? courseName.trim()
                            : ctrls.course.text.trim();
                        final String note = ctrls.note.text.trim();
                        Navigator.of(ctx).pop();
                        unawaited(
                          effectiveStore.addCourseTodo(
                            courseName: targetCourse,
                            title: title,
                            note: note,
                            dueAt: pickedDue,
                          ),
                        );
                      },
                      child: const Text('保存待办'),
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

/// 全部课程待办与随手记总览弹层（供首页快捷查看全部、勾选、删除与新增）。
void showAllCourseTodosSheet(
  BuildContext context, {
  TimetableAddonsStore? store,
}) {
  final TimetableAddonsStore effectiveStore =
      store ?? TimetableAddonsStore.instance;
  showPrismSheet<void>(
    context: context,
    title: '课程作业 DDL & 课堂随手记',
    builder: (BuildContext ctx) {
      return ListenableBuilder(
        listenable: effectiveStore,
        builder: (BuildContext ctx, _) {
          final PrismPalette p = PrismPalette.of(ctx);
          final DateTime now = DateTime.now();
          final List<CourseTodoItem> all = List<CourseTodoItem>.from(
            effectiveStore.todos,
          )..sort((CourseTodoItem a, CourseTodoItem b) {
            if (a.done != b.done) return a.done ? 1 : -1;
            final DateTime? da = a.dueAt;
            final DateTime? db = b.dueAt;
            if (da != null && db != null) return da.compareTo(db);
            if (da != null) return -1;
            if (db != null) return 1;
            return a.createdAt.compareTo(b.createdAt);
          });

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (all.isEmpty)
                  PrismBlock(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        '暂无课程待办或课堂笔记，点击下方按钮即可快速记录',
                        style: PrismTypography.footnote.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  )
                else
                  PrismBlock(
                    child: Column(
                      children: <Widget>[
                        for (int i = 0; i < all.length; i++) ...<Widget>[
                          _CourseTodoRow(
                            item: all[i],
                            now: now,
                            showCourseName: true,
                            onToggle: () => unawaited(
                              effectiveStore.toggleCourseTodo(all[i].id),
                            ),
                            onDelete: () => unawaited(
                              effectiveStore.deleteCourseTodo(all[i].id),
                            ),
                          ),
                          if (i < all.length - 1)
                            Divider(height: 12, color: p.divider),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: PrismSpacing.md),
                FilledButton.icon(
                  onPressed: () =>
                      showCourseTodoFormSheet(ctx, store: effectiveStore),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('添加待办 / 笔记'),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

class _CourseTodosSection extends StatelessWidget {
  const _CourseTodosSection({
    required this.courseName,
    required this.store,
  });

  final String courseName;
  final TimetableAddonsStore store;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (BuildContext context, _) {
        final PrismPalette p = PrismPalette.of(context);
        final DateTime now = DateTime.now();
        final List<CourseTodoItem> items = store.todosForCourse(courseName);
        final int pendingCount = items
            .where((CourseTodoItem item) => !item.done)
            .length;

        return PrismBlock(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.checklist_rounded, size: 16, color: p.accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '课程作业 DDL & 课堂随手记',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTypography.subheadline.copyWith(
                        color: p.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (pendingCount > 0)
                    Text(
                      '$pendingCount 项待办',
                      style: PrismTypography.caption2.copyWith(
                        color: p.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (items.isEmpty)
                Text(
                  '暂无该课程的作业截止或随手记',
                  style: PrismTypography.caption1.copyWith(
                    color: p.textSecondary,
                  ),
                )
              else
                Column(
                  children: <Widget>[
                    for (int i = 0; i < items.length; i++) ...<Widget>[
                      _CourseTodoRow(
                        item: items[i],
                        now: now,
                        showCourseName: false,
                        onToggle: () =>
                            unawaited(store.toggleCourseTodo(items[i].id)),
                        onDelete: () =>
                            unawaited(store.deleteCourseTodo(items[i].id)),
                      ),
                      if (i < items.length - 1)
                        Divider(height: 10, color: p.divider),
                    ],
                  ],
                ),
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: () => showCourseTodoFormSheet(
                  context,
                  courseName: courseName,
                  store: store,
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('添加待办 / 笔记'),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CourseTodoRow extends StatelessWidget {
  const _CourseTodoRow({
    required this.item,
    required this.now,
    required this.showCourseName,
    required this.onToggle,
    required this.onDelete,
  });

  final CourseTodoItem item;
  final DateTime now;
  final bool showCourseName;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final String? dueLabel = item.dueLabelAt(now);
    final int? days = item.daysUntilDueAt(now);
    final bool overdue = item.isOverdueAt(now);
    final bool urgent = !item.done && days != null && days <= 1;

    final Color chipBg = item.done
        ? p.surfaceInset
        : (overdue || urgent
              ? p.dangerContainer
              : (days != null && days <= 3
                    ? p.warningContainer
                    : p.accentContainer));
    final Color chipFg = item.done
        ? p.textTertiary
        : (overdue || urgent
              ? p.onDangerContainer
              : (days != null && days <= 3
                    ? p.onWarningContainer
                    : p.onAccentContainer));

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 32,
          height: 32,
          child: Checkbox(
            value: item.done,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            activeColor: p.accent,
            onChanged: (_) => onToggle(),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: PrismTypography.footnote.copyWith(
                  color: item.done ? p.textTertiary : p.textPrimary,
                  fontWeight: FontWeight.w600,
                  decoration: item.done
                      ? TextDecoration.lineThrough
                      : TextDecoration.none,
                ),
              ),
              if (showCourseName && item.courseName.isNotEmpty) ...<Widget>[
                const SizedBox(height: 1),
                Text(
                  item.courseName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.caption2.copyWith(
                    color: p.textSecondary,
                  ),
                ),
              ],
              if (item.note.isNotEmpty) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  item.note,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.caption2.copyWith(
                    color: item.done ? p.textTertiary : p.textSecondary,
                  ),
                ),
              ],
              if (dueLabel != null) ...<Widget>[
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: ShapeDecoration(
                    color: chipBg,
                    shape: PrismShape.pill(),
                  ),
                  child: Text(
                    dueLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PrismTypography.caption2.copyWith(
                      color: chipFg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        IconButton(
          tooltip: '删除待办',
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          padding: EdgeInsets.zero,
          onPressed: onDelete,
          icon: Icon(
            Icons.delete_outline_rounded,
            size: 18,
            color: p.textTertiary,
          ),
        ),
      ],
    );
  }
}

/// 详情弹窗通用图文行。
class TimetableDetailRow extends StatelessWidget {
  const TimetableDetailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          height: 22,
          child: Center(child: Icon(icon, size: 16, color: p.accent)),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 68,
          child: Padding(
            padding: const EdgeInsets.only(top: 1.5),
            child: Text(
              label,
              style: PrismTypography.footnote.copyWith(
                color: p.textSecondary,
                height: 1.35,
              ),
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: PrismTypography.body.copyWith(
              color: p.textPrimary,
              fontWeight: FontWeight.w500,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

String _describeWeekParity(List<int> weeks) {
  if (weeks.length < 2) return '';
  final bool allOdd = weeks.every((int w) => w.isOdd);
  if (allOdd) return '单周';
  final bool allEven = weeks.every((int w) => w.isEven);
  if (allEven) return '双周';
  return '';
}
