import 'package:flutter/material.dart';

import '../../core/design/prism.dart';
import 'weather_controller.dart';
import 'weather_models.dart';

/// 弹出双校区校园天气详情底部弹层。
Future<void> showCampusWeatherSheet(
  BuildContext context, {
  WeatherController? controller,
}) {
  final WeatherController ctrl = controller ?? WeatherController.instance;
  ctrl.refresh();
  return showPrismSheet<void>(
    context: context,
    title: '校园天气',
    builder: (BuildContext sheetContext) {
      return ListenableBuilder(
        listenable: ctrl,
        builder: (BuildContext context, Widget? _) {
          final PrismPalette p = PrismPalette.of(context);
          final CampusWeatherSnapshot? snap = ctrl.current;
          final DateTime now = DateTime.now();

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                PrismMorphingSegmentedControl<CampusZone>(
                  selected: ctrl.campus,
                  onChanged: ctrl.setCampus,
                  items: const <PrismSegmentItem<CampusZone>>[
                    PrismSegmentItem<CampusZone>(
                      value: CampusZone.main,
                      label: '校本部',
                    ),
                    PrismSegmentItem<CampusZone>(
                      value: CampusZone.iec,
                      label: '国际工程师学院',
                    ),
                  ],
                ),
                const SizedBox(height: PrismSpacing.md),
                if (snap == null)
                  PrismBlock(
                    child: Row(
                      children: <Widget>[
                        if (ctrl.loading)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else
                          Icon(Icons.cloud_off_outlined, color: p.textSecondary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            ctrl.loading
                                ? '正在获取 ${ctrl.campus.label} 实况天气…'
                                : (ctrl.error ?? '暂无天气数据，下拉或稍后重试'),
                            style: PrismTypography.subheadline.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else ...<Widget>[
                  PrismBlock(
                    child: Row(
                      children: <Widget>[
                        PrismIconTile(
                          icon: snap.currentInfo.icon,
                          tint: snap.currentInfo.isPrecipitation
                              ? p.info
                              : p.warning,
                          size: 52,
                          iconSize: 28,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: <Widget>[
                                  Text(
                                    '${snap.currentTempC.round()}°',
                                    style: PrismTypography.metric(
                                      34,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      snap.currentInfo.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PrismTypography.headline.copyWith(
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (snap.aqi != null) ...<Widget>[
                                    const SizedBox(width: 8),
                                    PrismStatusChip(
                                      label:
                                          '${snap.aqiText ?? 'AQI'} ${snap.aqi}',
                                      backgroundColor: snap.aqi! <= 100
                                          ? p.successContainer
                                          : p.warningContainer,
                                      foregroundColor: snap.aqi! <= 100
                                          ? p.onSuccessContainer
                                          : p.onWarningContainer,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                <String>[
                                  '体感 ${snap.apparentTempC.round()}°C',
                                  if (snap.humidityPercent != null)
                                    '湿度 ${snap.humidityPercent}%',
                                  if ((snap.windDirection ?? '').isNotEmpty)
                                    '${snap.windDirection}${snap.windPower != null ? ' ${snap.windPower}' : ''}'
                                  else
                                    '风速 ${snap.currentWindSpeedKmh.round()} km/h',
                                ].join(' · '),
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '刷新天气',
                          onPressed: ctrl.loading
                              ? null
                              : () => ctrl.refresh(force: true),
                          icon: const Icon(Icons.refresh_rounded, size: 20),
                        ),
                      ],
                    ),
                  ),
                  if ((snap.warningText ?? '').isNotEmpty) ...<Widget>[
                    const SizedBox(height: PrismSpacing.sm),
                    PrismBlock(
                      color: p.warningContainer,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 16,
                            color: p.onWarningContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              snap.warningText!,
                              style: PrismTypography.caption1.copyWith(
                                color: p.onWarningContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: PrismSpacing.md),
                  Text(
                    '未来 12 小时',
                    style: PrismTypography.caption1.copyWith(
                      color: p.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Builder(
                    builder: (BuildContext context) {
                      final List<HourlyWeather> hours = snap.nextHours(
                        now,
                        count: 12,
                      );
                      if (hours.isEmpty) {
                        return PrismBlock(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          child: Text(
                            '暂无逐小时预报数据，点击上方刷新按钮重试',
                            style: PrismTypography.footnote.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        );
                      }
                      return SizedBox(
                        height: 104,
                        child: PrismFadeEdgeScroll(
                          child: Row(
                            children: <Widget>[
                              for (
                                int index = 0;
                                index < hours.length;
                                index++
                              ) ...<Widget>[
                                if (index > 0) const SizedBox(width: 8),
                                Builder(
                                  builder: (BuildContext context) {
                                    final HourlyWeather h = hours[index];
                                    final bool isNow = index == 0;
                                    final bool showRain =
                                        h.precipitationProbability >= 20;
                                    return PrismBlock(
                                      width: 66,
                                      color: isNow ? p.accentContainer : null,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 10,
                                      ),
                                      radius: PrismRadius.md,
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: <Widget>[
                                          Text(
                                            isNow
                                                ? '现在'
                                                : '${h.time.hour.toString().padLeft(2, '0')}:00',
                                            maxLines: 1,
                                            style: PrismTypography.caption2
                                                .copyWith(
                                                  color: isNow
                                                      ? p.onAccentContainer
                                                      : p.textSecondary,
                                                  fontWeight: isNow
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                ),
                                          ),
                                          Icon(
                                            h.info.icon,
                                            size: 20,
                                            color: h.info.isPrecipitation
                                                ? p.info
                                                : (isNow
                                                      ? p.onAccentContainer
                                                      : p.textPrimary),
                                          ),
                                          Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: <Widget>[
                                              Text(
                                                '${h.temperatureC.round()}°',
                                                style: PrismTypography.metric(
                                                  14,
                                                  color: isNow
                                                      ? p.onAccentContainer
                                                      : p.textPrimary,
                                                ),
                                              ),
                                              if (showRain)
                                                Text(
                                                  '${h.precipitationProbability}%',
                                                  style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: p.info,
                                                    height: 1.1,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: PrismSpacing.md),
                  Text(
                    '近 5 天预报',
                    style: PrismTypography.caption1.copyWith(
                      color: p.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  PrismBlock(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Column(
                      children: <Widget>[
                        for (int i = 0; i < snap.daily.length; i++) ...<Widget>[
                          _DailyRow(day: snap.daily[i], index: i),
                          if (i < snap.daily.length - 1)
                            Divider(height: 1, color: p.divider),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: PrismSpacing.sm),
                  Text(
                    '数据来源：${snap.sourceLabel}${snap.observedAtText != null ? '（${snap.observedAtText}）' : ''}${snap.hourly.isNotEmpty ? ' + 逐小时预报' : ''} · 芜湖双校区固定坐标，不采集设备定位，可在设置中随时关闭。',
                    style: PrismTypography.caption2.copyWith(
                      color: p.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      );
    },
  );
}

class _DailyRow extends StatelessWidget {
  const _DailyRow({required this.day, required this.index});

  final DailyWeather day;
  final int index;

  static const List<String> _weekdays = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final String dayLabel = switch (index) {
      0 => '今天',
      1 => '明天',
      _ => '${day.date.month}/${day.date.day} ${_weekdays[day.date.weekday - 1]}',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 86,
            child: Text(
              dayLabel,
              style: PrismTypography.footnote.copyWith(
                color: p.textPrimary,
                fontWeight: index == 0 ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          Icon(
            day.info.icon,
            size: 18,
            color: day.info.isPrecipitation ? p.info : p.textSecondary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              day.precipitationProbabilityMax >= 30
                  ? '${day.info.label} · 降水 ${day.precipitationProbabilityMax}%'
                  : day.info.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTypography.caption1.copyWith(color: p.textSecondary),
            ),
          ),
          Text(
            '${day.tempMinC.round()}° / ${day.tempMaxC.round()}°',
            style: PrismTypography.metric(
              14,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
