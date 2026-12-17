import 'package:flutter/material.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import 'timetable_controller.dart';
import 'timetable_models.dart';

/// 12 节次安工程周课表页（支持切换教学周、多学期同步、手动加课与课程/教师详情弹层）。
class TimetablePage extends StatefulWidget {
  const TimetablePage({super.key, required this.controller});

  final TimetableController controller;

  @override
  State<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends State<TimetablePage> {
  static const double _rowHeight = 56.0;
  static const double _axisWidth = 42.0;
  static const List<String> _dayHeaders = <String>[
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];
  static const List<Color> _courseTints = <Color>[
    Color(0xFF0082EF),
    Color(0xFF0D9488),
    Color(0xFFEA580C),
    Color(0xFF7C3AED),
    Color(0xFFDC2655),
    Color(0xFF2563EB),
    Color(0xFF059669),
    Color(0xFFD97706),
  ];

  late int _selectedWeek;

  @override
  void initState() {
    super.initState();
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(
      DateTime.now(),
    );
    _selectedWeek = sem.weekOf(DateTime.now()).clamp(1, sem.maxWeeks);
    if (widget.controller.snapshot == null) {
      widget.controller.sync();
    }
  }

  Color _colorForCourse(String name) {
    final int hash = name.codeUnits.fold<int>(0, (int a, int b) => a + b * 31);
    return _courseTints[hash.abs() % _courseTints.length];
  }

  void _showWeekPicker(AhpuSemesterCalendar sem) {
    showPrismSheet<void>(
      context: context,
      title: '切换教学周',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        final int curWeek = sem.weekOf(DateTime.now()).clamp(1, sem.maxWeeks);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List<Widget>.generate(sem.maxWeeks, (int i) {
              final int w = i + 1;
              final bool selected = w == _selectedWeek;
              final bool isCur = w == curWeek;
              return PrismStatusChip(
                label: isCur ? '第$w周(本周)' : '第$w周',
                backgroundColor: selected ? p.accent : p.surfaceBlock,
                foregroundColor: selected ? p.onAccent : p.textPrimary,
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() => _selectedWeek = w);
                },
              );
            }),
          ),
        );
      },
    );
  }

  void _showCourseDetail(ScheduledClass sc) {
    showPrismSheet<void>(
      context: context,
      title: sc.course.name,
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        final String startTime =
            AhpuCalendar.standardPeriods[(sc.slot.startNode - 1).clamp(0, 11)].start;
        final String endTime =
            AhpuCalendar.standardPeriods[(sc.slot.endNode - 1).clamp(0, 11)].end;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PrismBlock(
                child: Column(
                  children: <Widget>[
                    _DetailLine(
                      icon: Icons.person_outline_rounded,
                      label: '任课教师',
                      value: sc.slot.teacher.isEmpty ? '教务未标注' : sc.slot.teacher,
                    ),
                    const SizedBox(height: 10),
                    _DetailLine(
                      icon: Icons.location_on_outlined,
                      label: '上课地点',
                      value: sc.slot.room.isEmpty ? '待定' : sc.slot.room,
                    ),
                    const SizedBox(height: 10),
                    _DetailLine(
                      icon: Icons.schedule_rounded,
                      label: '上课节次',
                      value:
                          '周${_dayHeaders[sc.slot.dayOfWeek - 1]} 第${sc.slot.startNode}-${sc.slot.endNode}节（$startTime-$endTime）',
                    ),
                    const SizedBox(height: 10),
                    _DetailLine(
                      icon: Icons.date_range_rounded,
                      label: '生效周次',
                      value: sc.slot.weeksLabel,
                    ),
                    if (sc.course.credit != null) ...<Widget>[
                      const SizedBox(height: 10),
                      _DetailLine(
                        icon: Icons.school_outlined,
                        label: '学分',
                        value: '${sc.course.credit}',
                      ),
                    ],
                  ],
                ),
              ),
              if (sc.course.isManual) ...<Widget>[
                const SizedBox(height: PrismSpacing.md),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: p.danger),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    widget.controller.removeCourse(sc.course.id);
                  },
                  child: const Text('删除手动添加的课程'),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  void _showAddCourseSheet() {
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController teacherCtrl = TextEditingController();
    final TextEditingController roomCtrl = TextEditingController();
    int day = 1;
    int startNode = 1;
    int endNode = 2;

    showPrismSheet<void>(
      context: context,
      title: '手动添加课程',
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setSheetState) {
            final PrismPalette p = PrismPalette.of(ctx);
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: '课程名称',
                      filled: true,
                      fillColor: p.surfaceBlock,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(PrismRadius.md),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: teacherCtrl,
                          decoration: InputDecoration(
                            labelText: '任课教师',
                            filled: true,
                            fillColor: p.surfaceBlock,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(PrismRadius.md),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: roomCtrl,
                          decoration: InputDecoration(
                            labelText: '教室',
                            filled: true,
                            fillColor: p.surfaceBlock,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(PrismRadius.md),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: day,
                          decoration: InputDecoration(
                            labelText: '星期',
                            filled: true,
                            fillColor: p.surfaceBlock,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(PrismRadius.md),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          items: List<DropdownMenuItem<int>>.generate(
                            7,
                            (int i) => DropdownMenuItem<int>(
                              value: i + 1,
                              child: Text('周${_dayHeaders[i]}'),
                            ),
                          ),
                          onChanged: (int? v) {
                            if (v != null) setSheetState(() => day = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: startNode,
                          decoration: InputDecoration(
                            labelText: '开始节',
                            filled: true,
                            fillColor: p.surfaceBlock,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(PrismRadius.md),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          items: List<DropdownMenuItem<int>>.generate(
                            12,
                            (int i) => DropdownMenuItem<int>(
                              value: i + 1,
                              child: Text('第${i + 1}节'),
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
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: endNode,
                          decoration: InputDecoration(
                            labelText: '结束节',
                            filled: true,
                            fillColor: p.surfaceBlock,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(PrismRadius.md),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          items: List<DropdownMenuItem<int>>.generate(
                            12,
                            (int i) => DropdownMenuItem<int>(
                              value: i + 1,
                              child: Text('第${i + 1}节'),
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
                  const SizedBox(height: PrismSpacing.md),
                  FilledButton(
                    onPressed: () {
                      final String name = nameCtrl.text.trim();
                      if (name.isEmpty) return;
                      Navigator.of(ctx).pop();
                      widget.controller.addManualCourse(
                        CourseItem(
                          id: 'manual_${DateTime.now().millisecondsSinceEpoch}',
                          name: name,
                          isManual: true,
                          slots: <CourseSlot>[
                            CourseSlot(
                              dayOfWeek: day,
                              startNode: startNode,
                              endNode: endNode,
                              weeks: List<int>.generate(18, (int i) => i + 1),
                              teacher: teacherCtrl.text.trim(),
                              room: roomCtrl.text.trim(),
                            ),
                          ],
                        ),
                      );
                    },
                    child: const Text('添加到课表'),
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
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(now);
    final int currentWeek = sem.weekOf(now).clamp(1, sem.maxWeeks);
    final List<DateTime> weekDates = sem.datesOfWeek(_selectedWeek);

    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: () => _showWeekPicker(sem),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text('第 $_selectedWeek 周'),
              const SizedBox(width: 4),
              const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
              if (_selectedWeek != currentWeek)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Text(
                    '(非本周)',
                    style: PrismTypography.caption1.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '手动加课',
            onPressed: _showAddCourseSheet,
            icon: const Icon(Icons.add_rounded),
          ),
          IconButton(
            tooltip: '同步教务课表',
            onPressed: widget.controller.loading
                ? null
                : () => widget.controller.sync(),
            icon: widget.controller.loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, _) {
          final TimetableSnapshot? snap = widget.controller.snapshot;

          return Column(
            children: <Widget>[
              if (widget.controller.error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                  child: PrismCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    radius: PrismRadius.md,
                    color: p.warningContainer,
                    elevated: false,
                    child: Text(
                      widget.controller.error!,
                      style: PrismTypography.caption1.copyWith(
                        color: p.onWarningContainer,
                      ),
                    ),
                  ),
                ),
              // 顶部星期与日期栏
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: p.surfaceCard,
                  border: Border(bottom: BorderSide(color: p.divider)),
                ),
                child: Row(
                  children: <Widget>[
                    SizedBox(
                      width: _axisWidth,
                      child: Text(
                        '${weekDates.first.month}月',
                        textAlign: TextAlign.center,
                        style: PrismTypography.caption2.copyWith(
                          color: p.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    for (int i = 0; i < 7; i++)
                      Expanded(
                        child: _DayHeaderCell(
                          weekday: _dayHeaders[i],
                          day: weekDates[i].day,
                          isToday: weekDates[i].year == now.year &&
                              weekDates[i].month == now.month &&
                              weekDates[i].day == now.day,
                        ),
                      ),
                  ],
                ),
              ),
              // 12 节次周网格
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: SizedBox(
                    height: 12 * _rowHeight,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        // 左侧节次与作息时间轴
                        SizedBox(
                          width: _axisWidth,
                          child: Column(
                            children: AhpuCalendar.standardPeriods.map((
                              AhpuBellPeriod period,
                            ) {
                              return SizedBox(
                                height: _rowHeight,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    Text(
                                      '${period.node}',
                                      style: PrismTypography.caption1.copyWith(
                                        color: p.textPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      period.start,
                                      style: const TextStyle(
                                        fontSize: 9,
                                        height: 1.2,
                                      ).copyWith(color: p.textTertiary),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(growable: false),
                          ),
                        ),
                        // 右侧 7 列课程块网格
                        Expanded(
                          child: LayoutBuilder(
                            builder: (BuildContext context, BoxConstraints box) {
                              final double colW = box.maxWidth / 7;
                              return Stack(
                                children: <Widget>[
                                  // 淡雅网格线
                                  for (int r = 1; r < 12; r++)
                                    Positioned(
                                      top: r * _rowHeight,
                                      left: 0,
                                      right: 0,
                                      child: Container(
                                        height: 0.6,
                                        color: p.hairline,
                                      ),
                                    ),
                                  if (snap != null)
                                    for (int d = 1; d <= 7; d++)
                                      for (final ScheduledClass sc in snap.classesOn(
                                        week: _selectedWeek,
                                        dayOfWeek: d,
                                      ))
                                        Positioned(
                                          left: (d - 1) * colW + 2,
                                          top: (sc.slot.startNode - 1) * _rowHeight + 2,
                                          width: colW - 4,
                                          height: sc.slot.span * _rowHeight - 4,
                                          child: _CourseCellCard(
                                            sc: sc,
                                            tint: _colorForCourse(sc.course.name),
                                            onTap: () => _showCourseDetail(sc),
                                          ),
                                        ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DayHeaderCell extends StatelessWidget {
  const _DayHeaderCell({
    required this.weekday,
    required this.day,
    required this.isToday,
  });

  final String weekday;
  final int day;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: isToday
          ? ShapeDecoration(
              color: p.accentContainer,
              shape: PrismShape.rounded(PrismRadius.sm),
            )
          : null,
      child: Column(
        children: <Widget>[
          Text(
            weekday,
            style: PrismTypography.caption2.copyWith(
              color: isToday ? p.onAccentContainer : p.textSecondary,
              fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            '$day',
            style: PrismTypography.caption2.copyWith(
              color: isToday ? p.onAccentContainer : p.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

class _CourseCellCard extends StatelessWidget {
  const _CourseCellCard({
    required this.sc,
    required this.tint,
    required this.onTap,
  });

  final ScheduledClass sc;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final Color bg = Color.lerp(
      p.surfaceCard,
      tint,
      p.isDark ? 0.28 : 0.16,
    )!;
    final Color fg = p.isDark
        ? Color.lerp(tint, Colors.white, 0.65)!
        : Color.lerp(tint, Colors.black, 0.35)!;

    return PrismPressSurface(
      radius: 10,
      scaleDown: 0.96,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: ShapeDecoration(
          color: bg,
          shape: PrismShape.rounded(
            10,
            side: BorderSide(
              color: tint.withValues(alpha: p.isDark ? 0.35 : 0.25),
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              sc.course.name,
              maxLines: sc.slot.span >= 3 ? 3 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.2,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
            if (sc.slot.room.isNotEmpty) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                '@${sc.slot.room}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  height: 1.15,
                  color: fg.withValues(alpha: 0.88),
                ),
              ),
            ],
            if (sc.slot.teacher.isNotEmpty) ...<Widget>[
              const SizedBox(height: 1),
              Text(
                sc.slot.teacher,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.0,
                  height: 1.15,
                  color: fg.withValues(alpha: 0.78),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({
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
        Icon(icon, size: 17, color: p.textSecondary),
        const SizedBox(width: 8),
        SizedBox(
          width: 64,
          child: Text(
            label,
            style: PrismTypography.footnote.copyWith(color: p.textSecondary),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: PrismTypography.footnote.copyWith(
              color: p.textPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

/// 考试安排分组页（待考 / 已结束 / 考试时间待定）。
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
      widget.controller.sync();
    }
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
          final List<ExamItem> upcoming =
              all.where((ExamItem e) => !e.isFinishedAt(now)).toList();
          final List<ExamItem> finished =
              all.where((ExamItem e) => e.isFinishedAt(now)).toList();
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
                            subtitle: u.remark.isEmpty ? '时间地点待教务处发布' : u.remark,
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
