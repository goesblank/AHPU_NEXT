import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/calendar/ahpu_calendar.dart';
import '../../core/config/app_meta.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../core/update/app_update_service.dart';
import '../../features/bulletin/bulletin_controller.dart';
import '../../features/electricity/electricity_controller.dart';
import '../../features/electricity/electricity_models.dart';
import '../../features/electricity/electricity_page.dart';
import '../../features/timetable/timetable_controller.dart';
import '../../features/timetable/timetable_models.dart';
import '../../features/timetable/timetable_schedule_engine.dart';
import '../../features/timetable/timetable_sheets.dart';
import '../../features/weather/weather_controller.dart';
import '../../features/weather/weather_models.dart';
import '../../features/weather/weather_sheet.dart';
import '../widgets/update_dialog.dart';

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

/// 首页校园仪表盘（Prism M3 Expressive Bento 布局）：
/// 透明渐隐顶栏 + 首行 2 列等宽 Bento 摘要卡（宿舍电费 + 信息公告）
/// + 全宽今日课表卡（含清晰天气微胶囊）+ 对称 3×3 校园服务宫格。
class HomeTab extends StatefulWidget {
  const HomeTab({
    super.key,
    required this.weatherController,
    required this.electricityController,
    required this.timetableController,
    required this.bulletinController,
    required this.useFloatingDock,
    this.authEngine,
    this.enableAutoUpdateCheck = false,
  });

  final WeatherController weatherController;
  final ElectricityController electricityController;
  final TimetableController timetableController;
  final BulletinController bulletinController;
  final bool useFloatingDock;
  final AhpuAuthEngine? authEngine;

  /// 是否在冷启动后静默探测新发行版并弹出一次性更新提示窗（测试环境默认关闭）。
  final bool enableAutoUpdateCheck;

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> with WidgetsBindingObserver {
  static const List<String> _weekdays = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  Timer? _updateTimer;
  Timer? _minuteTimer;
  bool _updateChecked = false;
  bool _finishedExpanded = false;
  DateTime _now = DateTime.now();

  WeatherController get weatherController => widget.weatherController;
  ElectricityController get electricityController => widget.electricityController;
  TimetableController get timetableController => widget.timetableController;
  BulletinController get bulletinController => widget.bulletinController;
  bool get useFloatingDock => widget.useFloatingDock;
  AhpuAuthEngine? get authEngine => widget.authEngine;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startMinuteTimer();
    if (widget.enableAutoUpdateCheck && !_updateChecked) {
      _updateChecked = true;
      _updateTimer = Timer(const Duration(milliseconds: 2600), () {
        if (mounted) unawaited(_checkStartupUpdate());
      });
    }
  }

