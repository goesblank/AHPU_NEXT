import 'package:flutter/material.dart';

import 'prism_palette.dart';
import 'prism_tokens.dart';

/// 单层阴影参数。
@immutable
class PrismShadowLayer {
  const PrismShadowLayer({
    required this.offset,
    required this.cssBlur,
    required this.color,
    this.spread = 0,
  });

  final Offset offset;

  /// CSS 等效模糊半径（绘制时转换为标准高斯 sigma）。
  final double cssBlur;

  final Color color;
  final double spread;

  /// 校准后的高斯模糊 sigma，避免 Flutter 默认模糊偏散。
  double get sigma {
    if (cssBlur <= 0) return 0;
    final double raw = (cssBlur / 2.0 - 0.5) / 0.57735;
    return raw > 0.25 ? raw : 0.25;
  }
}

/// 预设阴影层级。
abstract final class PrismShadows {
  /// 常规卡片柔影（对齐 FlClash：浅色极轻弥散影，深色依靠纯粹明度阶梯零黑影）。
  static List<PrismShadowLayer> card(PrismPalette p) {
    if (p.isDark) {
      return const <PrismShadowLayer>[];
    }
    return <PrismShadowLayer>[
      PrismShadowLayer(
        offset: const Offset(0, 4),
        cssBlur: 18,
        color: p.shadowColor.withValues(alpha: 0.045),
      ),
    ];
  }

  /// 悬浮圆钮与双联胶囊轻盈柔影。
  static List<PrismShadowLayer> floatingButton(PrismPalette p) {
    if (p.isDark) {
      return <PrismShadowLayer>[
        PrismShadowLayer(
          offset: const Offset(0, 4),
          cssBlur: 16,
          color: Colors.black.withValues(alpha: 0.30),
        ),
      ];
    }
    return <PrismShadowLayer>[
      PrismShadowLayer(
        offset: const Offset(0, 4),
        cssBlur: 16,
        color: p.shadowColor.withValues(alpha: 0.08),
      ),
    ];
  }

  /// 悬浮胶囊导航坞柔影。
  static List<PrismShadowLayer> floatingDock(PrismPalette p) {
    if (p.isDark) {
      return <PrismShadowLayer>[
        PrismShadowLayer(
          offset: const Offset(0, 8),
          cssBlur: 24,
          color: Colors.black.withValues(alpha: 0.38),
        ),
      ];
    }
    return <PrismShadowLayer>[
      PrismShadowLayer(
        offset: const Offset(0, 6),
        cssBlur: 22,
        color: p.shadowColor.withValues(alpha: 0.09),
      ),
    ];
  }
}

/// 空心裁剪超椭圆柔影容器。
///
/// 通过奇偶裁剪仅在卡片外圈绘制模糊阴影，避免在卡片内部产生 Impeller 过度绘制。
class PrismHollowShadow extends StatelessWidget {
  const PrismHollowShadow({
    super.key,
    required this.radius,
    required this.layers,
    required this.child,
  });

  final double radius;
  final List<PrismShadowLayer> layers;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (layers.isEmpty) return child;
    return CustomPaint(
      painter: _HollowSuperellipseShadowPainter(
        radius: radius,
        layers: layers,
      ),
      child: child,
    );
  }
}

class _HollowSuperellipseShadowPainter extends CustomPainter {
  const _HollowSuperellipseShadowPainter({
    required this.radius,
    required this.layers,
  });

  final double radius;
  final List<PrismShadowLayer> layers;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect bounds = Offset.zero & size;
    final RoundedSuperellipseBorder border = PrismShape.rounded(radius);
    final Path innerPath = border.getOuterPath(bounds);

    double maxPad = 0;
    for (final PrismShadowLayer layer in layers) {
      final double extent =
          layer.cssBlur * 1.5 +
          layer.spread.abs() +
          layer.offset.dx.abs() +
          layer.offset.dy.abs();
      if (extent > maxPad) maxPad = extent;
    }

    final Path hollowClip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(bounds.inflate(maxPad + 8))
      ..addPath(innerPath, Offset.zero);

    canvas.save();
    canvas.clipPath(hollowClip);

    for (final PrismShadowLayer layer in layers) {
      final Rect shadowRect = bounds.shift(layer.offset).inflate(layer.spread);
      final Path shadowPath = border.getOuterPath(shadowRect);
      final Paint paint = Paint()
        ..color = layer.color
        ..maskFilter = layer.sigma > 0
            ? MaskFilter.blur(BlurStyle.normal, layer.sigma)
            : null;
      canvas.drawPath(shadowPath, paint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_HollowSuperellipseShadowPainter oldDelegate) {
    return oldDelegate.radius != radius || oldDelegate.layers != layers;
  }
}
