import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'prism_motion.dart';
import 'prism_palette.dart';
import 'prism_shadows.dart';
import 'prism_skin.dart';
import 'prism_tokens.dart';

/// Prism 一级超椭圆卡片。
///
/// 默认使用 `PrismSurfaceLevel.card`、`PrismRadius.card`（30dp）与空心裁剪柔影；
/// 若传入 [onTap] 或 [onLongPress]，自动包裹防误触弹性按压反馈。
class PrismCard extends StatelessWidget {
  const PrismCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(PrismSpacing.cardPadding),
    this.radius = PrismRadius.card,
    this.level = PrismSurfaceLevel.card,
    this.color,
    this.borderSide,
    this.elevated = true,
    this.isolateRepaint = false,
    this.topMascot,
    this.cornerSticker,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final PrismSurfaceLevel level;
  final Color? color;
  final BorderSide? borderSide;
  final bool elevated;
  final bool isolateRepaint;

  /// 可选趴在卡片顶边的角色挂件（由皮肤包 `heroCardMascot` 提供）。
  final Widget? topMascot;

  /// 可选卡片右下角角色小贴纸（由皮肤包 `cardStickers` 提供）。
  final Widget? cornerSticker;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final PrismThemeSkin skin = PrismThemeSkin.of(context);
    final bool isOutlined =
        level == PrismSurfaceLevel.card &&
        skin.surfaceStyle == PrismSurfaceStyle.outlined;
    final Color rawBg = color ?? p.surfaceFor(level);
    final Color bg =
        (color == null &&
                level == PrismSurfaceLevel.card &&
                skin.cardOpacity < 0.999)
            ? rawBg.withValues(alpha: skin.cardOpacity.clamp(0.45, 1.0))
            : rawBg;
    final BorderSide side =
        borderSide ??
        (isOutlined ? BorderSide(color: p.divider, width: 1.0) : BorderSide.none);

    Widget content = Padding(padding: padding, child: child);
    if (cornerSticker != null) {
      content = Stack(
        children: <Widget>[
          content,
          Positioned(
            right: 8,
            bottom: 6,
            child: IgnorePointer(child: cornerSticker!),
          ),
        ],
      );
    }

    Widget surface = DecoratedBox(
      decoration: ShapeDecoration(
        color: bg,
        shape: PrismShape.rounded(radius, side: side),
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: PrismShape.rounded(radius)),
        child: Material(type: MaterialType.transparency, child: content),
      ),
    );

    if (elevated && !isOutlined) {
      surface = PrismHollowShadow(
        radius: radius,
        layers: PrismShadows.card(p),
        child: surface,
      );
    }

    if (onTap != null || onLongPress != null) {
      surface = PrismPressSurface(
        radius: radius,
        onTap: onTap,
        onLongPress: onLongPress,
        semanticLabel: semanticLabel,
        child: surface,
      );
    }

    if (topMascot != null) {
      surface = Padding(
        padding: const EdgeInsets.only(top: 34),
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            surface,
            Positioned(
              top: -42,
              left: 0,
              right: 0,
              child: IgnorePointer(child: Center(child: topMascot!)),
            ),
          ],
        ),
      );
    }

    if (isolateRepaint) {
      return RepaintBoundary(child: surface);
    }
    return surface;
  }
}

