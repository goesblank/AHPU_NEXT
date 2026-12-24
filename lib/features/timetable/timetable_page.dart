import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import 'partner_timetable_page.dart';
import 'timetable_controller.dart';
import 'timetable_export_sheet.dart';
import 'timetable_models.dart';
import 'timetable_schedule_engine.dart';
import 'timetable_settings_page.dart';
import 'timetable_sheets.dart';

export 'exams_page.dart';
export 'timetable_sheets.dart';

/// 12 节次安工程周课表页（左右滑动切周、考试卡片叠显、多学期切换、加课/改课、ICS 日历导出与设置）。
class TimetablePage extends StatefulWidget {
  const TimetablePage({super.key, required this.controller, this.initialWeek});

  final TimetableController controller;
  final int? initialWeek;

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
    _selectedWeek =
        (widget.initialWeek ?? sem.weekOf(DateTime.now())).clamp(1, sem.maxWeeks);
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
    final int delta = (target - _selectedWeek).abs();
    setState(() => _selectedWeek = target);
    if (_pageCtrl.hasClients) {
      if (delta <= 2) {
        _pageCtrl.animateToPage(
          target - 1,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      } else {
        // 大跨度切周直接跳转，避免途径十几张网格重绘造成卡顿
        _pageCtrl.jumpToPage(target - 1);
      }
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

  void _openPartnerTimetablePage() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PartnerTimetablePage(controller: widget.controller),
      ),
    );
  }

  void _showCourseDetail(ScheduledClass sc, {required int weekNum}) {
    final CourseItem c = sc.course;
    final CourseSlot s = sc.slot;
    final bool isEnding = TimetableScheduleEngine.isLastSessionOfCourse(
      course: c,
      slot: s,
      currentWeek: weekNum,
    );
    showCourseQuickDetailSheet(
      context,
      scheduled: sc,
      isEndingCourse: isEnding,
      onEdit: () {
        final int slotIdx = c.slots.indexOf(s);
        showTimetableCourseFormSheet(
          context,
          controller: widget.controller,
          editing: c,
          editingSlot: s,
          editingSlotIndex: slotIdx >= 0 ? slotIdx : 0,
        );
      },
      onDelete: () => showTimetableDeleteScopeSheet(
        context,
        controller: widget.controller,
        scheduled: sc,
        selectedWeek: _selectedWeek,
      ),
    );
  }

  /// 将考试时间区间（如 `15:00-17:00`）映射到 12 节次网格区间，供周课表叠显红色考试卡。
  static ({int startNode, int endNode}) _examNodeSpan(String timeRange) {
    final RegExpMatch? m = RegExp(
      r'(\d{1,2}):(\d{2})\s*[-~～—–]\s*(\d{1,2}):(\d{2})',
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

    return PrismPageScaffold(
      skinPage: PrismSkinPage.timetable,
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
                onTap: () => showTimetableWeekPickerSheet(
                  context,
                  sem: sem,
                  snapshot: widget.controller.snapshot,
                  selectedWeek: _selectedWeek,
                  onWeekSelected: (int w) => _jumpToWeek(w, sem.maxWeeks),
                ),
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
                onFirstTap: () => showTimetableCourseFormSheet(
                  context,
                  controller: widget.controller,
                ),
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
                  showTimetableTermPickerSheet(
                    context,
                    controller: widget.controller,
                  );
                case 'partner':
                  _openPartnerTimetablePage();
                case 'export_png':
                  showTimetableExportSheet(
                    context,
                    controller: widget.controller,
                    week: _selectedWeek,
                  );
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
                value: 'partner',
                child: Row(
                  children: <Widget>[
                    Icon(Icons.people_outline_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('双人空课表'),
                  ],
                ),
              ),
              const PopupMenuItem<String>(
                value: 'export_png',
                child: Row(
                  children: <Widget>[
                    Icon(Icons.image_outlined, size: 18),
                    SizedBox(width: 10),
                    Text('导出课表长图'),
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
              _buildWeekSwitchBar(
                p: p,
                sem: sem,
                snap: snap,
                currentWeek: currentWeek,
              ),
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

  Widget _buildWeekSwitchBar({
    required PrismPalette p,
    required AhpuSemesterCalendar sem,
    required TimetableSnapshot? snap,
    required int currentWeek,
  }) {
    final List<DateTime> dates = sem.datesOfWeek(_selectedWeek);
    final DateTime mon = dates.first;
    final DateTime sun = dates.last;
    final String rangeText = '${mon.month}.${mon.day}–${sun.month}.${sun.day}';
    final bool canPrev = _selectedWeek > 1;
    final bool canNext = _selectedWeek < sem.maxWeeks;
    final bool isCurrent = _selectedWeek == currentWeek;

    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 2),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: ShapeDecoration(
          color: p.surfaceCard,
          shape: PrismShape.rounded(14),
        ),
        child: Row(
          children: <Widget>[
            IconButton(
              tooltip: '上一周',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              padding: EdgeInsets.zero,
              onPressed: canPrev
                  ? () => _jumpToWeek(_selectedWeek - 1, sem.maxWeeks)
                  : null,
              icon: Icon(
                Icons.chevron_left_rounded,
                size: 20,
                color: canPrev ? p.textPrimary : p.textTertiary,
              ),
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => showTimetableWeekPickerSheet(
                  context,
                  sem: sem,
                  snapshot: snap,
                  selectedWeek: _selectedWeek,
                  onWeekSelected: (int w) => _jumpToWeek(w, sem.maxWeeks),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          '第 $_selectedWeek 周 · $rangeText',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTypography.caption1.copyWith(
                            color: p.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (isCurrent) ...<Widget>[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: ShapeDecoration(
                            color: p.accentContainer,
                            shape: PrismShape.pill(),
                          ),
                          child: Text(
                            '本周',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: p.onAccentContainer,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 2),
                      Icon(
                        Icons.unfold_more_rounded,
                        size: 15,
                        color: p.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (!isCurrent)
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: GestureDetector(
                  onTap: () => _jumpToWeek(currentWeek, sem.maxWeeks),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: ShapeDecoration(
                      color: p.accentContainer,
                      shape: PrismShape.pill(),
                    ),
                    child: Text(
                      '回本周',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.onAccentContainer,
                      ),
                    ),
                  ),
                ),
              ),
            IconButton(
              tooltip: '下一周',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              padding: EdgeInsets.zero,
              onPressed: canNext
                  ? () => _jumpToWeek(_selectedWeek + 1, sem.maxWeeks)
                  : null,
              icon: Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: canNext ? p.textPrimary : p.textTertiary,
              ),
            ),
          ],
        ),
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
                            ? () => showTimetablePinnedEventsSheet(
                                context,
                                date: dt,
                                events: dayPins,
                              )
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
                                    color: isToday ? p.onAccent : p.warning,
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
                                    weekNum: weekNum,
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
                                onTap: () =>
                                    _showCourseDetail(sc, weekNum: weekNum),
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
                                onTap: () =>
                                    showTimetableExamDetailSheet(context, exam),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    5,
                                    5,
                                    4.5,
                                    5,
                                  ),
                                  decoration: ShapeDecoration(
                                    color: p.danger,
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
                                                  color: p.onDanger,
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
                                                    color: p.onDanger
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
                                                    color: p.onDanger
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
                                                  color: p.onDanger
                                                      .withValues(alpha: 0.85),
                                                  width: 0.9,
                                                ),
                                              ),
                                            ),
                                            child: Text(
                                              '考试',
                                              maxLines: 1,
                                              softWrap: false,
                                              style: TextStyle(
                                                color: p.onDanger,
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
