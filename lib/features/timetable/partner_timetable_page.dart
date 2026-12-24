import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import 'partner_timetable_codec.dart';
import 'timetable_controller.dart';
import 'timetable_models.dart';
import 'timetable_page.dart';

/// 双人空课表与搭子实时状态页。
///
/// 零相机权限方案：通过 `qr_flutter` 生成脱敏二维码海报 + 剪贴板 `AHPU-TT1:` 口令自动识别与一键粘贴，
/// 支持多搭子管理、实时上课状态横幅、7 天共同空闲网格与同行/自习建议。
class PartnerTimetablePage extends StatefulWidget {
  const PartnerTimetablePage({
    super.key,
    required this.controller,
    this.store,
    this.initialWeek,
    this.nowOverride,
  });

  final TimetableController controller;
  final PartnerTimetableStore? store;
  final int? initialWeek;

  /// 测试用当前时刻覆盖；生产环境默认使用 `DateTime.now()`。
  final DateTime? nowOverride;

  @override
  State<PartnerTimetablePage> createState() => _PartnerTimetablePageState();
}

class _PartnerTimetablePageState extends State<PartnerTimetablePage> {
  static final ScopedLogger _log = AppLog.logger('features.timetable.partner');
  static const double _axisWidth = 38.0;
  static const double _rowHeight = 46.0;
  static const List<String> _dayHeaders = <String>[
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  late final PartnerTimetableStore _store =
      widget.store ?? PartnerTimetableStore.instance;
  late int _selectedWeek;

  DateTime get _now => widget.nowOverride ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(_now);
    _selectedWeek = (widget.initialWeek ?? sem.weekOf(_now)).clamp(
      1,
      sem.maxWeeks,
    );
    _store.hydrateSync();
    unawaited(_store.load());
  }

