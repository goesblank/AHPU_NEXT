import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';

import 'prism_palette.dart';
import 'prism_tokens.dart';

/// Prism 全局动效时长规范。
abstract final class PrismDurations {
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration tabFade = Duration(milliseconds: 220);
  static const Duration themeFade = Duration(milliseconds: 240);
  static const Duration medium = Duration(milliseconds: 300);
  static const Duration spring = Duration(milliseconds: 420);
  static const Duration pressRevealDelay = Duration(milliseconds: 140);
}

/// 基于真实物理阻尼弹簧的 Flutter 动画曲线。
///
/// 相比普通三次贝塞尔曲线，阻尼弹簧自带自然的启动加速度与微过冲收尾，
/// 并在 `t == 1.0` 时严格收敛至 `1.0`。
class PrismSpringCurve extends Curve {
  PrismSpringCurve({
    double mass = 1.0,
    double stiffness = 165.0,
    double dampingRatio = 0.8,
  }) : _simulation = SpringSimulation(
         SpringDescription.withDampingRatio(
           mass: mass,
           stiffness: stiffness,
           ratio: dampingRatio,
         ),
         0.0,
         1.0,
         0.0,
       );

  final SpringSimulation _simulation;

  @override
  double transformInternal(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    return _simulation.x(t);
  }
}

/// 预设物理动效曲线。
abstract final class PrismCurves {
  /// 水滴弹性曲线（对应卡片/弹层/开关微过冲）。
  static final Curve droplet = PrismSpringCurve(
    mass: 1.0,
    stiffness: 165.0,
    dampingRatio: 0.80,
  );

  /// 利落响应曲线（对应按钮/图标/指示器）。
  static final Curve snappy = PrismSpringCurve(
    mass: 1.0,
    stiffness: 280.0,
    dampingRatio: 0.86,
  );

  /// 温和无过冲曲线（对应面板展开与内容进场）。
  static final Curve gentle = PrismSpringCurve(
    mass: 1.0,
    stiffness: 120.0,
    dampingRatio: 0.94,
  );
}

/// 单帧 GPU 快照换肤容器。
///
/// 在明暗模式、种子色或色彩风格变化时，同步抓取切换前的整屏 `ui.Image` 快照并叠于顶层，
/// 让新主题在底层单帧切换完成，再将旧快照平滑淡出，彻底避免整棵组件树逐帧 `ThemeData.lerp` 掉帧。
class PrismThemeCrossFade extends StatefulWidget {
  const PrismThemeCrossFade({
    super.key,
    required this.themeKey,
    required this.child,
    this.duration = PrismDurations.themeFade,
  });

  /// 当该键值变化时触发平滑快照淡出。
  final Object themeKey;
  final Widget child;
  final Duration duration;

  @override
  State<PrismThemeCrossFade> createState() => _PrismThemeCrossFadeState();
}

