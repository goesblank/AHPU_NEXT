import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/design/prism.dart';
import '../../core/native/native_bridge.dart';
import '../../core/storage/hot_cache.dart';
import 'timetable_controller.dart';
import 'timetable_models.dart';

/// 桌面小组件工坊页（基于 Stitch Bento 设计稿重构）。
///
/// 支持 4 尺寸可左右滑动壁纸实时预览、3 套 4×2/4×4 布局模式（焦点时间轴 / 今明双栏 / 极简清单）、
/// 2×2 与 4×6 专属风格、独立明暗主题、背景不透明度与课表配色同步；任意切换均即时同步至桌面小组件。
class TimetableWidgetSettingsPage extends StatefulWidget {
  const TimetableWidgetSettingsPage({
    super.key,
    required this.controller,
    this.themeController,
  });

  final TimetableController controller;
  final PrismThemeController? themeController;

  @override
  State<TimetableWidgetSettingsPage> createState() =>
      _TimetableWidgetSettingsPageState();
}

class _TimetableWidgetSettingsPageState
    extends State<TimetableWidgetSettingsPage> {
  static const List<({String key, String label, String desc})> _sizes =
      <({String key, String label, String desc})>[
        (key: '2x2', label: '2×2', desc: '焦点'),
        (key: '4x2', label: '4×2', desc: '今明'),
        (key: '4x4', label: '4×4', desc: '完整'),
        (key: '4x6', label: '4×6', desc: '本周'),
      ];

  late final PageController _stageCtrl;
  late Listenable _listenable;
  int _selectedIdx = 1; // 默认展示 4×2
  bool _pinning = false;
  bool _syncingNow = false;
  double? _draggingOpacity;

  String get _selectedSize => _sizes[_selectedIdx].key;

  Listenable _buildListenable() => widget.themeController != null
      ? Listenable.merge(<Listenable>[
          widget.controller,
          widget.themeController!,
        ])
      : widget.controller;

  @override
  void initState() {
    super.initState();
    _stageCtrl = PageController(initialPage: _selectedIdx);
    _listenable = _buildListenable();
  }

  @override
  void didUpdateWidget(covariant TimetableWidgetSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.themeController != widget.themeController) {
      _listenable = _buildListenable();
    }
  }

  @override
  void dispose() {
    _stageCtrl.dispose();
    super.dispose();
  }

  void _selectSizeIndex(int idx, {bool animate = true}) {
    if (idx < 0 || idx >= _sizes.length) return;
    setState(() => _selectedIdx = idx);
    if (animate && _stageCtrl.hasClients && _stageCtrl.page?.round() != idx) {
      _stageCtrl.animateToPage(
        idx,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _updateSettingsAndSync(TimetableSettings next) {
    unawaited(widget.controller.updateSettings(next));
  }

  Future<void> _manualSyncWidgets() async {
    if (_syncingNow) return;
    setState(() => _syncingNow = true);
    widget.controller.requestWidgetSync();
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    setState(() => _syncingNow = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          duration: Duration(milliseconds: 1600),
          content: Text('已将最新课表与小组件样式同步至手机桌面'),
        ),
      );
  }

  Future<void> _pinSelected() async {
    if (_pinning) return;
    setState(() => _pinning = true);
    try {
      widget.controller.requestWidgetSync();
      final String res = await NativeBridge.instance.pinWidget(_selectedSize);
      if (!mounted) return;
      final String display = _selectedSize.replaceAll('x', '×');
      if (res == 'requested') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已请求添加 $display 桌面小组件，请在系统弹窗中确认')),
        );
      } else {
        await showDialog<void>(
          context: context,
          builder: (BuildContext ctx) => AlertDialog(
            title: const Text('手动添加到桌面'),
            content: Text(
              '当前系统桌面暂不支持应用内一键固定。请返回手机桌面，长按空白处 → 点击「添加小组件 / 窗口小工具」→ 找到「AHPU Next」并拖入 $display 小组件。',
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

  double _stageHeightFor(String sizeKey) => switch (sizeKey) {
    '2x2' => 214,
    '4x2' => 224,
    '4x4' => 318,
    _ => 348,
  };

  PrismThemeConfig? _resolveThemeConfig() {
    final PrismThemeController? ctrl = widget.themeController;
    if (ctrl != null) return ctrl.config;
    final Object? rawCfg = HotCache.instance.getSync<Object>(
      'settings',
      'theme_config',
    );
    if (rawCfg is Map) {
      return PrismThemeConfig.fromJson(Map<String, dynamic>.from(rawCfg));
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final String sizeDisplay = _selectedSize.replaceAll('x', '×');

    return PrismPageScaffold(
      skinPage: PrismSkinPage.timetable,
      appBar: AppBar(
        title: const Text('桌面小组件'),
        actions: <Widget>[
          IconButton(
            tooltip: '立即同步至桌面',
            onPressed: _syncingNow ? null : _manualSyncWidgets,
            icon: _syncingNow
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _listenable,
        builder: (BuildContext context, _) {
          final TimetableSettings rawSettings = widget.controller.settings;
          final double effectiveOpacity =
              _draggingOpacity ?? rawSettings.widgetOpacity;
          final TimetableSettings previewSettings = rawSettings.copyWith(
            widgetOpacity: effectiveOpacity,
          );
          final PrismThemeSkin skin = PrismThemeSkin.of(context);
          final _WidgetSkinPreviewSpec skinSpec =
              _WidgetSkinPreviewSpec.resolve(
                skin: skin,
                themeConfig: _resolveThemeConfig(),
              );
          final bool hasRealData = widget.controller.snapshot != null;
          final List<int> otherIndices = <int>[
            for (int i = 0; i < _sizes.length; i++)
              if (i != _selectedIdx) i,
          ];

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
            children: <Widget>[
              // 1. 4 尺寸胶囊切换栏（点击或下方左右滑动均可切换）
              Container(
                padding: const EdgeInsets.all(4),
                decoration: ShapeDecoration(
                  color: p.surfaceCard,
                  shape: PrismShape.rounded(18),
                ),
                child: Row(
                  children: <Widget>[
                    for (int i = 0; i < _sizes.length; i++) ...<Widget>[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(
                        child: _WidgetSizePill(
                          label: _sizes[i].label,
                          desc: _sizes[i].desc,
                          selected: _selectedIdx == i,
                          onTap: () => _selectSizeIndex(i),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2. 壁纸实时预览舞台（支持左右滑动切换四尺寸）
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                decoration: ShapeDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: p.isDark
                        ? <Color>[
                            const Color(0xFF1B2436),
                            const Color(0xFF141A26),
                            const Color(0xFF1D273B),
                          ]
                        : <Color>[
                            p.accentContainer.withValues(alpha: 0.78),
                            const Color(0xFFE7EEFF),
                            p.surfaceBlock,
                          ],
                  ),
                  shape: PrismShape.rounded(26),
                ),
                child: Column(
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          '左右滑动预览 · 切换即刻同步桌面',
                          style: PrismTypography.caption2.copyWith(
                            color: p.isDark
                                ? const Color(0xFFB5C2D8)
                                : p.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        PrismStatusChip(
                          label: hasRealData ? '实时课表' : '示例预览',
                          backgroundColor: p.surfaceCard.withValues(alpha: 0.8),
                          foregroundColor: hasRealData
                              ? p.accent
                              : p.textSecondary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      height: _stageHeightFor(_selectedSize),
                      child: PageView.builder(
                        controller: _stageCtrl,
                        itemCount: _sizes.length,
                        onPageChanged: (int idx) {
                          if (_selectedIdx != idx) {
                            setState(() => _selectedIdx = idx);
                          }
                        },
                        itemBuilder: (BuildContext context, int idx) {
                          return Center(
                            child: SingleChildScrollView(
                              physics: const NeverScrollableScrollPhysics(),
                              child: _BentoWidgetPreview(
                                sizeKey: _sizes[idx].key,
                                settings: previewSettings,
                                controller: widget.controller,
                                skinSpec: skinSpec,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    // 圆点页码指示器
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        for (int i = 0; i < _sizes.length; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: _selectedIdx == i ? 18 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: _selectedIdx == i
                                  ? p.accent
                                  : p.textTertiary.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 3. 其余三尺寸快速切换参考卡（对齐 Stitch 视觉稿）
              Row(
                children: <Widget>[
                  for (int j = 0; j < otherIndices.length; j++) ...<Widget>[
                    if (j > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _MiniSizeRefCard(
                        sizeKey: _sizes[otherIndices[j]].key,
                        title:
                            '${_sizes[otherIndices[j]].label} ${_sizes[otherIndices[j]].desc}',
                        layoutLabel: _miniSubtitleFor(
                          _sizes[otherIndices[j]].key,
                          previewSettings,
                        ),
                        onTap: () => _selectSizeIndex(otherIndices[j]),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),

              // 4. 主操作 CTA：一键添加到桌面
              FilledButton.icon(
                onPressed: _pinning ? null : _pinSelected,
                icon: _pinning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_to_home_screen_rounded, size: 18),
                label: Text(
                  '一键添加到桌面（$sizeDisplay）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 16),

              // 5. 布局与样式（更多选择：4×2/4×4 三选一 + 2×2 双风格 + 4×6 双风格）
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '布局与样式',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '4×2 / 4×4 布局模式',
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    PrismMorphingSegmentedControl<String>(
                      height: 38,
                      selected: rawSettings.widgetLayoutMode,
                      onChanged: (String mode) => _updateSettingsAndSync(
                        rawSettings.copyWith(widgetLayoutMode: mode),
                      ),
                      items: const <PrismSegmentItem<String>>[
                        PrismSegmentItem<String>(
                          value: TimetableSettings.layoutFocusTimeline,
                          label: '焦点时间轴',
                        ),
                        PrismSegmentItem<String>(
                          value: TimetableSettings.layoutDualColumn,
                          label: '今明双栏',
                        ),
                        PrismSegmentItem<String>(
                          value: TimetableSettings.layoutAgendaList,
                          label: '极简清单',
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '2×2 紧凑小组件样式',
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    PrismMorphingSegmentedControl<String>(
                      height: 36,
                      selected: rawSettings.widgetCompactStyle,
                      onChanged: (String style) => _updateSettingsAndSync(
                        rawSettings.copyWith(widgetCompactStyle: style),
                      ),
                      items: const <PrismSegmentItem<String>>[
                        PrismSegmentItem<String>(
                          value: TimetableSettings.compactFocusTime,
                          label: '大号时间焦点',
                        ),
                        PrismSegmentItem<String>(
                          value: TimetableSettings.compactDualStack,
                          label: '双课紧凑卡片',
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '4×6 本周总览样式',
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    PrismMorphingSegmentedControl<String>(
                      height: 36,
                      selected: rawSettings.widgetWeekStyle,
                      onChanged: (String style) => _updateSettingsAndSync(
                        rawSettings.copyWith(widgetWeekStyle: style),
                      ),
                      items: const <PrismSegmentItem<String>>[
                        PrismSegmentItem<String>(
                          value: TimetableSettings.weekBentoRows,
                          label: 'Bento 日程条',
                        ),
                        PrismSegmentItem<String>(
                          value: TimetableSettings.weekColorGrid,
                          label: '彩色周网格',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 6. 外观与材质（主题 / 背景不透明度 / 同步课表配色）
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '外观与材质',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '小组件主题',
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    PrismMorphingSegmentedControl<String>(
                      height: 36,
                      selected: rawSettings.widgetThemeMode,
                      onChanged: (String theme) => _updateSettingsAndSync(
                        rawSettings.copyWith(widgetThemeMode: theme),
                      ),
                      items: const <PrismSegmentItem<String>>[
                        PrismSegmentItem<String>(
                          value: TimetableSettings.themeSystem,
                          label: '跟随系统',
                        ),
                        PrismSegmentItem<String>(
                          value: TimetableSettings.themeLight,
                          label: '浅色',
                        ),
                        PrismSegmentItem<String>(
                          value: TimetableSettings.themeDark,
                          label: '深色',
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: <Widget>[
                        Text(
                          '背景不透明度',
                          style: PrismTypography.caption1.copyWith(
                            color: p.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${(effectiveOpacity * 100).round()}%',
                          style: PrismTypography.metric(13, color: p.accent),
                        ),
                      ],
                    ),
                    Slider(
                      value: effectiveOpacity.clamp(0.40, 1.0),
                      min: 0.40,
                      max: 1.0,
                      divisions: 12,
                      onChanged: (double v) =>
                          setState(() => _draggingOpacity = v),
                      onChangeEnd: (double v) {
                        setState(() => _draggingOpacity = null);
                        _updateSettingsAndSync(
                          rawSettings.copyWith(widgetOpacity: v),
                        );
                      },
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: <({String label, double value})>[
                        (label: '通透 65%', value: 0.65),
                        (label: '柔和 88%', value: 0.88),
                        (label: '实色 100%', value: 1.0),
                      ].map((({String label, double value}) preset) {
                        final bool active =
                            (effectiveOpacity - preset.value).abs() < 0.03;
                        return PrismStatusChip(
                          label: preset.label,
                          backgroundColor: active ? p.accent : p.surfaceBlock,
                          foregroundColor: active
                              ? p.onAccent
                              : p.textSecondary,
                          onTap: () {
                            setState(() => _draggingOpacity = null);
                            _updateSettingsAndSync(
                              rawSettings.copyWith(widgetOpacity: preset.value),
                            );
                          },
                        );
                      }).toList(growable: false),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '同步课表配色方案',
                                style: PrismTypography.body.copyWith(
                                  color: p.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: <Widget>[
                                  Text(
                                    rawSettings.palette.label,
                                    style: PrismTypography.caption2.copyWith(
                                      color: p.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  for (final Color c in rawSettings
                                      .palette
                                      .colors
                                      .take(5))
                                    Container(
                                      width: 8,
                                      height: 8,
                                      margin: const EdgeInsets.only(right: 3),
                                      decoration: BoxDecoration(
                                        color: c,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Switch.adaptive(
                          value: rawSettings.widgetSyncPalette,
                          onChanged: (bool v) => _updateSettingsAndSync(
                            rawSettings.copyWith(widgetSyncPalette: v),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 7. 显示与智能联动
              PrismListGroup(
                header: '显示与智能联动',
                children: <Widget>[
                  PrismListTile(
                    title: '今日已上完自动预览明日',
                    subtitle: '与首页同步，放学后自动切至明日课表与早八提醒',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: rawSettings.showTomorrowOnHome,
                      onChanged: (bool v) => _updateSettingsAndSync(
                        rawSettings.copyWith(showTomorrowOnHome: v),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '显示上课地点',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: rawSettings.widgetShowRoom,
                      onChanged: (bool v) => _updateSettingsAndSync(
                        rawSettings.copyWith(widgetShowRoom: v),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '显示节次编号',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: rawSettings.widgetShowNodes,
                      onChanged: (bool v) => _updateSettingsAndSync(
                        rawSettings.copyWith(widgetShowNodes: v),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '显示授课教师',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: rawSettings.widgetShowTeacher,
                      onChanged: (bool v) => _updateSettingsAndSync(
                        rawSettings.copyWith(widgetShowTeacher: v),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '显示剩余节数与早八提醒',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: rawSettings.widgetShowRemaining,
                      onChanged: (bool v) => _updateSettingsAndSync(
                        rawSettings.copyWith(widgetShowRemaining: v),
                      ),
                    ),
                  ),
                  PrismListTile(
                    title: '联动校园天气与出行提示',
                    subtitle: '需同时开启全局校园天气开关',
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: rawSettings.widgetShowWeather,
                      onChanged: (bool v) => _updateSettingsAndSync(
                        rawSettings.copyWith(widgetShowWeather: v),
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

  String _miniSubtitleFor(String key, TimetableSettings s) => switch (key) {
    '2x2' =>
      s.widgetCompactStyle == TimetableSettings.compactDualStack
          ? '双课紧凑'
          : '大号焦点',
    '4x6' =>
      s.widgetWeekStyle == TimetableSettings.weekColorGrid
          ? '彩色网格'
          : 'Bento 条',
    _ => s.widgetLayoutLabel,
  };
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
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: ShapeDecoration(
          color: selected ? p.accent : Colors.transparent,
          shape: PrismShape.rounded(14),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              maxLines: 1,
              style: PrismTypography.caption1.copyWith(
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

class _MiniSizeRefCard extends StatelessWidget {
  const _MiniSizeRefCard({
    required this.sizeKey,
    required this.title,
    required this.layoutLabel,
    required this.onTap,
  });

  final String sizeKey;
  final String title;
  final String layoutLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final IconData icon = switch (sizeKey) {
      '2x2' => Icons.crop_square_rounded,
      '4x2' => Icons.view_agenda_outlined,
      '4x4' => Icons.grid_view_rounded,
      _ => Icons.calendar_view_week_rounded,
    };
    return PrismPressSurface(
      radius: 16,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: ShapeDecoration(
          color: p.surfaceCard,
          shape: PrismShape.rounded(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 15, color: p.accent),
                const Spacer(),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 14,
                  color: p.textTertiary,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTypography.caption1.copyWith(
                color: p.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              layoutLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: p.textSecondary),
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

class _WidgetSkinPreviewSpec {
  const _WidgetSkinPreviewSpec({
    this.backgroundFile,
    this.stickerFile,
    this.scrimAlpha = 0.0,
    this.pureBlackDark = false,
  });

  final File? backgroundFile;
  final File? stickerFile;
  final double scrimAlpha;
  final bool pureBlackDark;

  bool get hasSkinBg => backgroundFile != null;
  bool get hasAnyVisual => backgroundFile != null || stickerFile != null;

  static _WidgetSkinPreviewSpec resolve({
    required PrismThemeSkin skin,
    required PrismThemeConfig? themeConfig,
  }) {
    final bool syncWidgetTheme = themeConfig?.syncWidgetTheme ?? true;
    if (!syncWidgetTheme) {
      return const _WidgetSkinPreviewSpec();
    }
    final PrismSkinManifest? manifest =
        skin.manifest ??
        (themeConfig != null
            ? PrismSkinRegistry.byId(themeConfig.activeSkinId)
            : null);
    final bool pureBlackDark =
        themeConfig?.pureBlackDark ?? (manifest?.pureBlackDark ?? false);
    if (manifest == null || !manifest.isExternal) {
      return _WidgetSkinPreviewSpec(pureBlackDark: pureBlackDark);
    }

    final bool sameManifestAsSkin = skin.manifest == manifest;
    final PrismSkinSlotToggles? toggles = themeConfig?.skinSlotToggles;
    final bool allowBg =
        (toggles?.background ?? true) &&
        (!sameManifestAsSkin || skin.pageBackgroundBuilder != null);
    final bool allowSticker =
        (toggles?.heroMascot ?? true) &&
        (!sameManifestAsSkin ||
            skin.heroCardMascotBuilder != null ||
            skin.cardStickerBuilder != null ||
            (manifest.assets.heroCardMascot == null &&
                manifest.assets.cardStickers[PrismCardStickerSlot.exam.name] ==
                    null &&
                skin.headerDecorationBuilder != null));

    File? existingFile(String? relativePath) {
      final String? abs = manifest.resolveAssetFilePath(relativePath);
      if (abs == null || abs.isEmpty) return null;
      final File file = File(abs);
      return file.existsSync() ? file : null;
    }

    final File? bgFile = allowBg
        ? existingFile(
            manifest.assets.timetableBackground ??
                manifest.assets.globalBackground,
          )
        : null;
    final File? stickerFile = allowSticker
        ? existingFile(
            manifest.assets.heroCardMascot ??
                manifest.assets.cardStickers[PrismCardStickerSlot.exam.name] ??
                manifest.assets.homeHeaderArt,
          )
        : null;
    final double scrimAlpha =
        (themeConfig?.backgroundScrimOverride ??
                manifest.assets.backgroundScrimAlpha)
            .clamp(0.0, 0.75);

    return _WidgetSkinPreviewSpec(
      backgroundFile: bgFile,
      stickerFile: stickerFile,
      scrimAlpha: scrimAlpha,
      pureBlackDark: pureBlackDark,
    );
  }
}

class _WidgetPreviewTheme {
  const _WidgetPreviewTheme({
    required this.surface,
    required this.skinScrim,
    required this.tile,
    required this.subTile,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.textPrimary,
    required this.textSecondary,
    required this.divider,
    required this.badgeBg,
    required this.warnBg,
    required this.warnFg,
    required this.dangerBg,
    required this.dangerFg,
  });

  final Color surface;
  final Color skinScrim;
  final Color tile;
  final Color subTile;
  final Color accent;
  final Color accentSoft;
  final Color onAccent;
  final Color textPrimary;
  final Color textSecondary;
  final Color divider;
  final Color badgeBg;
  final Color warnBg;
  final Color warnFg;
  final Color dangerBg;
  final Color dangerFg;

  factory _WidgetPreviewTheme.resolve(
    BuildContext context,
    TimetableSettings s, {
    required _WidgetSkinPreviewSpec skinSpec,
  }) {
    final PrismPalette p = PrismPalette.of(context);
    final bool dark = switch (s.widgetThemeMode) {
      TimetableSettings.themeLight => false,
      TimetableSettings.themeDark => true,
      _ => p.isDark,
    };
    final double op = s.widgetOpacity.clamp(0.40, 1.0);
    final bool hasSkinBg = skinSpec.hasSkinBg;
    final double surfaceDayOp = hasSkinBg
        ? (op * 0.24).clamp(0.10, 0.36)
        : op;
    final double surfaceNightOp = hasSkinBg
        ? (op * 0.50).clamp(0.28, 0.65)
        : op;
    final double tileOp = hasSkinBg
        ? (op * 0.84).clamp(0.62, 0.90)
        : (op * 0.94).clamp(0.48, 1.0);
    final double subOp = hasSkinBg
        ? (op * 0.78).clamp(0.56, 0.86)
        : (op * 0.90).clamp(0.46, 1.0);
    final Color accent = p.accent;
    if (dark) {
      return _WidgetPreviewTheme(
        surface: (skinSpec.pureBlackDark
                ? Colors.black
                : const Color(0xFF161B26))
            .withValues(alpha: surfaceNightOp),
        skinScrim: (skinSpec.pureBlackDark
                ? Colors.black
                : const Color(0xFF0E131D))
            .withValues(alpha: (skinSpec.scrimAlpha + 0.36).clamp(0.32, 0.78)),
        tile: (skinSpec.pureBlackDark
                ? const Color(0xFF101216)
                : const Color(0xFF212838))
            .withValues(alpha: tileOp),
        subTile: (skinSpec.pureBlackDark
                ? const Color(0xFF1A1D23)
                : const Color(0xFF293246))
            .withValues(alpha: subOp),
        accent: accent,
        accentSoft: accent.withValues(alpha: 0.24),
        onAccent: p.onAccent,
        textPrimary: const Color(0xFFF3F6FC),
        textSecondary: const Color(0xFF9BA8BE),
        divider: const Color(0xFF2E374B),
        badgeBg: (skinSpec.pureBlackDark
                ? const Color(0xFF252932)
                : const Color(0xFF2B3548))
            .withValues(alpha: (op + 0.06).clamp(0.0, 1.0)),
        warnBg: const Color(0xFF3A2918),
        warnFg: const Color(0xFFFFC17A),
        dangerBg: const Color(0xFF3B1E24),
        dangerFg: const Color(0xFFFF9696),
      );
    }
    return _WidgetPreviewTheme(
      surface: Colors.white.withValues(alpha: surfaceDayOp),
      skinScrim: Colors.white.withValues(
        alpha: skinSpec.scrimAlpha.clamp(0.0, 0.55),
      ),
      tile: const Color(0xFFF2F5FC).withValues(alpha: tileOp),
      subTile: const Color(0xFFE9EEFB).withValues(alpha: subOp),
      accent: accent,
      accentSoft: accent.withValues(alpha: 0.13),
      onAccent: p.onAccent,
      textPrimary: const Color(0xFF141B2B),
      textSecondary: const Color(0xFF5D677A),
      divider: const Color(0xFFE3E8F3),
      badgeBg: Colors.white.withValues(alpha: (op + 0.06).clamp(0.0, 1.0)),
      warnBg: const Color(0xFFFFF3E4),
      warnFg: const Color(0xFFB55D00),
      dangerBg: const Color(0xFFFFEBEB),
      dangerFg: const Color(0xFFC23030),
    );
  }
}

class _BentoWidgetPreview extends StatelessWidget {
  const _BentoWidgetPreview({
    required this.sizeKey,
    required this.settings,
    required this.controller,
    required this.skinSpec,
  });

  final String sizeKey;
  final TimetableSettings settings;
  final TimetableController controller;
  final _WidgetSkinPreviewSpec skinSpec;

  static const List<Color> _defaultPalette = <Color>[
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

  List<Color> get _activePalette =>
      settings.widgetSyncPalette ? settings.palette.colors : _defaultPalette;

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

  static int _stableCourseColorHash(String name) =>
      name.codeUnits.fold<int>(0, (int a, int b) => a + b * 31).abs();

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
    final List<Color> pal = _activePalette;
    return (
      name: sc.course.name,
      nodes: '${sc.slot.startNode}-${sc.slot.endNode}节',
      startTime: start,
      timeRange: '$start-$end',
      room: _compactRoom(sc.slot.room),
      teacher: sc.slot.teacher,
      bar: pal[_stableCourseColorHash(sc.course.name) % pal.length],
    );
  }

  String _wmoLabel(int code) {
    return switch (code) {
      0 => '晴',
      1 || 2 => '多云',
      3 => '阴',
      45 || 48 => '有雾',
      51 || 53 || 55 || 61 => '小雨',
      56 || 57 => '冻雨',
      63 => '中雨',
      65 || 66 || 67 => '大雨',
      71 || 73 || 75 || 77 || 85 || 86 => '降雪',
      80 || 81 || 82 => '阵雨',
      95 || 96 || 99 => '雷雨',
      _ => '多云',
    };
  }

  ({String todayWeather, String tomorrowWeather}) _cachedWeatherLabels() {
    if (!settings.widgetShowWeather) {
      return (todayWeather: '', tomorrowWeather: '');
    }
    final bool? globalEnabled = HotCache.instance.getSync<bool>(
      'weather',
      'enabled',
    );
    if (globalEnabled == false) {
      return (todayWeather: '', tomorrowWeather: '');
    }
    final String campus =
        HotCache.instance.getSync<String>('weather', 'campus') ?? 'main';
    final Object? raw = HotCache.instance.getSync<Object>(
      'weather',
      'snap_$campus',
    );
    if (raw is Map) {
      final num? temp = raw['currentTempC'] as num?;
      final num? code = raw['currentWeatherCode'] as num?;
      final String todayText = temp != null
          ? '${_wmoLabel(code?.toInt() ?? 0)} ${temp.round()}°'
          : '';
      String tmrText = '';
      final Object? daily = raw['daily'];
      if (daily is List && daily.length >= 2 && daily[1] is Map) {
        final Map<dynamic, dynamic> d1 = daily[1] as Map<dynamic, dynamic>;
        final num? tmax = d1['tempMaxC'] as num?;
        final num? dcode = d1['weatherCode'] as num?;
        if (tmax != null) {
          tmrText = '${_wmoLabel(dcode?.toInt() ?? 0)} ${tmax.round()}°';
        }
      }
      if (todayText.isNotEmpty) {
        return (todayWeather: todayText, tomorrowWeather: tmrText);
      }
    }
    return (todayWeather: '', tomorrowWeather: '');
  }

  @override
  Widget build(BuildContext context) {
    final _WidgetPreviewTheme wt = _WidgetPreviewTheme.resolve(
      context,
      settings,
      skinSpec: skinSpec,
    );
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime tomorrow = today.add(const Duration(days: 1));
    final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(today);
    final String weekLabel = sem.statusLabelAt(today);
    final String todayShort =
        '${today.month}月${today.day}日 ${_weekdays[today.weekday - 1]}';
    final String todayCompact = '今天 ${today.month}.${today.day}';
    final String tomorrowCompact = '明天 ${tomorrow.month}.${tomorrow.day}';
    final List<Color> pal = _activePalette;

    final List<_PreviewCourse> sampleToday = <_PreviewCourse>[
      (
        name: '高等数学 A',
        nodes: '1-2节',
        startTime: '08:00',
        timeRange: '08:00-09:35',
        room: 'A101',
        teacher: '张老师',
        bar: pal[0],
      ),
      (
        name: '大学英语',
        nodes: '3-4节',
        startTime: '09:55',
        timeRange: '09:55-11:30',
        room: 'C102',
        teacher: '李老师',
        bar: pal[1 % pal.length],
      ),
      (
        name: '机器视觉',
        nodes: '6-7节',
        startTime: '14:30',
        timeRange: '14:30-16:05',
        room: 'X512',
        teacher: '苏老师',
        bar: pal[3 % pal.length],
      ),
    ];
    final List<_PreviewCourse> sampleTomorrow = <_PreviewCourse>[
      (
        name: '数据结构',
        nodes: '1-2节',
        startTime: '08:00',
        timeRange: '08:00-09:35',
        room: 'X512',
        teacher: '王老师',
        bar: pal[2 % pal.length],
      ),
      (
        name: '线性代数',
        nodes: '6-7节',
        startTime: '14:30',
        timeRange: '14:30-16:05',
        room: '5J105',
        teacher: '赵老师',
        bar: pal[4 % pal.length],
      ),
    ];

    final List<ScheduledClass> realToday = controller.classesForDate(today);
    final List<ScheduledClass> realTomorrow = controller.classesForDate(
      tomorrow,
    );
    final List<ExamItem> allExams =
        controller.snapshot?.exams ?? const <ExamItem>[];
    final List<ExamItem> realTodayExams = allExams
        .where(
          (ExamItem e) =>
              e.date.year == today.year &&
              e.date.month == today.month &&
              e.date.day == today.day,
        )
        .toList(growable: false);
    final List<ExamItem> realTomorrowExams = allExams
        .where(
          (ExamItem e) =>
              e.date.year == tomorrow.year &&
              e.date.month == tomorrow.month &&
              e.date.day == tomorrow.day,
        )
        .toList(growable: false);
    final bool useReal =
        controller.snapshot != null &&
        (realToday.isNotEmpty ||
            realTomorrow.isNotEmpty ||
            realTodayExams.isNotEmpty ||
            realTomorrowExams.isNotEmpty);
    final List<_PreviewCourse> todayItems = useReal
        ? <_PreviewCourse>[
            ...realTodayExams.map(
              (ExamItem e) => (
                name: '[考] ${e.courseName}',
                nodes: '考试',
                startTime: e.timeRange.split(RegExp(r'[-~～—–]')).first.trim(),
                timeRange: e.timeRange,
                room: _compactRoom(e.room),
                teacher: e.seat.isEmpty ? '' : '${e.seat}号座',
                bar: wt.dangerFg,
              ),
            ),
            ...realToday.map(_fromScheduled),
          ]
        : sampleToday;
    final List<_PreviewCourse> tomorrowItems = useReal
        ? <_PreviewCourse>[
            ...realTomorrowExams.map(
              (ExamItem e) => (
                name: '[考] ${e.courseName}',
                nodes: '明日考',
                startTime: e.timeRange.split(RegExp(r'[-~～—–]')).first.trim(),
                timeRange: e.timeRange,
                room: _compactRoom(e.room),
                teacher: e.seat.isEmpty ? '' : '${e.seat}号座',
                bar: wt.dangerFg,
              ),
            ),
            ...realTomorrow.map(_fromScheduled),
          ]
        : sampleTomorrow;
    final ({String todayWeather, String tomorrowWeather}) weather =
        _cachedWeatherLabels();

    Widget surface(Widget child, {double? maxWidth}) {
      final Widget card = skinSpec.hasAnyVisual
          ? Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.10),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Stack(
                  children: <Widget>[
                    if (skinSpec.backgroundFile != null) ...<Widget>[
                      Positioned.fill(
                        child: Image.file(
                          skinSpec.backgroundFile!,
                          key: const ValueKey<String>('widget_preview_skin_bg'),
                          fit: BoxFit.cover,
                          cacheWidth: 480,
                          filterQuality: FilterQuality.medium,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                      Positioned.fill(
                        child: ColoredBox(
                          key: const ValueKey<String>(
                            'widget_preview_skin_scrim',
                          ),
                          color: wt.skinScrim,
                        ),
                      ),
                    ],
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: wt.surface,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: child,
                    ),
                    if (skinSpec.stickerFile != null)
                      Positioned(
                        right: 6,
                        bottom: 5,
                        child: IgnorePointer(
                          child: Image.file(
                            skinSpec.stickerFile!,
                            key: const ValueKey<String>(
                              'widget_preview_skin_sticker',
                            ),
                            width: 38,
                            height: 38,
                            fit: BoxFit.contain,
                            cacheWidth: 120,
                            filterQuality: FilterQuality.medium,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            )
          : Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: wt.surface,
                borderRadius: BorderRadius.circular(24),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.10),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: child,
            );
      if (maxWidth != null) {
        return ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: card,
        );
      }
      return card;
    }

    switch (sizeKey) {
      case '2x2':
        return surface(
          _build2x2(
            wt: wt,
            weekLabel: weekLabel,
            todayItems: todayItems,
            tomorrowItems: tomorrowItems,
            weatherText: weather.todayWeather,
          ),
          maxWidth: 190,
        );
      case '4x4':
        return surface(
          _build4x4(
            wt: wt,
            weekLabel: weekLabel,
            todayShort: todayShort,
            todayCompact: todayCompact,
            tomorrowCompact: tomorrowCompact,
            todayItems: todayItems,
            tomorrowItems: tomorrowItems,
            weather: weather,
          ),
        );
      case '4x6':
        return surface(
          _build4x6(
            wt: wt,
            weekLabel: weekLabel,
            today: today,
            sampleToday: sampleToday,
            sampleTomorrow: sampleTomorrow,
            weatherText: weather.todayWeather,
          ),
        );
      default:
        return surface(
          _build4x2(
            wt: wt,
            weekLabel: weekLabel,
            todayShort: todayShort,
            todayCompact: todayCompact,
            tomorrowCompact: tomorrowCompact,
            todayItems: todayItems,
            tomorrowItems: tomorrowItems,
            weather: weather,
          ),
        );
    }
  }

  Widget _buildHeader(
    _WidgetPreviewTheme wt, {
    required String leftText,
    String? remainBadge,
    String? weatherText,
  }) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            leftText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: wt.textSecondary,
            ),
          ),
        ),
        if (remainBadge != null && remainBadge.isNotEmpty) ...<Widget>[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: wt.accentSoft,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              remainBadge,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: wt.accent,
              ),
            ),
          ),
        ],
        if (weatherText != null && weatherText.isNotEmpty) ...<Widget>[
          const SizedBox(width: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: wt.tile,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              weatherText,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: wt.textSecondary,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _build2x2({
    required _WidgetPreviewTheme wt,
    required String weekLabel,
    required List<_PreviewCourse> todayItems,
    required List<_PreviewCourse> tomorrowItems,
    required String weatherText,
  }) {
    final List<_PreviewCourse> pool = todayItems.isNotEmpty
        ? todayItems
        : (settings.showTomorrowOnHome
              ? tomorrowItems
              : const <_PreviewCourse>[]);
    final _PreviewCourse? first = pool.isNotEmpty ? pool.first : null;
    final _PreviewCourse? second = pool.length >= 2 ? pool[1] : null;
    final String tempOnly = weatherText.isEmpty
        ? ''
        : weatherText.split(' ').last;

    if (settings.widgetCompactStyle == TimetableSettings.compactDualStack) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _buildHeader(
            wt,
            leftText: weekLabel,
            remainBadge: settings.widgetShowRemaining && pool.isNotEmpty
                ? '剩${pool.length}节'
                : null,
            weatherText: tempOnly,
          ),
          const SizedBox(height: 8),
          if (first == null)
            _emptyTile(wt, '今日已上完')
          else ...<Widget>[
            _timelineRow(wt, first, highlight: true),
            if (second != null) ...<Widget>[
              const SizedBox(height: 6),
              _timelineRow(wt, second),
            ],
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _buildHeader(
          wt,
          leftText: settings.widgetShowRemaining && pool.isNotEmpty
              ? '$weekLabel · 剩${pool.length}节'
              : weekLabel,
          weatherText: tempOnly,
        ),
        const SizedBox(height: 8),
        if (first == null)
          _emptyTile(wt, '今日已上完')
        else
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: wt.tile,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: wt.accent,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '● 上课中',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: wt.onAccent,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  first.startTime,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                    color: wt.accent,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  first.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: wt.textPrimary,
                  ),
                ),
                const SizedBox(height: 5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: wt.badgeBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    <String>[
                      if (settings.widgetShowRoom && first.room.isNotEmpty)
                        first.room,
                      if (settings.widgetShowNodes) first.nodes,
                    ].join(' · ').ifEmpty('教室待定'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: wt.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (second != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            '下节 ${second.startTime} ${second.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10, color: wt.textSecondary),
          ),
        ],
      ],
    );
  }

  Widget _build4x2({
    required _WidgetPreviewTheme wt,
    required String weekLabel,
    required String todayShort,
    required String todayCompact,
    required String tomorrowCompact,
    required List<_PreviewCourse> todayItems,
    required List<_PreviewCourse> tomorrowItems,
    required ({String todayWeather, String tomorrowWeather}) weather,
  }) {
    if (settings.widgetLayoutMode == TimetableSettings.layoutDualColumn) {
      final bool hasEarly8 =
          settings.widgetShowRemaining &&
          tomorrowItems.any((_PreviewCourse c) => c.startTime == '08:00');
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: _dualColumnPane(
                    wt: wt,
                    title: todayCompact,
                    badge: weather.todayWeather.isNotEmpty
                        ? weather.todayWeather
                        : (settings.widgetShowRemaining && todayItems.isNotEmpty
                              ? '剩${todayItems.length}节'
                              : ''),
                    highlight: true,
                    courses: todayItems.take(2).toList(growable: false),
                  ),
                ),
                VerticalDivider(width: 12, thickness: 1, color: wt.divider),
                Expanded(
                  child: _dualColumnPane(
                    wt: wt,
                    title: tomorrowCompact,
                    badge: hasEarly8
                        ? '早八'
                        : (weather.tomorrowWeather.isNotEmpty
                              ? weather.tomorrowWeather
                              : (settings.widgetShowRemaining &&
                                        tomorrowItems.isNotEmpty
                                    ? '${tomorrowItems.length}节'
                                    : '')),
                    highlight: false,
                    warnBadge: hasEarly8,
                    courses: tomorrowItems.take(2).toList(growable: false),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (settings.widgetLayoutMode == TimetableSettings.layoutAgendaList) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _buildHeader(
            wt,
            leftText: '$weekLabel · $todayShort',
            remainBadge: settings.widgetShowRemaining && todayItems.isNotEmpty
                ? '剩${todayItems.length}节'
                : null,
            weatherText: weather.todayWeather,
          ),
          const SizedBox(height: 8),
          if (todayItems.isEmpty)
            _emptyTile(wt, '今日无剩余课程')
          else
            for (int i = 0; i < todayItems.take(3).length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 5),
              _agendaRow(wt, todayItems[i], highlight: i == 0),
            ],
        ],
      );
    }

    // 默认：Stitch 4×2 焦点时间轴（左 46% 焦点大卡 + 右 54% 时间轴 + 明日早八预告）
    final _PreviewCourse? hero = todayItems.isNotEmpty ? todayItems.first : null;
    final List<_PreviewCourse> rest = todayItems.length > 1
        ? todayItems.skip(1).take(2).toList(growable: false)
        : const <_PreviewCourse>[];
    final _PreviewCourse? tmrFirst =
        (settings.showTomorrowOnHome && tomorrowItems.isNotEmpty)
        ? tomorrowItems.first
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _buildHeader(
          wt,
          leftText: '$weekLabel · $todayShort',
          remainBadge: settings.widgetShowRemaining && todayItems.isNotEmpty
              ? '剩${todayItems.length}节'
              : null,
          weatherText: weather.todayWeather,
        ),
        const SizedBox(height: 9),
        if (hero == null)
          _emptyTile(wt, '今日课程已全部结束')
        else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  flex: 46,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: wt.tile,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: wt.accent,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '● 上课中',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: wt.onAccent,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          hero.startTime,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            height: 1.0,
                            color: wt.accent,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          hero.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: wt.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: wt.badgeBg,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            <String>[
                              if (settings.widgetShowRoom &&
                                  hero.room.isNotEmpty)
                                hero.room,
                              if (settings.widgetShowNodes) hero.nodes,
                            ].join(' · ').ifEmpty('教室待定'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: wt.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 54,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      if (rest.isEmpty)
                        Expanded(child: _emptyTile(wt, '本节后今日无其他课'))
                      else
                        for (int i = 0; i < rest.length; i++) ...<Widget>[
                          if (i > 0) const SizedBox(height: 6),
                          _timelineRow(wt, rest[i], highlight: i == 0),
                        ],
                      if (tmrFirst != null) ...<Widget>[
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: tmrFirst.startTime == '08:00' &&
                                    settings.widgetShowRemaining
                                ? wt.warnBg
                                : wt.subTile,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            tmrFirst.startTime == '08:00' &&
                                    settings.widgetShowRemaining
                                ? '明日早八 · ${tmrFirst.startTime} ${tmrFirst.name}'
                                : '明日首节 · ${tmrFirst.startTime} ${tmrFirst.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: tmrFirst.startTime == '08:00' &&
                                      settings.widgetShowRemaining
                                  ? wt.warnFg
                                  : wt.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _build4x4({
    required _WidgetPreviewTheme wt,
    required String weekLabel,
    required String todayShort,
    required String todayCompact,
    required String tomorrowCompact,
    required List<_PreviewCourse> todayItems,
    required List<_PreviewCourse> tomorrowItems,
    required ({String todayWeather, String tomorrowWeather}) weather,
  }) {
    if (settings.widgetLayoutMode == TimetableSettings.layoutDualColumn) {
      final bool hasEarly8 =
          settings.widgetShowRemaining &&
          tomorrowItems.any((_PreviewCourse c) => c.startTime == '08:00');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _buildHeader(
            wt,
            leftText: '$weekLabel · 今明双栏',
            weatherText: weather.todayWeather,
          ),
          const SizedBox(height: 9),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: _dualColumnPane(
                    wt: wt,
                    title: todayCompact,
                    badge: settings.widgetShowRemaining && todayItems.isNotEmpty
                        ? '剩${todayItems.length}节'
                        : '',
                    highlight: true,
                    courses: todayItems.take(4).toList(growable: false),
                  ),
                ),
                VerticalDivider(width: 12, thickness: 1, color: wt.divider),
                Expanded(
                  child: _dualColumnPane(
                    wt: wt,
                    title: tomorrowCompact,
                    badge: hasEarly8
                        ? '早八'
                        : (settings.widgetShowRemaining &&
                                  tomorrowItems.isNotEmpty
                              ? '${tomorrowItems.length}节'
                              : ''),
                    highlight: false,
                    warnBadge: hasEarly8,
                    courses: tomorrowItems.take(4).toList(growable: false),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (settings.widgetLayoutMode == TimetableSettings.layoutAgendaList) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _buildHeader(
            wt,
            leftText: '$weekLabel · $todayShort',
            remainBadge: settings.widgetShowRemaining && todayItems.isNotEmpty
                ? '剩${todayItems.length}节'
                : null,
            weatherText: weather.todayWeather,
          ),
          const SizedBox(height: 9),
          for (int i = 0; i < todayItems.take(4).length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 6),
            _agendaRow(wt, todayItems[i], highlight: i == 0),
          ],
          if (settings.showTomorrowOnHome && tomorrowItems.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            _tomorrowFooter(wt, tomorrowItems),
          ],
        ],
      );
    }

    // 默认：4×4 焦点时间轴 Bento
    final _PreviewCourse? hero = todayItems.isNotEmpty ? todayItems.first : null;
    final List<_PreviewCourse> rest = todayItems.length > 1
        ? todayItems.skip(1).take(2).toList(growable: false)
        : const <_PreviewCourse>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _buildHeader(
          wt,
          leftText: '$weekLabel · $todayShort',
          remainBadge: settings.widgetShowRemaining && todayItems.isNotEmpty
              ? '剩${todayItems.length}节'
              : null,
          weatherText: weather.todayWeather,
        ),
        const SizedBox(height: 9),
        if (hero != null)
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: wt.accentSoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: <Widget>[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      hero.startTime,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        height: 1.0,
                        color: wt.accent,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      settings.widgetShowNodes ? hero.nodes : '当前焦点',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: wt.accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        hero.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: wt.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        <String>[
                          hero.timeRange,
                          if (settings.widgetShowRoom && hero.room.isNotEmpty)
                            hero.room,
                          if (settings.widgetShowTeacher &&
                              hero.teacher.isNotEmpty)
                            hero.teacher,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: wt.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (rest.isNotEmpty) ...<Widget>[
          const SizedBox(height: 7),
          for (int i = 0; i < rest.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 6),
            _agendaRow(wt, rest[i]),
          ],
        ],
        if (settings.showTomorrowOnHome && tomorrowItems.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          _tomorrowFooter(wt, tomorrowItems),
        ],
      ],
    );
  }

  Widget _build4x6({
    required _WidgetPreviewTheme wt,
    required String weekLabel,
    required DateTime today,
    required List<_PreviewCourse> sampleToday,
    required List<_PreviewCourse> sampleTomorrow,
    required String weatherText,
  }) {
    final DateTime weekMonday = today.subtract(
      Duration(days: today.weekday - 1),
    );
    final List<({String label, bool isToday, List<_PreviewCourse> items})>
    weekRows = <({String label, bool isToday, List<_PreviewCourse> items})>[
      for (int d = 1; d <= 5; d++)
        (
          label: _weekdays[d - 1],
          isToday: d == today.weekday,
          items: controller.snapshot != null
              ? <_PreviewCourse>[
                  for (final ExamItem ex in controller.snapshot!.exams)
                    if (ex.date.year ==
                            weekMonday.add(Duration(days: d - 1)).year &&
                        ex.date.month ==
                            weekMonday.add(Duration(days: d - 1)).month &&
                        ex.date.day ==
                            weekMonday.add(Duration(days: d - 1)).day)
                      (
                        name: '[考] ${ex.courseName}',
                        nodes: '考',
                        startTime:
                            ex.timeRange.split(RegExp(r'[-~～—–]')).first.trim(),
                        timeRange: ex.timeRange,
                        room: _compactRoom(ex.room),
                        teacher: '',
                        bar: wt.dangerFg,
                      ),
                  ...controller
                      .classesForDate(weekMonday.add(Duration(days: d - 1)))
                      .map(_fromScheduled),
                ]
              : (d == 1
                    ? sampleToday.take(2).toList()
                    : (d == 2
                          ? sampleTomorrow
                          : (d == 3
                                ? sampleToday.skip(1).toList()
                                : (d == 5
                                      ? sampleToday.take(2).toList()
                                      : const <_PreviewCourse>[])))),
        ),
    ];

    if (settings.widgetWeekStyle == TimetableSettings.weekColorGrid) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _buildHeader(
            wt,
            leftText: '$weekLabel · 彩色周网格',
            weatherText: weatherText,
          ),
          const SizedBox(height: 9),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (int i = 0; i < weekRows.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 5),
                Expanded(
                  child: Column(
                    children: <Widget>[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        decoration: BoxDecoration(
                          color: weekRows[i].isToday ? wt.accent : wt.tile,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          weekRows[i].label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: weekRows[i].isToday
                                ? wt.onAccent
                                : wt.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      if (weekRows[i].items.isEmpty)
                        Container(
                          width: double.infinity,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: wt.tile.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            '休',
                            style: TextStyle(
                              fontSize: 10,
                              color: wt.textSecondary,
                            ),
                          ),
                        )
                      else
                        for (final _PreviewCourse c in weekRows[i].items.take(3))
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 5),
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: c.bar.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  c.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: c.bar,
                                  ),
                                ),
                                if (settings.widgetShowRoom &&
                                    c.room.isNotEmpty)
                                  Text(
                                    c.room,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 8.5,
                                      color: wt.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _buildHeader(
          wt,
          leftText: '$weekLabel · 本周课表',
          weatherText: weatherText,
        ),
        const SizedBox(height: 8),
        for (int i = 0; i < weekRows.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: weekRows[i].isToday ? wt.accentSoft : wt.tile,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 34,
                  child: Column(
                    children: <Widget>[
                      Text(
                        weekRows[i].label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: weekRows[i].isToday
                              ? wt.accent
                              : wt.textPrimary,
                        ),
                      ),
                      if (settings.widgetShowRemaining &&
                          weekRows[i].items.isNotEmpty)
                        Text(
                          '${weekRows[i].items.length}节',
                          style: TextStyle(
                            fontSize: 9,
                            color: weekRows[i].isToday
                                ? wt.accent
                                : wt.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                Container(
                  width: 1,
                  height: 22,
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  color: wt.divider,
                ),
                Expanded(
                  child: weekRows[i].items.isEmpty
                      ? Text(
                          '无课安排',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: wt.textSecondary,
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
                                          borderRadius: BorderRadius.circular(
                                            99,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: Text(
                                          '${settings.widgetShowNodes ? '${c.nodes} ' : ''}${c.name}${settings.widgetShowRoom && c.room.isNotEmpty ? ' · ${c.room}' : ''}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: wt.textPrimary,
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
    );
  }

  Widget _dualColumnPane({
    required _WidgetPreviewTheme wt,
    required String title,
    required String badge,
    required bool highlight,
    bool warnBadge = false,
    required List<_PreviewCourse> courses,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: highlight ? wt.accent : wt.textPrimary,
                ),
              ),
            ),
            if (badge.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: warnBadge ? wt.warnBg : wt.tile,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: warnBadge ? FontWeight.w700 : FontWeight.w500,
                    color: warnBadge ? wt.warnFg : wt.textSecondary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (courses.isEmpty)
          _emptyTile(wt, '无课安排')
        else
          for (int i = 0; i < courses.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 5),
            _compactDualCard(wt, courses[i], highlight: highlight && i == 0),
          ],
      ],
    );
  }

  Widget _compactDualCard(
    _WidgetPreviewTheme wt,
    _PreviewCourse c, {
    bool highlight = false,
  }) {
    final String sub = <String>[
      c.startTime,
      if (settings.widgetShowRoom && c.room.isNotEmpty) c.room,
      if (settings.widgetShowNodes && c.room.isEmpty) c.nodes,
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: highlight ? wt.accentSoft : wt.tile,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 3,
            height: 24,
            decoration: BoxDecoration(
              color: highlight ? wt.accent : c.bar,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: wt.textPrimary,
                  ),
                ),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    color: highlight ? wt.accent : wt.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _timelineRow(
    _WidgetPreviewTheme wt,
    _PreviewCourse c, {
    bool highlight = false,
  }) {
    final String titleLine = settings.widgetShowRoom && c.room.isNotEmpty
        ? '${c.name} · ${c.room}'
        : c.name;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: wt.tile,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 3.5,
            height: 26,
            decoration: BoxDecoration(
              color: highlight ? wt.accent : c.bar,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  settings.widgetShowNodes
                      ? '${c.startTime} · ${c.nodes}'
                      : c.startTime,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: highlight ? wt.accent : wt.textSecondary,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  titleLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: wt.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _agendaRow(
    _WidgetPreviewTheme wt,
    _PreviewCourse c, {
    bool highlight = false,
  }) {
    final String sub = <String>[
      if (settings.widgetShowNodes) c.nodes,
      c.timeRange,
      if (settings.widgetShowRoom && c.room.isNotEmpty) c.room,
      if (settings.widgetShowTeacher && c.teacher.isNotEmpty) c.teacher,
    ].join(' · ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: highlight ? wt.accentSoft : wt.tile,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 3.5,
            height: 26,
            decoration: BoxDecoration(
              color: highlight ? wt.accent : c.bar,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: wt.textPrimary,
                  ),
                ),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: highlight ? wt.accent : wt.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tomorrowFooter(
    _WidgetPreviewTheme wt,
    List<_PreviewCourse> tomorrowItems,
  ) {
    final _PreviewCourse first = tomorrowItems.first;
    final bool early8 =
        settings.widgetShowRemaining && first.startTime == '08:00';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: early8 ? wt.warnBg : wt.subTile,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: <Widget>[
          Text(
            early8 ? '明日早八' : '明日预告',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: early8 ? wt.warnFg : wt.accent,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '共 ${tomorrowItems.length} 节 · ${first.startTime} ${first.name}${settings.widgetShowRoom && first.room.isNotEmpty ? ' · ${first.room}' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                color: early8 ? wt.warnFg : wt.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyTile(_WidgetPreviewTheme wt, String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      decoration: BoxDecoration(
        color: wt.tile,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, color: wt.textSecondary),
      ),
    );
  }
}

extension _StringIfEmptyExt on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