  Future<void> _openShareSheet() async {
    final TimetableSnapshot? snap = widget.controller.snapshot;
    if (snap == null || snap.courses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('暂无本地课表数据，请先同步或添加课程后再分享')),
      );
      return;
    }

    await showPrismSheet<void>(
      context: context,
      title: '分享我的脱敏课表',
      builder: (BuildContext sheetCtx) =>
          PrismDisposableScope<TextEditingController>(
            create: () => TextEditingController(text: '我的课表'),
            onDispose: (TextEditingController ctrl) => ctrl.dispose(),
            builder: (BuildContext ctx, TextEditingController labelCtrl) =>
                _ShareMyTimetableSheetBody(
                  snapshot: snap,
                  labelController: labelCtrl,
                ),
          ),
    );
  }

  Future<void> _openImportSheet() async {
    final PartnerTimetable? imported = await showPrismSheet<PartnerTimetable>(
      context: context,
      title: '导入 TA 的课表',
      builder: (BuildContext sheetCtx) =>
          PrismDisposableScope<
            ({TextEditingController token, TextEditingController label})
          >(
            create: () => (
              token: TextEditingController(),
              label: TextEditingController(),
            ),
            onDispose:
                (({TextEditingController token, TextEditingController label})
                    ctrls) {
                  ctrls.token.dispose();
                  ctrls.label.dispose();
                },
            builder:
                (
                  BuildContext ctx,
                  ({TextEditingController token, TextEditingController label})
                  ctrls,
                ) => _ImportPartnerSheetBody(
                  tokenController: ctrls.token,
                  labelController: ctrls.label,
                ),
          ),
    );

    if (imported == null) return;
    await _store.addOrUpdatePartner(imported);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '已导入「${imported.label}」的课表（共 ${imported.slots.length} 条排课）',
        ),
      ),
    );
  }

  Future<void> _openPartnerActionsSheet(PartnerTimetable partner) async {
    await showPrismSheet<void>(
      context: context,
      title: '管理「${partner.label}」',
      builder: (BuildContext sheetCtx) {
        final PrismPalette p = PrismPalette.of(sheetCtx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PrismBlock(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      partner.termCode.isNotEmpty
                          ? '学期：${partner.termCode}'
                          : '脱敏共享课表',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '共 ${partner.slots.length} 条排课时段',
                      style: PrismTypography.caption1.copyWith(
                        color: p.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: PrismSpacing.sm),
              PrismListGroup(
                children: <Widget>[
                  PrismListTile(
                    title: '修改备注昵称',
                    subtitle: '如改为「对象」「室友」「自习搭子」',
                    leadingIcon: Icons.edit_rounded,
                    leadingTint: p.accent,
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      unawaited(_openRenameSheet(partner));
                    },
                  ),
                  PrismListTile(
                    title: '移除该搭子课表',
                    subtitle: '仅删除本地保存的脱敏副本',
                    leadingIcon: Icons.delete_outline_rounded,
                    leadingTint: p.danger,
                    showChevron: false,
                    onTap: () async {
                      Navigator.of(sheetCtx).pop();
                      await _store.removePartner(partner.id);
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已移除「${partner.label}」')),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openRenameSheet(PartnerTimetable partner) async {
    final String? nextName = await showPrismSheet<String>(
      context: context,
      title: '修改备注昵称',
      builder: (BuildContext sheetCtx) =>
          PrismDisposableScope<TextEditingController>(
            create: () => TextEditingController(text: partner.label),
            onDispose: (TextEditingController ctrl) => ctrl.dispose(),
            builder: (BuildContext ctx, TextEditingController ctrl) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    TextField(
                      controller: ctrl,
                      autofocus: true,
                      maxLength: 16,
                      decoration: const InputDecoration(
                        labelText: '搭子昵称',
                        hintText: '例如：对象、室友、图书馆搭子',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    FilledButton(
                      onPressed: () {
                        final String clean = ctrl.text.trim();
                        if (clean.isNotEmpty) {
                          Navigator.of(ctx).pop(clean);
                        }
                      },
                      child: const Text('保存昵称'),
                    ),
                  ],
                ),
              );
            },
          ),
    );
    if (nextName == null || nextName.isEmpty) return;
    await _store.renamePartner(partner.id, nextName);
  }

  void _showMutualFreeDetailSheet({
    required DateTime date,
    required int dayOfWeek,
    required MutualFreeSlot tapped,
    required List<MutualFreeSlot> dayFreeSlots,
    required PartnerTimetable partner,
  }) {
    unawaited(
      showPrismSheet<void>(
        context: context,
        title: '周${_dayHeaders[dayOfWeek - 1]}（${date.month}.${date.day}）共同空闲',
        builder: (BuildContext sheetCtx) {
          final PrismPalette p = PrismPalette.of(sheetCtx);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                PrismCard(
                  color: p.successContainer,
                  elevated: false,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(
                            Icons.event_available_rounded,
                            size: 18,
                            color: p.onSuccessContainer,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${tapped.section} · ${tapped.nodeRangeLabel}（${tapped.timeRange}）',
                            style: PrismTypography.subheadline.copyWith(
                              color: p.onSuccessContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '你和「${partner.label}」此时均无课：${tapped.suggestion}',
                        style: PrismTypography.footnote.copyWith(
                          color: p.onSuccessContainer,
                        ),
                      ),
                    ],
                  ),
                ),
                if (dayFreeSlots.length > 1) ...<Widget>[
                  const SizedBox(height: PrismSpacing.md),
                  Text(
                    '当日全部共同空课（共 ${dayFreeSlots.length} 段）',
                    style: PrismTypography.caption1.copyWith(
                      color: p.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: PrismSpacing.xs),
                  for (final MutualFreeSlot slot in dayFreeSlots)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: PrismBlock(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          children: <Widget>[
                            PrismStatusChip(
                              label: slot.section,
                              backgroundColor: p.successContainer,
                              foregroundColor: p.onSuccessContainer,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '${slot.nodeRangeLabel} · ${slot.timeRange}',
                                    style: PrismTypography.footnote.copyWith(
                                      color: p.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    slot.suggestion,
                                    style: PrismTypography.caption1.copyWith(
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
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

  void _showOccupiedSlotDetailSheet({
    required DateTime date,
    required int dayOfWeek,
    required _PartnerGridSegment segment,
    required PartnerTimetable partner,
  }) {
    final String startClock =
        AhpuCalendar.standardPeriods[segment.startNode - 1].start;
    final String endClock =
        AhpuCalendar.standardPeriods[segment.endNode - 1].end;
    final String nodeLabel = segment.startNode == segment.endNode
        ? '第 ${segment.startNode} 节'
        : '第 ${segment.startNode}-${segment.endNode} 节';

    unawaited(
      showPrismSheet<void>(
        context: context,
        title:
            '周${_dayHeaders[dayOfWeek - 1]}（${date.month}.${date.day}）$nodeLabel',
        builder: (BuildContext sheetCtx) {
          final PrismPalette p = PrismPalette.of(sheetCtx);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '作息时间：$startClock-$endClock',
                  style: PrismTypography.caption1.copyWith(
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: PrismSpacing.sm),
                if (segment.myClass != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: PrismCard(
                      color: p.accentContainer,
                      elevated: false,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '我的课 · ${segment.myClass!.course.name}',
                            style: PrismTypography.subheadline.copyWith(
                              color: p.onAccentContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (segment.myClass!.slot.room.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 4),
                            Text(
                              '地点：${segment.myClass!.slot.room}',
                              style: PrismTypography.footnote.copyWith(
                                color: p.onAccentContainer,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (segment.partnerSlot != null)
                  PrismCard(
                    color: p.dangerContainer,
                    elevated: false,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '${partner.label}的课 · ${segment.partnerSlot!.name}',
                          style: PrismTypography.subheadline.copyWith(
                            color: p.onDangerContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (segment.partnerSlot!.room.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            '地点：${segment.partnerSlot!.room}',
                            style: PrismTypography.footnote.copyWith(
                              color: p.onDangerContainer,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<ScheduledClass> _myClassesForDay({
    required TimetableSnapshot? snap,
    required DateTime date,
    required int weekNum,
    required int dayOfWeek,
  }) {
    if (snap == null) return const <ScheduledClass>[];
    if (widget.controller.daySwaps.isNotEmpty) {
      return widget.controller.classesForDate(date);
    }
    return snap.classesOn(week: weekNum, dayOfWeek: dayOfWeek);
  }

  /// 将单日 1..12 节按（仅我 / 仅 TA / 都有课）归并成无重叠连续块。
  List<_PartnerGridSegment> _buildOccupiedSegments({
    required List<ScheduledClass> myDay,
    required List<PartnerCourseSlot> partnerDay,
  }) {
    final List<ScheduledClass?> myByNode = List<ScheduledClass?>.filled(
      13,
      null,
    );
    final List<PartnerCourseSlot?> partnerByNode =
        List<PartnerCourseSlot?>.filled(13, null);

    for (final ScheduledClass sc in myDay) {
      final int s = sc.slot.startNode.clamp(1, 12);
      final int e = sc.slot.endNode.clamp(s, 12);
      for (int n = s; n <= e; n++) {
        myByNode[n] ??= sc;
      }
    }
    for (final PartnerCourseSlot ps in partnerDay) {
      final int s = ps.startNode.clamp(1, 12);
      final int e = ps.endNode.clamp(s, 12);
      for (int n = s; n <= e; n++) {
        partnerByNode[n] ??= ps;
      }
    }

    final List<_PartnerGridSegment> segments = <_PartnerGridSegment>[];
    int n = 1;
    while (n <= 12) {
      final ScheduledClass? myCur = myByNode[n];
      final PartnerCourseSlot? partnerCur = partnerByNode[n];
      if (myCur == null && partnerCur == null) {
        n++;
        continue;
      }
      int end = n;
      while (end + 1 <= 12 &&
          identical(myByNode[end + 1], myCur) &&
          identical(partnerByNode[end + 1], partnerCur)) {
        end++;
      }
      final _PartnerCellKind kind = (myCur != null && partnerCur != null)
          ? _PartnerCellKind.bothBusy
          : (myCur != null
                ? _PartnerCellKind.mineOnly
                : _PartnerCellKind.partnerOnly);
      segments.add(
        _PartnerGridSegment(
          startNode: n,
          endNode: end,
          kind: kind,
          myClass: myCur,
          partnerSlot: partnerCur,
        ),
      );
      n = end + 1;
    }
    return segments;
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final DateTime now = _now;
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '双人空课表',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PrismTypography.title3.copyWith(
                      color: p.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '离线脱敏口令 · 零相机权限',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PrismTypography.caption2.copyWith(
                      color: p.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: <Widget>[
          PrismPairedPillActions(
            firstIcon: Icons.qr_code_2_rounded,
            firstTooltip: '分享我的课表',
            onFirstTap: _openShareSheet,
            secondIcon: Icons.person_add_alt_1_rounded,
            secondTooltip: '导入 TA 的课表',
            onSecondTap: _openImportSheet,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[widget.controller, _store]),
        builder: (BuildContext context, _) {
          final PartnerTimetable? active = _store.activePartner;
          final TimetableSnapshot? mySnap = widget.controller.snapshot;

          return CustomScrollView(
            slivers: <Widget>[
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                sliver: SliverToBoxAdapter(
                  child: _buildPartnerSwitcher(p: p, active: active),
                ),
              ),
              if (active == null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
                  sliver: SliverToBoxAdapter(child: _buildEmptyGuideCard(p)),
                )
              else ...<Widget>[
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  sliver: SliverToBoxAdapter(
                    child: _buildLiveStatusCard(
                      p: p,
                      partner: active,
                      mySnap: mySnap,
                      sem: sem,
                      now: now,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                  sliver: SliverToBoxAdapter(
                    child: _buildWeekAndLegendBar(
                      p: p,
                      sem: sem,
                      currentWeek: currentWeek,
                      partner: active,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    8,
                    8,
                    8,
                    MediaQuery.paddingOf(context).bottom + 28,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: _buildMutualFreeGrid(
                      p: p,
                      sem: sem,
                      mySnap: mySnap,
                      partner: active,
                      now: now,
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildPartnerSwitcher({
    required PrismPalette p,
    required PartnerTimetable? active,
  }) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (final PartnerTimetable partner in _store.partners)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: PrismPressSurface(
                radius: PrismRadius.full,
                onTap: () => _store.selectPartner(partner.id),
                onLongPress: () => _openPartnerActionsSheet(partner),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: ShapeDecoration(
                    color: active?.id == partner.id ? p.accent : p.surfaceCard,
                    shape: PrismShape.pill(
                      side: BorderSide(
                        color: active?.id == partner.id
                            ? p.accent
                            : p.divider,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.person_rounded,
                        size: 15,
                        color: active?.id == partner.id
                            ? p.onAccent
                            : p.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        partner.label,
                        style: PrismTypography.caption1.copyWith(
                          color: active?.id == partner.id
                              ? p.onAccent
                              : p.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          PrismPressSurface(
            radius: PrismRadius.full,
            onTap: _openImportSheet,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: ShapeDecoration(
                color: p.accentContainer,
                shape: PrismShape.pill(),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Icons.add_rounded,
                    size: 16,
                    color: p.onAccentContainer,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '导入搭子',
                    style: PrismTypography.caption1.copyWith(
                      color: p.onAccentContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyGuideCard(PrismPalette p) {
    return PrismCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              PrismIconTile(
                icon: Icons.people_alt_rounded,
                tint: p.accent,
                size: 46,
                iconSize: 22,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '和 TA 对照一周共同空闲',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '约饭、图书馆自习、查看 TA 此刻是否在下课',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: PrismSpacing.md),
          PrismBlock(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '隐私安全与免相机设计',
                  style: PrismTypography.caption1.copyWith(
                    color: p.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '• 分享口令（AHPU-TT1）自动剥离学号、教师与考试信息；\n'
                  '• 支持生成二维码海报，或一键复制口令发给 QQ/微信好友；\n'
                  '• 点击「导入 TA 的课表」时将自动检测剪贴板中的口令并一键导入。',
                  style: PrismTypography.caption1.copyWith(
                    color: p.textSecondary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.md),
          FilledButton.icon(
            onPressed: _openImportSheet,
            icon: const Icon(Icons.content_paste_go_rounded, size: 18),
            label: const Text('导入 TA 的课表口令'),
          ),
          const SizedBox(height: PrismSpacing.xs),
          OutlinedButton.icon(
            onPressed: _openShareSheet,
            icon: const Icon(Icons.qr_code_2_rounded, size: 18),
            label: const Text('生成我的分享二维码与口令'),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveStatusCard({
    required PrismPalette p,
    required PartnerTimetable partner,
    required TimetableSnapshot? mySnap,
    required AhpuSemesterCalendar sem,
    required DateTime now,
  }) {
    final PartnerLiveStatus live = resolvePartnerLiveStatus(partner, now);
    final Color statusColor = switch (live.phase) {
      PartnerLiveStatusPhase.inClass => p.danger,
      PartnerLiveStatusPhase.upcoming => p.warning,
      PartnerLiveStatusPhase.free => p.success,
    };
    final Color badgeBg = switch (live.phase) {
      PartnerLiveStatusPhase.inClass => p.dangerContainer,
      PartnerLiveStatusPhase.upcoming => p.warningContainer,
      PartnerLiveStatusPhase.free => p.successContainer,
    };
    final Color badgeFg = switch (live.phase) {
      PartnerLiveStatusPhase.inClass => p.onDangerContainer,
      PartnerLiveStatusPhase.upcoming => p.onWarningContainer,
      PartnerLiveStatusPhase.free => p.onSuccessContainer,
    };

    final int todayWeek = sem.weekOf(now).clamp(1, sem.maxWeeks);
    final List<ScheduledClass> myToday = _myClassesForDay(
      snap: mySnap,
      date: now,
      weekNum: todayWeek,
      dayOfWeek: now.weekday,
    );
    final List<PartnerCourseSlot> partnerToday = partner.slotsOn(
      week: todayWeek,
      dayOfWeek: now.weekday,
    );
    final List<MutualFreeSlot> todayMutualFree = computeMutualFreeSlots(
      myDay: myToday,
      partnerDay: partnerToday,
    );

    return PrismCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              PrismStatusChip(
                label: partner.label,
                dotColor: statusColor,
                backgroundColor: badgeBg,
                foregroundColor: badgeFg,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'TA 此刻状态：${live.summary}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.subheadline.copyWith(
                    color: p.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: '管理该搭子',
                visualDensity: VisualDensity.compact,
                onPressed: () => _openPartnerActionsSheet(partner),
                icon: Icon(
                  Icons.more_horiz_rounded,
                  size: 20,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            live.detail,
            style: PrismTypography.caption1.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: 10),
          PrismBlock(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 15,
                      color: p.success,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      todayMutualFree.isEmpty
                          ? '今日暂无双人共同空课时段'
                          : '今日共有 ${todayMutualFree.length} 段共同空课（点按网格查看建议）',
                      style: PrismTypography.caption1.copyWith(
                        color: p.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                if (todayMutualFree.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final MutualFreeSlot slot in todayMutualFree)
                        PrismStatusChip(
                          label: '${slot.section} ${slot.timeRange}',
                          backgroundColor: p.successContainer,
                          foregroundColor: p.onSuccessContainer,
                          onTap: () => _showMutualFreeDetailSheet(
                            date: now,
                            dayOfWeek: now.weekday,
                            tapped: slot,
                            dayFreeSlots: todayMutualFree,
                            partner: partner,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekAndLegendBar({
    required PrismPalette p,
    required AhpuSemesterCalendar sem,
    required int currentWeek,
    required PartnerTimetable partner,
  }) {
    final List<DateTime> dates = sem.datesOfWeek(_selectedWeek);
    final String rangeText =
        '${dates.first.month}.${dates.first.day}–${dates.last.month}.${dates.last.day}';
    final bool isCurrent = _selectedWeek == currentWeek;

    return PrismCard(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      radius: PrismRadius.block,
      elevated: false,
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              IconButton(
                tooltip: '上一周',
                visualDensity: VisualDensity.compact,
                onPressed: _selectedWeek > 1
                    ? () => setState(() => _selectedWeek -= 1)
                    : null,
                icon: Icon(
                  Icons.chevron_left_rounded,
                  size: 20,
                  color: _selectedWeek > 1 ? p.textPrimary : p.textTertiary,
                ),
              ),
              Expanded(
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
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!isCurrent) ...<Widget>[
                      const SizedBox(width: 6),
                      PrismStatusChip(
                        label: '回本周',
                        onTap: () => setState(() => _selectedWeek = currentWeek),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: '下一周',
                visualDensity: VisualDensity.compact,
                onPressed: _selectedWeek < sem.maxWeeks
                    ? () => setState(() => _selectedWeek += 1)
                    : null,
                icon: Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: _selectedWeek < sem.maxWeeks
                      ? p.textPrimary
                      : p.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: <Widget>[
              _LegendDot(color: p.accent, label: '我的课'),
              _LegendDot(color: p.danger, label: '${partner.label}的课'),
              _LegendDot(color: p.warning, label: '都有课'),
              _LegendDot(color: p.success, label: '共同空闲'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMutualFreeGrid({
    required PrismPalette p,
    required AhpuSemesterCalendar sem,
    required TimetableSnapshot? mySnap,
    required PartnerTimetable partner,
    required DateTime now,
  }) {
    final List<DateTime> weekDates = sem.datesOfWeek(_selectedWeek);
    const int dayCount = 7;
    final double totalHeight = _rowHeight * 12;

    return PrismCard(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      radius: PrismRadius.block,
      child: Column(
        children: <Widget>[
          Row(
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
                      return Container(
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        decoration: isToday
                            ? ShapeDecoration(
                                color: p.accent,
                                shape: PrismShape.rounded(10),
                              )
                            : null,
                        child: Column(
                          children: <Widget>[
                            Text(
                              _dayHeaders[d],
                              style: PrismTypography.caption2.copyWith(
                                color: isToday ? p.onAccent : p.textPrimary,
                                fontWeight: isToday
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${dt.day}',
                              style: TextStyle(
                                fontSize: 9.5,
                                color: isToday
                                    ? p.onAccent.withValues(alpha: 0.9)
                                    : p.textTertiary,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double colWidth =
                  (constraints.maxWidth - _axisWidth) / dayCount;
              final List<Widget> cells = <Widget>[];

              for (int d = 1; d <= dayCount; d++) {
                final DateTime dt = weekDates[d - 1];
                final List<ScheduledClass> myDay = _myClassesForDay(
                  snap: mySnap,
                  date: dt,
                  weekNum: _selectedWeek,
                  dayOfWeek: d,
                );
                final List<PartnerCourseSlot> partnerDay = partner.slotsOn(
                  week: _selectedWeek,
                  dayOfWeek: d,
                );
                final List<MutualFreeSlot> freeSlots = computeMutualFreeSlots(
                  myDay: myDay,
                  partnerDay: partnerDay,
                );
                final List<_PartnerGridSegment> occupied =
                    _buildOccupiedSegments(
                      myDay: myDay,
                      partnerDay: partnerDay,
                    );

                // 1) 共同空闲高光块（柔和祖母绿，可点按查看时间窗与出行建议）
                for (final MutualFreeSlot free in freeSlots) {
                  final double top = (free.startNode - 1) * _rowHeight + 1.5;
                  final double height = free.span * _rowHeight - 3.0;
                  final double left = _axisWidth + (d - 1) * colWidth + 1.5;
                  cells.add(
                    Positioned(
                      top: top,
                      left: left,
                      width: colWidth - 3.0,
                      height: height,
                      child: PrismPressSurface(
                        radius: 7,
                        onTap: () => _showMutualFreeDetailSheet(
                          date: dt,
                          dayOfWeek: d,
                          tapped: free,
                          dayFreeSlots: freeSlots,
                          partner: partner,
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: ShapeDecoration(
                            color: p.successContainer,
                            shape: PrismShape.rounded(
                              7,
                              side: BorderSide(
                                color: p.success.withValues(alpha: 0.35),
                                width: 0.8,
                              ),
                            ),
                          ),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  free.span >= 2 ? '共同\n空闲' : '共空',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: p.onSuccessContainer,
                                    fontSize: 9.2,
                                    fontWeight: FontWeight.w700,
                                    height: 1.15,
                                  ),
                                ),
                                if (free.span >= 3) ...<Widget>[
                                  const SizedBox(height: 2),
                                  Text(
                                    '${free.span}节',
                                    style: TextStyle(
                                      color: p.onSuccessContainer.withValues(
                                        alpha: 0.82,
                                      ),
                                      fontSize: 8.2,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }

                // 2) 我的课 / TA 的课 / 都有课卡片
                for (final _PartnerGridSegment seg in occupied) {
                  final double top = (seg.startNode - 1) * _rowHeight + 1.5;
                  final double height = seg.span * _rowHeight - 3.0;
                  final double left = _axisWidth + (d - 1) * colWidth + 1.5;

                  final Color bg;
                  final Color fg;
                  final Color stripe;
                  final String title;
                  final String sub;

                  switch (seg.kind) {
                    case _PartnerCellKind.mineOnly:
                      bg = p.accentContainer;
                      fg = p.onAccentContainer;
                      stripe = p.accent;
                      title = seg.myClass!.course.name;
                      sub = TimetablePage.compactRoomLabel(
                        seg.myClass!.slot.room,
                      );
                    case _PartnerCellKind.partnerOnly:
                      bg = p.dangerContainer;
                      fg = p.onDangerContainer;
                      stripe = p.danger;
                      title = seg.partnerSlot!.name;
                      sub = TimetablePage.compactRoomLabel(
                        seg.partnerSlot!.room,
                      );
                    case _PartnerCellKind.bothBusy:
                      bg = p.warningContainer;
                      fg = p.onWarningContainer;
                      stripe = p.warning;
                      title = '都有课';
                      sub = '${seg.myClass!.course.name} / ${seg.partnerSlot!.name}';
                  }

                  cells.add(
                    Positioned(
                      top: top,
                      left: left,
                      width: colWidth - 3.0,
                      height: height,
                      child: PrismPressSurface(
                        radius: 7,
                        onTap: () => _showOccupiedSlotDetailSheet(
                          date: dt,
                          dayOfWeek: d,
                          segment: seg,
                          partner: partner,
                        ),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(5, 3.5, 3.5, 3.5),
                          decoration: ShapeDecoration(
                            color: bg,
                            shape: PrismShape.rounded(
                              7,
                              side: BorderSide(
                                color: stripe.withValues(alpha: 0.45),
                                width: 0.9,
                              ),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  sub.isEmpty ? title : '$title\n$sub',
                                  overflow: TextOverflow.fade,
                                  style: TextStyle(
                                    color: fg,
                                    fontSize: 9.2,
                                    fontWeight: FontWeight.w700,
                                    height: 1.18,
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

              return SizedBox(
                height: totalHeight,
                child: Stack(
                  children: <Widget>[
                    for (int r = 0; r < 12; r++)
                      Positioned(
                        top: r * _rowHeight,
                        left: 0,
                        right: 0,
                        height: _rowHeight,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border(
                              top: r == 0
                                  ? BorderSide.none
                                  : BorderSide(
                                      color: p.divider.withValues(
                                        alpha: (r == 5 || r == 9) ? 0.85 : 0.4,
                                      ),
                                      width: (r == 5 || r == 9) ? 1.0 : 0.6,
                                    ),
                            ),
                          ),
                          child: Row(
                            children: <Widget>[
                              SizedBox(
                                width: _axisWidth,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    Text(
                                      '${r + 1}',
                                      style: PrismTypography.caption2.copyWith(
                                        color: p.textPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      AhpuCalendar.standardPeriods[r].start,
                                      style: TextStyle(
                                        fontSize: 7.8,
                                        color: p.textTertiary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ...cells,
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

enum _PartnerCellKind { mineOnly, partnerOnly, bothBusy }

@immutable
class _PartnerGridSegment {
  const _PartnerGridSegment({
    required this.startNode,
    required this.endNode,
    required this.kind,
    this.myClass,
    this.partnerSlot,
  });

  final int startNode;
  final int endNode;
  final _PartnerCellKind kind;
  final ScheduledClass? myClass;
  final PartnerCourseSlot? partnerSlot;

  int get span => (endNode - startNode + 1).clamp(1, 12);
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: PrismTypography.caption2.copyWith(color: p.textSecondary),
        ),
      ],
    );
  }
}

class _ShareMyTimetableSheetBody extends StatefulWidget {
  const _ShareMyTimetableSheetBody({
    required this.snapshot,
    required this.labelController,
  });

  final TimetableSnapshot snapshot;
  final TextEditingController labelController;

  @override
  State<_ShareMyTimetableSheetBody> createState() =>
      _ShareMyTimetableSheetBodyState();
}

class _ShareMyTimetableSheetBodyState
    extends State<_ShareMyTimetableSheetBody> {
  String _currentToken() => PartnerTimetableCodec.encode(
    widget.snapshot,
    label: widget.labelController.text.trim().isEmpty
        ? '我的课表'
        : widget.labelController.text.trim(),
  );

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final String token = _currentToken();
    final Color qrBg = p.isDark ? p.textPrimary : p.surfaceCard;
    final Color qrFg = p.isDark ? p.surfacePage : p.textPrimary;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            controller: widget.labelController,
            maxLength: 16,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: '给对方的显示称呼',
              hintText: '例如：我的课表、小明',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: PrismSpacing.xs),
          Center(
            child: PrismCard(
              color: qrBg,
              elevated: false,
              borderSide: BorderSide(color: p.divider),
              padding: const EdgeInsets.all(14),
              radius: PrismRadius.block,
              child: QrImageView(
                data: token,
                version: QrVersions.auto,
                size: 196,
                backgroundColor: qrBg,
                eyeStyle: QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: qrFg,
                ),
                dataModuleStyle: QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: qrFg,
                ),
              ),
            ),
          ),
          const SizedBox(height: PrismSpacing.sm),
          PrismBlock(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.verified_user_outlined,
                  size: 16,
                  color: p.success,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '已脱敏（${widget.snapshot.termCode}）：仅含课程名、教室与节次，不含学号/教师/考试。',
                    style: PrismTypography.caption1.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.md),
          FilledButton.icon(
            onPressed: () async {
              final ScaffoldMessengerState messenger = ScaffoldMessenger.of(
                context,
              );
              final String shareText =
                  '这是我的 AHPU Next 课表，复制整条消息打开「双人空课表」即可一键导入：\n$token';
              await Clipboard.setData(ClipboardData(text: shareText));
              if (!context.mounted) return;
              Navigator.of(context).pop();
              messenger.showSnackBar(
                const SnackBar(
                  content: Text('已复制 AHPU-TT1 课表口令，快发给 QQ/微信好友吧'),
                ),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: const Text('复制 AHPU-TT1 口令发给 QQ/微信好友'),
          ),
        ],
      ),
    );
  }
}

class _ImportPartnerSheetBody extends StatefulWidget {
  const _ImportPartnerSheetBody({
    required this.tokenController,
    required this.labelController,
  });

  final TextEditingController tokenController;
  final TextEditingController labelController;

  @override
  State<_ImportPartnerSheetBody> createState() =>
      _ImportPartnerSheetBodyState();
}

class _ImportPartnerSheetBodyState extends State<_ImportPartnerSheetBody> {
  static const List<String> _presetLabels = <String>['对象', '室友', '自习搭子', '同桌'];

  String? _clipboardToken;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    unawaited(_probeClipboard());
  }

  Future<void> _probeClipboard() async {
    try {
      final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
      final String? clipText = data?.text;
      final String? found = clipText == null
          ? null
          : PartnerTimetableCodec.extractTokenFromText(clipText);
      if (!mounted || found == null) return;
      setState(() => _clipboardToken = found);
    } catch (error) {
      _PartnerTimetablePageState._log.warning(
        'clipboard.probe_failed',
        error: error,
      );
    }
  }

  void _submitRaw(String raw) {
    try {
      final String customLabel = widget.labelController.text.trim();
      final PartnerTimetable parsed = PartnerTimetableCodec.decode(
        raw,
        overrideLabel: customLabel.isEmpty ? null : customLabel,
      );
      Navigator.of(context).pop(parsed);
    } on FormatException catch (e) {
      setState(() => _errorText = e.message);
    } catch (_) {
      setState(() => _errorText = '解析课表口令失败，请确认已完整复制');
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_clipboardToken != null) ...<Widget>[
            PrismCard(
              color: p.successContainer,
              elevated: false,
              padding: const EdgeInsets.all(12),
              radius: PrismRadius.block,
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.content_paste_go_rounded,
                    size: 20,
                    color: p.onSuccessContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '检测到剪贴板口令 · 立即导入',
                          style: PrismTypography.footnote.copyWith(
                            color: p.onSuccessContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '已自动提取有效 AHPU-TT1 口令',
                          style: PrismTypography.caption2.copyWith(
                            color: p.onSuccessContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      widget.tokenController.text = _clipboardToken!;
                      _submitRaw(_clipboardToken!);
                    },
                    child: const Text('一键导入'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: PrismSpacing.sm),
          ],
          TextField(
            controller: widget.labelController,
            maxLength: 16,
            decoration: const InputDecoration(
              labelText: '自定义备注昵称（可选）',
              hintText: '留空则使用对方分享时的称呼',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              for (final String preset in _presetLabels)
                PrismStatusChip(
                  label: preset,
                  backgroundColor: p.surfaceBlock,
                  foregroundColor: p.textSecondary,
                  onTap: () {
                    widget.labelController.text = preset;
                  },
                ),
            ],
          ),
          const SizedBox(height: PrismSpacing.sm),
          TextField(
            controller: widget.tokenController,
            maxLines: 4,
            onChanged: (_) {
              if (_errorText != null) setState(() => _errorText = null);
            },
            decoration: const InputDecoration(
              labelText: '粘贴 AHPU-TT1 口令（支持整段 QQ/微信消息）',
              hintText: '例如：AHPU-TT1:H4sI...',
              border: OutlineInputBorder(),
            ),
          ),
          if (_errorText != null) ...<Widget>[
            const SizedBox(height: PrismSpacing.xs),
            PrismCard(
              color: p.dangerContainer,
              elevated: false,
              radius: PrismRadius.sm,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                _errorText!,
                style: PrismTypography.caption1.copyWith(
                  color: p.onDangerContainer,
                ),
              ),
            ),
          ],
          const SizedBox(height: PrismSpacing.md),
          FilledButton.icon(
            onPressed: () => _submitRaw(widget.tokenController.text),
            icon: const Icon(Icons.download_done_rounded, size: 18),
            label: const Text('解析并保存搭子课表'),
          ),
        ],
      ),
    );
  }
}