  void _startMinuteTimer() {
    _minuteTimer?.cancel();
    _minuteTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });
  }

  void _stopMinuteTimer() {
    _minuteTimer?.cancel();
    _minuteTimer = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 回到前台立即校准时钟并重启 60 秒倒计时定时器
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
      _startMinuteTimer();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      // 切到后台暂停定时器避免空转耗电
      _stopMinuteTimer();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopMinuteTimer();
    _updateTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkStartupUpdate() async {
    final UpdateCheckResult? res = await AppUpdateService.instance
        .checkForStartupPopup();
    final AppReleaseInfo? rel = res?.release;
    if (!mounted || res == null || rel == null) return;
    await AppUpdateService.instance.markVersionPrompted(rel.tag);
    if (!mounted) return;
    await showAppUpdateSheet(
      context,
      release: rel,
      currentVersion: res.currentVersion,
      isNewer: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final DateTime now = _now;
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
                    // 0. 后台更新下载进度条（仅当用户转入后台下载或后台下载完成待安装时展示）
                    ValueListenableBuilder<AppUpdateDownloadState>(
                      valueListenable: AppUpdateService.instance.downloadState,
                      builder:
                          (BuildContext context, AppUpdateDownloadState dl, _) {
                            final AppReleaseInfo? rel = dl.release;
                            if (rel == null ||
                                !dl.inBackground ||
                                (!dl.isActive && !dl.isReady)) {
                              return const SizedBox.shrink();
                            }
                            final bool ready = dl.isReady;
                            final int? pct = dl.percent;
                            final String title = ready
                                ? '新版本 ${rel.tag} 已下载完成'
                                : (dl.status ==
                                          AppUpdateDownloadStatus.verifying
                                      ? '正在校验 ${rel.tag} 安装包…'
                                      : (pct != null
                                            ? '正在后台下载 ${rel.tag} · $pct%'
                                            : '正在后台下载 ${rel.tag}…'));
                            final String sub = ready
                                ? '已通过 SHA-256 校验 · 点击立即安装'
                                : (dl.progress?.sourceLabel ?? '国内加速节点');

                            return Padding(
                              padding: const EdgeInsets.only(
                                bottom: PrismSpacing.cardGap,
                              ),
                              child: PrismCard(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  12,
                                  10,
                                  12,
                                ),
                                onTap: () => showAppUpdateSheet(
                                  context,
                                  release: rel,
                                  currentVersion: '0.1.5',
                                  isNewer: true,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        Icon(
                                          ready
                                              ? Icons.install_mobile_rounded
                                              : Icons.downloading_rounded,
                                          size: 18,
                                          color: ready ? p.success : p.accent,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              Text(
                                                title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: PrismTypography
                                                    .subheadline
                                                    .copyWith(
                                                      color: p.textPrimary,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                              ),
                                              Text(
                                                sub,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: PrismTypography.caption2
                                                    .copyWith(
                                                      color: p.textSecondary,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (ready)
                                          PrismStatusChip(
                                            label: '安装',
                                            backgroundColor: p.successContainer,
                                            foregroundColor:
                                                p.onSuccessContainer,
                                          )
                                        else
                                          IconButton(
                                            tooltip: '取消下载',
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed: AppUpdateService
                                                .instance
                                                .cancelDownload,
                                            icon: Icon(
                                              Icons.close_rounded,
                                              size: 18,
                                              color: p.textTertiary,
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (!ready) ...<Widget>[
                                      const SizedBox(height: 8),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(
                                          value:
                                              dl.status ==
                                                  AppUpdateDownloadStatus
                                                      .verifying
                                              ? null
                                              : dl.progress?.fraction,
                                          minHeight: 4,
                                          color: p.accent,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                    ),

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

                    // 2. 今日课表卡（统一由 TimetableScheduleEngine 驱动：三态/倒计时/考试置顶/结课/明日早八/单节详情）
                    ListenableBuilder(
                      listenable: Listenable.merge(<Listenable>[
                        timetableController,
                        weatherController,
                      ]),
                      builder: (BuildContext context, _) {
                        final HomeSchedulePlan plan =
                            TimetableScheduleEngine.buildHomePlan(
                              controller: timetableController,
                              now: now,
                            );
                        final int maxHomeItems =
                            timetableController.settings.homeMaxItems;
                        final CampusWeatherSnapshot? weatherSnap =
                            weatherController.enabled
                            ? weatherController.current
                            : null;
                        final ({DateTime start, DateTime end})? nextWin =
                            plan.nextWeatherWindow;
                        final WeatherTravelTip? tip =
                            (weatherSnap == null || nextWin == null)
                            ? null
                            : buildTimetableWeatherTip(
                                weather: weatherSnap,
                                now: now,
                                windows: <({DateTime start, DateTime end})>[
                                  nextWin,
                                ],
                                isTomorrow: plan.weatherWindowIsTomorrow,
                                nextClassWindow: nextWin,
                              );

                        final String cardTitle = plan.showingTomorrow
                            ? (plan.hadClassesOrExamsToday
                                  ? '今日已上完 · 明日课表'
                                  : '明日课表')
                            : '今日课表';
                        final String cardSubtitle = plan.showingTomorrow
                            ? '${plan.tomorrowDate.month}月${plan.tomorrowDate.day}日 ${TimetableScheduleEngine.weekdayLabel(plan.tomorrowDate.weekday)} · 共 ${plan.tomorrowClasses.length} 节'
                            : '$weekday · $weekStatus';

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
                                          cardTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PrismTypography.headline
                                              .copyWith(color: p.textPrimary),
                                        ),
                                        Text(
                                          cardSubtitle,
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
                              if (plan.showingTomorrow &&
                                  plan.hasTomorrowEarlyEight) ...<Widget>[
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: ShapeDecoration(
                                    color: p.warningContainer,
                                    shape: PrismShape.pill(),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Icon(
                                        Icons.alarm_rounded,
                                        size: 14,
                                        color: p.onWarningContainer,
                                      ),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          '明日早八 08:00 · 记得定好闹钟',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PrismTypography.caption1
                                              .copyWith(
                                                color: p.onWarningContainer,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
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
                              else
                                _buildHomeScheduleBody(
                                  context,
                                  p: p,
                                  plan: plan,
                                  maxHomeItems: maxHomeItems,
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
                                        maxLines: 2,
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
                    // 2.5 首页近期考试安排提醒卡片（有未结束考试时自动出现，遵循 homeMaxExams 设置）
                    ListenableBuilder(
                      listenable: timetableController,
                      builder: (BuildContext context, _) {
                        final TimetableSnapshot? snap =
                            timetableController.snapshot;
                        if (snap == null || snap.exams.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        final DateTime todayStart = DateTime(
                          now.year,
                          now.month,
                          now.day,
                        );
                        final List<ExamItem> upcoming = snap.exams
                            .where((ExamItem e) => !e.isFinishedAt(now))
                            .toList()
                          ..sort(
                            (ExamItem a, ExamItem b) =>
                                a.date.compareTo(b.date),
                          );
                        if (upcoming.isEmpty) return const SizedBox.shrink();
                        final int maxExams =
                            timetableController.settings.homeMaxExams;
                        final List<ExamItem> shown = upcoming
                            .take(maxExams)
                            .toList(growable: false);

                        return Padding(
                          padding: const EdgeInsets.only(
                            top: PrismSpacing.cardGap,
                          ),
                          child: PrismCard(
                            onTap: () => context.push('/apps/exams'),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Icon(
                                      Icons.assignment_turned_in_rounded,
                                      size: 18,
                                      color: p.danger,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '考试安排',
                                      style: PrismTypography.headline.copyWith(
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '近期 ${upcoming.length} 场',
                                      style: PrismTypography.caption1.copyWith(
                                        color: p.textSecondary,
                                      ),
                                    ),
                                    const Spacer(),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 18,
                                      color: p.textTertiary,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: PrismSpacing.sm),
                                PrismBlock(
                                  child: Column(
                                    children: <Widget>[
                                      for (
                                        int i = 0;
                                        i < shown.length;
                                        i++
                                      ) ...<Widget>[
                                        Builder(
                                          builder: (BuildContext context) {
                                            final ExamItem ex = shown[i];
                                            final DateTime exDay = DateTime(
                                              ex.date.year,
                                              ex.date.month,
                                              ex.date.day,
                                            );
                                            final int diffDays = exDay
                                                .difference(todayStart)
                                                .inDays;
                                            final String countdown =
                                                diffDays <= 0
                                                ? '今天考试'
                                                : (diffDays == 1
                                                      ? '明天考试'
                                                      : '还有 $diffDays 天');
                                            final bool urgent = diffDays <= 3;
                                            final String wd =
                                                _weekdays[(ex.date.weekday - 1)
                                                    .clamp(0, 6)];
                                            final String seatLabel =
                                                ex.seat.isEmpty
                                                ? ''
                                                : (ex.seat.contains('座')
                                                      ? ex.seat
                                                      : '${ex.seat}号座');
                                            return Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: <Widget>[
                                                Container(
                                                  width: 3.5,
                                                  height: 44,
                                                  margin: const EdgeInsets.only(
                                                    top: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: p.danger,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          2,
                                                        ),
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: <Widget>[
                                                      Row(
                                                        children: <Widget>[
                                                          Expanded(
                                                            child: Text(
                                                              ex.courseName,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: PrismTypography
                                                                  .subheadline
                                                                  .copyWith(
                                                                    color: p
                                                                        .textPrimary,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .w700,
                                                                  ),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            width: 8,
                                                          ),
                                                          Text(
                                                            countdown,
                                                            style: PrismTypography
                                                                .caption1
                                                                .copyWith(
                                                                  color: urgent
                                                                      ? p.danger
                                                                      : p.textSecondary,
                                                                  fontWeight:
                                                                      urgent
                                                                      ? FontWeight
                                                                            .w700
                                                                      : FontWeight
                                                                            .w500,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        '${ex.date.month}月${ex.date.day}日 $wd ${ex.timeRange}',
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: PrismTypography
                                                            .caption1
                                                            .copyWith(
                                                              color: p
                                                                  .textSecondary,
                                                            ),
                                                      ),
                                                      if (ex.room.isNotEmpty ||
                                                          seatLabel
                                                              .isNotEmpty) ...<Widget>[
                                                        const SizedBox(
                                                          height: 2,
                                                        ),
                                                        Row(
                                                          children: <Widget>[
                                                            Expanded(
                                                              child: Text(
                                                                ex.room.isEmpty
                                                                    ? '考场待定'
                                                                    : ex.room,
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style: PrismTypography
                                                                    .caption2
                                                                    .copyWith(
                                                                      color: p
                                                                          .textTertiary,
                                                                    ),
                                                              ),
                                                            ),
                                                            if (seatLabel
                                                                .isNotEmpty)
                                                              Text(
                                                                seatLabel,
                                                                style: PrismTypography
                                                                    .caption2
                                                                    .copyWith(
                                                                      color: p
                                                                          .textSecondary,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w600,
                                                                    ),
                                                              ),
                                                          ],
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                        if (i < shown.length - 1)
                                          Divider(
                                            height: 14,
                                            color: p.divider,
                                          ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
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

  Widget _buildHomeScheduleBody(
    BuildContext context, {
    required PrismPalette p,
    required HomeSchedulePlan plan,
    required int maxHomeItems,
  }) {
    // 场景 A：今日全部结束且切换到明日课表预览
    if (plan.showingTomorrow) {
      final List<ScheduledCourseState> shown = plan.tomorrowClasses
          .take(maxHomeItems)
          .toList(growable: false);
      return PrismBlock(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (int i = 0; i < shown.length; i++) ...<Widget>[
              _buildHomeCourseRow(
                context,
                p: p,
                course: shown[i],
                isTomorrow: true,
              ),
              if (i < shown.length - 1) Divider(height: 14, color: p.divider),
            ],
            if (plan.tomorrowClasses.length > shown.length) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                '明日共 ${plan.tomorrowClasses.length} 节 · 点击查看完整课表',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PrismTypography.caption2.copyWith(color: p.textTertiary),
              ),
            ],
            if (plan.todayFinished.isNotEmpty) ...<Widget>[
              Divider(height: 16, color: p.divider),
              _buildCollapsedFinishedSection(
                context,
                p: p,
                finished: plan.todayFinished,
              ),
            ],
          ],
        ),
      );
    }

    // 场景 B：今日既有考试或课程（含进行中/下一节/已结束）
    final List<ScheduledExamState> activeExams = plan.activeTodayExams;
    final List<ScheduledCourseState> activeCourses = plan.todayActive
        .take(maxHomeItems)
        .toList(growable: false);
    final bool hasActiveRows =
        activeExams.isNotEmpty || activeCourses.isNotEmpty;

    if (hasActiveRows) {
      final List<Widget> rows = <Widget>[];
      for (final ScheduledExamState ex in activeExams) {
        if (rows.isNotEmpty) rows.add(Divider(height: 14, color: p.divider));
        rows.add(_buildHomeExamRow(context, p: p, state: ex));
      }
      for (final ScheduledCourseState course in activeCourses) {
        if (rows.isNotEmpty) rows.add(Divider(height: 14, color: p.divider));
        rows.add(
          _buildHomeCourseRow(
            context,
            p: p,
            course: course,
            isTomorrow: false,
          ),
        );
      }
      if (plan.todayActive.length > activeCourses.length) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '今日还有 ${plan.todayActive.length - activeCourses.length} 节待上 · 点击查看全部',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTypography.caption2.copyWith(color: p.textTertiary),
            ),
          ),
        );
      }
      if (plan.todayFinished.isNotEmpty) {
        rows.add(Divider(height: 16, color: p.divider));
        rows.add(
          _buildCollapsedFinishedSection(
            context,
            p: p,
            finished: plan.todayFinished,
          ),
        );
      }
      return PrismBlock(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: rows,
        ),
      );
    }

    // 场景 C：今日无剩余课程且未展示明日课表（关闭明日预览 / 周末无课 / 假期）
    if (!plan.tomorrowPreviewEnabled) {
      final String headline = plan.todayFinished.isNotEmpty
          ? '今日课程已全部结束'
          : '今天没有课';
      final String detail = plan.todayFinished.isNotEmpty
          ? '明日课表预览已关闭 · 点击查看完整课表'
          : '享受自由时光 · 点击查看完整课表';
      return PrismBlock(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              headline,
              style: PrismTypography.subheadline.copyWith(
                color: p.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              detail,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PrismTypography.caption1.copyWith(color: p.textSecondary),
            ),
            if (plan.todayFinished.isNotEmpty) ...<Widget>[
              Divider(height: 16, color: p.divider),
              _buildCollapsedFinishedSection(
                context,
                p: p,
                finished: plan.todayFinished,
              ),
            ],
          ],
        ),
      );
    }

    final NextClassDayPreview? nextDay = plan.nextClassDay;
    final String headline = plan.todayFinished.isNotEmpty
        ? '今日课程已全部结束'
        : (plan.isTomorrowWeekendNoClass ? '周末无课，好好休息' : '今天没有课');
    final String detail;
    if (plan.isTomorrowWeekendNoClass && nextDay != null) {
      final ScheduledCourseState first = nextDay.courses.first;
      final String earlyTag = nextDay.hasEarlyEight ? '（含早八）' : '';
      detail =
          '周末无课，好好休息 · 下一有课日 ${nextDay.dayTitle}$earlyTag 首节 ${first.startTimeText} ${first.item.course.name}';
    } else if (plan.isTomorrowWeekendNoClass) {
      detail = '周末无课，好好休息';
    } else if (nextDay != null) {
      final ScheduledCourseState first = nextDay.courses.first;
      final String earlyTag = nextDay.hasEarlyEight ? ' · 含早八' : '';
      detail =
          '${nextDay.dayTitle}共 ${nextDay.courses.length} 节$earlyTag · 首节 ${first.startTimeText} ${first.item.course.name}';
    } else {
      detail = '近期暂无排课，享受自由时光';
    }

    return PrismBlock(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            headline,
            style: PrismTypography.subheadline.copyWith(
              color: p.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            detail,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: PrismTypography.caption1.copyWith(color: p.textSecondary),
          ),
          if (plan.todayFinished.isNotEmpty) ...<Widget>[
            Divider(height: 16, color: p.divider),
            _buildCollapsedFinishedSection(
              context,
              p: p,
              finished: plan.todayFinished,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildHomeExamRow(
    BuildContext context, {
    required PrismPalette p,
    required ScheduledExamState state,
  }) {
    final ExamItem ex = state.exam;
    final String meta = <String>[
      if (ex.timeRange.isNotEmpty) ex.timeRange,
      if (ex.room.isNotEmpty) ex.room,
      if (ex.seat.isNotEmpty) '${ex.seat}号座',
    ].join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => showTimetableExamDetailSheet(context, ex),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              width: 3.5,
              height: 36,
              margin: const EdgeInsets.only(top: 2),
              decoration: BoxDecoration(
                color: p.danger,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: ShapeDecoration(
                          color: p.dangerContainer,
                          shape: PrismShape.pill(),
                        ),
                        child: Text(
                          state.isOngoing ? '考试中' : '考试',
                          style: PrismTypography.caption2.copyWith(
                            color: p.onDangerContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          ex.courseName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTypography.subheadline.copyWith(
                            color: p.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (meta.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTypography.caption2.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeCourseRow(
    BuildContext context, {
    required PrismPalette p,
    required ScheduledCourseState course,
    required bool isTomorrow,
    bool dimmed = false,
  }) {
    final CourseSlot slot = course.item.slot;
    final bool isOngoing = !isTomorrow && course.status == CourseSessionStatus.ongoing;
    final bool isNextUp = !isTomorrow && course.status == CourseSessionStatus.nextUp;
    final Color barColor = dimmed
        ? p.textTertiary.withValues(alpha: 0.45)
        : (isTomorrow
              ? p.info
              : (isOngoing || isNextUp
                    ? p.accent
                    : p.accent.withValues(alpha: 0.55)));
    final String? badgeText = isTomorrow ? null : course.statusBadgeText;
    final String metaLine = <String>[
      '第${slot.startNode}-${slot.endNode}节',
      course.timeRangeText,
      if (slot.room.isNotEmpty) slot.room,
      if (slot.teacher.isNotEmpty) slot.teacher,
    ].join(' · ');

    final Widget rowContent = InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => showCourseQuickDetailSheet(
        context,
        scheduled: course.item,
        isEndingCourse: course.isEndingCourse,
        onOpenTimetable: () => context.push('/apps/timetable'),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              width: 3.5,
              height: badgeText != null ? 44 : 34,
              margin: const EdgeInsets.only(top: 2),
              decoration: BoxDecoration(
                color: barColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          course.item.course.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTypography.subheadline.copyWith(
                            color: dimmed ? p.textSecondary : p.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (course.isEndingCourse) ...<Widget>[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: ShapeDecoration(
                            color: p.warningContainer,
                            shape: PrismShape.pill(),
                          ),
                          child: Text(
                            '结课',
                            style: PrismTypography.caption2.copyWith(
                              color: p.onWarningContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (badgeText != null) ...<Widget>[
                    const SizedBox(height: 3),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 1.5,
                      ),
                      decoration: ShapeDecoration(
                        color: isOngoing ? p.accent : p.accentContainer,
                        shape: PrismShape.pill(),
                      ),
                      child: Text(
                        badgeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTypography.caption2.copyWith(
                          color: isOngoing ? p.onAccent : p.onAccentContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 2),
                  Text(
                    metaLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PrismTypography.caption2.copyWith(
                      color: dimmed ? p.textTertiary : p.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (!dimmed) return rowContent;
    return Opacity(opacity: 0.62, child: rowContent);
  }

  Widget _buildCollapsedFinishedSection(
    BuildContext context, {
    required PrismPalette p,
    required List<ScheduledCourseState> finished,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _finishedExpanded = !_finishedExpanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.check_circle_outline_rounded,
                  size: 14,
                  color: p.textTertiary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _finishedExpanded
                        ? '已结束 ${finished.length} 节 · 点击收起'
                        : '已结束 ${finished.length} 节 · 点击展开',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PrismTypography.caption1.copyWith(
                      color: p.textTertiary,
                    ),
                  ),
                ),
                Icon(
                  _finishedExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: p.textTertiary,
                ),
              ],
            ),
          ),
        ),
        if (_finishedExpanded) ...<Widget>[
          const SizedBox(height: 8),
          for (int i = 0; i < finished.length; i++) ...<Widget>[
            _buildHomeCourseRow(
              context,
              p: p,
              course: finished[i],
              isTomorrow: false,
              dimmed: true,
            ),
            if (i < finished.length - 1) Divider(height: 12, color: p.divider),
          ],
        ],
      ],
    );
  }

  void _showAnnouncementSheet(BuildContext context) {
    final DateTime now = DateTime.now();
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(now);
    showPrismSheet<void>(
      context: context,
      title: '公告与使用说明',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        Widget tipRow(IconData icon, Color tint, String title, String desc) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(icon, size: 17, color: tint),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: PrismTypography.subheadline.copyWith(
                        color: p.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      desc,
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PrismBlock(
                color: p.accentContainer,
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '$kAppName · ${sem.title}',
                            style: PrismTypography.headline.copyWith(
                              color: p.onAccentContainer,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '当前 ${sem.statusLabelAt(now)} · 原生轻量直连 · 数据仅留本机',
                            style: PrismTypography.caption1.copyWith(
                              color: p.onAccentContainer.withValues(alpha: 0.85),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              PrismBlock(
                child: Column(
                  children: <Widget>[
                    tipRow(
                      Icons.schedule_rounded,
                      p.accent,
                      '实时课表、三态倒计时与小组件',
                      '首页按分钟实时区分上课中/下一节/已结束，自动标出结课、置顶当日考试并在放学后切明日与早八提醒；4 尺寸桌面小组件同步按课程下课点自动刷新。',
                    ),
                    Divider(height: 18, color: p.divider),
                    tipRow(
                      Icons.wifi_tethering_rounded,
                      p.success,
                      '校内外网络自动切换',
                      '校园网下自动直连教务与电费系统；校外自动经学校 Enlink WebVPN 加密转发，账号密码仅加密保存在本机安全存储。',
                    ),
                    Divider(height: 18, color: p.divider),
                    tipRow(
                      Icons.auto_stories_outlined,
                      p.info,
                      '学业成绩、二课与问题反馈',
                      '支持多学期绩点与成绩同步、二课五育学年预警与活动直达；如需排查网络或网页异常，可在「关于」页连点版本号 5 次开启诊断日志。',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              ValueListenableBuilder<bool>(
                valueListenable: AppLog.instance.diagnosticsEnabled,
                builder: (BuildContext context, bool diagEnabled, _) {
                  if (!diagEnabled) {
                    return FilledButton.icon(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        context.push('/settings/about');
                      },
                      icon: const Icon(Icons.system_update_outlined, size: 17),
                      label: const Text(
                        '检查更新',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }
                  return Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            context.push('/settings/about');
                          },
                          icon: const Icon(
                            Icons.system_update_outlined,
                            size: 17,
                          ),
                          label: const Text(
                            '检查更新',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            context.push('/settings/diagnostics');
                          },
                          icon: const Icon(Icons.bug_report_outlined, size: 17),
                          label: const Text(
                            '诊断与日志',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
