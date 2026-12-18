import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/calendar/ahpu_calendar.dart';
import '../../core/config/app_meta.dart';
import '../../core/design/prism.dart';
import '../../features/bulletin/bulletin_controller.dart';
import '../../features/electricity/electricity_controller.dart';
import '../../features/electricity/electricity_models.dart';
import '../../features/electricity/electricity_page.dart';
import '../../features/timetable/timetable_controller.dart';
import '../../features/timetable/timetable_models.dart';
import '../../features/weather/weather_controller.dart';
import '../../features/weather/weather_models.dart';
import '../../features/weather/weather_sheet.dart';

/// 首页校园服务宫格入口描述。
class _MiniAppEntry {
  const _MiniAppEntry({
    required this.id,
    required this.title,
    required this.icon,
    required this.tint,
  });

  final String id;
  final String title;
  final IconData icon;
  final Color tint;
}

/// 首页校园仪表盘（对齐 Stitch / FlClash M3 Expressive Bento 布局）：
/// 透明渐隐顶栏 + 首行 2 列等宽 Bento 摘要卡（宿舍电费 + 信息公告）
/// + 全宽今日课表卡（含清晰天气微胶囊）+ 对称 3×3 校园服务宫格。
class HomeTab extends StatelessWidget {
  const HomeTab({
    super.key,
    required this.weatherController,
    required this.electricityController,
    required this.timetableController,
    required this.bulletinController,
    required this.useFloatingDock,
    this.authEngine,
  });

  final WeatherController weatherController;
  final ElectricityController electricityController;
  final TimetableController timetableController;
  final BulletinController bulletinController;
  final bool useFloatingDock;
  final AhpuAuthEngine? authEngine;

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
    final DateTime now = DateTime.now();
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(now);
    final String weekday = _weekdays[now.weekday - 1];
    final String weekStatus = sem.statusLabelAt(now);
    final double topInset = MediaQuery.paddingOf(context).top;

    // 顶部已有「宿舍电费」与「信息公告」高曝光 2 列 Bento 摘要卡，此处保留其余 9 项核心服务成对称 3×3 宫格
    const List<_MiniAppEntry> entries = <_MiniAppEntry>[
      _MiniAppEntry(
        id: 'mobile-jwxt',
        title: '移动教务',
        icon: Icons.cast_for_education_rounded,
        tint: Color(0xFF3B82F6),
      ),
      _MiniAppEntry(
        id: 'timetable',
        title: '课表',
        icon: Icons.calendar_month_rounded,
        tint: Color(0xFF0EA5E9),
      ),
      _MiniAppEntry(
        id: 'exams',
        title: '考试安排',
        icon: Icons.assignment_turned_in_rounded,
        tint: Color(0xFFDC2655),
      ),
      _MiniAppEntry(
        id: 'calendar',
        title: '校历',
        icon: Icons.event_note_rounded,
        tint: Color(0xFF2563EB),
      ),
      _MiniAppEntry(
        id: 'campus-map',
        title: '校园地图',
        icon: Icons.map_rounded,
        tint: Color(0xFF10B981),
      ),
      _MiniAppEntry(
        id: 'second-class',
        title: '第二课堂',
        icon: Icons.school_rounded,
        tint: Color(0xFFEA580C),
      ),
      _MiniAppEntry(
        id: 'library',
        title: '图书馆',
        icon: Icons.local_library_rounded,
        tint: Color(0xFF0D9488),
      ),
      _MiniAppEntry(
        id: 'library-seat',
        title: '座位预约',
        icon: Icons.event_seat_rounded,
        tint: Color(0xFF14B8A6),
      ),
      _MiniAppEntry(
        id: 'chaoxing',
        title: '学习通作业',
        icon: Icons.checklist_rounded,
        tint: Color(0xFF4F46E5),
      ),
    ];

    final AhpuAuthEngine auth = authEngine ?? AhpuAuthEngine.instance;

