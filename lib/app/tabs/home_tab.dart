import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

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

/// 首页 11 大校园功能宫格入口描述。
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

/// 首页校园仪表盘。
///
/// 布局严格对标 FlClash 卡片体系：大标题页头 + 信息公告卡 + 宿舍电费余额卡
/// + 今日课表卡（含克制天气微胶囊）+ 11 入口柔光超椭圆宫格。
class HomeTab extends StatelessWidget {
  const HomeTab({
    super.key,
    required this.weatherController,
    required this.electricityController,
    required this.timetableController,
    required this.bulletinController,
    required this.useFloatingDock,
  });

  final WeatherController weatherController;
  final ElectricityController electricityController;
  final TimetableController timetableController;
  final BulletinController bulletinController;
  final bool useFloatingDock;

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

    final List<_MiniAppEntry> entries = <_MiniAppEntry>[
      const _MiniAppEntry(
        id: 'bulletin',
        title: '信息公告',
        icon: Icons.campaign_rounded,
        tint: Color(0xFF0082EF),
      ),
      const _MiniAppEntry(
        id: 'electricity',
        title: '宿舍电费',
        icon: Icons.bolt_rounded,
        tint: Color(0xFFF97316),
      ),
      const _MiniAppEntry(
        id: 'mobile-jwxt',
        title: '移动教务',
        icon: Icons.cast_for_education_rounded,
        tint: Color(0xFF3B82F6),
      ),
      const _MiniAppEntry(
        id: 'timetable',
        title: '课表',
        icon: Icons.calendar_month_rounded,
        tint: Color(0xFF0EA5E9),
      ),
      const _MiniAppEntry(
        id: 'exams',
        title: '考试安排',
        icon: Icons.assignment_turned_in_rounded,
        tint: Color(0xFFDC2655),
      ),
      const _MiniAppEntry(
        id: 'calendar',
        title: '校历',
        icon: Icons.event_note_rounded,
        tint: Color(0xFF2563EB),
      ),
      const _MiniAppEntry(
        id: 'campus-map',
        title: '校园地图',
        icon: Icons.map_rounded,
        tint: Color(0xFF10B981),
      ),
      const _MiniAppEntry(
        id: 'second-class',
        title: '第二课堂',
        icon: Icons.school_rounded,
        tint: Color(0xFFEA580C),
      ),
      const _MiniAppEntry(
        id: 'library',
        title: '图书馆',
        icon: Icons.local_library_rounded,
        tint: Color(0xFF0D9488),
      ),
      const _MiniAppEntry(
        id: 'library-seat',
        title: '座位预约',
        icon: Icons.event_seat_rounded,
        tint: Color(0xFF14B8A6),
      ),
      const _MiniAppEntry(
        id: 'chaoxing',
        title: '学习通作业',
        icon: Icons.checklist_rounded,
        tint: Color(0xFF4F46E5),
      ),
    ];

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: p.accent,
        backgroundColor: p.surfaceCard,
        onRefresh: () => Future.wait<void>(<Future<void>>[
          weatherController.refresh(force: true),
          electricityController.refresh(),
        ]),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: PrismPageHeader(
                title: kAppName,
                subtitle: '${now.month}月${now.day}日 $weekday · $weekStatus',
                actions: <Widget>[
                  PrismPressSurface(
                    radius: PrismRadius.full,
                    onTap: () => _showAnnouncementSheet(context),
                    semanticLabel: '应用公告与说明',
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: ShapeDecoration(
                        color: p.surfaceCard,
                        shape: PrismShape.pill(
                          side: BorderSide(color: p.hairline),
                        ),
                      ),
                      child: Icon(
                        Icons.notifications_none_rounded,
                        size: 20,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                PrismSpacing.pageHorizontal,
                PrismSpacing.xs,
                PrismSpacing.pageHorizontal,
                useFloatingDock ? 104 : PrismSpacing.xl,
              ),
              sliver: SliverList.list(
                children: <Widget>[
                  // 1. 信息公告订阅卡（实时展示命中关键词的公告）
                  ListenableBuilder(
                    listenable: bulletinController,
                    builder: (BuildContext context, _) {
                      final List<BulletinItem> matches =
                          bulletinController.subscribedMatches;
                      final String sub = matches.isNotEmpty
                          ? matches.first.title
                          : (bulletinController.items.isNotEmpty
                                ? bulletinController.items.first.title
                                : '开启关键词订阅，快速跟踪教务处与学校通知');
                      return PrismCard(
                        onTap: () => context.push('/apps/bulletin'),
                        child: Row(
                          children: <Widget>[
                            PrismIconTile(
                              icon: Icons.campaign_rounded,
                              tint: p.accent,
                              size: 40,
                              iconSize: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '信息公告',
                                    style: PrismTypography.headline.copyWith(
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    sub,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PrismTypography.footnote.copyWith(
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: p.textTertiary,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: PrismSpacing.cardGap),

                  // 2. 宿舍电费余额卡（含 7 日迷你趋势曲线）
                  ListenableBuilder(
                    listenable: electricityController,
                    builder: (BuildContext context, _) {
                      final ElecRecord? latest = electricityController.latest;
                      final ElecRoom? room = electricityController.room;
                      final List<DailyElecPoint> miniPoints =
                          AhpuDormCatalog.aggregateDaily(
                            electricityController.history,
                            days: 7,
                          );
                      return PrismCard(
                        isolateRepaint: true,
                        onTap: () => context.push('/apps/electricity'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                PrismIconTile(
                                  icon: Icons.bolt_rounded,
                                  tint: p.warning,
                                  size: 36,
                                  iconSize: 18,
                                  radius: PrismRadius.sm,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '宿舍电费',
                                    style: PrismTypography.headline.copyWith(
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                                if (latest != null)
                                  Text(
                                    '${latest.recordedAt.month.toString().padLeft(2, '0')}-${latest.recordedAt.day.toString().padLeft(2, '0')} ${latest.recordedAt.hour.toString().padLeft(2, '0')}:${latest.recordedAt.minute.toString().padLeft(2, '0')}',
                                    style: PrismTypography.caption2.copyWith(
                                      color: p.textTertiary,
                                    ),
                                  ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: p.textTertiary,
                                ),
                              ],
                            ),
                            const SizedBox(height: PrismSpacing.sm),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: <Widget>[
                                Expanded(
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
                                          32,
                                          color: latest != null &&
                                                  latest.balanceYuan < 15
                                              ? p.danger
                                              : p.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        '元',
                                        style: PrismTypography.subheadline
                                            .copyWith(color: p.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                                if (miniPoints.length >= 2)
                                  ElecMiniSparkline(points: miniPoints),
                              ],
                            ),
                            const SizedBox(height: PrismSpacing.xs),
                            Text(
                              room == null
                                  ? '点击绑定宿舍房间并授权一卡通电控查询'
                                  : room.displayLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PrismTypography.footnote.copyWith(
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: PrismSpacing.cardGap),

                  // 3. 今日课表卡 + 克制天气微胶囊与出行提示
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
                                  ? timetableController.classWindowsForDate(now)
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
                                PrismIconTile(
                                  icon: Icons.calendar_month_rounded,
                                  tint: p.accent,
                                  size: 36,
                                  iconSize: 18,
                                  radius: PrismRadius.sm,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        showingTomorrow ? '明日课表' : '今日课表',
                                        style: PrismTypography.headline
                                            .copyWith(color: p.textPrimary),
                                      ),
                                      Text(
                                        '$weekday · $weekStatus',
                                        style: PrismTypography.caption1
                                            .copyWith(color: p.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                                if (weatherController.enabled)
                                  PrismStatusChip(
                                    label: weatherSnap == null
                                        ? weatherController.campus.shortLabel
                                        : '${weatherSnap.currentTempC.round()}°',
                                    icon: weatherSnap?.currentInfo.icon ??
                                        Icons.wb_cloudy_outlined,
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
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      '今天没有课',
                                      style: PrismTypography.subheadline
                                          .copyWith(color: p.textPrimary),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      tomorrowClasses.isEmpty
                                          ? '明天也没有课，好好休息'
                                          : '明天共有 ${tomorrowClasses.length} 节排课 · 首节 ${tomorrowClasses.first.course.name}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PrismTypography.caption1.copyWith(
                                        color: p.textSecondary,
                                      ),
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
                                            width: 4,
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
                                                  displayClasses[i].course.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: PrismTypography
                                                      .subheadline
                                                      .copyWith(
                                                        color: p.textPrimary,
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
                                                        color: p.textSecondary,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (i < displayClasses.length - 1 &&
                                          i < maxHomeItems - 1)
                                        Divider(height: 12, color: p.divider),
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
                                      style: PrismTypography.caption1.copyWith(
                                        color: p.textSecondary,
                                      ),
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

                  // 4. 11 入口柔光超椭圆功能宫格
                  PrismCard(
                    padding: const EdgeInsets.fromLTRB(12, 18, 12, 16),
                    child: LayoutBuilder(
                      builder: (BuildContext context, BoxConstraints box) {
                        final int cols = box.maxWidth >= 520 ? 6 : 4;
                        final double tileWidth =
                            (box.maxWidth - (cols - 1) * 4) / cols;
                        return Wrap(
                          spacing: 4,
                          runSpacing: 14,
                          children: entries.map((_MiniAppEntry e) {
                            return SizedBox(
                              width: tileWidth,
                              child: PrismPressSurface(
                                radius: PrismRadius.md,
                                scaleDown: 0.94,
                                onTap: () => context.push('/apps/${e.id}'),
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
                                        size: 50,
                                        iconSize: 24,
                                        radius: 16,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        e.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: PrismTypography.caption1.copyWith(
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
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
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