class _PrismThemeCrossFadeState extends State<PrismThemeCrossFade>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _controller;
  ui.Image? _snapshot;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener(_handleStatus);
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      _disposeSnapshot();
    }
  }

  void _disposeSnapshot({bool rebuild = true}) {
    final ui.Image? old = _snapshot;
    if (old == null) return;
    _snapshot = null;
    if (rebuild && mounted) {
      setState(() {});
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      old.dispose();
    });
  }

  @override
  void didUpdateWidget(covariant PrismThemeCrossFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.themeKey != widget.themeKey) {
      _captureAndFade();
    }
  }

  void _captureAndFade() {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _disposeSnapshot(rebuild: false);
      return;
    }
    final RenderObject? renderObj =
        _boundaryKey.currentContext?.findRenderObject();
    if (renderObj is! RenderRepaintBoundary ||
        renderObj.debugNeedsPaint ||
        !renderObj.hasSize ||
        renderObj.size.isEmpty) {
      return;
    }
    try {
      final double dpr = View.maybeOf(context)?.devicePixelRatio ?? 1.0;
      final ui.Image captured = renderObj.toImageSync(
        pixelRatio: math.max(1.0, dpr),
      );
      final ui.Image? prev = _snapshot;
      _snapshot = captured;
      if (prev != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          prev.dispose();
        });
      }
      _controller.forward(from: 0.0);
    } catch (_) {
      // 测试环境或光栅化未就绪时静默退回即时切换
      _disposeSnapshot(rebuild: false);
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    final ui.Image? old = _snapshot;
    _snapshot = null;
    old?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui.Image? snap = _snapshot;
    // 始终保持固定 Stack 拓扑，确保 RepaintBoundary(key: _boundaryKey) 恒定处于 slot 0，
    // 彻底避免换肤首尾帧因 GlobalKey 重挂整棵 Navigator/GoRouter 子树导致 `_dependents.isEmpty` 红屏。
    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        RepaintBoundary(
          key: _boundaryKey,
          child: widget.child,
        ),
        if (snap != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (BuildContext context, Widget? _) {
                  final double opacity =
                      1.0 - Curves.easeOutCubic.transform(_controller.value);
                  if (opacity <= 0.001) return const SizedBox.shrink();
                  return Opacity(
                    opacity: opacity,
                    child: RawImage(
                      image: snap,
                      fit: BoxFit.fill,
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// 具备滚动防误触与物理微缩放的触感按压表面。
///
/// 位于可滚动容器内时自动施加 140ms 按下显影延迟，避免手指滑动列表时卡片闪烁；
/// 抬手时立即响应并平滑弹回。
class PrismPressSurface extends StatefulWidget {
  const PrismPressSurface({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius = PrismRadius.card,
    this.scaleDown = 0.982,
    this.enableFeedback = true,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;
  final double scaleDown;
  final bool enableFeedback;
  final String? semanticLabel;

  @override
  State<PrismPressSurface> createState() => _PrismPressSurfaceState();
}

class _PrismPressSurfaceState extends State<PrismPressSurface> {
  Timer? _delayTimer;
  bool _pressed = false;
  bool _pointerActive = false;

  bool get _interactive => widget.onTap != null || widget.onLongPress != null;

  void _setPressed(bool value) {
    if (_pressed == value || !mounted) return;
    setState(() => _pressed = value);
  }

  void _handleTapDown(TapDownDetails _) {
    if (!_interactive) return;
    _pointerActive = true;
    _delayTimer?.cancel();
    final bool inScrollable = Scrollable.maybeOf(context) != null;
    if (!inScrollable) {
      _setPressed(true);
      return;
    }
    _delayTimer = Timer(PrismDurations.pressRevealDelay, () {
      if (_pointerActive) {
        _setPressed(true);
      }
    });
  }

  void _handleTapCancel() {
    _pointerActive = false;
    _delayTimer?.cancel();
    _setPressed(false);
  }

  void _handleTapUp(TapUpDetails _) {
    _pointerActive = false;
    _delayTimer?.cancel();
    if (!_pressed && mounted) {
      // 快速轻点仍展示一瞬微反馈后自然弹回
      _setPressed(true);
      Future<void>.delayed(const Duration(milliseconds: 70), () {
        if (mounted) _setPressed(false);
      });
    } else {
      _setPressed(false);
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_interactive) return widget.child;

    final PrismPalette p = PrismPalette.of(context);
    final bool reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final Duration duration =
        reduceMotion ? Duration.zero : PrismDurations.fast;

    final Color overlay = _pressed
        ? (p.isDark
              ? Colors.white.withValues(alpha: 0.05)
              : Colors.black.withValues(alpha: 0.035))
        : Colors.transparent;

    Widget body = AnimatedScale(
      scale: (_pressed && !reduceMotion) ? widget.scaleDown : 1.0,
      duration: duration,
      curve: PrismCurves.snappy,
      child: Stack(
        fit: StackFit.passthrough,
        children: <Widget>[
          widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: duration,
                decoration: ShapeDecoration(
                  color: overlay,
                  shape: PrismShape.rounded(widget.radius),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    body = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _handleTapDown,
      onTapUp: _handleTapUp,
      onTapCancel: _handleTapCancel,
      onTap: () {
        if (widget.enableFeedback) {
          Feedback.forTap(context);
        }
        widget.onTap?.call();
      },
      onLongPress: widget.onLongPress,
      child: body,
    );

    if (widget.semanticLabel != null) {
      return Semantics(
        button: true,
        label: widget.semanticLabel,
        child: body,
      );
    }
    return body;
  }
}

/// 轻量列表条目平滑显隐动效容器（`SizeTransition + FadeTransition`）。
class PrismAnimatedEntry extends StatelessWidget {
  const PrismAnimatedEntry({
    super.key,
    required this.visible,
    required this.child,
    this.duration = PrismDurations.medium,
  });

  final bool visible;
  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final Duration d = reduceMotion ? Duration.zero : duration;
    return AnimatedSwitcher(
      duration: d,
      switchInCurve: PrismCurves.gentle,
      switchOutCurve: Curves.easeOutCubic,
      transitionBuilder: (Widget item, Animation<double> anim) {
        return FadeTransition(
          opacity: anim,
          child: SizeTransition(
            sizeFactor: anim,
            alignment: Alignment.topCenter,
            child: item,
          ),
        );
      },
      child: visible ? child : const SizedBox.shrink(),
    );
  }
}
