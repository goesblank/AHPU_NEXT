import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/design/prism.dart';
import '../../core/native/native_bridge.dart';
import 'timetable_controller.dart';
import 'timetable_models.dart';

enum _LivePreviewScenario {
  classOngoing('class_ongoing', '上课中'),
  classUpcoming('class_upcoming', '课前'),
  examUpcoming('exam_upcoming', '考前'),
  examOngoing('exam_ongoing', '考试中'),
  lowElectricity('low_electricity', '低电费');

  const _LivePreviewScenario(this.key, this.label);

  final String key;
  final String label;
}

/// 课表实况通知配置与 5 态模拟预览页（依据 Stitch Bento 设计稿实现）。
///
/// 统一收拢总开关、提前时长、考试联动、宿舍低电费自定义阈值、系统权限引导与 30 秒真机预览。
class TimetableLiveUpdateSettingsPage extends StatefulWidget {
  const TimetableLiveUpdateSettingsPage({
    super.key,
    required this.controller,
    this.electricityBalanceYuan,
    this.electricityBuildingName,
  });

  final TimetableController controller;
  final double? electricityBalanceYuan;
  final String? electricityBuildingName;

  @override
  State<TimetableLiveUpdateSettingsPage> createState() =>
      _TimetableLiveUpdateSettingsPageState();
}