/// 卡片内嵌套的二级微染超椭圆信息块（默认撑满父宽，防止空态半宽塌陷）。
class PrismBlock extends StatelessWidget {
  const PrismBlock({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(PrismSpacing.blockPadding),
    this.radius = PrismRadius.block,
    this.color,
    this.width = double.infinity,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final double? width;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget card = PrismCard(
      padding: padding,
      radius: radius,
      level: PrismSurfaceLevel.block,
      color: color,
      elevated: false,
      onTap: onTap,
      child: child,
    );
    if (width == null) return card;
    return SizedBox(width: width, child: card);
  }
}

/// 分段器单项数据。
@immutable
class PrismSegmentItem<T> {
  const PrismSegmentItem({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// 支持点按与水平拖拽的物理弹簧分段控制器。
///
/// 滑块遵循阻尼弹簧物理方程（`k = 240.25, c = 26.35`），拖动时伴随微抬起反馈，
/// 松手按速度惯性吸附至最近分格。
class PrismSegmentedControl<T> extends StatefulWidget {
  const PrismSegmentedControl({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.height = 42,
    this.padding = const EdgeInsets.all(4),
    this.radius = PrismRadius.full,
  }) : assert(items.length >= 2, '分段器至少需要 2 个选项');

  final List<PrismSegmentItem<T>> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final double height;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  State<PrismSegmentedControl<T>> createState() =>
      _PrismSegmentedControlState<T>();
}

class _PrismSegmentedControlState<T> extends State<PrismSegmentedControl<T>>
    with SingleTickerProviderStateMixin {
  static const SpringDescription _thumbSpring = SpringDescription(
    mass: 1.0,
    stiffness: 240.25,
    damping: 26.35,
  );

  late final AnimationController _posController;
  bool _dragging = false;

  int get _selectedIndex {
    final int idx = widget.items.indexWhere(
      (PrismSegmentItem<T> e) => e.value == widget.selected,
    );
    return idx < 0 ? 0 : idx;
  }

  @override
  void initState() {
    super.initState();
    _posController = AnimationController.unbounded(
      vsync: this,
      value: _selectedIndex.toDouble(),
    );
  }

  @override
  void didUpdateWidget(covariant PrismSegmentedControl<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final int target = _selectedIndex;
    final double maxIndex = (widget.items.length - 1).toDouble();
    if (_posController.value > maxIndex) {
      _posController.value = maxIndex;
    }
    if (!_dragging && oldWidget.selected != widget.selected) {
      _animateTo(target.toDouble(), velocity: 0.0);
    }
  }

  void _animateTo(double target, {double velocity = 0.0}) {
    final bool reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _posController.value = target;
      return;
    }
    final SpringSimulation sim = SpringSimulation(
      _thumbSpring,
      _posController.value,
      target,
      velocity,
    );
    _posController.animateWith(sim);
  }

  void _selectIndex(int index, {double velocity = 0.0}) {
    final int clamped = index.clamp(0, widget.items.length - 1);
    _animateTo(clamped.toDouble(), velocity: velocity);
    final T next = widget.items[clamped].value;
    if (next != widget.selected) {
      widget.onChanged(next);
    }
  }

  @override
  void dispose() {
    _posController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final int count = widget.items.length;

    return Container(
      height: widget.height,
      padding: widget.padding,
      decoration: ShapeDecoration(
        color: p.surfaceInset,
        shape: PrismShape.rounded(
          widget.radius,
          side: BorderSide(color: p.hairline),
        ),
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double segWidth = constraints.maxWidth / count;
          final double thumbRadius =
              widget.radius >= PrismRadius.full ? PrismRadius.full : widget.radius - 3;

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) {
              _posController.stop();
              setState(() => _dragging = true);
            },
            onHorizontalDragUpdate: (DragUpdateDetails details) {
              if (segWidth <= 0) return;
              final double next = (_posController.value + details.delta.dx / segWidth)
                  .clamp(0.0, (count - 1).toDouble());
              _posController.value = next;
            },
            onHorizontalDragEnd: (DragEndDetails details) {
              setState(() => _dragging = false);
              final double vx =
                  segWidth > 0 ? details.velocity.pixelsPerSecond.dx / segWidth : 0.0;
              final double projected = _posController.value + vx * 0.08;
              final int target = projected.round().clamp(0, count - 1);
              _selectIndex(target, velocity: vx.clamp(-12.0, 12.0));
            },
            onHorizontalDragCancel: () {
              setState(() => _dragging = false);
              _animateTo(_selectedIndex.toDouble());
            },
            child: Stack(
              children: <Widget>[
                AnimatedBuilder(
                  animation: _posController,
                  builder: (BuildContext context, Widget? _) {
                    final double left = (_posController.value * segWidth).clamp(
                      0.0,
                      math.max(0.0, constraints.maxWidth - segWidth),
                    );
                    return Positioned(
                      left: left,
                      top: 0,
                      bottom: 0,
                      width: segWidth,
                      child: AnimatedScale(
                        scale: _dragging ? 1.03 : 1.0,
                        duration: PrismDurations.fast,
                        curve: PrismCurves.snappy,
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            color: p.surfaceCard,
                            shape: PrismShape.rounded(
                              thumbRadius,
                              side: BorderSide(color: p.hairline),
                            ),
                            shadows: <BoxShadow>[
                              BoxShadow(
                                color: p.shadowColor.withValues(
                                  alpha: p.isDark ? 0.35 : 0.09,
                                ),
                                blurRadius: _dragging ? 12 : 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                        ),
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
                          onTap: () => _selectIndex(i),
                          child: Center(
                            child: AnimatedBuilder(
                              animation: _posController,
                              builder: (BuildContext context, Widget? _) {
                                final double dist =
                                    (_posController.value - i).abs().clamp(0.0, 1.0);
                                final Color labelColor = Color.lerp(
                                  p.textPrimary,
                                  p.textSecondary,
                                  dist,
                                )!;
                                final PrismSegmentItem<T> item = widget.items[i];
                                return Row(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    if (item.icon != null) ...<Widget>[
                                      Icon(
                                        item.icon,
                                        size: 16,
                                        color: labelColor,
                                      ),
                                      const SizedBox(width: 5),
                                    ],
                                    Flexible(
                                      child: Text(
                                        item.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PrismTypography.footnote.copyWith(
                                          color: labelColor,
                                          fontWeight: dist < 0.5
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 表现力波浪进度条（用于学期进度、学分修读等场景）。
///
/// 静态驻留时不启动无限 Ticker，确保零后台掉电且测试可瞬间稳定。
class PrismWavyProgress extends StatelessWidget {
  const PrismWavyProgress({
    super.key,
    required this.value,
    this.height = 10,
    this.amplitude = 2.0,
    this.wavelength = 24.0,
    this.strokeWidth = 4.0,
    this.color,
    this.trackColor,
  });

  /// 进度比例，范围 `0.0 ~ 1.0`。
  final double value;
  final double height;
  final double amplitude;
  final double wavelength;
  final double strokeWidth;
  final Color? color;
  final Color? trackColor;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final Widget? thumb = PrismThemeSkin.of(context).buildProgressThumb(context);
    final double clamped = value.clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: clamped),
      duration: PrismDurations.medium,
      curve: PrismCurves.gentle,
      builder: (BuildContext context, double animatedValue, Widget? _) {
        final Widget track = SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _WavyProgressPainter(
              progress: animatedValue,
              activeColor: color ?? p.accent,
              trackColor: trackColor ?? p.surfaceInset,
              amplitude: amplitude,
              wavelength: wavelength,
              strokeWidth: strokeWidth,
            ),
          ),
        );
        if (thumb == null) return track;
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints box) {
            final double pad = strokeWidth / 2;
            final double x =
                (pad +
                        math.max(0.0, box.maxWidth - strokeWidth) *
                            animatedValue -
                        11)
                    .clamp(0.0, math.max(0.0, box.maxWidth - 22));
            return Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.centerLeft,
              children: <Widget>[
                track,
                Positioned(left: x, child: thumb),
              ],
            );
          },
        );
      },
    );
  }
}

class _WavyProgressPainter extends CustomPainter {
  const _WavyProgressPainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
    required this.amplitude,
    required this.wavelength,
    required this.strokeWidth,
  });

  final double progress;
  final Color activeColor;
  final Color trackColor;
  final double amplitude;
  final double wavelength;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final double midY = size.height / 2;
    final double pad = strokeWidth / 2;
    final double usableWidth = math.max(0.0, size.width - strokeWidth);
    final double splitX = pad + usableWidth * progress;

    final Paint trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final double trackStart = progress > 0.01 ? math.min(size.width - pad, splitX + 5) : pad;
    if (trackStart < size.width - pad) {
      canvas.drawLine(
        Offset(trackStart, midY),
        Offset(size.width - pad, midY),
        trackPaint,
      );
    }

    // M3 Expressive 末端收尾圆点（Stop Indicator）
    if (progress < 0.97) {
      canvas.drawCircle(
        Offset(size.width - pad, midY),
        strokeWidth * 0.55,
        Paint()..color = activeColor,
      );
    }

    if (progress <= 0.001) return;

    final Paint activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final Path wave = Path();
    final double safeAmp = math.min(amplitude, math.max(0.0, midY - pad));
    const double step = 2.0;
    bool started = false;
    for (double x = pad; x <= splitX; x += step) {
      final double y = midY + math.sin((x - pad) / wavelength * 2 * math.pi) * safeAmp;
      if (!started) {
        wave.moveTo(x, y);
        started = true;
      } else {
        wave.lineTo(x, y);
      }
    }
    if (!started) {
      wave.moveTo(pad, midY);
    }
    final double endY =
        midY + math.sin((splitX - pad) / wavelength * 2 * math.pi) * safeAmp;
    wave.lineTo(splitX, endY);
    canvas.drawPath(wave, activePaint);
  }

  @override
  bool shouldRepaint(_WavyProgressPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor;
  }
}

/// 多段比例条单项数据。
@immutable
class PrismProportionSegment {
  const PrismProportionSegment({
    required this.value,
    required this.color,
    this.label,
  });

  final double value;
  final Color color;
  final String? label;
}

/// 多段分类比例进度条（用于五育学时、学分构成等分布展示）。
class PrismProportionBar extends StatelessWidget {
  const PrismProportionBar({
    super.key,
    required this.segments,
    this.height = 8,
    this.gap = 3,
  });

  final List<PrismProportionSegment> segments;
  final double height;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final List<PrismProportionSegment> active = segments
        .where((PrismProportionSegment s) => s.value > 0)
        .toList(growable: false);
    final double total = active.fold<double>(
      0.0,
      (double sum, PrismProportionSegment s) => sum + s.value,
    );
    if (total <= 0) {
      return Container(
        height: height,
        decoration: ShapeDecoration(
          color: p.surfaceInset,
          shape: PrismShape.pill(),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < active.length; i++) ...<Widget>[
            Expanded(
              flex: math.max(1, (active[i].value / total * 1000).round()),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: active[i].color,
                  shape: PrismShape.pill(),
                ),
                child: const SizedBox.expand(),
              ),
            ),
            if (i < active.length - 1) SizedBox(width: gap),
          ],
        ],
      ),
    );
  }
}

/// 柔光超椭圆图标徽章（用于首页 11 入口宫格、卡片标题与设置项图标）。
class PrismIconTile extends StatelessWidget {
  const PrismIconTile({
    super.key,
    required this.icon,
    required this.tint,
    this.size = 48,
    this.iconSize = 24,
    this.radius = PrismRadius.badge,
  });

  final IconData icon;
  final Color tint;
  final double size;
  final double iconSize;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final Color fill = Color.lerp(
      p.surfaceCard,
      tint,
      p.isDark ? 0.22 : 0.14,
    )!;
    final Color fg = p.isDark
        ? Color.lerp(tint, Colors.white, 0.25)!
        : Color.lerp(tint, Colors.black, 0.12)!;
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: fill,
        shape: PrismShape.rounded(
          radius,
          side: BorderSide(
            color: tint.withValues(alpha: p.isDark ? 0.26 : 0.16),
          ),
        ),
      ),
      child: Icon(icon, size: iconSize, color: fg),
    );
  }
}

/// 状态语义胶囊标签（支持圆点、图标与语义底色）。
class PrismStatusChip extends StatelessWidget {
  const PrismStatusChip({
    super.key,
    required this.label,
    this.backgroundColor,
    this.foregroundColor,
    this.dotColor,
    this.icon,
    this.onTap,
  });

