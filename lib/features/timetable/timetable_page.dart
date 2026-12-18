import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import 'timetable_controller.dart';
import 'timetable_models.dart';
import 'timetable_settings_page.dart';

/// 12 节次安工程周课表页（左右滑动切周、考试卡片叠显、多学期切换、加课/改课、ICS 日历导出与设置）。
class TimetablePage extends StatefulWidget {
  const TimetablePage({super.key, required this.controller});

  final TimetableController controller;

  /// 精简周课表格子内的教室名（移除冗长括号校区后缀，如 `X512(国际工程师学院)` → `X512`），
  /// 完整教室名称仍保留在点击课程后的详情弹窗中。
  static String compactRoomLabel(String raw) {
    String s = raw.trim();
    if (s.isEmpty) return '';
    s = s.replaceAll(
      RegExp(r'[\(（][^\)）]*(?:国际|校区|本部|学院|教学楼)[^\)）]*[\)）]'),
      '',
    );
    s = s.replaceAll(RegExp(r'^@+'), '').trim();
    return s.isEmpty ? raw.trim() : s;
  }

  /// 计算第 `node`（1..12）节在课表网格中的纵向顶部偏移（第 5 节后与第 9 节后留出午休/晚间呼吸带）。
  static double nodeTopOffset(
    int node,
    double rowHeight, {
    double breakGap = 10.0,
  }) {
    final int clamped = node.clamp(1, 12);
    double extra = 0;
    if (clamped >= 6) extra += breakGap;
    if (clamped >= 10) extra += breakGap;
    return (clamped - 1) * rowHeight + extra;
  }

  /// 计算 `startNode..endNode` 跨越的准确像素高度（跨午休/晚间自动含过渡间隙）。
  static double nodeSpanHeight(
    int startNode,
    int endNode,
    double rowHeight, {
    double breakGap = 10.0,
  }) {
    final int s = startNode.clamp(1, 12);
    final int e = endNode.clamp(s, 12);
    final double top = nodeTopOffset(s, rowHeight, breakGap: breakGap);
    final double bottom =
        nodeTopOffset(e, rowHeight, breakGap: breakGap) + rowHeight;
    return bottom - top;
  }

  @override
  State<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends State<TimetablePage> {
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

  late int _selectedWeek;
  late PageController _pageCtrl;

  @override
  void initState() {
    super.initState();
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(
      DateTime.now(),
    );
    _selectedWeek = sem.weekOf(DateTime.now()).clamp(1, sem.maxWeeks);
    _pageCtrl = PageController(initialPage: _selectedWeek - 1);
    if (widget.controller.snapshot == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(widget.controller.sync());
      });
    }
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _jumpToWeek(int week, int maxWeeks) {
    final int target = week.clamp(1, maxWeeks);
    setState(() => _selectedWeek = target);
    if (_pageCtrl.hasClients) {
      _pageCtrl.animateToPage(
        target - 1,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Color _colorForCourse(String name) {
    final List<Color> palette = widget.controller.settings.palette.colors;
    final int hash = name.codeUnits.fold<int>(0, (int a, int b) => a + b * 31);
    return palette[hash.abs() % palette.length];
  }

  void _openSettingsPage() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TimetableSettingsPage(controller: widget.controller),
      ),
    );
  }

