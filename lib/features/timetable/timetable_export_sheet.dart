import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import 'timetable_controller.dart';
import 'timetable_models.dart';
import 'timetable_page.dart';

/// 弹出高清周课表长图预览与导出分享面板。
///
/// 支持实时切换「叠加当前皮肤壁纸」「显示周末」「显示任课教师」「紧凑模式」，
/// 并通过 `RepaintBoundary.toImage(pixelRatio: 3.0)` 渲染高清 PNG 写入临时目录后调用系统分享。
Future<void> showTimetableExportSheet(
  BuildContext context, {
  required TimetableController controller,
  required int week,
}) {
  return showPrismSheet<void>(
    context: context,
    title: '导出高清课表长图',
    builder: (BuildContext sheetContext) {
      return TimetableExportSheetBody(
        controller: controller,
        week: week,
      );
    },
  );
}

/// 高清课表长图导出面板主体（含实时选项开关、可滚动预览海报与一键导出按钮）。
class TimetableExportSheetBody extends StatefulWidget {
  const TimetableExportSheetBody({
    super.key,
    required this.controller,
    required this.week,
  });

  final TimetableController controller;
  final int week;

  @override
  State<TimetableExportSheetBody> createState() =>
      _TimetableExportSheetBodyState();
}

class _TimetableExportSheetBodyState extends State<TimetableExportSheetBody> {
  static final ScopedLogger _log = AppLog.logger('features.timetable.export');

  final GlobalKey _posterKey = GlobalKey();
  late bool _showWeekend = widget.controller.showWeekend;
  bool _overlaySkinWallpaper = true;
  bool _showTeacher = true;
  bool _compactMode = false;
  bool _exporting = false;

  Future<void> _exportAndShare() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final RenderObject? ro = _posterKey.currentContext?.findRenderObject();
      if (ro is! RenderRepaintBoundary) {
        throw StateError('课表海报尚未完成渲染，请稍后再试');
      }
      final ui.Image image = await ro.toImage(pixelRatio: 3.0);
      final List<int>? pngBytes;
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        pngBytes = byteData?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
      if (pngBytes == null) {
        throw StateError('生成 PNG 图片字节失败');
      }
      final Directory dir = await getTemporaryDirectory();
      final String stamp = DateTime.now().millisecondsSinceEpoch.toString();
      final File outFile = File(
        '${dir.path}${Platform.pathSeparator}'
        'ahpu-next-timetable-w${widget.week}-$stamp.png',
      );
      await outFile.writeAsBytes(pngBytes, flush: true);