  final String label;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? dotColor;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final Color bg = backgroundColor ?? p.accentContainer;
    final Color fg = foregroundColor ?? p.onAccentContainer;

    final Widget pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: ShapeDecoration(
        color: bg,
        shape: PrismShape.pill(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (dotColor != null) ...<Widget>[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          if (icon != null) ...<Widget>[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTypography.caption1.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return pill;
    return PrismPressSurface(
      radius: PrismRadius.full,
      onTap: onTap,
      child: pill,
    );
  }
}

/// 分组超椭圆设置/列表容器，自动在子项间插入内缩细分割线。
class PrismListGroup extends StatelessWidget {
  const PrismListGroup({
    super.key,
    required this.children,
    this.header,
    this.footer,
    this.radius = PrismRadius.listGroup,
  });

  final List<Widget> children;
  final String? header;
  final String? footer;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (header != null)
          Padding(
            padding: const EdgeInsets.only(left: 14, right: 14, bottom: 8),
            child: Text(
              header!,
              style: PrismTypography.caption1.copyWith(
                color: p.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        PrismCard(
          padding: EdgeInsets.zero,
          radius: radius,
          child: Column(
            children: <Widget>[
              for (int i = 0; i < children.length; i++) ...<Widget>[
                children[i],
                if (i < children.length - 1)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: 56,
                    endIndent: 16,
                    color: p.divider,
                  ),
              ],
            ],
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.only(left: 14, right: 14, top: 8),
            child: Text(
              footer!,
              style: PrismTypography.caption1.copyWith(color: p.textTertiary),
            ),
          ),
      ],
    );
  }
}

/// 分组列表项，支持前置极简线性图标或柔光徽章、副标题、尾部控件与触感按压。
class PrismListTile extends StatelessWidget {
  const PrismListTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leadingIcon,
    this.leadingTint,
    this.minimalIcon = false,
    this.leading,
    this.trailing,
    this.showChevron = true,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final IconData? leadingIcon;
  final Color? leadingTint;
  final bool minimalIcon;
  final Widget? leading;
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final Widget? leadingWidget = leading ??
        (leadingIcon != null
            ? (minimalIcon
                  ? SizedBox(
                      width: 28,
                      height: 28,
                      child: Icon(
                        leadingIcon!,
                        size: 21,
                        color: leadingTint ?? p.textSecondary,
                      ),
                    )
                  : PrismIconTile(
                      icon: leadingIcon!,
                      tint: leadingTint ?? p.accent,
                      size: 36,
                      iconSize: 18,
                      radius: PrismRadius.sm,
                    ))
            : null);

    final Widget row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: <Widget>[
          if (leadingWidget != null) ...<Widget>[
            leadingWidget,
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: PrismTypography.body.copyWith(
                    color: p.textPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: PrismTypography.footnote.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 10),
            trailing!,
          ] else if (showChevron && onTap != null) ...<Widget>[
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: p.textTertiary,
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return row;
    return PrismPressSurface(
      radius: PrismRadius.sm,
      scaleDown: 0.992,
      onTap: onTap,
      child: row,
    );
  }
}

/// 顶层大标题页头（对齐 FlClash 大字号留白与胶囊操作区）。
class PrismPageHeader extends StatelessWidget {
  const PrismPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const <Widget>[],
    this.skinPage,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final PrismSkinPage? skinPage;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final PrismThemeSkin skin = PrismThemeSkin.of(context);
    final Widget? deco = skinPage == null
        ? null
        : skin.buildHeaderDecoration(context, skinPage!);
    final String? greeting =
        skinPage == PrismSkinPage.home &&
            skin.headerGreeting != null &&
            skin.headerGreeting!.trim().isNotEmpty
        ? skin.headerGreeting!.trim()
        : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        PrismSpacing.pageHorizontal,
        PrismSpacing.sm,
        PrismSpacing.pageHorizontal,
        PrismSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTypography.pageTitle.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTypography.footnote.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (deco != null) ...<Widget>[
                deco,
                const SizedBox(width: 8),
              ],
              if (actions.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (int i = 0; i < actions.length; i++) ...<Widget>[
                      if (i > 0) const SizedBox(width: 8),
                      actions[i],
                    ],
                  ],
                ),
            ],
          ),
          if (greeting != null) ...<Widget>[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 4,
                ),
                decoration: ShapeDecoration(
                  color: p.surfaceCard.withValues(alpha: 0.9),
                  shape: PrismShape.pill(
                    side: BorderSide(
                      color: p.accent.withValues(alpha: 0.35),
                      width: 1.0,
                    ),
                  ),
                ),
                child: Text(
                  greeting,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.caption1.copyWith(
                    color: p.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 在底部弹层或对话框子树生命周期内安全托管临时资源（如 `TextEditingController`）。
///
/// 仅在路由退出动画彻底完成且子 `TextField` 卸载后才触发 [onDispose]，
/// 避免在 `showModalBottomSheet`/`showDialog` 返回瞬间提前 `dispose()` 导致红屏。
class PrismDisposableScope<T> extends StatefulWidget {
  const PrismDisposableScope({
    super.key,
    required this.create,
    required this.onDispose,
    required this.builder,
  });

  final T Function() create;
  final void Function(T value) onDispose;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<PrismDisposableScope<T>> createState() =>
      _PrismDisposableScopeState<T>();
}

class _PrismDisposableScopeState<T> extends State<PrismDisposableScope<T>> {
  late final T _value = widget.create();

  @override
  void dispose() {
    widget.onDispose(_value);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}

/// 统一弹出 Prism 超椭圆底部弹层。
Future<T?> showPrismSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  String? title,
  bool isScrollControlled = true,
}) {
  final PrismPalette p = PrismPalette.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    backgroundColor: p.surfaceCard,
    shape: PrismShape.sheetTop(),
    builder: (BuildContext sheetContext) {
      final PrismPalette sp = PrismPalette.of(sheetContext);
      return SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(top: 10, bottom: 12),
                  decoration: ShapeDecoration(
                    color: sp.divider,
                    shape: PrismShape.pill(),
                  ),
                ),
              ),
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Text(
                    title,
                    style: PrismTypography.title3.copyWith(
                      color: sp.textPrimary,
                    ),
                  ),
                ),
              Flexible(child: builder(sheetContext)),
            ],
          ),
        ),
      );
    },
  );
}

