import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/design/prism.dart';
import '../../core/native/native_bridge.dart';
import 'timetable_controller.dart';
import 'timetable_live_update_page.dart';
import 'timetable_models.dart';
import 'timetable_widget_studio_page.dart';

export 'timetable_live_update_page.dart';
export 'timetable_widget_studio_page.dart';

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
    await showPrismSheet<void>(
      context: context,
      title: title,
      builder: (BuildContext ctx) {
        return PrismDisposableScope<TextEditingController>(
          create: () => TextEditingController(text: '$current'),
          onDispose: (TextEditingController c) => c.dispose(),
          builder: (BuildContext ctx, TextEditingController customCtrl) {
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
                              borderRadius: BorderRadius.circular(
                                PrismRadius.md,
                              ),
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
    return PrismPageScaffold(
      skinPage: PrismSkinPage.timetable,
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
                    subtitle: s.widgetSummaryLabel,
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            TimetableWidgetSettingsPage(controller: controller),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '课表实况通知',
                    subtitle: s.liveUpdatesSummaryLabel,
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => TimetableLiveUpdateSettingsPage(
                          controller: controller,
                        ),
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
                          controller.settings.copyWith(classReminderEnabled: v),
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
                          controller.settings.copyWith(
                            nextDayReminderEnabled: v,
                          ),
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
    return PrismPageScaffold(
      skinPage: PrismSkinPage.timetable,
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
    final PrismPalette p = PrismPalette.of(context);
    final Color fg = p.isDark ? Color.lerp(color, Colors.white, 0.32)! : color;
    return Expanded(
      child: Container(
        height: height,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: opacity * (p.isDark ? 0.28 : 0.22)),
          border: Border.all(color: fg.withValues(alpha: 0.45)),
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
                color: fg,
              ),
            ),
            const Spacer(),
            Text(
              room,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5 * fontScale,
                color: fg.withValues(alpha: 0.88),
              ),
            ),
          ],
        ),
      ),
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

    String fmt(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    await showPrismSheet<void>(
      context: context,
      title: '新增整天调课',
      builder: (BuildContext ctx) => PrismDisposableScope<TextEditingController>(
        create: TextEditingController.new,
        onDispose: (TextEditingController c) => c.dispose(),
        builder: (BuildContext ctx, TextEditingController noteCtrl) =>
            StatefulBuilder(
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
                              if (picked != null && ctx.mounted) {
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
                              if (picked != null && ctx.mounted) {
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
                          final String note = noteCtrl.text;
                          Navigator.of(ctx).pop();
                          unawaited(
                            controller.addDaySwap(
                              fromDate: fromDate,
                              toDate: toDate,
                              note: note,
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
    await showPrismSheet<void>(
      context: context,
      title: '导入 JSON 课表',
      builder: (BuildContext ctx) => PrismDisposableScope<TextEditingController>(
        create: TextEditingController.new,
        onDispose: (TextEditingController c) => c.dispose(),
        builder: (BuildContext ctx, TextEditingController ctrl) => Padding(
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
    return PrismPageScaffold(
      skinPage: PrismSkinPage.timetable,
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
