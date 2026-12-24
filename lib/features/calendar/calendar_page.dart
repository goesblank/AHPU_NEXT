import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import '../../core/native/native_bridge.dart';

enum _CalendarTab { overview, schedule }

/// 校历内嵌考试日程只读摘要（由组装层按需注入，避免跨 feature 耦合）。
@immutable
class CalendarExamItem {
  const CalendarExamItem({
    required this.id,
    required this.courseName,
    required this.date,
    required this.timeRange,
    this.room = '',
    this.seat = '',
    this.batchName = '',
  });

  final String id;
  final String courseName;
  final DateTime date;
  final String timeRange;
  final String room;
  final String seat;
  final String batchName;
}

/// 安徽工程大学校历与 12 节作息表页面。
class CalendarPage extends StatefulWidget {
  const CalendarPage({
    super.key,
    this.nowProvider,
    this.exams = const <CalendarExamItem>[],
  });

  /// 可选时钟注入（便于测试验证作息表实时跟进状态）。
  final DateTime Function()? nowProvider;

  /// 可选注入本学期考试列表（在网格中标红「考」并在选日卡片中展示考场明细）。
  final List<CalendarExamItem> exams;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage>
    with WidgetsBindingObserver {
  final PageController _pageCtrl = PageController();
  _CalendarTab _tab = _CalendarTab.overview;
  late DateTime _selectedDate;
  late DateTime _now;
  Timer? _clockTimer;

  DateTime _readNow() => (widget.nowProvider ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _now = _readNow();
    _selectedDate = _now;
    WidgetsBinding.instance.addObserver(this);
    _startClockTimer();
  }

  void _startClockTimer() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      final DateTime next = _readNow();
      if (next.minute != _now.minute || next.hour != _now.hour) {
        setState(() => _now = next);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted) {
        setState(() => _now = _readNow());
      }
      _startClockTimer();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _clockTimer?.cancel();
      _clockTimer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clockTimer?.cancel();
    _pageCtrl.dispose();
    super.dispose();
  }