/// FlClash 标杆 42dp 纯白/炭灰悬浮圆形图标按钮。
class PrismFloatingIconButton extends StatelessWidget {
  const PrismFloatingIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.size = 42,
    this.iconSize = 20,
    this.loading = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;
  final double iconSize;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    Widget btn = PrismHollowShadow(
      radius: PrismRadius.full,
      layers: PrismShadows.floatingButton(p),
      child: Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(
          color: p.surfaceCard,
          shape: PrismShape.pill(
            side: p.isDark ? BorderSide(color: p.hairline) : BorderSide.none,
          ),
        ),
        child: Center(
          child: loading
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: p.accent,
                  ),
                )
              : Icon(
                  icon,
                  size: iconSize,
                  color: onTap == null ? p.textTertiary : p.textPrimary,
                ),
        ),
      ),
    );
    if (onTap != null && !loading) {
      btn = PrismPressSurface(
        radius: PrismRadius.full,
        onTap: onTap,
        semanticLabel: tooltip,
        child: btn,
      );
    }
    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

/// FlClash 标杆双联悬浮胶囊操作组（2 个关联动作合并为 1 枚轻盈胶囊，消除顶栏拥挤）。
class PrismPairedPillActions extends StatelessWidget {
  const PrismPairedPillActions({
    super.key,
    required this.firstIcon,
    required this.onFirstTap,
    required this.secondIcon,
    required this.onSecondTap,
    this.firstTooltip,
    this.secondTooltip,
    this.secondLoading = false,
  });