  void _showPinnedEventsSheet(DateTime date, List<TimetablePinnedEvent> events) {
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

  void _showWeekPicker(AhpuSemesterCalendar sem, TimetableSnapshot? snap) {
    showPrismSheet<void>(
      context: context,
      title: '切换教学周（支持左右滑动）',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        final int curWeek = sem.weekOf(DateTime.now()).clamp(1, sem.maxWeeks);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List<Widget>.generate(sem.maxWeeks, (int i) {
              final int w = i + 1;
              final bool selected = w == _selectedWeek;
              final bool isCur = w == curWeek;
              int count = 0;
              if (snap != null) {
                for (int d = 1; d <= 7; d++) {
                  count += snap.classesOn(week: w, dayOfWeek: d).length;
                }
              }
              return PrismStatusChip(
                label: isCur
                    ? '第$w周·本周'
                    : (count > 0 ? '第$w周($count)' : '第$w周'),
                backgroundColor: selected
                    ? p.accent
                    : (isCur ? p.accentContainer : p.surfaceBlock),
                foregroundColor: selected
                    ? p.onAccent
                    : (isCur ? p.onAccentContainer : p.textPrimary),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _jumpToWeek(w, sem.maxWeeks);
                },
              );
            }),
          ),
        );
      },
    );
  }

  void _showTermPicker() {
    final List<EamsTermOption> terms = widget.controller.terms;
    if (terms.isEmpty) {
      unawaited(widget.controller.sync());
      return;
    }
    showPrismSheet<void>(
      context: context,
      title: '切换教务学期',
      builder: (BuildContext ctx) {
        final String? current = widget.controller.snapshot?.termCode;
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
                        unawaited(widget.controller.sync(termCode: t.termCode));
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

  void _showDeleteScopeSheet(ScheduledClass sc) {
    showPrismSheet<void>(
      context: context,
      title: '删除「${sc.course.name}」',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
          child: PrismListGroup(
            children: <Widget>[
              PrismListTile(
                title: '仅删除第 $_selectedWeek 周的这一节',
                subtitle: '保留其他教学周与该课其余上课时间',
                leadingIcon: Icons.event_busy_outlined,
                leadingTint: p.warning,
                onTap: () {
                  Navigator.of(ctx).pop();
                  unawaited(
                    widget.controller.removeSlotInWeek(
                      courseId: sc.course.id,
                      targetSlot: sc.slot,
                      week: _selectedWeek,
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
                  unawaited(widget.controller.removeCourse(sc.course.id));
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _showCourseDetail(ScheduledClass sc) {
    final CourseItem c = sc.course;
    final CourseSlot s = sc.slot;
    final int sIdx = (s.startNode - 1).clamp(
      0,
      AhpuCalendar.standardPeriods.length - 1,
    );
    final int eIdx = (s.endNode - 1).clamp(
      0,
      AhpuCalendar.standardPeriods.length - 1,
    );
    final String timeRange =
        '${AhpuCalendar.standardPeriods[sIdx].start} - ${AhpuCalendar.standardPeriods[eIdx].end}';

    showPrismSheet<void>(
      context: context,
      title: c.name,
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PrismBlock(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _DetailRow(
                      icon: Icons.person_outline_rounded,
                      label: '任课教师',
                      value: s.teacher.isEmpty ? '教务暂未公布' : s.teacher,
                    ),
                    const SizedBox(height: 10),
                    _DetailRow(
                      icon: Icons.location_on_outlined,
                      label: '上课地点',
                      value: s.room.isEmpty ? '地点待定' : s.room,
                    ),
                    const SizedBox(height: 10),
                    _DetailRow(
                      icon: Icons.schedule_rounded,
                      label: '节次时间',
                      value:
                          '周${_dayHeaders[s.dayOfWeek - 1]} 第 ${s.startNode}-${s.endNode} 节（$timeRange）',
                    ),
                    const SizedBox(height: 10),
                    _DetailRow(
                      icon: Icons.date_range_rounded,
                      label: '上课周次',
                      value: s.weeksLabel.isEmpty ? '全学期' : s.weeksLabel,
                    ),
                    if (c.code.isNotEmpty || c.credit != null) ...<Widget>[
                      const SizedBox(height: 10),
                      _DetailRow(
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
              const SizedBox(height: PrismSpacing.md),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        final int slotIdx = c.slots.indexOf(s);
                        _showCourseFormSheet(
                          editing: c,
                          editingSlot: s,
                          editingSlotIndex: slotIdx >= 0 ? slotIdx : 0,
                        );
                      },
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('编辑课程'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.danger,
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _showDeleteScopeSheet(sc);
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('删除课程'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  void _showExamDetail(ExamItem exam) {
    showPrismSheet<void>(
      context: context,
      title: '${exam.courseName} · 考试',
      builder: (BuildContext ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: PrismBlock(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _DetailRow(
                  icon: Icons.event_rounded,
                  label: '考试日期',
                  value:
                      '${exam.date.year}年${exam.date.month}月${exam.date.day}日 ${exam.timeRange}',
                ),
                const SizedBox(height: 10),
                _DetailRow(
                  icon: Icons.location_on_outlined,
                  label: '考场座位',
                  value: <String>[
                    if (exam.room.isNotEmpty) exam.room,
                    if (exam.seat.isNotEmpty) '${exam.seat}号座',
                  ].join(' · '),
                ),
                if (exam.batchName.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  _DetailRow(
                    icon: Icons.layers_outlined,
                    label: '考试批次',
                    value: exam.batchName,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  void _showCourseFormSheet({
    CourseItem? editing,
    CourseSlot? editingSlot,
    int? editingSlotIndex,
  }) {
    final CourseSlot? firstSlot =
        editingSlot ??
        (editing != null && editing.slots.isNotEmpty ? editing.slots.first : null);
    final TextEditingController nameCtrl = TextEditingController(
      text: editing?.name ?? '',
    );
    final TextEditingController teacherCtrl = TextEditingController(
      text: firstSlot?.teacher ?? '',
    );
    final TextEditingController roomCtrl = TextEditingController(
      text: firstSlot?.room ?? '',
    );
    int day = firstSlot?.dayOfWeek ?? DateTime.now().weekday;
    int startNode = firstSlot?.startNode ?? 1;
    int endNode = firstSlot?.endNode ?? 2;
    int startWeek = firstSlot != null && firstSlot.weeks.isNotEmpty
        ? firstSlot.weeks.first
        : 1;
    int endWeek = firstSlot != null && firstSlot.weeks.isNotEmpty
        ? firstSlot.weeks.last
        : 16;
    int weekParity = 0; // 0 全部, 1 单周, 2 双周

    showPrismSheet<void>(
      context: context,
      title: editing == null ? '手动添加课程' : '编辑课程',
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setSheetState) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: '课程名称'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: teacherCtrl,
                          decoration: const InputDecoration(labelText: '教师'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: roomCtrl,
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
                          decoration: const InputDecoration(labelText: '星期'),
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
                          decoration: const InputDecoration(labelText: '起始节'),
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
                          decoration: const InputDecoration(labelText: '结束节'),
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
                  const SizedBox(height: 12),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: startWeek,
                          decoration: const InputDecoration(labelText: '起始周'),
                          items: List<DropdownMenuItem<int>>.generate(
                            20,
                            (int i) => DropdownMenuItem<int>(
                              value: i + 1,
                              child: Text('第${i + 1}周'),
                            ),
                          ),
                          onChanged: (int? v) {
                            if (v != null) {
                              setSheetState(() {
                                startWeek = v;
                                if (endWeek < startWeek) endWeek = startWeek;
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: endWeek,
                          decoration: const InputDecoration(labelText: '结束周'),
                          items: List<DropdownMenuItem<int>>.generate(
                            20,
                            (int i) => DropdownMenuItem<int>(
                              value: i + 1,
                              child: Text('第${i + 1}周'),
                            ),
                          ),
                          onChanged: (int? v) {
                            if (v != null && v >= startWeek) {
                              setSheetState(() => endWeek = v);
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
                    onChanged: (int v) => setSheetState(() => weekParity = v),
                    items: const <PrismSegmentItem<int>>[
                      PrismSegmentItem<int>(value: 0, label: '全部周'),
                      PrismSegmentItem<int>(value: 1, label: '仅单周'),
                      PrismSegmentItem<int>(value: 2, label: '仅双周'),
                    ],
                  ),
                  const SizedBox(height: PrismSpacing.md),
                  FilledButton(
                    onPressed: () {
                      final String title = nameCtrl.text.trim();
                      if (title.isEmpty) return;
                      final List<int> weeks = <int>[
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
                        teacher: teacherCtrl.text.trim(),
                        room: roomCtrl.text.trim(),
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
                        unawaited(widget.controller.addManualCourse(next));
                      } else {
                        unawaited(
                          widget.controller.updateCourse(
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
  }

  /// 将考试时间区间（如 `15:00-17:00`）映射到 12 节次网格区间，供周课表叠显红色考试卡。
  static ({int startNode, int endNode}) _examNodeSpan(String timeRange) {
    final RegExpMatch? m = RegExp(
      r'(\d{1,2}):(\d{2})\s*[-~—]\s*(\d{1,2}):(\d{2})',
    ).firstMatch(timeRange);
    if (m == null) return (startNode: 6, endNode: 7);
    final int sMin = int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
    final int eMin = int.parse(m.group(3)!) * 60 + int.parse(m.group(4)!);
    int toMin(String hhmm) {
      final List<String> p = hhmm.split(':');
      return int.parse(p[0]) * 60 + int.parse(p[1]);
    }

    int startNode = 1;
    int endNode = 2;
    for (final AhpuBellPeriod bp in AhpuCalendar.standardPeriods) {
      if (sMin <= toMin(bp.end)) {
        startNode = bp.node;
        break;
      }
    }
    for (final AhpuBellPeriod bp in AhpuCalendar.standardPeriods.reversed) {
      if (eMin >= toMin(bp.start)) {
        endNode = bp.node;
        break;
      }
    }
    if (endNode < startNode) endNode = startNode;
    return (startNode: startNode, endNode: endNode);
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final DateTime now = DateTime.now();
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(now);
    final int currentWeek = sem.weekOf(now).clamp(1, sem.maxWeeks);

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: 12,
        title: Row(
          children: <Widget>[
            PrismFloatingIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: '返回',
              size: 38,
              iconSize: 19,
              onTap: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _showWeekPicker(sem, widget.controller.snapshot),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            '第 $_selectedWeek 周',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTypography.title3.copyWith(
                              color: p.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: p.textSecondary,
                        ),
                      ],
                    ),
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            widget.controller.snapshot?.termCode ??
                                sem.termCode,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTypography.caption2.copyWith(
                              color: p.textTertiary,
                            ),
                          ),
                        ),
                        if (_selectedWeek != currentWeek) ...<Widget>[
                          const SizedBox(width: 6),
                          GestureDetector(
                            onTap: () => _jumpToWeek(currentWeek, sem.maxWeeks),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 1.5,
                              ),
                              decoration: ShapeDecoration(
                                color: p.accentContainer,
                                shape: PrismShape.pill(),
                              ),
                              child: Text(
                                '回本周',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: p.onAccentContainer,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          ListenableBuilder(
            listenable: widget.controller,
            builder: (BuildContext context, _) {
              return PrismPairedPillActions(
                firstIcon: Icons.add_rounded,
                firstTooltip: '手动加课',
                onFirstTap: () => _showCourseFormSheet(),
                secondIcon: Icons.refresh_rounded,
                secondTooltip: '同步教务课表',
                secondLoading: widget.controller.loading,
                onSecondTap: () => widget.controller.sync(),
              );
            },
          ),
          const SizedBox(width: 8),
          PopupMenuButton<String>(
            tooltip: '更多课表操作',
            onSelected: (String action) {
              switch (action) {
                case 'term':
                  _showTermPicker();
                case 'exams':
                  context.push('/apps/exams');
                case 'settings':
                  _openSettingsPage();
              }
            },
            itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
              const PopupMenuItem<String>(
                value: 'term',
                child: Row(
                  children: <Widget>[
                    Icon(Icons.swap_horiz_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('切换教务学期'),
                  ],
                ),
              ),
              const PopupMenuItem<String>(
                value: 'exams',
                child: Row(
                  children: <Widget>[
                    Icon(Icons.assignment_turned_in_outlined, size: 18),
                    SizedBox(width: 10),
                    Text('考试安排'),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem<String>(
                value: 'settings',
                child: Row(
                  children: <Widget>[
                    Icon(Icons.tune_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('课表设置与小组件'),
                  ],
                ),
              ),
            ],
            child: PrismHollowShadow(
              radius: PrismRadius.full,
              layers: PrismShadows.floatingButton(p),
              child: Container(
                width: 40,
                height: 40,
                decoration: ShapeDecoration(
                  color: p.surfaceCard,
                  shape: PrismShape.pill(
                    side: p.isDark
                        ? BorderSide(color: p.hairline)
                        : BorderSide.none,
                  ),
                ),
                child: Icon(
                  Icons.more_horiz_rounded,
                  size: 20,
                  color: p.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, _) {
          final TimetableSnapshot? snap = widget.controller.snapshot;
          final bool showWeekend = widget.controller.showWeekend;
          final int dayCount = showWeekend ? 7 : 5;

          return Column(
            children: <Widget>[
              if (widget.controller.loading)
                LinearProgressIndicator(minHeight: 2, color: p.accent),
              if (widget.controller.error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                  child: PrismCard(
                    color: p.warningContainer,
                    elevated: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            widget.controller.error!,
                            style: PrismTypography.footnote.copyWith(
                              color: p.onWarningContainer,
                            ),
                          ),
                        ),
                        if (widget.controller.error!.contains('验证码') ||
                            widget.controller.error!.contains('网页'))
                          TextButton(
                            onPressed: () =>
                                context.push('/settings/portal?web=1'),
                            child: const Text('网页补签'),
                          ),
                        TextButton(
                          onPressed: () => widget.controller.sync(),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: PageView.builder(
                  controller: _pageCtrl,
                  itemCount: sem.maxWeeks,
                  onPageChanged: (int idx) {
                    setState(() => _selectedWeek = idx + 1);
                  },
                  itemBuilder: (BuildContext context, int pageIndex) {
                    final int weekNum = pageIndex + 1;
                    return _buildWeekGrid(
                      p: p,
                      sem: sem,
                      snap: snap,
                      weekNum: weekNum,
                      dayCount: dayCount,
                      now: now,
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildWeekGrid({
    required PrismPalette p,
    required AhpuSemesterCalendar sem,
    required TimetableSnapshot? snap,
    required int weekNum,
    required int dayCount,
    required DateTime now,
  }) {
    final List<DateTime> weekDates = sem.datesOfWeek(weekNum);
    final TimetableSettings cfg = widget.controller.settings;
    final bool showNonCur = cfg.showNonCurrentWeek;
    final double rowHeight = cfg.cellHeight;
    final double fontScale = cfg.fontScaleFactor;
    final double opacity = cfg.cellOpacity;
    final List<TimetablePinnedEvent> pinnedEvents =
        widget.controller.pinnedSecondClassEvents;

    // 网格课表采用连续无缝单元格（breakGap = 0），并在 5/9 节后以轻强调线区分早/午/晚
    const double gridBreakGap = 0.0;

    return Column(
      children: <Widget>[
        // 星期与日期表头（与下方网格严格同宽对齐，支持整天调课角标 + 二课日程圆点）
        Container(
          margin: const EdgeInsets.fromLTRB(6, 4, 6, 4),
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: ShapeDecoration(
            color: p.surfaceCard,
            shape: PrismShape.rounded(16),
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
              for (int d = 0; d < dayCount; d++)
                Expanded(
                  child: Builder(
                    builder: (BuildContext context) {
                      final DateTime dt = weekDates[d];
                      final bool isToday =
                          dt.year == now.year &&
                          dt.month == now.month &&
                          dt.day == now.day;
                      final String? swapHint =
                          widget.controller.swapHintForDate(dt);
                      final List<TimetablePinnedEvent> dayPins = pinnedEvents
                          .where((TimetablePinnedEvent e) => e.coversDate(dt))
                          .toList(growable: false);
                      return GestureDetector(
                        onTap: dayPins.isNotEmpty
                            ? () => _showPinnedEventsSheet(dt, dayPins)
                            : null,
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          decoration: isToday
                              ? ShapeDecoration(
                                  color: p.accent,
                                  shape: PrismShape.rounded(11),
                                )
                              : null,
                          child: Column(
                            children: <Widget>[
                              Text(
                                _dayHeaders[d],
                                style: PrismTypography.caption1.copyWith(
                                  color: isToday
                                      ? p.onAccent
                                      : p.textPrimary,
                                  fontWeight: isToday
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                '${dt.day}',
                                style: PrismTypography.caption2.copyWith(
                                  color: isToday
                                      ? p.onAccent.withValues(alpha: 0.9)
                                      : p.textTertiary,
                                  fontWeight: isToday
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                              if (swapHint != null)
                                Text(
                                  '调',
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    color: isToday ? p.onAccent : p.warning,
                                    fontWeight: FontWeight.w700,
                                  ),
                                )
                              else if (dayPins.isNotEmpty)
                                Container(
                                  margin: const EdgeInsets.only(top: 2),
                                  width: 5,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: isToday
                                        ? p.onAccent
                                        : const Color(0xFFEA580C),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        // 12 节次清爽网格课表主体（纵横精细网格 + 100% 不透明柔和色块 + 紧凑高密度排布）
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              6,
              2,
              6,
              MediaQuery.paddingOf(context).bottom + 36,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: ColoredBox(
                color: p.surfaceCard,
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final double colWidth =
                        (constraints.maxWidth - _axisWidth) / dayCount;
                    final double totalHeight =
                        TimetablePage.nodeTopOffset(
                          12,
                          rowHeight,
                          breakGap: gridBreakGap,
                        ) +
                        rowHeight;

                    final List<Widget> cells = <Widget>[];
                    if (snap != null) {
                      // 非本周淡色课程底层（100% 不透明浅灰底，彻底遮蔽网格线）
                      if (showNonCur) {
                        for (final CourseItem c in snap.courses) {
                          for (final CourseSlot s in c.slots) {
                            if (s.dayOfWeek > dayCount ||
                                s.occursInWeek(weekNum)) {
                              continue;
                            }
                            final double top =
                                TimetablePage.nodeTopOffset(
                                  s.startNode,
                                  rowHeight,
                                  breakGap: gridBreakGap,
                                ) +
                                1.5;
                            final double height =
                                TimetablePage.nodeSpanHeight(
                                  s.startNode,
                                  s.endNode,
                                  rowHeight,
                                  breakGap: gridBreakGap,
                                ) -
                                3.0;
                            final double left =
                                _axisWidth + (s.dayOfWeek - 1) * colWidth + 1.5;
                            cells.add(
                              Positioned(
                                top: top,
                                left: left,
                                width: colWidth - 3.0,
                                height: height,
                                child: GestureDetector(
                                  onTap: () => _showCourseDetail(
                                    ScheduledClass(course: c, slot: s),
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.all(4.5),
                                    decoration: ShapeDecoration(
                                      color: p.surfaceBlock,
                                      shape: PrismShape.rounded(8),
                                    ),
                                    child: Text(
                                      '[非本周]\n${c.name}',
                                      maxLines: s.span >= 2 ? 4 : 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: p.textTertiary,
                                        fontSize: 9.5 * fontScale,
                                        height: 1.2,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }
                        }
                      }

                      // 本周正常排课卡片（100% 不透明柔和色块 + 顶部连贯流式排布，杜绝透线与腰部留白）
                      for (int d = 1; d <= dayCount; d++) {
                        final DateTime dt = weekDates[d - 1];
                        final List<ScheduledClass> classes =
                            widget.controller.daySwaps.isEmpty
                            ? snap.classesOn(week: weekNum, dayOfWeek: d)
                            : widget.controller.classesForDate(dt);
                        for (final ScheduledClass sc in classes) {
                          final Color tint = _colorForCourse(sc.course.name);
                          // 使用 opacity 调节色彩浓淡而保持底色 100% 不透明，网格线永不穿透
                          final double mixRatio =
                              (p.isDark ? 0.30 : 0.16) *
                              opacity.clamp(0.45, 1.0);
                          final Color cardBg = Color.lerp(
                            p.surfaceCard,
                            tint,
                            mixRatio,
                          )!;
                          final Color titleColor = p.isDark
                              ? Color.lerp(tint, Colors.white, 0.78)!
                              : Color.lerp(tint, const Color(0xFF0F172A), 0.42)!;
                          final Color metaColor = titleColor.withValues(
                            alpha: p.isDark ? 0.84 : 0.82,
                          );
                          final String shortRoom =
                              TimetablePage.compactRoomLabel(sc.slot.room);
                          final double top =
                              TimetablePage.nodeTopOffset(
                                sc.slot.startNode,
                                rowHeight,
                                breakGap: gridBreakGap,
                              ) +
                              1.5;
                          final double height =
                              TimetablePage.nodeSpanHeight(
                                sc.slot.startNode,
                                sc.slot.endNode,
                                rowHeight,
                                breakGap: gridBreakGap,
                              ) -
                              3.0;
                          final double left =
                              _axisWidth + (d - 1) * colWidth + 1.5;

                          cells.add(
                            Positioned(
                              top: top,
                              left: left,
                              width: colWidth - 3.0,
                              height: height,
                              child: PrismPressSurface(
                                radius: 8,
                                onTap: () => _showCourseDetail(sc),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    4.5,
                                    4.5,
                                    4,
                                    4,
                                  ),
                                  decoration: ShapeDecoration(
                                    color: cardBg,
                                    shape: PrismShape.rounded(8),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Expanded(
                                        child: Text.rich(
                                          TextSpan(
                                            children: <InlineSpan>[
                                              TextSpan(
                                                text: sc.course.name,
                                                style: TextStyle(
                                                  color: titleColor,
                                                  fontSize: 10.5 * fontScale,
                                                  fontWeight: FontWeight.w700,
                                                  height: 1.2,
                                                ),
                                              ),
                                              if (shortRoom
                                                  .isNotEmpty) ...<InlineSpan>[
                                                TextSpan(
                                                  text: '\n@$shortRoom',
                                                  style: TextStyle(
                                                    color: metaColor,
                                                    fontSize: 9.5 * fontScale,
                                                    fontWeight: FontWeight.w600,
                                                    height: 1.22,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          overflow: TextOverflow.fade,
                                        ),
                                      ),
                                      if (sc.slot.teacher.isNotEmpty &&
                                          sc.slot.span >= 2)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 2,
                                          ),
                                          child: Text(
                                            sc.slot.teacher,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: metaColor.withValues(
                                                alpha: 0.78,
                                              ),
                                              fontSize: 8.6 * fontScale,
                                              height: 1.1,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }
                      }

                      // 本周考试卡片叠显（不透明绯红卡 + 完整时间地点 + 底部描边「考试」徽标）
                      for (final ExamItem exam in snap.exams) {
                        for (int d = 0; d < dayCount; d++) {
                          final DateTime dt = weekDates[d];
                          if (exam.date.year != dt.year ||
                              exam.date.month != dt.month ||
                              exam.date.day != dt.day) {
                            continue;
                          }
                          final span = _examNodeSpan(exam.timeRange);
                          final int endNode = (span.endNode < span.startNode + 1)
                              ? (span.startNode + 1).clamp(1, 12)
                              : span.endNode;
                          final double top =
                              TimetablePage.nodeTopOffset(
                                span.startNode,
                                rowHeight,
                                breakGap: gridBreakGap,
                              ) +
                              1.5;
                          final double height =
                              TimetablePage.nodeSpanHeight(
                                span.startNode,
                                endNode,
                                rowHeight,
                                breakGap: gridBreakGap,
                              ) -
                              3.0;
                          final double left = _axisWidth + d * colWidth + 1.5;
                          final String shortRoom =
                              TimetablePage.compactRoomLabel(exam.room);
                          cells.add(
                            Positioned(
                              top: top,
                              left: left,
                              width: colWidth - 3.0,
                              height: height,
                              child: PrismPressSurface(
                                radius: 8,
                                onTap: () => _showExamDetail(exam),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    5,
                                    5,
                                    4.5,
                                    5,
                                  ),
                                  decoration: ShapeDecoration(
                                    color: p.isDark
                                        ? const Color(0xFF9F1239)
                                        : const Color(0xFFD62839),
                                    shape: PrismShape.rounded(8),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Expanded(
                                        child: Text.rich(
                                          TextSpan(
                                            children: <InlineSpan>[
                                              TextSpan(
                                                text: exam.courseName,
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10.5 * fontScale,
                                                  fontWeight: FontWeight.w700,
                                                  height: 1.2,
                                                ),
                                              ),
                                              if (exam
                                                  .timeRange
                                                  .isNotEmpty) ...<InlineSpan>[
                                                TextSpan(
                                                  text: '\n${exam.timeRange}',
                                                  style: TextStyle(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.94,
                                                        ),
                                                    fontSize: 9.2 * fontScale,
                                                    fontWeight: FontWeight.w500,
                                                    height: 1.22,
                                                  ),
                                                ),
                                              ],
                                              if (shortRoom
                                                  .isNotEmpty) ...<InlineSpan>[
                                                TextSpan(
                                                  text: '\n@$shortRoom',
                                                  style: TextStyle(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.92,
                                                        ),
                                                    fontSize: 9.2 * fontScale,
                                                    fontWeight: FontWeight.w600,
                                                    height: 1.2,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          overflow: TextOverflow.fade,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Center(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 1.5,
                                            ),
                                            decoration: ShapeDecoration(
                                              shape: PrismShape.pill(
                                                side: BorderSide(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.85),
                                                  width: 0.9,
                                                ),
                                              ),
                                            ),
                                            child: const Text(
                                              '考试',
                                              maxLines: 1,
                                              softWrap: false,
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 8.8,
                                                fontWeight: FontWeight.w600,
                                                height: 1.1,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }
                      }
                    }

                    return SizedBox(
                      height: totalHeight,
                      child: Stack(
                        children: <Widget>[
                          // 1) 底层全网格绘制（纵横精细格线 + 午/晚轻强调横线，严格位于卡片下方）
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _TimetableGridPainter(
                                axisWidth: _axisWidth,
                                dayCount: dayCount,
                                rowCount: 12,
                                rowHeight: rowHeight,
                                lineColor: p.divider.withValues(
                                  alpha: p.isDark ? 0.34 : 0.45,
                                ),
                                sectionLineColor: p.divider.withValues(
                                  alpha: p.isDark ? 0.65 : 0.85,
                                ),
                              ),
                            ),
                          ),
                          // 2) 左侧节次与作息时间轴
                          for (int r = 0; r < 12; r++)
                            Positioned(
                              top: r * rowHeight,
                              left: 0,
                              width: _axisWidth,
                              height: rowHeight,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 2,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: <Widget>[
                                      Text(
                                        '${r + 1}',
                                        style: PrismTypography.caption1
                                            .copyWith(
                                              color: p.textPrimary,
                                              fontWeight: FontWeight.w600,
                                              height: 1.1,
                                            ),
                                      ),
                                      if (cfg.showPeriodTime) ...<Widget>[
                                        Text(
                                          AhpuCalendar.standardPeriods[r].start,
                                          style: TextStyle(
                                            fontSize: 8.2,
                                            height: 1.08,
                                            color: p.textTertiary,
                                          ),
                                        ),
                                        Text(
                                          AhpuCalendar.standardPeriods[r].end,
                                          style: TextStyle(
                                            fontSize: 8.2,
                                            height: 1.08,
                                            color: p.textTertiary.withValues(
                                              alpha: 0.78,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          // 3) 上层 100% 不透明课程与考试卡片
                          ...cells,
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TimetableGridPainter extends CustomPainter {
  const _TimetableGridPainter({
    required this.axisWidth,
    required this.dayCount,
    required this.rowCount,
    required this.rowHeight,
    required this.lineColor,
    required this.sectionLineColor,
  });

  final double axisWidth;
  final int dayCount;
  final int rowCount;
  final double rowHeight;
  final Color lineColor;
  final Color sectionLineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint gridPaint = Paint()
      ..color = lineColor
      ..strokeWidth = 0.65;
    final Paint sectionPaint = Paint()
      ..color = sectionLineColor
      ..strokeWidth = 0.9;

    final double colWidth = (size.width - axisWidth) / dayCount;

    // 纵线（含左侧节次轴分隔线与每天列分隔线）
    for (int d = 0; d < dayCount; d++) {
      final double x = axisWidth + d * colWidth;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }

    // 横线（第 5 节午休、第 9 节晚间采用轻强调线，其余为轻网格线）
    for (int r = 1; r < rowCount; r++) {
      final double y = r * rowHeight;
      final bool isSection = r == 5 || r == 9;
      canvas.drawLine(
        Offset(axisWidth, y),
        Offset(size.width, y),
        isSection ? sectionPaint : gridPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TimetableGridPainter oldDelegate) =>
      oldDelegate.axisWidth != axisWidth ||
      oldDelegate.dayCount != dayCount ||
      oldDelegate.rowCount != rowCount ||
      oldDelegate.rowHeight != rowHeight ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.sectionLineColor != sectionLineColor;
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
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
                            subtitle:
                                u.remark.isEmpty ? '时间地点待教务处发布' : u.remark,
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