class _TimetableLiveUpdateSettingsPageState
    extends State<TimetableLiveUpdateSettingsPage>
    with WidgetsBindingObserver {
  _LivePreviewScenario _scenario = _LivePreviewScenario.classOngoing;
  LiveUpdateCapability _capability = const LiveUpdateCapability();
  bool _sendingPreview = false;

  static const Color _examRed = Color(0xFFDC2626);
  static const Color _elecAmber = Color(0xFFEA580C);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshCapability());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshCapability());
    }
  }

  Future<void> _refreshCapability() async {
    final LiveUpdateCapability cap =
        await NativeBridge.instance.getLiveUpdateCapability();
    if (!mounted) return;
    setState(() => _capability = cap);
  }

  Future<void> _sendPreview() async {
    if (_sendingPreview) return;
    setState(() => _sendingPreview = true);
    try {
      await NativeBridge.instance.requestNotificationPermission();
      final bool ok = await NativeBridge.instance.previewLiveUpdate(
        scenario: _scenario.key,
      );
      await _refreshCapability();
      if (!mounted) return;
      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              ok
                  ? '已发送「${_scenario.label}」30 秒实况预览，可查看状态栏胶囊或锁屏卡片'
                  : '当前环境暂不支持发送原生通知，请在 Android 真机测试',
            ),
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _sendingPreview = false);
      }
    }
  }

  Future<void> _pickCustomElectricityThreshold(TimetableSettings s) async {
    final double? picked = await showPrismSheet<double>(
      context: context,
      title: '自定义低电费阈值（元）',
      builder: (BuildContext ctx) => _CustomThresholdSheetBody(
        initialValue: s.liveElectricityThresholdLabel,
      ),
    );
    if (picked != null) {
      unawaited(
        widget.controller.updateSettings(
          s.copyWith(liveElectricityThresholdYuan: picked),
        ),
      );
    }
  }

  String _capabilityBannerText() {
    if (!_capability.notificationsEnabled) {
      return '通知权限未开启，请先授权';
    }
    if (_capability.supportsPromoted && _capability.canPostPromoted) {
      return '已支持 Android 16 实况';
    }
    if (_capability.supportsPromoted) {
      return 'Android 16 实况权限待开启';
    }
    return '标准置顶倒计时模式';
  }

  String _headerPillText() {
    if (_capability.supportsPromoted) {
      return 'Android 16 原生胶囊';
    }
    return '置顶倒计时模式';
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('课表实况通知'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: PrismStatusChip(
                label: '实验性',
                backgroundColor: p.accentContainer,
                foregroundColor: p.onAccentContainer,
              ),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, _) {
          final TimetableSettings s = widget.controller.settings;
          final bool isPresetThreshold = TimetableSettings
              .liveElectricityThresholdOptions
              .any(
                (double v) => (v - s.liveElectricityThresholdYuan).abs() < 0.01,
              );
          final String elecSubtitle = widget.electricityBalanceYuan != null
              ? '当前余额 ${widget.electricityBalanceYuan!.toStringAsFixed(2)} 元 · 低于 ${s.liveElectricityThresholdLabel} 元时提醒'
              : '低于设定阈值 ${s.liveElectricityThresholdLabel} 元时在空闲时段提醒';

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: <Widget>[
              // 1. 首屏核心 Bento 卡：真机效果模拟预览 + 30 秒实况预览按钮
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          '真机效果模拟预览',
                          style: PrismTypography.headline.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                        PrismStatusChip(
                          label: _headerPillText(),
                          dotColor: p.accent,
                          backgroundColor: p.accentContainer,
                          foregroundColor: p.onAccentContainer,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _LivePreviewScenario.values.map((
                        _LivePreviewScenario item,
                      ) {
                        final bool sel = item == _scenario;
                        return PrismStatusChip(
                          label: item.label,
                          backgroundColor: sel ? p.accent : p.surfaceBlock,
                          foregroundColor: sel ? p.onAccent : p.textSecondary,
                          onTap: () => setState(() => _scenario = item),
                        );
                      }).toList(growable: false),
                    ),
                    const SizedBox(height: 14),
                    _LivePreviewStage(
                      scenario: _scenario,
                      accentColor: p.accent,
                      examColor: _examRed,
                      elecColor: _elecAmber,
                      thresholdLabel: s.liveElectricityThresholdLabel,
                      buildingName:
                          (widget.electricityBuildingName ?? '').isNotEmpty
                          ? widget.electricityBuildingName!
                          : '梦溪7-1栋',
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: _sendingPreview ? null : _sendPreview,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        shape: const StadiumBorder(),
                      ),
                      child: _sendingPreview
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('发送 30 秒实况预览'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '发送后可亮屏看胶囊或锁屏看卡片，30 秒后自动收起',
                      textAlign: TextAlign.center,
                      style: PrismTypography.caption2.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 2. 总开关与系统能力卡片
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.notifications_active_outlined,
                          size: 22,
                          color: p.textPrimary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '开启课表实况通知',
                                style: PrismTypography.headline.copyWith(
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '课前、课中、考前与低电费自动显示，无活动自动收起',
                                style: PrismTypography.caption1.copyWith(
                                  color: p.textSecondary,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch.adaptive(
                          value: s.liveUpdatesEnabled,
                          onChanged: (bool v) async {
                            if (v) {
                              await NativeBridge.instance
                                  .requestNotificationPermission();
                            }
                            await widget.controller.updateSettings(
                              widget.controller.settings.copyWith(
                                liveUpdatesEnabled: v,
                              ),
                            );
                            await _refreshCapability();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceBlock,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            _capability.notificationsEnabled
                                ? Icons.check_circle_outline_rounded
                                : Icons.info_outline_rounded,
                            size: 18,
                            color: _capability.notificationsEnabled
                                ? p.accent
                                : p.warning,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _capabilityBannerText(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PrismTypography.footnote.copyWith(
                                color: p.textPrimary,
                                height: 1.35,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () async {
                              await NativeBridge.instance
                                  .openLiveUpdateSettings();
                            },
                            style: TextButton.styleFrom(
                              backgroundColor: p.surfaceCard,
                              foregroundColor: p.textPrimary,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: const StadiumBorder(),
                            ),
                            child: const Text('权限设置'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 3. 触发与联动（课前提前时长 + 考试实况联动 + 宿舍低电费自定义阈值）
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '触发与联动',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '课前提前显示（连堂课间 ≤15 分钟自动无缝衔接）',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: TimetableSettings.liveLeadMinuteOptions.map((
                        int m,
                      ) {
                        final bool sel = s.liveUpdatesLeadMinutes == m;
                        return PrismStatusChip(
                          label: '$m 分钟',
                          backgroundColor: sel ? p.accent : p.surfaceBlock,
                          foregroundColor: sel ? p.onAccent : p.textPrimary,
                          onTap: () => unawaited(
                            widget.controller.updateSettings(
                              s.copyWith(liveUpdatesLeadMinutes: m),
                            ),
                          ),
                        );
                      }).toList(growable: false),
                    ),
                    Divider(height: 24, color: p.divider),
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.assignment_outlined,
                          size: 20,
                          color: p.textPrimary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '考试实况联动',
                                style: PrismTypography.subheadline.copyWith(
                                  color: p.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '考前 60 分钟与考试中优先展示考场与座位号',
                                style: PrismTypography.caption1.copyWith(
                                  color: p.textSecondary,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch.adaptive(
                          value: s.liveUpdatesShowExam,
                          onChanged: (bool v) => unawaited(
                            widget.controller.updateSettings(
                              s.copyWith(liveUpdatesShowExam: v),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Divider(height: 24, color: p.divider),
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.bolt_rounded,
                          size: 20,
                          color: p.textPrimary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '宿舍低电费提醒',
                                style: PrismTypography.subheadline.copyWith(
                                  color: p.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                elecSubtitle,
                                style: PrismTypography.caption1.copyWith(
                                  color: p.textSecondary,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Switch.adaptive(
                          value: s.liveElectricityEnabled,
                          onChanged: (bool v) => unawaited(
                            widget.controller.updateSettings(
                              s.copyWith(liveElectricityEnabled: v),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (s.liveElectricityEnabled) ...<Widget>[
                      const SizedBox(height: 12),
                      Text(
                        '低电费提醒阈值（低于该金额时弹出）',
                        style: PrismTypography.footnote.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          ...TimetableSettings.liveElectricityThresholdOptions
                              .map((double yuan) {
                                final bool sel =
                                    (s.liveElectricityThresholdYuan - yuan)
                                        .abs() <
                                    0.01;
                                return PrismStatusChip(
                                  label: '${yuan.toInt()} 元',
                                  backgroundColor: sel
                                      ? p.accent
                                      : p.surfaceBlock,
                                  foregroundColor: sel
                                      ? p.onAccent
                                      : p.textPrimary,
                                  onTap: () => unawaited(
                                    widget.controller.updateSettings(
                                      s.copyWith(
                                        liveElectricityThresholdYuan: yuan,
                                      ),
                                    ),
                                  ),
                                );
                              }),
                          PrismStatusChip(
                            label: isPresetThreshold
                                ? '自定义'
                                : '自定义 (${s.liveElectricityThresholdLabel} 元)',
                            backgroundColor: !isPresetThreshold
                                ? p.accent
                                : p.surfaceBlock,
                            foregroundColor: !isPresetThreshold
                                ? p.onAccent
                                : p.textPrimary,
                            onTap: () => _pickCustomElectricityThreshold(s),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 4. 底部标准规范与维护边界声明
              PrismBlock(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: p.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '仅遵循 Android 标准通知规范：Android 16+ 自动升级为原生胶囊，Android 7–15 及未开放原生接口的国产 ROM 自动降级为锁屏/通知栏置顶倒计时卡。不接入厂商私有推送 SDK，不提供针对特定国产 ROM 的私有保活定制，数据仅留本机。',
                        style: PrismTypography.caption1.copyWith(
                          color: p.textSecondary,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LivePreviewStage extends StatelessWidget {
  const _LivePreviewStage({
    required this.scenario,
    required this.accentColor,
    required this.examColor,
    required this.elecColor,
    required this.thresholdLabel,
    required this.buildingName,
  });

  final _LivePreviewScenario scenario;
  final Color accentColor;
  final Color examColor;
  final Color elecColor;
  final String thresholdLabel;
  final String buildingName;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final ({
      String chipText,
      String subText,
      String? timerText,
      String title,
      String body,
      Color tint,
      IconData icon,
      double? progress,
      bool hasMilestone,
    })
    spec = switch (scenario) {
      _LivePreviewScenario.classOngoing => (
        chipText: '剩24分',
        subText: '课表实况',
        timerText: '24:00',
        title: '上课中 · 高等数学 A',
        body: '第 1-2 节 · 08:00-09:40 · 2教305',
        tint: accentColor,
        icon: Icons.calendar_today_outlined,
        progress: 0.65,
        hasMilestone: true,
      ),
      _LivePreviewScenario.classUpcoming => (
        chipText: '课 15m',
        subText: '课表实况',
        timerText: '15:00',
        title: '下节 · 2教305 · 高等数学 A',
        body: '14:00 开始 · 第 5-6 节 · 阴 18°C',
        tint: accentColor,
        icon: Icons.calendar_today_outlined,
        progress: null,
        hasMilestone: false,
      ),
      _LivePreviewScenario.examUpcoming => (
        chipText: '考 45m',
        subText: '考试实况',
        timerText: '45:00',
        title: '考前 · 数据结构与算法',
        body: '考场：2教305 · 座位 18 号 · 09:00 开考',
        tint: examColor,
        icon: Icons.assignment_outlined,
        progress: null,
        hasMilestone: false,
      ),
      _LivePreviewScenario.examOngoing => (
        chipText: '考剩35m',
        subText: '考试实况',
        timerText: '35:00',
        title: '考试中 · 数据结构与算法',
        body: '考场：2教305 · 座位 18 号 · 09:00-11:00',
        tint: examColor,
        icon: Icons.assignment_outlined,
        progress: 0.71,
        hasMilestone: false,
      ),
      _LivePreviewScenario.lowElectricity => (
        chipText: '电11元',
        subText: '宿舍电费',
        timerText: null,
        title: '电费偏低 · 剩 11.21 元',
        body: '低于阈值 $thresholdLabel 元 · $buildingName · 建议及时充值',
        tint: elecColor,
        icon: Icons.bolt_rounded,
        progress: 0.56,
        hasMilestone: false,
      ),
    };

    const Color capsuleBg = Color(0xFF12151C);
    const Color cardSurface = Color(0xFF1B1F27);
    const Color cardTitleColor = Color(0xFFF6F7FA);
    const Color cardSubColor = Color(0xFFB3BAC7);
    const Color cardActionBg = Color(0xFF2D333E);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surfaceBlock,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 模拟状态栏 + 居中系统灵动胶囊（贴近 Android 16 / 国产 ROM 实机形态）
          Row(
            children: <Widget>[
              Text(
                '16:48',
                style: PrismTypography.caption2.copyWith(
                  color: p.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: capsuleBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(spec.icon, size: 12, color: Colors.white),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            spec.chipText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTypography.caption2.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.signal_cellular_4_bar_rounded,
                size: 12,
                color: p.textPrimary,
              ),
              const SizedBox(width: 2),
              Icon(Icons.wifi_rounded, size: 12, color: p.textPrimary),
              const SizedBox(width: 2),
              Icon(Icons.battery_full_rounded, size: 12, color: p.textPrimary),
            ],
          ),
          const SizedBox(height: 12),

          // 模拟系统展开实况卡片（对齐真实通知顶栏、连续进度条与全宽操作胶囊）
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: cardSurface,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(spec.icon, size: 14, color: cardTitleColor),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        spec.timerText != null
                            ? '${spec.subText} · ${spec.timerText}'
                            : spec.subText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTypography.caption1.copyWith(
                          color: cardSubColor,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  spec.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.headline.copyWith(
                    color: cardTitleColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  spec.body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.caption1.copyWith(
                    color: cardSubColor,
                    height: 1.35,
                  ),
                ),
                if (spec.progress != null) ...<Widget>[
                  const SizedBox(height: 12),
                  _PreviewProgressTrack(
                    progress: spec.progress!,
                    color: spec.tint,
                    hasMilestone: spec.hasMilestone,
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: cardActionBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '收起本次',
                    style: PrismTypography.footnote.copyWith(
                      color: cardTitleColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '状态栏胶囊配色与展开卡片材质由系统（MagicOS / HyperOS / ColorOS / 原生 Android 等）自动渲染，预览仅示意信息层级与文案',
            style: PrismTypography.caption2.copyWith(
              color: p.textTertiary,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewProgressTrack extends StatelessWidget {
  const _PreviewProgressTrack({
    required this.progress,
    required this.color,
    required this.hasMilestone,
  });

  final double progress;
  final Color color;
  final bool hasMilestone;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth;
        return SizedBox(
          height: 8,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 5,
                  backgroundColor: Colors.white.withValues(alpha: 0.16),
                  valueColor: AlwaysStoppedAnimation<Color>(color),
                ),
              ),
              if (hasMilestone && width > 24)
                Positioned(
                  left: width * 0.5 - 3,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: color, width: 1.2),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CustomThresholdSheetBody extends StatefulWidget {
  const _CustomThresholdSheetBody({required this.initialValue});

  final String initialValue;

  @override
  State<_CustomThresholdSheetBody> createState() =>
      _CustomThresholdSheetBodyState();
}

class _CustomThresholdSheetBodyState extends State<_CustomThresholdSheetBody> {
  late final TextEditingController _ctrl;
  String? _errText;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '当宿舍电费余额低于该数值且无上课/考试冲突时，将在空闲时段弹出实况提醒（范围 1–500 元）。',
            style: PrismTypography.footnote.copyWith(
              color: p.textSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: '提醒阈值（元）',
              hintText: '例如：15 或 25.5',
              suffixText: '元',
              errorText: _errText,
              filled: true,
              fillColor: p.surfaceBlock,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(PrismRadius.md),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: () {
              final double? parsed = double.tryParse(_ctrl.text.trim());
              if (parsed == null || parsed < 1.0 || parsed > 500.0) {
                setState(() => _errText = '请输入 1 到 500 之间的有效金额');
                return;
              }
              Navigator.of(context).pop(parsed);
            },
            child: const Text('保存阈值'),
          ),
        ],
      ),
    );
  }
}