  final IconData firstIcon;
  final VoidCallback? onFirstTap;
  final IconData secondIcon;
  final VoidCallback? onSecondTap;
  final String? firstTooltip;
  final String? secondTooltip;
  final bool secondLoading;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismHollowShadow(
      radius: PrismRadius.full,
      layers: PrismShadows.floatingButton(p),
      child: Container(
        height: 40,
        decoration: ShapeDecoration(
          color: p.surfaceCard,
          shape: PrismShape.pill(
            side: p.isDark ? BorderSide(color: p.hairline) : BorderSide.none,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _PillActionHalf(
              icon: firstIcon,
              onTap: onFirstTap,
              tooltip: firstTooltip,
            ),
            Container(width: 1, height: 18, color: p.divider),
            _PillActionHalf(
              icon: secondIcon,
              onTap: secondLoading ? null : onSecondTap,
              tooltip: secondTooltip,
              loading: secondLoading,
            ),
          ],
        ),
      ),
    );
  }
}

class _PillActionHalf extends StatelessWidget {
  const _PillActionHalf({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.loading = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final Widget inner = SizedBox(
      width: 40,
      height: 40,
      child: Center(
        child: loading
            ? SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: p.accent,
                ),
              )
            : Icon(
                icon,
                size: 19,
                color: onTap == null ? p.textTertiary : p.textPrimary,
              ),
      ),
    );
    final Widget clickable = onTap == null
        ? inner
        : PrismPressSurface(
            radius: PrismRadius.full,
            onTap: onTap,
            semanticLabel: tooltip,
            child: inner,
          );
    return tooltip != null
        ? Tooltip(message: tooltip!, child: clickable)
        : clickable;
  }
}

