import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/config/campus_config.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../core/native/native_bridge.dart';
import 'electricity_controller.dart';
import 'electricity_models.dart';

/// 宿舍电费详情页（余额元显示 + 弹簧 7/30 日趋势折线图 + 楼宇选房 + 一卡通电控授权）。
class ElectricityPage extends StatefulWidget {
  const ElectricityPage({
    super.key,
    required this.controller,
    this.lowBalanceThresholdYuan = 15.0,
  });

  final ElectricityController controller;
  final double lowBalanceThresholdYuan;

  @override
  State<ElectricityPage> createState() => _ElectricityPageState();
}

class _ElectricityPageState extends State<ElectricityPage> {
  ElecHistoryRange _range = ElecHistoryRange.days7;

  @override
  void initState() {
    super.initState();
    if (widget.controller.room != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(widget.controller.refresh());
      });
    }
  }

  void _openRoomPicker() {
    final ElecOption? saved = widget.controller.room?.building;
    ElecOption selectedBuilding = AhpuDormCatalog.buildings.firstWhere(
      (ElecOption b) => b == saved,
      orElse: () => AhpuDormCatalog.buildings.firstWhere(
        (ElecOption b) => saved != null && b.value == saved.value,
        orElse: () => AhpuDormCatalog.buildings.first,
      ),
    );
    final String initialRoomNo = widget.controller.room?.roomNo ?? '';

    showPrismSheet<void>(
      context: context,
      title: '绑定宿舍房间',
      builder: (BuildContext ctx) {
        return PrismDisposableScope<TextEditingController>(
          create: () => TextEditingController(text: initialRoomNo),
          onDispose: (TextEditingController c) => c.dispose(),
          builder: (BuildContext ctx, TextEditingController roomCtrl) {
            return StatefulBuilder(
              builder: (BuildContext ctx, StateSetter setSheetState) {
                final PrismPalette p = PrismPalette.of(ctx);
                return Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        '选择宿舍楼栋',
                        style: PrismTypography.caption1.copyWith(
                          color: p.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<ElecOption>(
                        initialValue: selectedBuilding,
                        isExpanded: true,
                        decoration: const InputDecoration(hintText: '选择楼栋'),
                        items: AhpuDormCatalog.buildings
                            .map(
                              (ElecOption b) => DropdownMenuItem<ElecOption>(
                                value: b,
                                child: Text(
                                  b.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: (ElecOption? v) {
                          if (v != null) {
                            setSheetState(() => selectedBuilding = v);
                          }
                        },
                      ),
                      const SizedBox(height: PrismSpacing.sm),
                      Text(
                        '房间号',
                        style: PrismTypography.caption1.copyWith(
                          color: p.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: roomCtrl,
                        decoration: const InputDecoration(hintText: '如 605'),
                      ),
                      const SizedBox(height: PrismSpacing.md),
                      FilledButton(
                        onPressed: () {
                          final String no = roomCtrl.text.trim();
                          if (no.isEmpty) return;
                          Navigator.of(ctx).pop();
                          widget.controller.setRoom(
                            ElecRoom(
                              campus: AhpuDormCatalog.defaultCampus,
                              building: selectedBuilding,
                              roomNo: no,
                            ),
                          );
                        },
                        child: const Text('保存并查询电费'),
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

  Future<void> _openAuthWebView() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _ElectricityAuthWebView(controller: widget.controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final PrismThemeSkin skin = PrismThemeSkin.of(context);
    return PrismPageScaffold(
      skinPage: PrismSkinPage.electricity,
      appBar: AppBar(
        title: const Text('宿舍电费'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新余额',
            onPressed: widget.controller.loading
                ? null
                : widget.controller.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, _) {
          final ElecRoom? room = widget.controller.room;
          final ElecRecord? latest = widget.controller.latest;
          final List<DailyElecPoint> points = AhpuDormCatalog.aggregateDaily(
            widget.controller.history,
            days: _range.days,
          );

          return RefreshIndicator(
            color: p.accent,
            onRefresh: widget.controller.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                PrismSpacing.pageHorizontal,
                PrismSpacing.xs,
                PrismSpacing.pageHorizontal,
                PrismSpacing.xxl,
              ),
              children: <Widget>[
                PrismCard(
                  radius: PrismRadius.heroCard,
                  cornerSticker: skin.buildCardSticker(
                    context,
                    PrismCardStickerSlot.electricity,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          PrismIconTile(
                            icon: Icons.bolt_rounded,
                            tint: p.warning,
                            size: 42,
                            iconSize: 22,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  room == null ? '未绑定宿舍' : room.displayLabel,
                                  style: PrismTypography.headline.copyWith(
                                    color: p.textPrimary,
                                  ),
                                ),
                                if (latest != null)
                                  Text(
                                    '更新于 ${_fmtTime(latest.recordedAt)}',
                                    style: PrismTypography.caption1.copyWith(
                                      color: p.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (widget.controller.loading)
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                        ],
                      ),
                      const SizedBox(height: PrismSpacing.md),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: <Widget>[
                          Text(
                            latest == null
                                ? '--.--'
                                : latest.balanceYuan.toStringAsFixed(2),
                            style: PrismTypography.metric(
                              40,
                              color: latest != null &&
                                      latest.balanceYuan <
                                          widget.lowBalanceThresholdYuan
                                  ? p.danger
                                  : p.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '元',
                            style: PrismTypography.title3.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      if (widget.controller.error != null) ...<Widget>[
                        const SizedBox(height: PrismSpacing.sm),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: ShapeDecoration(
                            color: p.warningContainer,
                            shape: PrismShape.rounded(PrismRadius.sm),
                          ),
                          child: Text(
                            widget.controller.error!,
                            style: PrismTypography.footnote.copyWith(
                              color: p.onWarningContainer,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: PrismSpacing.md),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: room == null
                                  ? _openRoomPicker
                                  : _openAuthWebView,
                              icon: Icon(
                                room == null
                                    ? Icons.add_home_outlined
                                    : Icons.vpn_key_outlined,
                                size: 18,
                              ),
                              label: Text(room == null ? '绑定宿舍' : '一卡通电控授权'),
                            ),
                          ),
                          if (room != null) ...<Widget>[
                            const SizedBox(width: 10),
                            OutlinedButton(
                              onPressed: _openRoomPicker,
                              child: const Text('换房'),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: PrismSpacing.cardGap),
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragEnd: (DragEndDetails d) {
                    final double vx = d.primaryVelocity ?? 0;
                    if (vx.abs() < 260) return;
                    final List<ElecHistoryRange> all = ElecHistoryRange.values;
                    final int cur = all.indexOf(_range);
                    final int next = vx < 0 ? cur + 1 : cur - 1;
                    if (next >= 0 && next < all.length) {
                      setState(() => _range = all[next]);
                    }
                  },
                  child: PrismCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '余额趋势（元）',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PrismTypography.headline.copyWith(
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 156,
                            child: PrismMorphingSegmentedControl<
                              ElecHistoryRange
                            >(
                              height: 34,
                              selected: _range,
                              onChanged: (ElecHistoryRange r) =>
                                  setState(() => _range = r),
                              items: ElecHistoryRange.values
                                  .map(
                                    (ElecHistoryRange r) =>
                                        PrismSegmentItem<ElecHistoryRange>(
                                          value: r,
                                          label: r.label,
                                        ),
                                  )
                                  .toList(growable: false),
                            ),
                          ),
                        ],
                      ),
                      if (points.length >= 2) ...<Widget>[
                        const SizedBox(height: 12),
                        _ElecTrendStatsRow(points: points),
                      ],
                      const SizedBox(height: PrismSpacing.md),
                      if (points.isEmpty)
                        PrismBlock(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 36,
                          ),
                          child: Center(
                            child: Text(
                              '完成查询后自动累积自然日余额曲线',
                              style: PrismTypography.footnote.copyWith(
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        )
                      else if (points.length == 1)
                        _SingleDayTrendView(point: points.first)
                      else
                        SizedBox(
                          height: 214,
                          child: _ElecLineChart(points: points),
                        ),
                    ],
                  ),
                ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _fmtTime(DateTime t) =>
      '${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

class _ElecTrendStatsRow extends StatelessWidget {
  const _ElecTrendStatsRow({required this.points});

  final List<DailyElecPoint> points;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final double minVal = points
        .map((DailyElecPoint e) => e.balanceYuan)
        .reduce(math.min);
    final double maxVal = points
        .map((DailyElecPoint e) => e.balanceYuan)
        .reduce(math.max);
    final double delta = points.last.balanceYuan - points.first.balanceYuan;
    final String deltaText = delta >= 0
        ? '+${delta.toStringAsFixed(2)}'
        : delta.toStringAsFixed(2);
    final Color deltaColor = delta >= 0 ? p.success : p.warning;

    Widget statItem(String label, String value, {Color? valueColor}) {
      return Expanded(
        child: PrismBlock(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          radius: PrismRadius.sm,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                style: PrismTypography.caption2.copyWith(color: p.textTertiary),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PrismTypography.metric(
                  14,
                  fontWeight: FontWeight.w700,
                  color: valueColor ?? p.textPrimary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      children: <Widget>[
        statItem('区间最高', '${maxVal.toStringAsFixed(2)} 元'),
        const SizedBox(width: 8),
        statItem('区间最低', '${minVal.toStringAsFixed(2)} 元'),
        const SizedBox(width: 8),
        statItem('净变化', '$deltaText 元', valueColor: deltaColor),
      ],
    );
  }
}

/// 单日余额基准点可视化画布（避免 1 个数据点在空坐标系中孤立与标签重叠）。
class _SingleDayTrendView extends StatelessWidget {
  const _SingleDayTrendView({required this.point});

  final DailyElecPoint point;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final String dateText = '${point.date.month}月${point.date.day}日';
    return Container(
      height: 186,
      decoration: ShapeDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            p.accent.withValues(alpha: p.isDark ? 0.14 : 0.08),
            p.surfaceBlock.withValues(alpha: p.isDark ? 0.65 : 0.55),
          ],
        ),
        shape: PrismShape.rounded(PrismRadius.md),
      ),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(
              painter: _SingleDayGridPainter(
                lineColor: p.divider.withValues(alpha: p.isDark ? 0.36 : 0.55),
                accentColor: p.accent.withValues(alpha: 0.35),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    PrismStatusChip(
                      label: '已记录首日基准',
                      backgroundColor: p.surfaceCard,
                      foregroundColor: p.textSecondary,
                      dotColor: p.accent,
                    ),
                    Text(
                      dateText,
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: ShapeDecoration(
                    color: p.accent,
                    shape: PrismShape.pill(),
                  ),
                  child: Text(
                    '${point.balanceYuan.toStringAsFixed(2)} 元',
                    style: PrismTypography.metric(
                      13.5,
                      fontWeight: FontWeight.w700,
                      color: p.onAccent,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.22),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: p.accent,
                      shape: BoxShape.circle,
                      border: Border.all(color: p.surfaceCard, width: 2),
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  '明日再次查询后将自动连成每日耗电趋势曲线',
                  textAlign: TextAlign.center,
                  style: PrismTypography.caption2.copyWith(
                    color: p.textSecondary,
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

class _SingleDayGridPainter extends CustomPainter {
  const _SingleDayGridPainter({
    required this.lineColor,
    required this.accentColor,
  });

  final Color lineColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint guide = Paint()
      ..color = lineColor
      ..strokeWidth = 0.8;
    for (final double frac in const <double>[0.32, 0.56, 0.78]) {
      final double y = size.height * frac;
      double x = 14;
      while (x < size.width - 14) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 4, size.width - 14), y),
          guide,
        );
        x += 9;
      }
    }
    // 水平柔和中轴参考线
    final Paint centerLine = Paint()
      ..color = accentColor
      ..strokeWidth = 1.2;
    final double cy = size.height * 0.56;
    canvas.drawLine(Offset(24, cy), Offset(size.width - 24, cy), centerLine);
  }

  @override
  bool shouldRepaint(covariant _SingleDayGridPainter oldDelegate) =>
      oldDelegate.lineColor != lineColor ||
      oldDelegate.accentColor != accentColor;
}

class _ElecLineChart extends StatelessWidget {
  const _ElecLineChart({required this.points});

  final List<DailyElecPoint> points;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final List<FlSpot> spots = <FlSpot>[
      for (int i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].balanceYuan),
    ];
    final double minVal = points
        .map((DailyElecPoint e) => e.balanceYuan)
        .reduce(math.min);
    final double maxVal = points
        .map((DailyElecPoint e) => e.balanceYuan)
        .reduce(math.max);
    final double rawSpan = math.max(8.0, (maxVal - minVal) * 1.45);
    final double yInterval = rawSpan <= 12
        ? 4.0
        : (rawSpan <= 28 ? 8.0 : (rawSpan / 3.5).ceilToDouble());
    final double chartMinY = math.max(
      0.0,
      ((minVal - yInterval * 0.65) / yInterval).floor() * yInterval,
    );
    final double chartMaxY = math.max(
      chartMinY + yInterval * 2,
      ((maxVal + yInterval * 0.65) / yInterval).ceil() * yInterval,
    );
    final double xStep = math.max(1.0, ((points.length - 1) / 4).ceilToDouble());

    return Container(
      padding: const EdgeInsets.fromLTRB(6, 14, 14, 8),
      decoration: ShapeDecoration(
        color: p.surfaceBlock.withValues(alpha: p.isDark ? 0.5 : 0.45),
        shape: PrismShape.rounded(PrismRadius.md),
      ),
      child: LineChart(
        LineChartData(
          minX: -0.15,
          maxX: (points.length - 1) + 0.15,
          minY: chartMinY,
          maxY: chartMaxY,
          clipData: const FlClipData.none(),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: yInterval,
            getDrawingHorizontalLine: (_) => FlLine(
              color: p.divider.withValues(alpha: p.isDark ? 0.5 : 0.72),
              strokeWidth: 0.9,
              dashArray: const <int>[4, 4],
            ),
          ),
          borderData: FlBorderData(
            show: true,
            border: Border(
              bottom: BorderSide(
                color: p.divider.withValues(alpha: 0.75),
                width: 1,
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            enabled: true,
            handleBuiltInTouches: true,
            touchTooltipData: LineTouchTooltipData(
              tooltipBorderRadius: BorderRadius.circular(12),
              tooltipPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 6,
              ),
              getTooltipColor: (_) =>
                  p.isDark ? p.surfaceInset : p.textPrimary,
              getTooltipItems: (List<LineBarSpot> touchedSpots) {
                return touchedSpots.map((LineBarSpot spot) {
                  final int idx = spot.x.round().clamp(0, points.length - 1);
                  final DailyElecPoint pt = points[idx];
                  return LineTooltipItem(
                    '${pt.date.month}月${pt.date.day}日\n${pt.balanceYuan.toStringAsFixed(2)} 元',
                    PrismTypography.caption2.copyWith(
                      color: p.isDark ? p.textPrimary : Colors.white,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  );
                }).toList(growable: false);
              },
            ),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 42,
                interval: yInterval,
                getTitlesWidget: (double v, TitleMeta meta) {
                  if ((v - meta.max).abs() > 0.01 &&
                      (meta.max - v).abs() < yInterval * 0.35) {
                    return const SizedBox.shrink();
                  }
                  if ((v - meta.min).abs() > 0.01 &&
                      (v - meta.min).abs() < yInterval * 0.35) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      v.toStringAsFixed(0),
                      textAlign: TextAlign.right,
                      style: PrismTypography.caption2.copyWith(
                        color: p.textTertiary,
                      ),
                    ),
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 26,
                interval: 1,
                getTitlesWidget: (double x, _) {
                  if ((x - x.round()).abs() > 0.01) {
                    return const SizedBox.shrink();
                  }
                  final int idx = x.round();
                  if (idx < 0 || idx >= points.length) {
                    return const SizedBox.shrink();
                  }
                  if (idx != 0 &&
                      idx != points.length - 1 &&
                      idx % xStep.round() != 0) {
                    return const SizedBox.shrink();
                  }
                  final DateTime d = points[idx].date;
                  return Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Text(
                      '${d.month}/${d.day}',
                      style: PrismTypography.caption2.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: <LineChartBarData>[
            LineChartBarData(
              spots: spots,
              isCurved: points.length >= 3,
              preventCurveOverShooting: true,
              color: p.accent,
              barWidth: 2.8,
              isStrokeCapRound: true,
              dotData: FlDotData(
                show: points.length <= 14,
                getDotPainter: (
                  FlSpot spot,
                  double percent,
                  LineChartBarData bar,
                  int index,
                ) => FlDotCirclePainter(
                  radius: 4,
                  color: p.accent,
                  strokeWidth: 2,
                  strokeColor: p.surfaceCard,
                ),
              ),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    p.accent.withValues(alpha: 0.28),
                    p.accent.withValues(alpha: 0.02),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 首页卡片内嵌迷你 7 日电费曲线。
class ElecMiniSparkline extends StatelessWidget {
  const ElecMiniSparkline({super.key, required this.points});

  final List<DailyElecPoint> points;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    if (points.length < 2) return const SizedBox.shrink();
    return SizedBox(
      height: 36,
      width: 96,
      child: LineChart(
        LineChartData(
          gridData: const FlGridData(show: false),
          titlesData: const FlTitlesData(show: false),
          borderData: FlBorderData(show: false),
          lineTouchData: const LineTouchData(enabled: false),
          lineBarsData: <LineChartBarData>[
            LineChartBarData(
              spots: <FlSpot>[
                for (int i = 0; i < points.length; i++)
                  FlSpot(i.toDouble(), points[i].balanceYuan),
              ],
              isCurved: true,
              color: p.accent,
              barWidth: 2.2,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                color: p.accent.withValues(alpha: 0.14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ElectricityAuthWebView extends StatefulWidget {
  const _ElectricityAuthWebView({required this.controller});

  final ElectricityController controller;

  @override
  State<_ElectricityAuthWebView> createState() =>
      _ElectricityAuthWebViewState();
}

class _ElectricityAuthWebViewState extends State<_ElectricityAuthWebView> {
  static final ScopedLogger _log = AppLog.logger('features.electricity.auth');
  static final RegExp _ipv4Re = RegExp(r'^\d{1,3}(?:\.\d{1,3}){3}$');
  static const String _bridgeChannel = 'AhpuElecBridge';

  late final WebViewController _web;
  double _progress = 0;
  bool _syncing = false;
  String? _capturedAccount;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        _bridgeChannel,
        onMessageReceived: (JavaScriptMessage msg) {
          final String acc = msg.message.trim();
          if (RegExp(r'^\d{4,12}$').hasMatch(acc)) {
            _capturedAccount = acc;
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int p) {
            if (mounted) setState(() => _progress = p / 100.0);
          },
          onNavigationRequest: (NavigationRequest req) {
            final Uri? uri = Uri.tryParse(req.url);
            if (uri == null ||
                (uri.scheme != 'http' && uri.scheme != 'https')) {
              return NavigationDecision.prevent;
            }
            // 将一卡通网关跳出的裸 IP（:8053 / :8063）还原为规范主机名，避免 Cookie 跨主丢失
            if ((uri.port == 8053 || uri.port == 8063) &&
                _ipv4Re.hasMatch(uri.host)) {
              final Uri rewritten = uri.replace(host: CampusHosts.tysf);
              unawaited(_web.loadRequest(rewritten));
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageFinished: (String url) {
            _log.debug(
              'elec_auth.page_finished',
              fields: <String, Object?>{'url': url},
            );
            unawaited(_installBridgeScript());
          },
        ),
      );
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    await AhpuAuthEngine.instance.syncCookiesToWebView(
      extraUris: <Uri>[
        ElectricityController.cardPortalUri,
        ElectricityController.checkEleUri,
      ],
      ensureWebVpn: false,
    );
    if (!mounted) return;
    await _web.loadRequest(ElectricityController.cardPortalUri);
  }

  Future<void> _installBridgeScript() async {
    try {
      await _web.runJavaScript('''
        (function() {
          if (window.__ahpuElecInstalled) return;
          window.__ahpuElecInstalled = true;
          var origOpen = window.open;
          window.open = function(url) {
            if (url && typeof url === 'string') {
              window.location.href = url;
              return window;
            }
            return origOpen ? origOpen.apply(window, arguments) : window;
          };
          document.addEventListener('click', function(e) {
            var a = e.target && e.target.closest ? e.target.closest('a[target="_blank"]') : null;
            if (a && a.href) {
              e.preventDefault();
              window.location.href = a.href;
            }
          }, true);
          function report(raw) {
            if (!raw || typeof raw !== 'string') return;
            var text = raw;
            try {
              if (text.indexOf('%22') >= 0 || text.indexOf('%7B') >= 0 || text.indexOf('%7b') >= 0) {
                text = decodeURIComponent(text.replace(/\\+/g, ' '));
              }
            } catch (_) {}
            var m = text.match(/"account"\\s*:\\s*"(\\d{4,12})"/);
            if (m && m[1]) {
              window.__ahpuCardAccount = m[1];
              if (window.$_bridgeChannel && window.$_bridgeChannel.postMessage) {
                window.$_bridgeChannel.postMessage(m[1]);
              }
            }
          }
          var origXhrOpen = XMLHttpRequest.prototype.open;
          var origXhrSend = XMLHttpRequest.prototype.send;
          XMLHttpRequest.prototype.open = function(method, url) {
            this.__ahpuUrl = typeof url === 'string' ? url : '';
            return origXhrOpen.apply(this, arguments);
          };
          XMLHttpRequest.prototype.send = function(body) {
            var u = this.__ahpuUrl || '';
            if (u.indexOf('Tsm.html') >= 0) {
              if (typeof body === 'string') report(body);
              this.addEventListener('load', function() {
                try { report(this.responseText); } catch (_) {}
              });
            }
            return origXhrSend.apply(this, arguments);
          };
        })();
      ''');
    } catch (_) {}
  }

  Future<void> _openElecQueryPage() async {
    final String cur = await _web.currentUrl() ?? '';
    final Uri? uri = Uri.tryParse(cur);
    final Uri target = (uri != null && uri.port == 8053)
        ? ElectricityController.cardToElecUri
        : ElectricityController.checkEleUri;
    await _web.loadRequest(target);
  }

  Future<void> _captureAndClose() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      // 优先通过原生 Android CookieManager 读取包含 HttpOnly JSESSIONID 的完整 Cookie
      String cookie = await NativeBridge.instance.getWebViewCookies(
        ElectricityController.checkEleUri.toString(),
      );
      if (!cookie.toUpperCase().contains('JSESSIONID=')) {
        final Object jsCookieObj = await _web.runJavaScriptReturningResult(
          'document.cookie',
        );
        final String jsCookie = _unquoteJs('$jsCookieObj');
        if (jsCookie.isNotEmpty) {
          cookie = cookie.isEmpty ? jsCookie : '$cookie; $jsCookie';
        }
      }

      String? account = _capturedAccount;
      if (account == null || account.isEmpty) {
        try {
          final Object accObj = await _web.runJavaScriptReturningResult('''
            (function() {
              if (window.__ahpuCardAccount && /^\\d{4,12}\$/.test(String(window.__ahpuCardAccount))) {
                return String(window.__ahpuCardAccount);
              }
              var el = document.querySelector('select[id*="acc"], select[name*="acc"], input[name="account"], #account');
              if (el && el.value && /^\\d{4,12}\$/.test(String(el.value).trim())) {
                return String(el.value).trim();
              }
              var html = document.documentElement ? document.documentElement.innerHTML : '';
              var m = html.match(/"account"\\s*:\\s*"(\\d{4,12})"/) ||
                      html.match(/account\\s*[:=]\\s*['"](\\d{4,12})['"]/);
              return m ? m[1] : '';
            })();
          ''');
          final String decoded = _unquoteJs('$accObj').trim();
          if (RegExp(r'^\d{4,12}$').hasMatch(decoded)) {
            account = decoded;
          }
        } catch (_) {}
      }

      if (!cookie.toUpperCase().contains('JSESSIONID=')) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('未检测到电控会话，请先登录一卡通并点击「进入电控」后再点完成授权'),
          ),
        );
        return;
      }

      await widget.controller.saveAuthorizedSession(
        cookieString: cookie,
        cardAccount: account,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  String _unquoteJs(String raw) {
    final String t = raw.trim();
    if (t.length >= 2 && t.startsWith('"') && t.endsWith('"')) {
      try {
        final Object? decoded = jsonDecode(t);
        if (decoded is String) return decoded;
      } catch (_) {}
      return t
          .substring(1, t.length - 1)
          .replaceAll(r'\"', '"')
          .replaceAll(r'\n', '\n');
    }
    return t;
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismPageScaffold(
      skinPage: PrismSkinPage.electricity,
      appBar: AppBar(
        leading: IconButton(
          tooltip: '关闭',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded),
        ),
        title: const Text('一卡通电控授权'),
        actions: <Widget>[
          TextButton(
            onPressed: _openElecQueryPage,
            child: const Text('进入电控'),
          ),
          TextButton(
            onPressed: _syncing ? null : _captureAndClose,
            child: Text(_syncing ? '同步中…' : '完成授权'),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_progress > 0 && _progress < 1.0)
            LinearProgressIndicator(
              value: _progress,
              minHeight: 2,
              color: p.accent,
            ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: p.accentContainer,
            child: Text(
              '1. 登录一卡通账号 → 2. 在「更多 → 电控缴费」中进入电控页（或点右上角「进入电控」）→ 3. 点右上角「完成授权」即可自动查询电费',
              style: PrismTypography.caption1.copyWith(
                color: p.onAccentContainer,
              ),
            ),
          ),
          Expanded(child: WebViewWidget(controller: _web)),
        ],
      ),
    );
  }
}
