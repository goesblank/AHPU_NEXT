import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../core/design/prism.dart';

/// 顶层导航 Tab 元数据。
@immutable
class ShellTabDestination {
  const ShellTabDestination({
    this.id = '',
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String id;
  final String label;
  final IconData icon;
  final IconData activeIcon;
}

/// AHPU Next 自适应主壳层。
///
/// - 窄屏（`< 840dp`）：默认采用 FlClash 风格悬浮胶囊导航坞（物理弹簧滑块），
///   也可在设置页一键切换回经典贴底导航栏；
/// - 宽屏（`>= 840dp`）：自动切换为左侧导航栏 + 居中最大宽度内容区；
/// - 切页采用 `220ms` 柔和淡入淡出并保持三分支滚动位置，完整支持 Android 预测性返回。
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.destinations,
    required this.pages,
    required this.useFloatingDock,
    this.initialIndex = 0,
  }) : assert(destinations.length == pages.length);

  final List<ShellTabDestination> destinations;
  final List<Widget> pages;
  final bool useFloatingDock;
  final int initialIndex;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.pages.length - 1);
  }

  void _selectTab(int next) {
    if (next == _index) return;
    Feedback.forTap(context);
    setState(() => _index = next);
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final bool reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final PrismSkinPage activeSkinPage = switch (
      widget.destinations[_index].id
    ) {
      'study' => PrismSkinPage.study,
      'profile' => PrismSkinPage.profile,
      _ => PrismSkinPage.home,
    };

    final Widget body = PrismSkinBackgroundLayer(
      page: activeSkinPage,
      child: Stack(
        children: <Widget>[
          for (int i = 0; i < widget.pages.length; i++)
            Positioned.fill(
              child: ExcludeSemantics(
                excluding: i != _index,
                child: IgnorePointer(
                  ignoring: i != _index,
                  // AnimatedOpacity 必须位于 TickerMode 之外，否则切走瞬间 Ticker 被冻结在 opacity=1.0 导致多页重叠
                  child: AnimatedOpacity(
                    opacity: i == _index ? 1.0 : 0.0,
                    duration: reduceMotion
                        ? Duration.zero
                        : PrismDurations.tabFade,
                    curve: Curves.easeInOut,
                    child: TickerMode(
                      enabled: i == _index,
                      child: widget.pages[i],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    return PopScope(
      // 在首页时交给系统预测性返回自然退出；在学习/我的页时先回到首页
      canPop: _index == 0,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop && _index != 0) {
          setState(() => _index = 0);
        }
      },
      child: wide
          ? Scaffold(
              body: Row(
                children: <Widget>[
                  _WideNavigationRail(
                    destinations: widget.destinations,
                    selectedIndex: _index,
                    onSelect: _selectTab,
                  ),
                  VerticalDivider(width: 1, thickness: 1, color: p.divider),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 920),
                        child: body,
                      ),
                    ),
                  ),
                ],
              ),
            )
          : Scaffold(
              extendBody: widget.useFloatingDock,
              body: body,
              bottomNavigationBar: widget.useFloatingDock
                  ? _PrismFloatingDock(
                      destinations: widget.destinations,
                      selectedIndex: _index,
                      onSelect: _selectTab,
                    )
                  : _ClassicBottomBar(
                      destinations: widget.destinations,
                      selectedIndex: _index,
                      onSelect: _selectTab,
                    ),
            ),
    );
  }
}

/// FlClash 标杆悬浮胶囊导航坞（物理弹簧选中滑块 + 空心裁剪柔影）。
class _PrismFloatingDock extends StatefulWidget {
  const _PrismFloatingDock({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<ShellTabDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  State<_PrismFloatingDock> createState() => _PrismFloatingDockState();
}

class _PrismFloatingDockState extends State<_PrismFloatingDock>
    with SingleTickerProviderStateMixin {
  static const SpringDescription _dockSpring = SpringDescription(
    mass: 1.0,
    stiffness: 240.25,
    damping: 26.35,
  );

  late final AnimationController _pos;

  @override
  void initState() {
    super.initState();
    _pos = AnimationController.unbounded(
      vsync: this,
      value: widget.selectedIndex.toDouble(),
    );
  }

  @override
  void didUpdateWidget(covariant _PrismFloatingDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      final bool reduceMotion =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (reduceMotion) {
        _pos.value = widget.selectedIndex.toDouble();
      } else {
        _pos.animateWith(
          SpringSimulation(
            _dockSpring,
            _pos.value,
            widget.selectedIndex.toDouble(),
            0.0,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final int count = widget.destinations.length;

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const <double>[0.0, 0.45, 1.0],
          colors: <Color>[
            p.surfacePage.withValues(alpha: 0.0),
            p.surfacePage.withValues(alpha: 0.88),
            p.surfacePage,
          ],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: Center(
            heightFactor: 1.0,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: PrismHollowShadow(
                radius: PrismRadius.full,
                layers: PrismShadows.floatingDock(p),
                child: Container(
                  height: 64,
                  padding: const EdgeInsets.all(5),
                  decoration: ShapeDecoration(
                    color: p.floatingDock.withValues(
                      alpha: p.isDark ? 0.96 : 0.98,
                    ),
                    shape: PrismShape.pill(
                      side: p.isDark
                          ? BorderSide(color: p.hairline, width: 0.8)
                          : BorderSide.none,
                    ),
                  ),
                  child: LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints constraints) {
                      final double itemW = constraints.maxWidth / count;
                      final PrismDockEarStyle earStyle = PrismThemeSkin.of(
                        context,
                      ).dockEarStyle;
                      return Stack(
                        clipBehavior: Clip.none,
                        children: <Widget>[
                          AnimatedBuilder(
                            animation: _pos,
                            builder: (BuildContext context, Widget? _) {
                              final double left = (_pos.value * itemW).clamp(
                                0.0,
                                math.max(0.0, constraints.maxWidth - itemW),
                              );
                              return Positioned(
                                left: left,
                                top: 0,
                                bottom: 0,
                                width: itemW,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: <Widget>[
                                    Positioned.fill(
                                      child: DecoratedBox(
                                        decoration: ShapeDecoration(
                                          color: p.dockIndicator,
                                          shape: PrismShape.pill(),
                                        ),
                                      ),
                                    ),
                                    if (earStyle != PrismDockEarStyle.none)
                                      Positioned(
                                        top: earStyle == PrismDockEarStyle.bunny
                                            ? -18
                                            : -11,
                                        left: 0,
                                        right: 0,
                                        height:
                                            earStyle == PrismDockEarStyle.bunny
                                            ? 22
                                            : 15,
                                        child: IgnorePointer(
                                          child: CustomPaint(
                                            painter: _DockEarAccentPainter(
                                              style: earStyle,
                                              fillColor: p.dockIndicator,
                                              accentColor: p.accent,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                          Row(
                            children: <Widget>[
                              for (int i = 0; i < count; i++)
                                Expanded(
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => widget.onSelect(i),
                                    child: AnimatedBuilder(
                                      animation: _pos,
                                      builder: (BuildContext context, Widget? _) {
                                        final double dist =
                                            (_pos.value - i).abs().clamp(0.0, 1.0);
                                        final bool active = dist < 0.5;
                                        final Color fg = Color.lerp(
                                          p.accent,
                                          p.textSecondary,
                                          dist,
                                        )!;
                                        final ShellTabDestination d =
                                            widget.destinations[i];
                                        return Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: <Widget>[
                                            PrismThemeSkin.of(context)
                                                    .buildNavIcon(
                                                      context,
                                                      d.id,
                                                      active: active,
                                                      fallbackColor: fg,
                                                    ) ??
                                                Icon(
                                                  active ? d.activeIcon : d.icon,
                                                  size: 22,
                                                  color: fg,
                                                ),
                                            const SizedBox(height: 2),
                                            Text(
                                              d.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: PrismTypography.caption2
                                                  .copyWith(
                                                    color: fg,
                                                    fontWeight: active
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                  ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 经典贴底导航栏（供用户在设置中自由切换）。
class _ClassicBottomBar extends StatelessWidget {
  const _ClassicBottomBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<ShellTabDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.surfaceCard,
        border: Border(top: BorderSide(color: p.divider)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: <Widget>[
              for (int i = 0; i < destinations.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelect(i),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        PrismThemeSkin.of(context).buildNavIcon(
                              context,
                              destinations[i].id,
                              active: i == selectedIndex,
                              fallbackColor: i == selectedIndex
                                  ? p.accent
                                  : p.textSecondary,
                            ) ??
                            Icon(
                              i == selectedIndex
                                  ? destinations[i].activeIcon
                                  : destinations[i].icon,
                              size: 22,
                              color: i == selectedIndex
                                  ? p.accent
                                  : p.textSecondary,
                            ),
                        const SizedBox(height: 3),
                        Text(
                          destinations[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTypography.caption2.copyWith(
                            color:
                                i == selectedIndex ? p.accent : p.textSecondary,
                            fontWeight: i == selectedIndex
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 宽屏平板/桌面左侧导航轨道。
class _WideNavigationRail extends StatelessWidget {
  const _WideNavigationRail({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<ShellTabDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Container(
      width: 92,
      color: p.surfaceCard,
      child: SafeArea(
        right: false,
        child: Column(
          children: <Widget>[
            const SizedBox(height: 20),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset(
                'assets/icons/app_icon.png',
                width: 42,
                height: 42,
                errorBuilder: (_, _, _) => Icon(
                  Icons.school_rounded,
                  size: 32,
                  color: p.accent,
                ),
              ),
            ),
            const SizedBox(height: 24),
            for (int i = 0; i < destinations.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: PrismPressSurface(
                  radius: PrismRadius.md,
                  onTap: () => onSelect(i),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: ShapeDecoration(
                      color: i == selectedIndex
                          ? p.accentContainer
                          : Colors.transparent,
                      shape: PrismShape.rounded(PrismRadius.md),
                    ),
                    child: Column(
                      children: <Widget>[
                        PrismThemeSkin.of(context).buildNavIcon(
                              context,
                              destinations[i].id,
                              active: i == selectedIndex,
                              fallbackColor: i == selectedIndex
                                  ? p.onAccentContainer
                                  : p.textSecondary,
                            ) ??
                            Icon(
                              i == selectedIndex
                                  ? destinations[i].activeIcon
                                  : destinations[i].icon,
                              size: 22,
                              color: i == selectedIndex
                                  ? p.onAccentContainer
                                  : p.textSecondary,
                            ),
                        const SizedBox(height: 4),
                        Text(
                          destinations[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTypography.caption2.copyWith(
                            color: i == selectedIndex
                                ? p.onAccentContainer
                                : p.textSecondary,
                            fontWeight: i == selectedIndex
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 悬浮导航坞选中胶囊顶边角色耳廓轮廓绘制器（猫耳 / 圆耳 / 长兔耳）。
class _DockEarAccentPainter extends CustomPainter {
  const _DockEarAccentPainter({
    required this.style,
    required this.fillColor,
    required this.accentColor,
  });

  final PrismDockEarStyle style;
  final Color fillColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final double cx = size.width / 2;
    final Paint fill = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    final Paint inner = Paint()
      ..color = accentColor.withValues(alpha: 0.45)
      ..style = PaintingStyle.fill;

    switch (style) {
      case PrismDockEarStyle.none:
        return;
      case PrismDockEarStyle.cat:
        for (final int sign in const <int>[-1, 1]) {
          final double base = cx + sign * 22;
          final Path ear = Path()
            ..moveTo(base - sign * 11, size.height)
            ..quadraticBezierTo(
              base + sign * 2,
              1,
              base + sign * 10,
              size.height,
            )
            ..close();
          canvas.drawPath(ear, fill);
          final Path innerEar = Path()
            ..moveTo(base - sign * 6, size.height)
            ..quadraticBezierTo(
              base + sign * 1,
              5,
              base + sign * 5,
              size.height,
            )
            ..close();
          canvas.drawPath(innerEar, inner);
        }
      case PrismDockEarStyle.round:
        for (final int sign in const <int>[-1, 1]) {
          final Offset center = Offset(cx + sign * 22, size.height - 4);
          canvas.drawCircle(center, 9.5, fill);
          canvas.drawCircle(center, 5.0, inner);
        }
      case PrismDockEarStyle.bunny:
        for (final int sign in const <int>[-1, 1]) {
          final Rect outer = Rect.fromCenter(
            center: Offset(cx + sign * 16, size.height * 0.56),
            width: 11.5,
            height: size.height * 0.96,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(outer, const Radius.circular(6)),
            fill,
          );
          final Rect earIn = Rect.fromCenter(
            center: Offset(cx + sign * 16, size.height * 0.62),
            width: 5.5,
            height: size.height * 0.58,
          );
          canvas.drawRRect(
            RRect.fromRectAndRadius(earIn, const Radius.circular(3)),
            inner,
          );
        }
    }
  }

  @override
  bool shouldRepaint(covariant _DockEarAccentPainter oldDelegate) {
    return oldDelegate.style != style ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.accentColor != accentColor;
  }
}
