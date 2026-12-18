import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import '../../core/native/native_bridge.dart';
import '../../core/storage/hot_cache.dart';
import 'timetable_controller.dart';
import 'timetable_models.dart';

/// 课表完整设置主页（外观 / 首页与桌面 / 提醒 / 课表管理）。
class TimetableSettingsPage extends StatelessWidget {
  const TimetableSettingsPage({super.key, required this.controller});

  final TimetableController controller;

  Future<void> _pickHomeCount(
    BuildContext context, {
    required String title,
    required int current,
    required ValueChanged<int> onSaved,
  }) async {
    final TextEditingController customCtrl = TextEditingController(
      text: '$current',
    );
    await showPrismSheet<void>(
      context: context,
      title: title,
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <int>[1, 2, 3, 4, 6].map((int n) {
                  final bool sel = n == current;
                  return PrismStatusChip(
                    label: '$n 条',
                    backgroundColor: sel ? p.accent : p.surfaceBlock,
                    foregroundColor: sel ? p.onAccent : p.textPrimary,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      onSaved(n);
                    },
                  );
                }).toList(growable: false),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: customCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: '自定义数量（1–99）',
                        filled: true,
                        fillColor: p.surfaceBlock,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(PrismRadius.md),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton(
                    onPressed: () {
                      final int? v = int.tryParse(customCtrl.text.trim());
                      if (v == null || v < 1 || v > 99) return;
                      Navigator.of(ctx).pop();
                      onSaved(v);
                    },
                    child: const Text('确定'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _pickLeadMinutes(BuildContext context, TimetableSettings s) {
    return showPrismSheet<void>(
      context: context,
      title: '上课提前提醒时间',
      builder: (BuildContext ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: <Widget>[
          PrismListGroup(
            children: TimetableSettings.leadMinuteOptions
                .map(
                  (int m) => PrismListTile(
                    title: '$m 分钟',
                    showChevron: false,
                    trailing: m == s.classReminderLeadMinutes
                        ? const Icon(Icons.check_rounded, size: 18)
                        : null,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(
                        controller.updateSettings(
                          s.copyWith(classReminderLeadMinutes: m),
                        ),
                      );
                    },
                  ),
                )
                .toList(growable: false),
          ),
        ],
      ),
    );
  }

  Future<void> _pickNextDayMinute(BuildContext context, TimetableSettings s) {
    String fmt(int m) =>
        '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
    return showPrismSheet<void>(
      context: context,
      title: '前一晚提醒时间',
      builder: (BuildContext ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: <Widget>[
          PrismListGroup(
            children: TimetableSettings.nextDayMinuteOptions
                .map(
                  (int m) => PrismListTile(
                    title: fmt(m),
                    showChevron: false,
                    trailing: m == s.nextDayReminderMinute
                        ? const Icon(Icons.check_rounded, size: 18)
                        : null,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(
                        controller.updateSettings(
                          s.copyWith(nextDayReminderMinute: m),
                        ),
                      );
                    },
                  ),
                )
                .toList(growable: false),
          ),
        ],
      ),
    );
  }

  void _showBackgroundGuide(BuildContext context) {
    showPrismSheet<void>(
      context: context,
      title: '后台运行与提醒权限',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PrismBlock(
                child: Text(
                  '为保证上课前提醒与每晚次日课表提醒准时送达，请允许本应用发送通知，并在系统电池设置中设为「无限制」或允许自启动。',
                  style: PrismTypography.footnote.copyWith(
                    color: p.textSecondary,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () async {
                  await NativeBridge.instance.requestNotificationPermission();
                  await NativeBridge.instance.openNotificationSettings();
                },
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: const Text('打开系统通知设置'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => NativeBridge.instance.openBatterySettings(),
                icon: const Icon(Icons.battery_charging_full_rounded, size: 18),
                label: const Text('打开电池与后台运行设置'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, _) {
          final TimetableSettings s = controller.settings;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: <Widget>[
              // 1. 课表
              PrismListGroup(
                header: '课表',
                children: <Widget>[
                  PrismListTile(
                    title: '外观',
                    subtitle: '${s.palette.label} · 字号${s.fontScaleLabel}',
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            TimetableAppearancePage(controller: controller),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 2. 首页与桌面
              PrismListGroup(
                header: '首页与桌面',
                children: <Widget>[
                  PrismListTile(
                    title: '首页显示课程数量',
                    trailing: Text(
                      '${s.homeMaxItems}',
                      style: PrismTypography.subheadline.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    onTap: () => _pickHomeCount(
                      context,
                      title: '首页显示课程数量',
                      current: s.homeMaxItems,
                      onSaved: (int n) => unawaited(
                        controller.updateSettings(s.copyWith(homeMaxItems: n)),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '首页显示考试数量',
                    trailing: Text(
                      '${s.homeMaxExams}',
                      style: PrismTypography.subheadline.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    onTap: () => _pickHomeCount(
                      context,
                      title: '首页显示考试数量',
                      current: s.homeMaxExams,
                      onSaved: (int n) => unawaited(
                        controller.updateSettings(s.copyWith(homeMaxExams: n)),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '今日已上完与明日预览',
                    subtitle: '今日课程结束后自动切换明日课表、早八与周末无课提示',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: s.showTomorrowOnHome,
                      onChanged: (bool v) => unawaited(
                        controller.updateSettings(
                          s.copyWith(showTomorrowOnHome: v),
                        ),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '桌面小组件',
                    subtitle: s.widgetDualColumn ? '今明双栏并排 · 天气联动' : '单栏日课表',
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            TimetableWidgetSettingsPage(controller: controller),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 3. 提醒
              PrismListGroup(
                header: '提醒',
                children: <Widget>[
                  PrismListTile(
                    title: '上课提醒',
                    subtitle: '开课前自动推送上课通知',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: s.classReminderEnabled,
                      onChanged: (bool v) async {
                        if (v) {
                          await NativeBridge.instance
                              .requestNotificationPermission();
                        }
                        await controller.updateSettings(
                          s.copyWith(classReminderEnabled: v),
                        );
                      },
                    ),
                  ),
                  PrismListTile(
                    title: '提前时间',
                    trailing: Text(
                      '${s.classReminderLeadMinutes} 分钟',
                      style: PrismTypography.subheadline.copyWith(
                        color: s.classReminderEnabled
                            ? p.textSecondary
                            : p.textTertiary,
                      ),
                    ),
                    onTap: s.classReminderEnabled
                        ? () => _pickLeadMinutes(context, s)
                        : null,
                  ),
                  PrismListTile(
                    title: '次日课表提醒',
                    subtitle: '每晚推送次日课程安排',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: s.nextDayReminderEnabled,
                      onChanged: (bool v) async {
                        if (v) {
                          await NativeBridge.instance
                              .requestNotificationPermission();
                        }
                        await controller.updateSettings(
                          s.copyWith(nextDayReminderEnabled: v),
                        );
                      },
                    ),
                  ),
                  PrismListTile(
                    title: '前一晚提醒时间',
                    trailing: Text(
                      s.nextDayTimeLabel,
                      style: PrismTypography.subheadline.copyWith(
                        color: s.nextDayReminderEnabled
                            ? p.textSecondary
                            : p.textTertiary,
                      ),
                    ),
                    onTap: s.nextDayReminderEnabled
                        ? () => _pickNextDayMinute(context, s)
                        : null,
                  ),
                  PrismListTile(
                    title: '后台运行设置',
                    subtitle: '通知权限与电池优化引导',
                    onTap: () => _showBackgroundGuide(context),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 4. 课表管理
              PrismListGroup(
                children: <Widget>[
                  PrismListTile(
                    title: '课表管理',
                    subtitle: '整天调课、变动记录与恢复课表',
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            TimetableManagementPage(controller: controller),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 课表外观定制独立页（色板 / 格子高度 / 不透明度 / 字号 / 显示开关 + 实时预览）。
class TimetableAppearancePage extends StatelessWidget {
  const TimetableAppearancePage({super.key, required this.controller});

  final TimetableController controller;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('课表外观')),
      body: ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, _) {
          final TimetableSettings s = controller.settings;
          final List<Color> colors = s.palette.colors;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: <Widget>[
              // 实时迷你预览
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '效果预览',
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        _PreviewCourseBox(
                          name: '高等数学 A',
                          room: '@A101',
                          color: colors[0],
                          opacity: s.cellOpacity,
                          fontScale: s.fontScaleFactor,
                          height: s.cellHeight * 1.45,
                        ),
                        const SizedBox(width: 8),
                        _PreviewCourseBox(
                          name: '数据结构',
                          room: '@X512',
                          color: colors[1],
                          opacity: s.cellOpacity,
                          fontScale: s.fontScaleFactor,
                          height: s.cellHeight * 1.45,
                        ),
                        const SizedBox(width: 8),
                        _PreviewCourseBox(
                          name: '大学英语',
                          room: '@C102',
                          color: colors[2],
                          opacity: s.cellOpacity,
                          fontScale: s.fontScaleFactor,
                          height: s.cellHeight * 1.45,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 课程调色板
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '课程配色方案',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: List<Widget>.generate(
                        TimetablePalettePreset.values.length,
                        (int idx) {
                          final TimetablePalettePreset preset =
                              TimetablePalettePreset.values[idx];
                          final bool sel = s.paletteIndex == idx;
                          return PrismStatusChip(
                            label: preset.label,
                            backgroundColor: sel ? p.accent : p.surfaceBlock,
                            foregroundColor: sel ? p.onAccent : p.textPrimary,
                            onTap: () => unawaited(
                              controller.updateSettings(
                                s.copyWith(paletteIndex: idx),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 网格参数
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          '格子高度',
                          style: PrismTypography.subheadline.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${s.cellHeight.round()} dp',
                          style: PrismTypography.caption1.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: s.cellHeight,
                      min: 46,
                      max: 76,
                      divisions: 15,
                      onChanged: (double v) => unawaited(
                        controller.updateSettings(s.copyWith(cellHeight: v)),
                      ),
                    ),
                    Row(
                      children: <Widget>[
                        Text(
                          '格子不透明度',
                          style: PrismTypography.subheadline.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${(s.cellOpacity * 100).round()}%',
                          style: PrismTypography.caption1.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: s.cellOpacity,
                      min: 0.60,
                      max: 1.0,
                      divisions: 8,
                      onChanged: (double v) => unawaited(
                        controller.updateSettings(s.copyWith(cellOpacity: v)),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '卡片文字大小',
                      style: PrismTypography.subheadline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    PrismSegmentedControl<int>(
                      height: 36,
                      selected: s.fontScaleIndex,
                      onChanged: (int idx) => unawaited(
                        controller.updateSettings(
                          s.copyWith(fontScaleIndex: idx),
                        ),
                      ),
                      items: const <PrismSegmentItem<int>>[
                        PrismSegmentItem<int>(value: 0, label: '小'),
                        PrismSegmentItem<int>(value: 1, label: '标准'),
                        PrismSegmentItem<int>(value: 2, label: '大'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              PrismListGroup(
                header: '视图开关',
                children: <Widget>[
                  PrismListTile(
                    title: '显示周末列（周六 / 周日）',
                    subtitle: '关闭后仅展示周一至周五，每列更宽敞',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: s.showWeekend,
                      onChanged: (bool v) => unawaited(
                        controller.updateSettings(s.copyWith(showWeekend: v)),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '显示非本周课程（淡色提示）',
                    subtitle: '提前预知单双周或其他周次排课',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: s.showNonCurrentWeek,
                      onChanged: (bool v) => unawaited(
                        controller.updateSettings(
                          s.copyWith(showNonCurrentWeek: v),
                        ),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '显示节次起止时刻',
                    subtitle: '在左侧节次轴展示作息时间',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: s.showPeriodTime,
                      onChanged: (bool v) => unawaited(
                        controller.updateSettings(
                          s.copyWith(showPeriodTime: v),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PreviewCourseBox extends StatelessWidget {
  const _PreviewCourseBox({
    required this.name,
    required this.room,
    required this.color,
    required this.opacity,
    required this.fontScale,
    required this.height,
  });

  final String name;
  final String room;
  final Color color;
  final double opacity;
  final double fontScale;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        height: height,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: opacity * 0.22),
          border: Border.all(color: color.withValues(alpha: 0.45)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11 * fontScale,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            const Spacer(),
            Text(
              room,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5 * fontScale,
                color: color.withValues(alpha: 0.85),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 桌面小组件设置独立页（对齐用户截图 2：4 尺寸预览、天气联动预览、一键添加到桌面与 5 项显示开关）。
class TimetableWidgetSettingsPage extends StatefulWidget {
  const TimetableWidgetSettingsPage({super.key, required this.controller});

  final TimetableController controller;

  @override
  State<TimetableWidgetSettingsPage> createState() =>
      _TimetableWidgetSettingsPageState();
}

class _TimetableWidgetSettingsPageState
    extends State<TimetableWidgetSettingsPage> {
  String _selectedSize = '4x2';
  bool _pinning = false;

  static const List<({String key, String label, String desc})> _sizes =
      <({String key, String label, String desc})>[
        (key: '2x2', label: '2×2', desc: '当前/下节'),
        (key: '4x2', label: '4×2', desc: '今明紧凑'),
        (key: '4x4', label: '4×4', desc: '今明完整'),
        (key: '4x6', label: '4×6', desc: '本周总览'),
      ];

  Future<void> _pinSelected() async {
    if (_pinning) return;
    setState(() => _pinning = true);
    try {
      final String res = await NativeBridge.instance.pinWidget(_selectedSize);
      if (!mounted) return;
      if (res == 'requested') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已请求添加 $_selectedSize 桌面小组件，请在系统弹窗中确认')),
        );
      } else {
        await showDialog<void>(
          context: context,
          builder: (BuildContext ctx) => AlertDialog(
            title: const Text('手动添加到桌面'),
            content: Text(
              '当前系统桌面暂不支持应用内一键固定。请返回手机桌面，长按空白处 → 点击「添加小组件 / 窗口小工具」→ 找到「AHPU Next」并拖入 $_selectedSize 小组件。',
            ),
            actions: <Widget>[
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('知道了'),
              ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _pinning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final String sizeDisplay = _selectedSize.replaceAll('x', '×');
    return Scaffold(
      appBar: AppBar(title: const Text('桌面小组件')),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, _) {
          final TimetableSettings s = widget.controller.settings;
          final bool hasRealData = widget.controller.snapshot != null;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: <Widget>[
              PrismCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // 4 尺寸胶囊切换栏（无折行、等宽对齐）
                    Row(
                      children: <Widget>[
                        for (int i = 0; i < _sizes.length; i++) ...<Widget>[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(
                            child: _WidgetSizePill(
                              label: _sizes[i].label,
                              desc: _sizes[i].desc,
                              selected: _selectedSize == _sizes[i].key,
                              onTap: () => setState(
                                () => _selectedSize = _sizes[i].key,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: <Widget>[
                        Text(
                          '桌面效果实时预览',
                          style: PrismTypography.caption1.copyWith(
                            color: p.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        PrismStatusChip(
                          label: hasRealData ? '实时课表' : '示例数据',
                          backgroundColor: hasRealData
                              ? p.accentContainer
                              : p.surfaceBlock,
                          foregroundColor: hasRealData
                              ? p.onAccentContainer
                              : p.textSecondary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _WidgetPreviewBox(
                      sizeKey: _selectedSize,
                      settings: s,
                      controller: widget.controller,
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: _pinning ? null : _pinSelected,
                      icon: _pinning
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(
                              Icons.add_to_home_screen_rounded,
                              size: 18,
                            ),
                      label: Text(
                        '一键添加到桌面（$sizeDisplay）',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              PrismListGroup(
                header: '小组件显示选项',
                children: <Widget>[
                  PrismListTile(
                    title: '今明双栏并排',
                    subtitle: '左栏今日、右栏明日，紧凑展示课程（4×2 / 4×4 均生效）',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: s.widgetDualColumn,
                      onChanged: (bool v) => unawaited(
                        widget.controller.updateSettings(
                          s.copyWith(widgetDualColumn: v),
                        ),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '显示教师',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: s.widgetShowTeacher,
                      onChanged: (bool v) => unawaited(
                        widget.controller.updateSettings(
                          s.copyWith(widgetShowTeacher: v),
                        ),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '显示地点',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: s.widgetShowRoom,
                      onChanged: (bool v) => unawaited(
                        widget.controller.updateSettings(
                          s.copyWith(widgetShowRoom: v),
                        ),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '显示节次',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: s.widgetShowNodes,
                      onChanged: (bool v) => unawaited(
                        widget.controller.updateSettings(
                          s.copyWith(widgetShowNodes: v),
                        ),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '显示剩余节数',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: s.widgetShowRemaining,
                      onChanged: (bool v) => unawaited(
                        widget.controller.updateSettings(
                          s.copyWith(widgetShowRemaining: v),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _WidgetSizePill extends StatelessWidget {
  const _WidgetSizePill({
    required this.label,
    required this.desc,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String desc;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismPressSurface(
      radius: 14,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
        decoration: ShapeDecoration(
          color: selected ? p.accent : p.surfaceBlock,
          shape: PrismShape.rounded(14),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              maxLines: 1,
              style: PrismTypography.subheadline.copyWith(
                color: selected ? p.onAccent : p.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              desc,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                color: selected
                    ? p.onAccent.withValues(alpha: 0.88)
                    : p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef _PreviewCourse = ({
  String name,
  String nodes,
  String startTime,
  String timeRange,
  String room,
  String teacher,
  Color bar,
});

class _WidgetPreviewBox extends StatelessWidget {
  const _WidgetPreviewBox({
    required this.sizeKey,
    required this.settings,
    required this.controller,
  });

  final String sizeKey;
  final TimetableSettings settings;
  final TimetableController controller;

  static const List<Color> _barPalette = <Color>[
    Color(0xFF0082EF),
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFF8B5CF6),
    Color(0xFFEC4899),
    Color(0xFF06B6D4),
    Color(0xFFEF4444),
    Color(0xFF6366F1),
  ];

  static const List<String> _weekdays = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  String _compactRoom(String raw) {
    final String t = raw.trim();
    if (t.isEmpty) return '';
    final String c = t
        .replaceAll(
          RegExp(r'[\(（][^\)）]*(校区|国际工程师学院|校本部|苏滁|芜湖)[^\)）]*[\)）]'),
          '',
        )
        .trim();
    return c.isEmpty ? t : c;
  }

  _PreviewCourse _fromScheduled(ScheduledClass sc) {
    final int sIdx = (sc.slot.startNode - 1).clamp(
      0,
      AhpuCalendar.standardPeriods.length - 1,
    );
    final int eIdx = (sc.slot.endNode - 1).clamp(
      0,
      AhpuCalendar.standardPeriods.length - 1,
    );
    final String start = AhpuCalendar.standardPeriods[sIdx].start;
    final String end = AhpuCalendar.standardPeriods[eIdx].end;
    return (
      name: sc.course.name,
      nodes: '${sc.slot.startNode}-${sc.slot.endNode}节',
      startTime: start,
      timeRange: '$start-$end',
      room: _compactRoom(sc.slot.room),
      teacher: sc.slot.teacher,
      bar: _barPalette[sc.course.name.hashCode.abs() % _barPalette.length],
    );
  }

  String _meta(_PreviewCourse c, {required bool compact}) {
    final List<String> parts = <String>[
      if (settings.widgetShowNodes) c.nodes,
      compact ? c.startTime : c.timeRange,
      if (settings.widgetShowRoom && c.room.isNotEmpty) c.room,
      if (settings.widgetShowTeacher && !compact && c.teacher.isNotEmpty)
        c.teacher,
    ];
    return parts.join(' · ');
  }

  ({String todayWeather, String tomorrowWeather}) _cachedWeatherLabels() {
    final bool? enabled = HotCache.instance.getSync<bool>('weather', 'enabled');
    if (enabled == false) {
      return (todayWeather: '', tomorrowWeather: '');
    }
    return (todayWeather: '小雨 12°', tomorrowWeather: '晴 17°');
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime tomorrow = today.add(const Duration(days: 1));
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(today);
    final String weekLabel = sem.statusLabelAt(today);
    final String todayTitle =
        '今天 ${today.month}.${today.day} ${_weekdays[today.weekday - 1]}';
    final String tomorrowTitle =
        '明天 ${tomorrow.month}.${tomorrow.day} ${_weekdays[tomorrow.weekday - 1]}';

    final List<_PreviewCourse> sampleToday = const <_PreviewCourse>[
      (
        name: '高等数学 A',
        nodes: '1-2节',
        startTime: '08:00',
        timeRange: '08:00-09:35',
        room: 'A101',
        teacher: '张老师',
        bar: Color(0xFF0082EF),
      ),
      (
        name: '大学英语',
        nodes: '3-4节',
        startTime: '09:55',
        timeRange: '09:55-11:30',
        room: 'C102',
        teacher: '李老师',
        bar: Color(0xFF10B981),
      ),
      (
        name: '机器视觉',
        nodes: '6-7节',
        startTime: '14:30',
        timeRange: '14:30-16:05',
        room: 'X512',
        teacher: '苏老师',
        bar: Color(0xFF8B5CF6),
      ),
    ];
    final List<_PreviewCourse> sampleTomorrow = const <_PreviewCourse>[
      (
        name: '数据结构',
        nodes: '1-2节',
        startTime: '08:00',
        timeRange: '08:00-09:35',
        room: 'X512',
        teacher: '王老师',
        bar: Color(0xFFF59E0B),
      ),
      (
        name: '线性代数',
        nodes: '6-7节',
        startTime: '14:30',
        timeRange: '14:30-16:05',
        room: '5J105',
        teacher: '赵老师',
        bar: Color(0xFFEC4899),
      ),
    ];

    final List<ScheduledClass> realToday = controller.classesForDate(today);
    final List<ScheduledClass> realTomorrow = controller.classesForDate(
      tomorrow,
    );
    final bool useReal =
        controller.snapshot != null &&
        (realToday.isNotEmpty || realTomorrow.isNotEmpty);
    final List<_PreviewCourse> todayItems = useReal
        ? realToday.map(_fromScheduled).toList(growable: false)
        : sampleToday;
    final List<_PreviewCourse> tomorrowItems = useReal
        ? realTomorrow.map(_fromScheduled).toList(growable: false)
        : sampleTomorrow;
    final weather = _cachedWeatherLabels();

    Widget widgetSurface(Widget child, {double? maxWidth}) {
      final Widget card = PrismHollowShadow(
        radius: 22,
        layers: PrismShadows.card(p),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: ShapeDecoration(
            color: p.surfaceCard,
            shape: PrismShape.rounded(22),
          ),
          child: child,
        ),
      );
      if (maxWidth != null) {
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: card,
          ),
        );
      }
      return card;
    }

    Widget previewBody;
    switch (sizeKey) {
      case '2x2':
        final _PreviewCourse? first = todayItems.isNotEmpty
            ? todayItems.first
            : (tomorrowItems.isNotEmpty ? tomorrowItems.first : null);
        final _PreviewCourse? second =
            todayItems.length >= 2 ? todayItems[1] : null;
        previewBody = widgetSurface(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      settings.widgetShowRemaining && todayItems.isNotEmpty
                          ? '$weekLabel · 剩${todayItems.length}节'
                          : weekLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTypography.caption2.copyWith(
                        color: p.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (weather.todayWeather.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: ShapeDecoration(
                        color: p.surfaceBlock,
                        shape: PrismShape.pill(),
                      ),
                      child: Text(
                        weather.todayWeather.split(' ').last,
                        style: TextStyle(fontSize: 9.5, color: p.textSecondary),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (first == null)
                PrismBlock(
                  padding: const EdgeInsets.all(10),
                  radius: 14,
                  child: Text(
                    '今明均无课',
                    style: PrismTypography.footnote.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                )
              else
                PrismBlock(
                  padding: const EdgeInsets.all(10),
                  radius: 14,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 3,
                            height: 12,
                            decoration: BoxDecoration(
                              color: first.bar,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: ShapeDecoration(
                              color: p.accentContainer,
                              shape: PrismShape.pill(),
                            ),
                            child: Text(
                              settings.widgetShowNodes
                                  ? first.nodes
                                  : first.startTime,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: p.onAccentContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        first.name,
                        maxLines: second != null ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTypography.subheadline.copyWith(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        <String>[
                          first.startTime,
                          if (settings.widgetShowRoom && first.room.isNotEmpty)
                            first.room,
                          if (settings.widgetShowTeacher &&
                              first.teacher.isNotEmpty)
                            first.teacher,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTypography.caption2.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                      if (second != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 4,
                          ),
                          decoration: ShapeDecoration(
                            color: p.surfaceInset,
                            shape: PrismShape.rounded(8),
                          ),
                          child: Text(
                            '下节 ${second.nodes} ${second.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
          maxWidth: 186,
        );
      case '4x6':
        final TimetableSnapshot? snap = controller.snapshot;
        final int curWeek = sem.weekOf(today).clamp(1, sem.maxWeeks);
        final List<({String label, bool isToday, List<_PreviewCourse> items})>
        weekRows = <({String label, bool isToday, List<_PreviewCourse> items})>[
          for (int d = 1; d <= 5; d++)
            (
              label: _weekdays[d - 1],
              isToday: d == today.weekday,
              items: snap != null
                  ? snap
                        .classesOn(week: curWeek, dayOfWeek: d)
                        .map(_fromScheduled)
                        .toList(growable: false)
                  : (d == 1
                        ? sampleToday.take(2).toList()
                        : (d == 2
                              ? sampleTomorrow
                              : (d == 3
                                    ? sampleToday.skip(1).toList()
                                    : const <_PreviewCourse>[]))),
            ),
        ];
        previewBody = widgetSurface(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _PreviewHeaderBar(
                title: '$weekLabel · 本周课表',
                weatherText: weather.todayWeather,
              ),
              const SizedBox(height: 8),
              for (int i = 0; i < weekRows.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 7,
                  ),
                  decoration: ShapeDecoration(
                    color: weekRows[i].isToday
                        ? p.accentContainer
                        : p.surfaceBlock,
                    shape: PrismShape.rounded(12),
                  ),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 34,
                        child: Column(
                          children: <Widget>[
                            Text(
                              weekRows[i].label,
                              style: PrismTypography.caption2.copyWith(
                                color: weekRows[i].isToday
                                    ? p.onAccentContainer
                                    : p.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (settings.widgetShowRemaining &&
                                weekRows[i].items.isNotEmpty)
                              Text(
                                '${weekRows[i].items.length}节',
                                style: TextStyle(
                                  fontSize: 9,
                                  color: weekRows[i].isToday
                                      ? p.onAccentContainer
                                      : p.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 22,
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                        color: p.divider,
                      ),
                      Expanded(
                        child: weekRows[i].items.isEmpty
                            ? Text(
                                '无课安排',
                                style: PrismTypography.caption2.copyWith(
                                  color: p.textTertiary,
                                ),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: weekRows[i].items
                                    .take(2)
                                    .map(
                                      (_PreviewCourse c) => Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 1,
                                        ),
                                        child: Row(
                                          children: <Widget>[
                                            Container(
                                              width: 3,
                                              height: 10,
                                              decoration: BoxDecoration(
                                                color: c.bar,
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                            ),
                                            const SizedBox(width: 5),
                                            Expanded(
                                              child: Text(
                                                '${settings.widgetShowNodes ? '${c.nodes} ' : ''}${c.name}${settings.widgetShowRoom && c.room.isNotEmpty ? ' · ${c.room}' : ''}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: PrismTypography.caption2
                                                    .copyWith(
                                                      color: p.textPrimary,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                    .toList(growable: false),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      default:
        // 4x2 与 4x4（双栏 / 单栏自适应）
        final bool is4x4 = sizeKey == '4x4';
        final bool dual = settings.widgetDualColumn;
        final int maxPerCol = is4x4 ? 4 : 2;
        previewBody = widgetSurface(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (is4x4 || !dual) ...<Widget>[
                _PreviewHeaderBar(
                  title: '$weekLabel · ${dual ? '今明课表' : todayTitle}',
                  weatherText: weather.todayWeather,
                ),
                const SizedBox(height: 8),
              ],
              if (dual)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Expanded(
                        child: _PreviewCol(
                          dayTitle: todayTitle,
                          badge: is4x4
                              ? (settings.widgetShowRemaining
                                    ? '${todayItems.length}节'
                                    : '')
                              : weather.todayWeather,
                          highlight: true,
                          compact: true,
                          items: todayItems
                              .take(maxPerCol)
                              .map(
                                (_PreviewCourse c) => (
                                  name: c.name,
                                  sub: _meta(c, compact: true),
                                  bar: c.bar,
                                ),
                              )
                              .toList(growable: false),
                        ),
                      ),
                      VerticalDivider(width: 14, color: p.divider),
                      Expanded(
                        child: _PreviewCol(
                          dayTitle: tomorrowTitle,
                          badge: is4x4
                              ? (settings.widgetShowRemaining
                                    ? '${tomorrowItems.length}节'
                                    : '')
                              : weather.tomorrowWeather,
                          highlight: false,
                          compact: true,
                          items: tomorrowItems
                              .take(maxPerCol)
                              .map(
                                (_PreviewCourse c) => (
                                  name: c.name,
                                  sub: _meta(c, compact: true),
                                  bar: c.bar,
                                ),
                              )
                              .toList(growable: false),
                        ),
                      ),
                    ],
                  ),
                )
              else
                _PreviewCol(
                  dayTitle: '',
                  badge: '',
                  highlight: true,
                  compact: !is4x4,
                  items: todayItems
                      .take(is4x4 ? 4 : 3)
                      .map(
                        (_PreviewCourse c) => (
                          name: c.name,
                          sub: _meta(c, compact: !is4x4),
                          bar: c.bar,
                        ),
                      )
                      .toList(growable: false),
                ),
            ],
          ),
        );
    }

    // 模拟桌面壁纸衬底，直观呈现真实圆角卡片比例
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: p.isDark
              ? <Color>[
                  const Color(0xFF1A2232),
                  const Color(0xFF121620),
                ]
              : <Color>[
                  p.accentContainer.withValues(alpha: 0.72),
                  p.surfaceBlock,
                ],
        ),
        shape: PrismShape.rounded(22),
      ),
      child: previewBody,
    );
  }
}

class _PreviewHeaderBar extends StatelessWidget {
  const _PreviewHeaderBar({
    required this.title,
    required this.weatherText,
  });

  final String title;
  final String weatherText;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PrismTypography.caption1.copyWith(
              color: p.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (weatherText.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: ShapeDecoration(
              color: p.surfaceBlock,
              shape: PrismShape.pill(),
            ),
            child: Text(
              weatherText,
              style: TextStyle(fontSize: 10, color: p.textSecondary),
            ),
          ),
      ],
    );
  }
}

class _PreviewCol extends StatelessWidget {
  const _PreviewCol({
    required this.dayTitle,
    required this.badge,
    required this.highlight,
    required this.compact,
    required this.items,
  });

  final String dayTitle;
  final String badge;
  final bool highlight;
  final bool compact;
  final List<({String name, String sub, Color bar})> items;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (dayTitle.isNotEmpty) ...<Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  dayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.caption2.copyWith(
                    color: highlight ? p.accent : p.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (badge.isNotEmpty)
                Text(
                  badge,
                  style: TextStyle(fontSize: 9.5, color: p.textSecondary),
                ),
            ],
          ),
          const SizedBox(height: 6),
        ],
        if (items.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            decoration: ShapeDecoration(
              color: p.surfaceBlock,
              shape: PrismShape.rounded(10),
            ),
            child: Text(
              '无课安排',
              style: PrismTypography.caption2.copyWith(color: p.textTertiary),
            ),
          )
        else
          ...items.map(
            (({String name, String sub, Color bar}) it) => Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 7 : 9,
                vertical: compact ? 5 : 6,
              ),
              decoration: ShapeDecoration(
                color: p.surfaceBlock,
                shape: PrismShape.rounded(10),
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 3,
                    height: compact ? 24 : 28,
                    decoration: BoxDecoration(
                      color: it.bar,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          it.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTypography.caption1.copyWith(
                            color: p.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (it.sub.isNotEmpty)
                          Text(
                            it.sub,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.5,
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
    );
  }
}

/// 课表管理独立页（整天调课 / 变动记录 / 教务学期切换 / 导入导出 / 恢复教务课程）。
class TimetableManagementPage extends StatelessWidget {
  const TimetableManagementPage({super.key, required this.controller});

  final TimetableController controller;

  Future<void> _showDaySwapSheet(BuildContext context) async {
    DateTime fromDate = DateTime.now();
    DateTime toDate = DateTime.now().add(const Duration(days: 1));
    final TextEditingController noteCtrl = TextEditingController();

    String fmt(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    await showPrismSheet<void>(
      context: context,
      title: '新增整天调课',
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setSheetState) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                PrismListGroup(
                  children: <Widget>[
                    PrismListTile(
                      title: '将这一天的课（原日期）',
                      trailing: Text(fmt(fromDate)),
                      onTap: () async {
                        final DateTime? picked = await showDatePicker(
                          context: ctx,
                          initialDate: fromDate,
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2032),
                        );
                        if (picked != null) {
                          setSheetState(() => fromDate = picked);
                        }
                      },
                    ),
                    PrismListTile(
                      title: '调整到这一天（补课日）',
                      trailing: Text(fmt(toDate)),
                      onTap: () async {
                        final DateTime? picked = await showDatePicker(
                          context: ctx,
                          initialDate: toDate,
                          firstDate: DateTime(2024),
                          lastDate: DateTime(2032),
                        );
                        if (picked != null) {
                          setSheetState(() => toDate = picked);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: '备注（如：国庆调休补周四课）',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    unawaited(
                      controller.addDaySwap(
                        fromDate: fromDate,
                        toDate: toDate,
                        note: noteCtrl.text,
                      ),
                    );
                  },
                  child: const Text('确认调课'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _exportIcs(BuildContext context) async {
    try {
      final String ics = controller.buildIcsContent();
      final Directory dir = await getApplicationCacheDirectory();
      final File file = File(
        '${dir.path}${Platform.pathSeparator}ahpu-next-timetable.ics',
      );
      await file.writeAsString(ics, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path, mimeType: 'text/calendar')],
          subject: 'AHPU Next 学期课表 (.ics)',
        ),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('导出 .ics 失败：$e')));
      }
    }
  }

  Future<void> _exportJson(BuildContext context) async {
    final String raw = controller.exportJsonString();
    if (raw.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('暂无可导出的课表数据')));
      return;
    }
    await Clipboard.setData(ClipboardData(text: raw));
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已复制 JSON 课表快照到剪贴板')));
    }
  }

  Future<void> _importJson(BuildContext context) async {
    final TextEditingController ctrl = TextEditingController();
    await showPrismSheet<void>(
      context: context,
      title: '导入 JSON 课表',
      builder: (BuildContext ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: ctrl,
              maxLines: 5,
              decoration: const InputDecoration(
                hintText: '粘贴由 AHPU Next 导出的课表 JSON',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () async {
                try {
                  final int count = await controller.importJsonString(
                    ctrl.text,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('已成功导入 $count 门课程')),
                    );
                  }
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('导入失败：JSON 格式无效')),
                    );
                  }
                }
              },
              child: const Text('确认导入'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmRestore(BuildContext context) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('恢复教务课程'),
        content: const Text('恢复所有教务课程和考试？你的修改、删除和整天调课都会清除。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('恢复'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final bool restored = await controller.restoreOfficialTimetable();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(restored ? '已恢复全部教务官方课程与考试' : '暂无可恢复的官方课表备份，请先同步教务课表'),
      ),
    );
  }

  void _showTermPicker(BuildContext context) {
    final List<EamsTermOption> terms = controller.terms;
    if (terms.isEmpty) {
      unawaited(controller.sync());
      return;
    }
    showPrismSheet<void>(
      context: context,
      title: '切换教务学期',
      builder: (BuildContext ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: <Widget>[
          PrismListGroup(
            children: terms
                .map(
                  (EamsTermOption t) => PrismListTile(
                    title: t.displayName,
                    subtitle: t.termCode,
                    showChevron: false,
                    trailing: t.termCode == controller.snapshot?.termCode
                        ? const Icon(Icons.check_rounded, size: 18)
                        : null,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(controller.sync(termCode: t.termCode));
                    },
                  ),
                )
                .toList(growable: false),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('课表管理')),
      body: ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, _) {
          final List<TimetableDaySwap> swaps = controller.daySwaps;
          final List<TimetableChangeLog> logs = controller.changeLogs;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: <Widget>[
              // 整天调课
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '整天调课（节假日调休）',
                            style: PrismTypography.headline.copyWith(
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _showDaySwapSheet(context),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('添加调课'),
                        ),
                      ],
                    ),
                    if (swaps.isEmpty)
                      Text(
                        '暂无调课记录，例如国庆/五一调休补课时可在此一键把某天全天课搬到另一天。',
                        style: PrismTypography.footnote.copyWith(
                          color: p.textSecondary,
                        ),
                      )
                    else
                      ...swaps.map(
                        (TimetableDaySwap s) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${s.fromDateIso} → ${s.toDateIso}'),
                          subtitle: s.note.isEmpty ? null : Text(s.note),
                          trailing: IconButton(
                            tooltip: '撤销',
                            onPressed: () =>
                                unawaited(controller.removeDaySwap(s.id)),
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: p.danger,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 学期与数据导入导出
              PrismListGroup(
                header: '课表数据',
                children: <Widget>[
                  PrismListTile(
                    title: '切换教务学期',
                    subtitle: controller.snapshot?.termCode ?? '点击同步可选全部学期',
                    onTap: () => _showTermPicker(context),
                  ),
                  PrismListTile(
                    title: '导出为 .ics 日历文件',
                    subtitle: '导入系统日历同步全部周次课程',
                    onTap: () => _exportIcs(context),
                  ),
                  PrismListTile(
                    title: '导出 JSON 课表快照',
                    subtitle: '复制课表备份或分享给同学',
                    onTap: () => _exportJson(context),
                  ),
                  PrismListTile(
                    title: '导入 JSON 课表',
                    subtitle: '从剪贴板 JSON 恢复或导入课表',
                    onTap: () => _importJson(context),
                  ),
                  PrismListTile(
                    title: '恢复教务课程',
                    subtitle: '清除所有手动修改、删课与整天调课，恢复官方课表',
                    onTap: () => _confirmRestore(context),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 变动记录
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '课表变动记录（${logs.length}）',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (logs.isEmpty)
                      Text(
                        '暂无变动记录，教务同步差异、手动加减课和调课均会自动记入此处。',
                        style: PrismTypography.footnote.copyWith(
                          color: p.textSecondary,
                        ),
                      )
                    else
                      ...logs.take(15).map((TimetableChangeLog log) {
                        final String ts =
                            '${log.timestamp.month.toString().padLeft(2, '0')}-${log.timestamp.day.toString().padLeft(2, '0')} '
                            '${log.timestamp.hour.toString().padLeft(2, '0')}:${log.timestamp.minute.toString().padLeft(2, '0')}';
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                ts,
                                style: PrismTypography.caption2.copyWith(
                                  color: p.textTertiary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      log.title,
                                      style: PrismTypography.caption1.copyWith(
                                        color: p.textPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      log.detail,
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
                      }),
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