      final String termCode =
          widget.controller.snapshot?.termCode ??
          AhpuCalendar.semesterForDate(DateTime.now()).termCode;
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(outFile.path, mimeType: 'image/png')],
          text: 'AHPU Next · $termCode 第 ${widget.week} 周课表',
        ),
      );
      _log.info(
        'timetable.export_png.shared',
        fields: <String, Object?>{
          'week': widget.week,
          'bytes': pngBytes.length,
          'showWeekend': _showWeekend,
          'overlaySkin': _overlaySkinWallpaper,
          'compact': _compactMode,
        },
      );
    } catch (error, stackTrace) {
      _log.warning(
        'timetable.export_png.failed',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导出课表长图失败：$error')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.84;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                _ExportToggleChip(
                  label: '叠加当前皮肤壁纸',
                  icon: Icons.wallpaper_rounded,
                  selected: _overlaySkinWallpaper,
                  onSelected: (bool v) =>
                      setState(() => _overlaySkinWallpaper = v),
                ),
                _ExportToggleChip(
                  label: '显示周末',
                  icon: Icons.weekend_outlined,
                  selected: _showWeekend,
                  onSelected: (bool v) => setState(() => _showWeekend = v),
                ),
                _ExportToggleChip(
                  label: '显示任课教师',
                  icon: Icons.person_outline_rounded,
                  selected: _showTeacher,
                  onSelected: (bool v) => setState(() => _showTeacher = v),
                ),
                _ExportToggleChip(
                  label: '紧凑模式',
                  icon: Icons.compress_rounded,
                  selected: _compactMode,
                  onSelected: (bool v) => setState(() => _compactMode = v),
                ),
              ],
            ),
            const SizedBox(height: PrismSpacing.sm),
            Flexible(
              child: Container(
                decoration: ShapeDecoration(
                  color: p.surfaceInset,
                  shape: PrismShape.rounded(
                    PrismRadius.block,
                    side: BorderSide(color: p.hairline),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(10),
                  child: RepaintBoundary(
                    key: _posterKey,
                    child: TimetableExportPosterCard(
                      controller: widget.controller,
                      week: widget.week,
                      overlaySkinWallpaper: _overlaySkinWallpaper,
                      showWeekend: _showWeekend,
                      showTeacher: _showTeacher,
                      compactMode: _compactMode,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: PrismSpacing.sm),
            FilledButton.icon(
              onPressed: _exporting ? null : _exportAndShare,
              icon: _exporting
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: p.onAccent,
                      ),
                    )
                  : const Icon(Icons.ios_share_rounded, size: 18),
              label: Text(_exporting ? '正在生成高清长图...' : '导出高清长图并分享'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExportToggleChip extends StatelessWidget {
  const _ExportToggleChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismPressSurface(
      radius: PrismRadius.full,
      onTap: () => onSelected(!selected),
      child: AnimatedContainer(
        duration: PrismDurations.fast,
        curve: PrismCurves.snappy,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: ShapeDecoration(
          color: selected ? p.accentContainer : p.surfaceBlock,
          shape: PrismShape.pill(
            side: BorderSide(
              color: selected ? p.accent.withValues(alpha: 0.45) : p.hairline,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              selected ? Icons.check_circle_rounded : icon,
              size: 14,
              color: selected ? p.onAccentContainer : p.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: PrismTypography.caption1.copyWith(
                color: selected ? p.onAccentContainer : p.textSecondary,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 独立可渲染的周课表高清海报卡片（供 `RepaintBoundary` 离屏截图与实时预览共用）。
class TimetableExportPosterCard extends StatelessWidget {
  const TimetableExportPosterCard({
    super.key,
    required this.controller,
    required this.week,
    required this.overlaySkinWallpaper,
    required this.showWeekend,
    required this.showTeacher,
    required this.compactMode,
  });

  final TimetableController controller;
  final int week;
  final bool overlaySkinWallpaper;
  final bool showWeekend;
  final bool showTeacher;
  final bool compactMode;

  static const List<String> _dayHeaders = <String>[
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  Color _colorForCourse(String name) {
    final List<Color> palette = controller.settings.palette.colors;
    final int hash = name.codeUnits.fold<int>(0, (int a, int b) => a + b * 31);
    return palette[hash.abs() % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final PrismThemeSkin skin = PrismThemeSkin.of(context);
    final TimetableSnapshot? snap = controller.snapshot;
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(
      DateTime.now(),
    );
    final int clampedWeek = week.clamp(1, sem.maxWeeks);
    final List<DateTime> weekDates = sem.datesOfWeek(clampedWeek);
    final int dayCount = showWeekend ? 7 : 5;
    final double axisWidth = compactMode ? 30.0 : 36.0;
    final double rowHeight = compactMode ? 32.0 : 44.0;
    final double totalHeight = rowHeight * 12;

    final Widget? skinWallpaper = overlaySkinWallpaper
        ? skin.buildPageBackground(context, PrismSkinPage.timetable)
        : null;
    final Color gridSurfaceColor = overlaySkinWallpaper
        ? p.surfaceCard.withValues(
            alpha: skinWallpaper != null
                ? skin.cardOpacity.clamp(0.76, 0.92)
                : 0.92,
          )
        : p.surfaceCard;

    int weekSessionCount = 0;
    final List<List<ScheduledClass>> classesByDay = <List<ScheduledClass>>[];
    for (int d = 1; d <= dayCount; d++) {
      final DateTime dt = weekDates[d - 1];
      final List<ScheduledClass> dayItems = snap == null
          ? const <ScheduledClass>[]
          : (controller.daySwaps.isEmpty
                ? snap.classesOn(week: clampedWeek, dayOfWeek: d)
                : controller.classesForDate(dt));
      weekSessionCount += dayItems.length;
      classesByDay.add(dayItems);
    }

    final String termLabel =
        (snap?.termCode.isNotEmpty ?? false) ? snap!.termCode : sem.termCode;
    final String rangeText =
        '${weekDates.first.month}.${weekDates.first.day}–'
        '${weekDates[dayCount - 1].month}.${weekDates[dayCount - 1].day}';

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: p.surfacePage,
                gradient: overlaySkinWallpaper && skinWallpaper == null
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[
                          p.accentContainer,
                          p.surfacePage,
                          p.surfaceBlock,
                        ],
                      )
                    : null,
              ),
            ),
          ),
          if (skinWallpaper != null) Positioned.fill(child: skinWallpaper),
          Padding(
            padding: EdgeInsets.all(compactMode ? 10 : 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // 海报顶部标题栏 + AHPU Next 轻水印
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: compactMode ? 10 : 12,
                    vertical: compactMode ? 8 : 10,
                  ),
                  decoration: ShapeDecoration(
                    color: gridSurfaceColor,
                    shape: PrismShape.rounded(14),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '第 $clampedWeek 周课表',
                              style:
                                  (compactMode
                                          ? PrismTypography.headline
                                          : PrismTypography.title3)
                                      .copyWith(
                                        color: p.textPrimary,
                                        fontWeight: FontWeight.w700,
                                      ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$termLabel · $rangeText · 共 $weekSessionCount 节次排课',
                              style: PrismTypography.caption2.copyWith(
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: ShapeDecoration(
                          color: p.accentContainer,
                          shape: PrismShape.pill(),
                        ),
                        child: Text(
                          'AHPU Next',
                          style: PrismTypography.caption2.copyWith(
                            color: p.onAccentContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: compactMode ? 6 : 8),
                // 星期表头 + 12 节次课表网格
                Container(
                  decoration: ShapeDecoration(
                    color: gridSurfaceColor,
                    shape: PrismShape.rounded(14),
                  ),
                  padding: EdgeInsets.fromLTRB(
                    4,
                    compactMode ? 6 : 8,
                    4,
                    compactMode ? 6 : 8,
                  ),
                  child: Column(
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          SizedBox(
                            width: axisWidth,
                            child: Text(
                              '${weekDates.first.month}月',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: compactMode ? 8.8 : 9.5,
                                color: p.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          for (int d = 0; d < dayCount; d++)
                            Expanded(
                              child: Column(
                                children: <Widget>[
                                  Text(
                                    _dayHeaders[d],
                                    style: TextStyle(
                                      fontSize: compactMode ? 9.5 : 10.5,
                                      color: p.textPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${weekDates[d].day}',
                                    style: TextStyle(
                                      fontSize: compactMode ? 8.2 : 9.0,
                                      color: p.textTertiary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      LayoutBuilder(
                        builder: (
                          BuildContext context,
                          BoxConstraints constraints,
                        ) {
                          final double colWidth =
                              (constraints.maxWidth - axisWidth) / dayCount;
                          final List<Widget> cards = <Widget>[];

                          for (int d = 0; d < dayCount; d++) {
                            for (final ScheduledClass sc in classesByDay[d]) {
                              final Color tint = _colorForCourse(
                                sc.course.name,
                              );
                              final Color cardBg = Color.lerp(
                                p.surfaceCard,
                                tint,
                                p.isDark ? 0.30 : 0.16,
                              )!;
                              final Color titleColor = p.isDark
                                  ? Color.lerp(tint, p.textPrimary, 0.78)!
                                  : Color.lerp(tint, p.textPrimary, 0.44)!;
                              final String shortRoom =
                                  TimetablePage.compactRoomLabel(sc.slot.room);
                              final double top =
                                  TimetablePage.nodeTopOffset(
                                    sc.slot.startNode,
                                    rowHeight,
                                    breakGap: 0.0,
                                  ) +
                                  1.2;
                              final double height =
                                  TimetablePage.nodeSpanHeight(
                                    sc.slot.startNode,
                                    sc.slot.endNode,
                                    rowHeight,
                                    breakGap: 0.0,
                                  ) -
                                  2.4;
                              final double left = axisWidth + d * colWidth + 1.2;

                              cards.add(
                                Positioned(
                                  top: top,
                                  left: left,
                                  width: colWidth - 2.4,
                                  height: height,
                                  child: Container(
                                    padding: EdgeInsets.all(
                                      compactMode ? 2.5 : 3.5,
                                    ),
                                    decoration: ShapeDecoration(
                                      color: cardBg,
                                      shape: PrismShape.rounded(7),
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
                                                    fontSize: compactMode
                                                        ? 8.0
                                                        : 9.2,
                                                    fontWeight: FontWeight.w700,
                                                    height: 1.15,
                                                  ),
                                                ),
                                                if (shortRoom
                                                    .isNotEmpty) ...<InlineSpan>[
                                                  TextSpan(
                                                    text: '\n@$shortRoom',
                                                    style: TextStyle(
                                                      color: titleColor
                                                          .withValues(
                                                            alpha: 0.84,
                                                          ),
                                                      fontSize: compactMode
                                                          ? 7.2
                                                          : 8.2,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      height: 1.16,
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            overflow: TextOverflow.fade,
                                          ),
                                        ),
                                        if (showTeacher &&
                                            sc.slot.teacher.isNotEmpty &&
                                            sc.slot.span >= 2)
                                          Text(
                                            sc.slot.teacher,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: titleColor.withValues(
                                                alpha: 0.76,
                                              ),
                                              fontSize: compactMode ? 6.8 : 7.6,
                                              height: 1.1,
                                            ),
                                          ),
                                      ],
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
                                    top: r * rowHeight,
                                    left: 0,
                                    right: 0,
                                    height: rowHeight,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        border: Border(
                                          top: r == 0
                                              ? BorderSide.none
                                              : BorderSide(
                                                  color: p.divider.withValues(
                                                    alpha: (r == 5 || r == 9)
                                                        ? 0.85
                                                        : 0.38,
                                                  ),
                                                  width: (r == 5 || r == 9)
                                                      ? 0.9
                                                      : 0.55,
                                                ),
                                        ),
                                      ),
                                      child: Row(
                                        children: <Widget>[
                                          SizedBox(
                                            width: axisWidth,
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: <Widget>[
                                                Text(
                                                  '${r + 1}',
                                                  style: TextStyle(
                                                    fontSize: compactMode
                                                        ? 8.5
                                                        : 9.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: p.textPrimary,
                                                  ),
                                                ),
                                                if (!compactMode)
                                                  Text(
                                                    AhpuCalendar
                                                        .standardPeriods[r]
                                                        .start,
                                                    style: TextStyle(
                                                      fontSize: 7.2,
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
                                ...cards,
                                if (weekSessionCount == 0)
                                  Center(
                                    child: Text(
                                      '本周暂无排课',
                                      style: PrismTypography.footnote.copyWith(
                                        color: p.textTertiary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                SizedBox(height: compactMode ? 6 : 8),
                // 底部品牌角标
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      '由 AHPU Next 生成',
                      style: PrismTypography.caption2.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      AhpuCalendar.motto,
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
      ),
    );
  }
}