    return Stack(
      children: <Widget>[
        RefreshIndicator(
          color: p.accent,
          backgroundColor: p.surfaceCard,
          edgeOffset: topInset,
          onRefresh: () => Future.wait<void>(<Future<void>>[
            weatherController.refresh(force: true),
            electricityController.refresh(),
            bulletinController.refresh(),
            if (auth.credential.value != null) timetableController.sync(),
          ]),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              SliverToBoxAdapter(child: SizedBox(height: topInset)),
              SliverToBoxAdapter(
                child: PrismPageHeader(
                  title: kAppName,
                  subtitle: '${now.month}月${now.day}日 $weekday · $weekStatus',
                  actions: <Widget>[
                    PrismFloatingIconButton(
                      icon: Icons.notifications_none_rounded,
                      tooltip: '应用公告与说明',
                      onTap: () => _showAnnouncementSheet(context),
                    ),
                  ],
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  PrismSpacing.pageHorizontal,
                  PrismSpacing.xs,
                  PrismSpacing.pageHorizontal,
                  useFloatingDock ? 112 : PrismSpacing.xl,
                ),
                sliver: SliverList.list(
                  children: <Widget>[
                    // 1. 首行 2 列等宽 Bento 摘要卡（左：宿舍电费；右：信息公告）
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Expanded(
                            child: ListenableBuilder(
                              listenable: electricityController,
                              builder: (BuildContext context, _) {
                                final ElecRecord? latest =
                                    electricityController.latest;
                                final ElecRoom? room =
                                    electricityController.room;
                                final List<DailyElecPoint> miniPoints =
                                    AhpuDormCatalog.aggregateDaily(
                                      electricityController.history,
                                      days: 7,
                                    );
                                return PrismCard(
                                  isolateRepaint: true,
                                  padding: const EdgeInsets.all(15),
                                  onTap: () =>
                                      context.push('/apps/electricity'),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: <Widget>[
                                      Row(
                                        children: <Widget>[
                                          Icon(
                                            Icons.bolt_rounded,
                                            size: 18,
                                            color: p.warning,
                                          ),
                                          const SizedBox(width: 5),
                                          Expanded(
                                            child: Text(
                                              '宿舍电费',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: PrismTypography.subheadline
                                                  .copyWith(
                                                    color: p.textPrimary,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                          ),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 16,
                                            color: p.textTertiary,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.baseline,
                                          textBaseline: TextBaseline.alphabetic,
                                          children: <Widget>[
                                            Text(
                                              latest == null
                                                  ? '--.--'
                                                  : latest.balanceYuan
                                                        .toStringAsFixed(2),
                                              style: PrismTypography.metric(
                                                26,
                                                color:
                                                    latest != null &&
                                                        latest.balanceYuan < 15
                                                    ? p.danger
                                                    : p.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              '元',
                                              style: PrismTypography.caption1
                                                  .copyWith(
                                                    color: p.textSecondary,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      if (miniPoints.length >= 2)
                                        SizedBox(
                                          height: 20,
                                          child: ElecMiniSparkline(
                                            points: miniPoints,
                                          ),
                                        )
                                      else
                                        Text(
                                          room == null
                                              ? '点击绑定宿舍房间'
                                              : '${room.building.name} · ${room.roomNo}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PrismTypography.caption2
                                              .copyWith(color: p.textSecondary),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ListenableBuilder(
                              listenable: bulletinController,
                              builder: (BuildContext context, _) {
                                final List<BulletinItem> matches =
                                    bulletinController.subscribedMatches;
                                final BulletinItem? top = matches.isNotEmpty
                                    ? matches.first
                                    : (bulletinController.items.isNotEmpty
                                          ? bulletinController.items.first
                                          : null);
                                return PrismCard(
                                  padding: const EdgeInsets.all(15),
                                  onTap: () => context.push('/apps/bulletin'),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: <Widget>[
                                      Row(
                                        children: <Widget>[
                                          Icon(
                                            Icons.campaign_outlined,
                                            size: 18,
                                            color: p.accent,
                                          ),
                                          const SizedBox(width: 5),
                                          Expanded(
                                            child: Text(
                                              '信息公告',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: PrismTypography.subheadline
                                                  .copyWith(
                                                    color: p.textPrimary,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                          ),
                                          if (matches.isNotEmpty)
                                            Container(
                                              width: 7,
                                              height: 7,
                                              margin: const EdgeInsets.only(
                                                right: 3,
                                              ),
                                              decoration: BoxDecoration(
                                                color: p.accent,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 16,
                                            color: p.textTertiary,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        top?.title ?? '开启关键词订阅，跟踪学校通知',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: PrismTypography.footnote
                                            .copyWith(
                                              color: p.textPrimary,
                                              fontWeight: FontWeight.w500,
                                              height: 1.35,
                                            ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        top == null
                                            ? '点击浏览教务与校园公告'
                                            : (top.date.isNotEmpty
                                                  ? top.date
                                                  : top.source.label),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PrismTypography.caption2
                                            .copyWith(color: p.textTertiary),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.cardGap),

                    // 2. 今日课表卡 + 清晰天气微胶囊与出行提示
                    ListenableBuilder(
                      listenable: Listenable.merge(<Listenable>[
                        timetableController,
                        weatherController,
                      ]),
                      builder: (BuildContext context, _) {
                        final TimetableSettings ttSettings =
                            timetableController.settings;
                        final List<ScheduledClass> todayClasses =
                            timetableController.classesForDate(now);
                        final List<ScheduledClass> todayRemaining =
                            timetableController.remainingClassesForDate(now);
                        final DateTime tomorrow = now.add(
                          const Duration(days: 1),
                        );
                        final List<ScheduledClass> tomorrowClasses =
                            timetableController.classesForDate(tomorrow);
                        final bool showingTomorrow =
                            ttSettings.showTomorrowOnHome &&
                            todayRemaining.isEmpty &&
                            tomorrowClasses.isNotEmpty;
                        final List<ScheduledClass> displayClasses =
                            showingTomorrow
                            ? tomorrowClasses
                            : (todayRemaining.isNotEmpty
                                  ? todayRemaining
                                  : todayClasses);
                        final int maxHomeItems = ttSettings.homeMaxItems;
                        final CampusWeatherSnapshot? weatherSnap =
                            weatherController.enabled
                            ? weatherController.current
                            : null;
                        final WeatherTravelTip? tip = weatherSnap == null
                            ? null
                            : buildTimetableWeatherTip(
                                weather: weatherSnap,
                                now: now,
                                windows: todayClasses.isNotEmpty
                                    ? timetableController.classWindowsForDate(
                                        now,
                                      )
                                    : timetableController.classWindowsForDate(
                                        tomorrow,
                                      ),
                                isTomorrow: todayClasses.isEmpty,
                              );

                        return PrismCard(
                          isolateRepaint: true,
                          onTap: () => context.push('/apps/timetable'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Icon(
                                    Icons.calendar_today_outlined,
                                    size: 19,
                                    color: p.textSecondary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          showingTomorrow ? '明日课表' : '今日课表',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PrismTypography.headline
                                              .copyWith(color: p.textPrimary),
                                        ),
                                        Text(
                                          '$weekday · $weekStatus',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PrismTypography.caption2
                                              .copyWith(color: p.textTertiary),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (weatherController.enabled)
                                    PrismStatusChip(
                                      label: weatherSnap == null
                                          ? weatherController.campus.shortLabel
                                          : '${weatherSnap.currentInfo.label} ${weatherSnap.currentTempC.round()}°',
                                      icon:
                                          weatherSnap?.currentInfo.icon ??
                                          Icons.wb_cloudy_rounded,
                                      backgroundColor: p.surfaceBlock,
                                      foregroundColor: p.textPrimary,
                                      onTap: () => showCampusWeatherSheet(
                                        context,
                                        controller: weatherController,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: PrismSpacing.sm),
                              if (timetableController.snapshot == null)
                                PrismBlock(
                                  child: Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: Text(
                                          '点击同步 12 节次教务课表与考试安排',
                                          style: PrismTypography.footnote
                                              .copyWith(color: p.textSecondary),
                                        ),
                                      ),
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        size: 18,
                                        color: p.textTertiary,
                                      ),
                                    ],
                                  ),
                                )
                              else if (displayClasses.isEmpty)
                                PrismBlock(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        '今天没有课',
                                        style: PrismTypography.subheadline
                                            .copyWith(
                                              color: p.textPrimary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        tomorrowClasses.isEmpty
                                            ? '明天也没有课，好好休息'
                                            : '明天共有 ${tomorrowClasses.length} 节排课 · 首节 ${tomorrowClasses.first.course.name}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PrismTypography.caption1
                                            .copyWith(color: p.textSecondary),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                PrismBlock(
                                  child: Column(
                                    children: <Widget>[
                                      for (
                                        int i = 0;
                                        i < displayClasses.length &&
                                            i < maxHomeItems;
                                        i++
                                      ) ...<Widget>[
                                        Row(
                                          children: <Widget>[
                                            Container(
                                              width: 3.5,
                                              height: 28,
                                              decoration: BoxDecoration(
                                                color: showingTomorrow
                                                    ? p.info
                                                    : p.accent,
                                                borderRadius:
                                                    BorderRadius.circular(2),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: <Widget>[
                                                  Text(
                                                    displayClasses[i]
                                                        .course
                                                        .name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: PrismTypography
                                                        .subheadline
                                                        .copyWith(
                                                          color: p.textPrimary,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                  ),
                                                  Text(
                                                    '第${displayClasses[i].slot.startNode}-${displayClasses[i].slot.endNode}节'
                                                    '${displayClasses[i].slot.room.isEmpty ? '' : ' · ${displayClasses[i].slot.room}'}'
                                                    '${displayClasses[i].slot.teacher.isEmpty ? '' : ' · ${displayClasses[i].slot.teacher}'}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: PrismTypography
                                                        .caption2
                                                        .copyWith(
                                                          color:
                                                              p.textSecondary,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (i < displayClasses.length - 1 &&
                                            i < maxHomeItems - 1)
                                          Divider(
                                            height: 14,
                                            color: p.divider,
                                          ),
                                      ],
                                    ],
                                  ),
                                ),
                              if (tip != null) ...<Widget>[
                                const SizedBox(height: 8),
                                Row(
                                  children: <Widget>[
                                    Icon(
                                      tip.icon,
                                      size: 14,
                                      color: tip.isSevere ? p.warning : p.info,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        tip.message,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PrismTypography.caption1
                                            .copyWith(color: p.textSecondary),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: PrismSpacing.cardGap),

                    // 3. 校园服务对称 3×3 宫格（去重后无冗余项，视觉克制紧凑）
                    PrismCard(
                      padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.only(
                              left: 6,
                              right: 6,
                              bottom: 12,
                            ),
                            child: Text(
                              '校园服务',
                              style: PrismTypography.subheadline.copyWith(
                                color: p.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          LayoutBuilder(
                            builder:
                                (BuildContext context, BoxConstraints box) {
                                  final int cols = box.maxWidth >= 520 ? 5 : 3;
                                  final double tileWidth =
                                      (box.maxWidth - (cols - 1) * 6) / cols;
                                  return Wrap(
                                    spacing: 6,
                                    runSpacing: 12,
                                    children: entries.map((_MiniAppEntry e) {
                                      return SizedBox(
                                        width: tileWidth,
                                        child: PrismPressSurface(
                                          radius: PrismRadius.md,
                                          scaleDown: 0.95,
                                          onTap: () =>
                                              context.push('/apps/${e.id}'),
                                          semanticLabel: e.title,
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 4,
                                            ),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: <Widget>[
                                                PrismIconTile(
                                                  icon: e.icon,
                                                  tint: e.tint,
                                                  size: 46,
                                                  iconSize: 22,
                                                  radius: 14,
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  e.title,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  textAlign: TextAlign.center,
                                                  style: PrismTypography
                                                      .caption1
                                                      .copyWith(
                                                        color: p.textPrimary,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    }).toList(growable: false),
                                  );
                                },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Positioned(top: 0, left: 0, right: 0, child: PrismTopFadeScrim()),
      ],
    );
  }

  void _showAnnouncementSheet(BuildContext context) {
    showPrismSheet<void>(
      context: context,
      title: '使用说明与公告',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              PrismBlock(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '欢迎使用 $kAppName',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '所有校园数据均直连学校官方系统并在本机加密保存，支持校内直连与校外 Enlink WebVPN 自动切换。可在「我的 → 外观与动效」中自由定制 6 款主题种子色、悬浮导航坞与 8 款桌面图标。',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
