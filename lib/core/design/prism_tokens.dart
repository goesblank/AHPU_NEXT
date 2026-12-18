import 'package:flutter/material.dart';

/// Prism 四级微染表面层级。
///
/// 浅色模式下由页面底色抬升至卡片白纸，再在卡片内嵌入微染块与深陷槽；
/// 深色模式下严格逐级提亮（`page < card < block < inset`），避免层级倒挂。
enum PrismSurfaceLevel {
  /// 页面画布底层。
  page,

  /// 一级内容卡片层。
  card,

  /// 卡片内部嵌套的二级信息块。
  block,

  /// 输入框、轨道或按下态的深陷层。
  inset,
}

/// Prism 连续超椭圆圆角规范（严格遵循外 26 − 内距 10 = 内 16 同心比例）。
abstract final class PrismRadius {
  static const double heroCard = 28;
  static const double card = 26;
  static const double sheet = 28;
  static const double listGroup = 24;
  static const double block = 16;
  static const double md = 14;
  static const double badge = 14;
  static const double sm = 10;
  static const double xs = 8;
  static const double full = 1000;
}

/// Prism 间距与留白规范。
abstract final class PrismSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;

  static const double pageHorizontal = 16;
  static const double cardPadding = 18;
  static const double blockPadding = 14;
  static const double cardGap = 12;
}

/// Prism 连续超椭圆形状构造工具。
abstract final class PrismShape {
  /// 构造指定半径的连续超椭圆边框。
  static RoundedSuperellipseBorder rounded(
    double radius, {
    BorderSide side = BorderSide.none,
  }) {
    return RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(radius),
      side: side,
    );
  }

  /// 一级卡片超椭圆形状。
  static RoundedSuperellipseBorder card({BorderSide side = BorderSide.none}) {
    return rounded(PrismRadius.card, side: side);
  }

  /// 二级嵌套块超椭圆形状。
  static RoundedSuperellipseBorder block({BorderSide side = BorderSide.none}) {
    return rounded(PrismRadius.block, side: side);
  }

  /// 顶部圆角底部弹层形状。
  static RoundedSuperellipseBorder sheetTop() {
    return const RoundedSuperellipseBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(PrismRadius.sheet),
      ),
    );
  }

  /// 胶囊形状。
  static RoundedSuperellipseBorder pill({BorderSide side = BorderSide.none}) {
    return rounded(PrismRadius.full, side: side);
  }
}

/// Prism 字体阶梯与等宽数字样式规范。
abstract final class PrismTypography {
  static const TextStyle display = TextStyle(
    fontSize: 40,
    fontWeight: FontWeight.w700,
    height: 1.12,
    letterSpacing: -0.8,
  );

  static const TextStyle largeTitle = TextStyle(
    fontSize: 32,
    fontWeight: FontWeight.w700,
    height: 1.18,
    letterSpacing: -0.6,
  );

  static const TextStyle pageTitle = TextStyle(
    fontSize: 24,
    fontWeight: FontWeight.w700,
    height: 1.24,
    letterSpacing: -0.4,
  );

  static const TextStyle title2 = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w700,
    height: 1.28,
    letterSpacing: -0.3,
  );

  static const TextStyle title3 = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1.32,
    letterSpacing: -0.2,
  );

  static const TextStyle headline = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w600,
    height: 1.35,
  );

  static const TextStyle body = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 1.45,
  );

  static const TextStyle subheadline = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.4,
  );

  static const TextStyle footnote = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.38,
  );

  static const TextStyle caption1 = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.35,
  );

  static const TextStyle caption2 = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w500,
    height: 1.3,
  );

  /// 仪表盘核心指标数字样式（等宽数字 + 紧凑字距）。
  static TextStyle metric(
    double fontSize, {
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
  }) {
    return TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: 1.12,
      letterSpacing: -0.02 * fontSize,
      color: color,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
  }
}