  void _selectTab(_CalendarTab next) {
    final int idx = next == _CalendarTab.overview ? 0 : 1;
    setState(() => _tab = next);
    if (_pageCtrl.hasClients && _pageCtrl.page?.round() != idx) {
      _pageCtrl.animateToPage(
        idx,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  static const List<String> _dayLabels = <String>[
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final DateTime now = _now;
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(now);

    return PrismPageScaffold(
      skinPage: PrismSkinPage.timetable,
      appBar: AppBar(
        title: const Text(
          '校历与作息',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: <Widget>[
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(44, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () {
              final DateTime fresh = _readNow();
              setState(() {
                _now = fresh;
                _selectedDate = fresh;
              });
            },
            child: const Text('今天'),
          ),
          IconButton(
            tooltip: '教务处校历原页',
            onPressed: () => unawaited(
              NativeBridge.instance.openExternalUrl(
                AhpuCalendar.officialCalendarListUri.toString(),
              ),
            ),
            icon: const Icon(Icons.open_in_new_rounded, size: 19),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: PrismMorphingSegmentedControl<_CalendarTab>(
              selected: _tab,
              onChanged: _selectTab,
              items: const <PrismSegmentItem<_CalendarTab>>[
                PrismSegmentItem<_CalendarTab>(
                  value: _CalendarTab.overview,
                  label: '校历总览',
                ),
                PrismSegmentItem<_CalendarTab>(
                  value: _CalendarTab.schedule,
                  label: '作息表',
                ),
              ],
            ),
          ),
          Expanded(
            child: PageView(
              controller: _pageCtrl,
              onPageChanged: (int idx) {
                final _CalendarTab next = idx == 0
                    ? _CalendarTab.overview
                    : _CalendarTab.schedule;
                if (_tab != next) {
                  setState(() => _tab = next);
                }
              },
              children: <Widget>[
                _buildOverview(context, p, sem, now),
                _buildSchedule(context, p, now),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

  Widget _buildOverview(
    BuildContext context,
    PrismPalette p,
    AhpuSemesterCalendar sem,
    DateTime now,
  ) {
    final AhpuCalendarDayMark? mark = sem.markOn(_selectedDate);
    final List<AhpuCalendarMilestone> milestones = sem.milestonesOn(
      _selectedDate,
    );
    final int selectedWeek = sem.weekOf(_selectedDate);
    final Map<String, List<CalendarExamItem>> examsByDay =
        <String, List<CalendarExamItem>>{};
    for (final CalendarExamItem ex in widget.exams) {
      examsByDay.putIfAbsent(_dayKey(ex.date), () => <CalendarExamItem>[]).add(ex);
    }
    final List<CalendarExamItem> selectedExams =
        examsByDay[_dayKey(_selectedDate)] ?? const <CalendarExamItem>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        PrismSpacing.pageHorizontal,
        0,
        PrismSpacing.pageHorizontal,
        PrismSpacing.xxl,
      ),
      children: <Widget>[
        PrismCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      sem.title,
                      style: PrismTypography.title3.copyWith(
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
              const SizedBox(height: 6),
              Text(
                '今天 ${now.year}年${now.month}月${now.day}日 · 共 ${sem.maxWeeks} 个教学周',
                style: PrismTypography.footnote.copyWith(
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: PrismSpacing.sm),
              PrismWavyProgress(value: sem.progressAt(now)),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    '${sem.start.month.toString().padLeft(2, '0')}-${sem.start.day.toString().padLeft(2, '0')} 开学',
                    style: PrismTypography.caption1.copyWith(
                      color: p.textTertiary,
                    ),
                  ),
                  Text(
                    '${sem.vacationStart.month.toString().padLeft(2, '0')}-${sem.vacationStart.day.toString().padLeft(2, '0')} ${sem.term == '1' ? '寒假开始' : '暑假开始'}',
                    style: PrismTypography.caption1.copyWith(
                      color: p.textTertiary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: PrismSpacing.cardGap),
        PrismCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${_selectedDate.year}年${_selectedDate.month}月${_selectedDate.day}日 · 周${_dayLabels[_selectedDate.weekday - 1]} · ${selectedWeek <= 0 ? '预备周' : (selectedWeek > sem.maxWeeks ? '寒假第 ${selectedWeek - sem.maxWeeks} 周' : '第 $selectedWeek 周')}',
                style: PrismTypography.headline.copyWith(color: p.textPrimary),
              ),
              const SizedBox(height: 6),
              if (mark != null || selectedExams.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      if (mark != null)
                        PrismStatusChip(
                          label: mark.label,
                          backgroundColor: mark.isStatutoryHoliday
                              ? p.dangerContainer
                              : p.accentContainer,
                          foregroundColor: mark.isStatutoryHoliday
                              ? p.onDangerContainer
                              : p.onAccentContainer,
                        ),
                      if (selectedExams.isNotEmpty)
                        PrismStatusChip(
                          label: '当日 ${selectedExams.length} 场考试',
                          backgroundColor: p.dangerContainer,
                          foregroundColor: p.onDangerContainer,
                        ),
                    ],
                  ),
                ),
              if (selectedExams.isNotEmpty) ...<Widget>[
                PrismBlock(
                  color: p.dangerContainer.withValues(alpha: 0.55),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      for (int i = 0; i < selectedExams.length; i++) ...<Widget>[
                        if (i > 0) Divider(height: 12, color: p.divider),
                        Text(
                          selectedExams[i].courseName,
                          style: PrismTypography.subheadline.copyWith(
                            color: p.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          <String>[
                            if (selectedExams[i].timeRange.isNotEmpty)
                              selectedExams[i].timeRange,
                            if (selectedExams[i].room.isNotEmpty)
                              selectedExams[i].room,
                            if (selectedExams[i].seat.isNotEmpty)
                              (selectedExams[i].seat.contains('座')
                                  ? selectedExams[i].seat
                                  : '${selectedExams[i].seat}号座'),
                          ].join(' · '),
                          style: PrismTypography.caption1.copyWith(
                            color: p.onDangerContainer,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (milestones.isNotEmpty) const SizedBox(height: 6),
              ],
              if (milestones.isEmpty && selectedExams.isEmpty)
                Text(
                  '常规教学日（点选下方任意日期查看放假与考试安排）',
                  style: PrismTypography.footnote.copyWith(
                    color: p.textSecondary,
                  ),
                )
              else
                for (final AhpuCalendarMilestone m in milestones)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${m.title}：${m.detail}',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: PrismSpacing.cardGap),
        PrismCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  SizedBox(
                    width: 44,
                    child: Text(
                      '周次',
                      style: PrismTypography.caption2.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                  for (int i = 0; i < 7; i++)
                    Expanded(
                      child: Text(
                        _dayLabels[i],
                        textAlign: TextAlign.center,
                        style: PrismTypography.caption2.copyWith(
                          color: i >= 5 ? p.accent : p.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              for (int w = 0; w <= sem.maxWeeks + sem.vacationWeeks; w++) ...<Widget>[
                if (w == sem.maxWeeks + 1) ...<Widget>[
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: PrismStatusChip(
                          label: '寒假 4 周 · 1月16日起',
                          backgroundColor: p.infoContainer,
                          foregroundColor: p.onInfoContainer,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                _WeekRow(
                  week: w,
                  isVacation: w > sem.maxWeeks,
                  dates: sem.datesOfWeek(w),
                  sem: sem,
                  today: now,
                  selected: _selectedDate,
                  examsByDay: examsByDay,
                  onTap: (DateTime d) => setState(() => _selectedDate = d),
                ),
                const SizedBox(height: 4),
              ],
            ],
          ),
        ),
        const SizedBox(height: PrismSpacing.cardGap),
        // 教务处官方重要事项时间轴（报到注册 / 节假日 / 期中检查 / 考试实践周 / 寒假）
        PrismCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '本学期重要安排',
                style: PrismTypography.headline.copyWith(color: p.textPrimary),
              ),
              const SizedBox(height: 10),
              for (int i = 0; i < sem.milestones.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: 8),
                PrismBlock(
                  onTap: sem.milestones[i].start == null
                      ? null
                      : () => setState(
                          () => _selectedDate = sem.milestones[i].start!,
                        ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  radius: PrismRadius.sm,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: p.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              sem.milestones[i].title,
                              style: PrismTypography.subheadline.copyWith(
                                color: p.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (sem.milestones[i].start != null)
                            Icon(
                              Icons.arrow_outward_rounded,
                              size: 14,
                              color: p.textTertiary,
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        sem.milestones[i].detail,
                        style: PrismTypography.caption1.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    AhpuCalendar.motto,
                    style: PrismTypography.caption2.copyWith(
                      color: p.textTertiary,
                    ),
                  ),
                  Text(
                    AhpuCalendar.spirit,
                    style: PrismTypography.caption2.copyWith(
                      color: p.textTertiary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSchedule(BuildContext context, PrismPalette p, DateTime now) {
    final List<String> sections = <String>['上午', '下午', '晚上'];
    final AhpuScheduleLiveStatus live = AhpuCalendar.liveScheduleStatusAt(now);
    final int curMin = now.hour * 60 + now.minute;

    final Color phaseAccent = switch (live.phase) {
      AhpuBellPhase.inClass => p.accent,
      AhpuBellPhase.prepBell => p.warning,
      AhpuBellPhase.inBreak => p.success,
      AhpuBellPhase.beforeDay => p.info,
      AhpuBellPhase.afterDay => p.textSecondary,
    };
    final Color phaseBg = switch (live.phase) {
      AhpuBellPhase.inClass => p.accentContainer,
      AhpuBellPhase.prepBell => p.warningContainer,
      AhpuBellPhase.inBreak => p.successContainer,
      AhpuBellPhase.beforeDay => p.infoContainer,
      AhpuBellPhase.afterDay => p.surfaceBlock,
    };
    final Color phaseFg = switch (live.phase) {
      AhpuBellPhase.inClass => p.onAccentContainer,
      AhpuBellPhase.prepBell => p.onWarningContainer,
      AhpuBellPhase.inBreak => p.onSuccessContainer,
      AhpuBellPhase.beforeDay => p.onInfoContainer,
      AhpuBellPhase.afterDay => p.textSecondary,
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        PrismSpacing.pageHorizontal,
        0,
        PrismSpacing.pageHorizontal,
        PrismSpacing.xxl,
      ),
      children: <Widget>[
        // 实时作息跟进主卡：当前时钟、所处节次/课间/午休进度与全天进度条
        PrismCard(
          radius: PrismRadius.heroCard,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            PrismStatusChip(
                              label: switch (live.phase) {
                                AhpuBellPhase.inClass => '上课中',
                                AhpuBellPhase.prepBell => '预备铃',
                                AhpuBellPhase.inBreak => '休息中',
                                AhpuBellPhase.beforeDay => '未开课',
                                AhpuBellPhase.afterDay => '已结束',
                              },
                              dotColor: phaseAccent,
                              backgroundColor: phaseBg,
                              foregroundColor: phaseFg,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '实时跟进',
                              style: PrismTypography.caption2.copyWith(
                                color: p.textTertiary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          live.title,
                          style: PrismTypography.title3.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          live.subtitle,
                          style: PrismTypography.footnote.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: ShapeDecoration(
                      color: phaseBg.withValues(alpha: 0.7),
                      shape: PrismShape.rounded(PrismRadius.md),
                    ),
                    child: Column(
                      children: <Widget>[
                        Text(
                          live.clockText,
                          style: PrismTypography.metric(22, color: phaseFg),
                        ),
                        Text(
                          '当前时刻',
                          style: PrismTypography.caption2.copyWith(
                            color: phaseFg.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (live.segmentProgress != null) ...<Widget>[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: live.segmentProgress,
                    minHeight: 6,
                    color: phaseAccent,
                    backgroundColor: p.surfaceInset,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    '07:50 上午',
                    style: PrismTypography.caption2.copyWith(
                      color: p.textTertiary,
                    ),
                  ),
                  Text(
                    '今日作息进度 ${(live.dayProgress * 100).round()}%',
                    style: PrismTypography.caption2.copyWith(
                      color: p.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '21:25 晚课止',
                    style: PrismTypography.caption2.copyWith(
                      color: p.textTertiary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              PrismWavyProgress(
                value: live.dayProgress,
                height: 8,
                amplitude: 1.5,
                strokeWidth: 3.2,
                color: phaseAccent,
              ),
            ],
          ),
        ),
        const SizedBox(height: PrismSpacing.cardGap),
        // 预备铃卡片：高亮当前/下一预备铃，已过时段柔和置灰
        PrismCard(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: <Widget>[
              for (int i = 0; i < AhpuCalendar.prepBells.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 8),
                Builder(
                  builder: (BuildContext context) {
                    final AhpuPrepBell bell = AhpuCalendar.prepBells[i];
                    final bool isActive =
                        live.activePrepSection == bell.section;
                    final bool isPast = curMin >= bell.minutes + 10 && !isActive;
                    return Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                        decoration: ShapeDecoration(
                          color: isActive
                              ? p.accentContainer
                              : p.surfaceBlock.withValues(
                                  alpha: isPast ? 0.55 : 1.0,
                                ),
                          shape: PrismShape.rounded(
                            PrismRadius.md,
                            side: isActive
                                ? BorderSide(
                                    color: p.accent.withValues(alpha: 0.45),
                                  )
                                : BorderSide.none,
                          ),
                        ),
                        child: Column(
                          children: <Widget>[
                            Text(
                              '${bell.section}预备铃',
                              style: PrismTypography.caption2.copyWith(
                                color: isActive
                                    ? p.onAccentContainer
                                    : (isPast
                                          ? p.textTertiary
                                          : p.textSecondary),
                                fontWeight: isActive
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              bell.time,
                              style: PrismTypography.metric(
                                18,
                                color: isActive
                                    ? p.accent
                                    : (isPast ? p.textTertiary : p.accent),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: PrismSpacing.cardGap),
        for (final String sec in sections) ...<Widget>[
          Builder(
            builder: (BuildContext context) {
              final List<AhpuBellPeriod> secPeriods = AhpuCalendar
                  .standardPeriods
                  .where((AhpuBellPeriod b) => b.section == sec)
                  .toList(growable: false);
              final List<Widget> rows = <Widget>[];
              for (int i = 0; i < secPeriods.length; i++) {
                final AhpuBellPeriod b = secPeriods[i];
                final bool isCurrent = live.currentPeriod?.node == b.node;
                final bool isNext =
                    !isCurrent && live.nextPeriod?.node == b.node;
                final bool isPassed = curMin >= b.endMinutes;
                final int remainMin = (b.endMinutes - curMin).clamp(0, 999);

                rows.add(
                  _SchedulePeriodRow(
                    period: b,
                    isCurrent: isCurrent,
                    isNext: isNext,
                    isPassed: isPassed,
                    progress: isCurrent ? live.segmentProgress : null,
                    remainMinutes: isCurrent ? remainMin : null,
                  ),
                );

                // 若当前正处于该节次与下一节的同段课间，在两节之间插入实时时间线提示条
                final bool hasInlineBreakMarker =
                    (live.phase == AhpuBellPhase.inBreak ||
                        live.phase == AhpuBellPhase.prepBell) &&
                    live.afterPeriodNode == b.node &&
                    i < secPeriods.length - 1;
                if (hasInlineBreakMarker) {
                  rows.add(
                    _ScheduleBreakTimelineRow(
                      clockText: live.clockText,
                      title: live.title,
                      subtitle: live.subtitle,
                      accent: phaseAccent,
                    ),
                  );
                }
              }

              // 若处于跨大段休息（午休 5->6 或 傍晚 9->10），在该大段列表末尾展示过渡时间线
              final bool showCrossSectionMarker =
                  (live.phase == AhpuBellPhase.inBreak ||
                      live.phase == AhpuBellPhase.prepBell) &&
                  secPeriods.isNotEmpty &&
                  live.afterPeriodNode == secPeriods.last.node;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  PrismListGroup(header: '$sec作息', children: rows),
                  if (showCrossSectionMarker) ...<Widget>[
                    const SizedBox(height: 10),
                    _ScheduleCrossBreakPill(
                      clockText: live.clockText,
                      title: live.title,
                      subtitle: live.subtitle,
                      accent: phaseAccent,
                      background: phaseBg,
                      foreground: phaseFg,
                    ),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: PrismSpacing.md),
        ],
        PrismCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '教学场所说明',
                style: PrismTypography.headline.copyWith(color: p.textPrimary),
              ),
              const SizedBox(height: 6),
              for (final String note in AhpuCalendar.campusVenueNotes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    note,
                    style: PrismTypography.footnote.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SchedulePeriodRow extends StatelessWidget {
  const _SchedulePeriodRow({
    required this.period,
    required this.isCurrent,
    required this.isNext,
    required this.isPassed,
    this.progress,
    this.remainMinutes,
  });

  final AhpuBellPeriod period;
  final bool isCurrent;
  final bool isNext;
  final bool isPassed;
  final double? progress;
  final int? remainMinutes;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Container(
      color: isCurrent ? p.accentContainer.withValues(alpha: 0.45) : null,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: 24,
                child: isCurrent
                    ? Center(
                        child: Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: p.accent,
                            shape: BoxShape.circle,
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: p.accent.withValues(alpha: 0.35),
                                blurRadius: 6,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                        ),
                      )
                    : Icon(
                        isPassed
                            ? Icons.check_circle_outline_rounded
                            : (isNext
                                  ? Icons.schedule_rounded
                                  : Icons.radio_button_unchecked_rounded),
                        size: 16,
                        color: isPassed
                            ? p.textTertiary.withValues(alpha: 0.65)
                            : (isNext ? p.accent : p.textTertiary),
                      ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  children: <Widget>[
                    Text(
                      '第 ${period.node} 节',
                      style: PrismTypography.body.copyWith(
                        color: isCurrent
                            ? p.accent
                            : (isPassed ? p.textTertiary : p.textPrimary),
                        fontWeight: isCurrent || isNext
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    if (isCurrent) ...<Widget>[
                      const SizedBox(width: 8),
                      PrismStatusChip(
                        label: remainMinutes != null
                            ? '进行中 · 剩 $remainMinutes 分'
                            : '进行中',
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                      ),
                    ] else if (isNext) ...<Widget>[
                      const SizedBox(width: 8),
                      PrismStatusChip(
                        label: '下一节',
                        backgroundColor: p.accentContainer,
                        foregroundColor: p.onAccentContainer,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                period.range,
                style: PrismTypography.metric(
                  15,
                  fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                  color: isCurrent
                      ? p.accent
                      : (isPassed ? p.textTertiary : p.textPrimary),
                ),
              ),
            ],
          ),
          if (isCurrent && progress != null) ...<Widget>[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 32),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  color: p.accent,
                  backgroundColor: p.surfaceCard.withValues(alpha: 0.8),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScheduleBreakTimelineRow extends StatelessWidget {
  const _ScheduleBreakTimelineRow({
    required this.clockText,
    required this.title,
    required this.subtitle,
    required this.accent,
  });

  final String clockText;
  final String title;
  final String subtitle;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: accent.withValues(alpha: 0.08),
      child: Row(
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(
            clockText,
            style: PrismTypography.metric(12, color: accent),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '$title · $subtitle',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTypography.caption2.copyWith(
                color: p.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScheduleCrossBreakPill extends StatelessWidget {
  const _ScheduleCrossBreakPill({
    required this.clockText,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.background,
    required this.foreground,
  });

  final String clockText;
  final String title;
  final String subtitle;
  final Color accent;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: ShapeDecoration(
        color: background.withValues(alpha: 0.72),
        shape: PrismShape.rounded(
          PrismRadius.md,
          side: BorderSide(color: accent.withValues(alpha: 0.3)),
        ),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(
            clockText,
            style: PrismTypography.metric(13, color: foreground),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$title · $subtitle',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTypography.caption1.copyWith(
                color: foreground,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekRow extends StatelessWidget {
  const _WeekRow({
    required this.week,
    this.isVacation = false,
    required this.dates,
    required this.sem,
    required this.today,
    required this.selected,
    required this.examsByDay,
    required this.onTap,
  });

  final int week;
  final bool isVacation;
  final List<DateTime> dates;
  final AhpuSemesterCalendar sem;
  final DateTime today;
  final DateTime selected;
  final Map<String, List<CalendarExamItem>> examsByDay;
  final ValueChanged<DateTime> onTap;

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final bool isExamWeek = week == 19 || week == 20;
    return Row(
      children: <Widget>[
        SizedBox(
          width: 44,
          child: Text(
            week == 0
                ? '预备'
                : (isVacation ? '寒假' : '第$week周'),
            style: PrismTypography.caption2.copyWith(
              color: isExamWeek
                  ? p.warning
                  : (isVacation ? p.info : p.textTertiary),
              fontWeight: (isExamWeek || isVacation)
                  ? FontWeight.w600
                  : FontWeight.w400,
            ),
          ),
        ),
        for (final DateTime d in dates)
          Expanded(
            child: GestureDetector(
              onTap: () => onTap(d),
              child: Builder(
                builder: (BuildContext context) {
                  final AhpuCalendarDayMark? mark = sem.markOn(d);
                  final bool isToday = _sameDay(d, today);
                  final bool isSel = _sameDay(d, selected);
                  final bool holiday = mark?.isStatutoryHoliday == true;
                  final List<CalendarExamItem> dayExams =
                      examsByDay['${d.year}-${d.month}-${d.day}'] ??
                      const <CalendarExamItem>[];
                  final bool hasExam = dayExams.isNotEmpty;

                  return Container(
                    margin: const EdgeInsets.all(1.5),
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    decoration: ShapeDecoration(
                      color: isToday
                          ? p.accent
                          : (holiday || hasExam)
                          ? p.dangerContainer
                          : isSel
                          ? p.accentContainer
                          : Colors.transparent,
                      shape: PrismShape.rounded(
                        PrismRadius.sm,
                        side: isSel && !isToday
                            ? BorderSide(
                                color: hasExam ? p.danger : p.accent,
                                width: 1.2,
                              )
                            : BorderSide.none,
                      ),
                    ),
                    child: Column(
                      children: <Widget>[
                        Text(
                          '${d.day}',
                          style: PrismTypography.caption1.copyWith(
                            color: isToday
                                ? p.onAccent
                                : (holiday || hasExam)
                                ? p.onDangerContainer
                                : p.textPrimary,
                            fontWeight: (isToday || isSel || hasExam)
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                        if (hasExam)
                          Text(
                            dayExams.length > 1 ? '考×${dayExams.length}' : '考',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              color: isToday ? p.onAccent : p.danger,
                            ),
                          )
                        else if (mark != null)
                          Text(
                            mark.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 8.5,
                              color: isToday
                                  ? p.onAccent
                                  : holiday
                                  ? p.onDangerContainer
                                  : p.accent,
                            ),
                          )
                        else if (d.day == 1)
                          Text(
                            '${d.month}月',
                            style: TextStyle(
                              fontSize: 8.5,
                              color: isToday ? p.onAccent : p.accent,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}
