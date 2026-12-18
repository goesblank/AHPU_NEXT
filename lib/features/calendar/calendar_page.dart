import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import '../../core/native/native_bridge.dart';

enum _CalendarTab { overview, schedule }

/// 安徽工程大学校历与 12 节作息表页面。
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  final PageController _pageCtrl = PageController();
  _CalendarTab _tab = _CalendarTab.overview;
  DateTime _selectedDate = DateTime.now();

  @override
  void dispose() {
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
    final DateTime now = DateTime.now();
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(now);

    return Scaffold(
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
            onPressed: () => setState(() => _selectedDate = DateTime.now()),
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
                _buildSchedule(context, p),
              ],
            ),
          ),
        ],
      ),
    );
  }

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
                    '${sem.vacationStart.month.toString().padLeft(2, '0')}-${sem.vacationStart.day.toString().padLeft(2, '0')} 寒假开始',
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
              if (mark != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: PrismStatusChip(
                    label: mark.label,
                    backgroundColor: mark.isStatutoryHoliday
                        ? p.dangerContainer
                        : p.accentContainer,
                    foregroundColor: mark.isStatutoryHoliday
                        ? p.onDangerContainer
                        : p.onAccentContainer,
                  ),
                ),
              if (milestones.isEmpty)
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

  Widget _buildSchedule(BuildContext context, PrismPalette p) {
    final List<String> sections = <String>['上午', '下午', '晚上'];
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        PrismSpacing.pageHorizontal,
        0,
        PrismSpacing.pageHorizontal,
        PrismSpacing.xxl,
      ),
      children: <Widget>[
        PrismCard(
          child: Row(
            children: <Widget>[
              for (final AhpuPrepBell bell in AhpuCalendar.prepBells)
                Expanded(
                  child: Column(
                    children: <Widget>[
                      Text(
                        '${bell.section}预备铃',
                        style: PrismTypography.caption2.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        bell.time,
                        style: PrismTypography.metric(18, color: p.accent),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: PrismSpacing.cardGap),
        for (final String sec in sections) ...<Widget>[
          PrismListGroup(
            header: '$sec作息',
            children: AhpuCalendar.standardPeriods
                .where((AhpuBellPeriod b) => b.section == sec)
                .map(
                  (AhpuBellPeriod b) => PrismListTile(
                    title: '第 ${b.node} 节',
                    showChevron: false,
                    trailing: Text(
                      b.range,
                      style: PrismTypography.metric(
                        15,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                )
                .toList(growable: false),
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

class _WeekRow extends StatelessWidget {
  const _WeekRow({
    required this.week,
    this.isVacation = false,
    required this.dates,
    required this.sem,
    required this.today,
    required this.selected,
    required this.onTap,
  });

  final int week;
  final bool isVacation;
  final List<DateTime> dates;
  final AhpuSemesterCalendar sem;
  final DateTime today;
  final DateTime selected;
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

                  return Container(
                    margin: const EdgeInsets.all(1.5),
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    decoration: ShapeDecoration(
                      color: isToday
                          ? p.accent
                          : holiday
                          ? p.dangerContainer
                          : isSel
                          ? p.accentContainer
                          : Colors.transparent,
                      shape: PrismShape.rounded(
                        PrismRadius.sm,
                        side: isSel && !isToday
                            ? BorderSide(color: p.accent, width: 1.2)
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
                                : holiday
                                ? p.onDangerContainer
                                : p.textPrimary,
                            fontWeight: (isToday || isSel)
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                        if (mark != null)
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