/// 顶部状态栏安全区渐隐护垫（滚动时柔化过渡，杜绝大标题穿入状态栏被生硬削半）。
class PrismTopFadeScrim extends StatelessWidget {
  const PrismTopFadeScrim({super.key, this.extraHeight = 16});

  final double extraHeight;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final double topInset = MediaQuery.paddingOf(context).top;
    return IgnorePointer(
      child: Container(
        height: topInset + extraHeight,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: <double>[
              0.0,
              topInset > 0 ? (topInset / (topInset + extraHeight)).clamp(0.4, 0.85) : 0.6,
              1.0,
            ],
            colors: <Color>[
              p.surfacePage,
              p.surfacePage.withValues(alpha: 0.92),
              p.surfacePage.withValues(alpha: 0.0),
            ],
          ),
        ),
      ),
    );
  }
}

/// M3 Expressive 形状变形分段控制器（对齐 FlClash：选中舒展为全胶囊实心主色，未选中为 14dp 圆角中性块）。
class PrismMorphingSegmentedControl<T> extends StatelessWidget {
  const PrismMorphingSegmentedControl({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.height = 40,
    this.gap = 6,
    this.unselectedColor,
  });

  final List<PrismSegmentItem<T>> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final double height;
  final double gap;
  final Color? unselectedColor;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final Color idleBg = unselectedColor ?? p.surfaceBlock;
    return SizedBox(
      height: height,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < items.length; i++) ...<Widget>[
            if (i > 0) SizedBox(width: gap),
            Expanded(
              child: _MorphingSegmentChip<T>(
                item: items[i],
                selected: items[i].value == selected,
                idleBg: idleBg,
                onTap: () => onChanged(items[i].value),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MorphingSegmentChip<T> extends StatelessWidget {
  const _MorphingSegmentChip({
    required this.item,
    required this.selected,
    required this.idleBg,
    required this.onTap,
  });

  final PrismSegmentItem<T> item;
  final bool selected;
  final Color idleBg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final double radius = selected ? PrismRadius.full : PrismRadius.md;
    final Color fg = selected ? p.onAccent : p.textSecondary;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: PrismDurations.fast,
        curve: PrismCurves.snappy,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: ShapeDecoration(
          color: selected ? p.accent : idleBg,
          shape: PrismShape.rounded(radius),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (item.icon != null) ...<Widget>[
              Icon(item.icon, size: 16, color: fg),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PrismTypography.footnote.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 带右侧柔和渐隐过渡的横向滚动容器（防止横向学期胶囊在右边缘生硬硬切半个字）。
class PrismFadeEdgeScroll extends StatelessWidget {
  const PrismFadeEdgeScroll({
    super.key,
    required this.child,
    this.controller,
    this.physics,
    this.padding = const EdgeInsets.only(right: 20),
  });

  final Widget child;
  final ScrollController? controller;
  final ScrollPhysics? physics;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (Rect bounds) => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        stops: <double>[0.0, 0.90, 1.0],
        colors: <Color>[Colors.white, Colors.white, Colors.transparent],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: SingleChildScrollView(
        controller: controller,
        physics: physics,
        scrollDirection: Axis.horizontal,
        padding: padding,
        child: child,
      ),
    );
  }
}
