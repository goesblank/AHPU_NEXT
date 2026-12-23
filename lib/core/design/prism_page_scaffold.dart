import 'package:flutter/material.dart';

import 'prism_palette.dart';
import 'prism_skin.dart';

/// AHPU Next 统一防覆盖皮肤页面脚手架。
///
/// 所有二级功能页与新增业务页应优先使用 [PrismPageScaffold] 替代裸 `Scaffold`：
/// - 自动挂载 [PrismSkinBackgroundLayer]，确保全屏皮肤壁纸与柔化蒙层完整透出；
/// - 当当前皮肤启用了页面背景时，自动将底层 `Scaffold.backgroundColor` 与 `AppBar` 设为透明，
///   杜绝新功能硬编码不透明底色把主题皮肤盖死；
/// - 未启用背景皮肤时自动回落至 `PrismPalette.of(context).surfacePage`，保持原生极简观感。
class PrismPageScaffold extends StatelessWidget {
  const PrismPageScaffold({
    super.key,
    required this.skinPage,
    this.appBar,
    this.body,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
    this.bottomNavigationBar,
    this.bottomSheet,
    this.drawer,
    this.endDrawer,
    this.backgroundColor,
    this.resizeToAvoidBottomInset,
    this.extendBody = false,
    this.extendBodyBehindAppBar = false,
  });

  final PrismSkinPage skinPage;
  final PreferredSizeWidget? appBar;
  final Widget? body;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;
  final Widget? bottomNavigationBar;
  final Widget? bottomSheet;
  final Widget? drawer;
  final Widget? endDrawer;

  /// 仅在未启用全屏皮肤壁纸时作为回落背景色使用。
  final Color? backgroundColor;
  final bool? resizeToAvoidBottomInset;
  final bool extendBody;
  final bool extendBodyBehindAppBar;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final PrismThemeSkin skin = PrismThemeSkin.of(context);
    final bool hasBg = skin.hasActiveBackground(context, skinPage);
    final ThemeData baseTheme = Theme.of(context);

    Widget scaffold = Scaffold(
      backgroundColor: hasBg
          ? Colors.transparent
          : (backgroundColor ?? p.surfacePage),
      appBar: appBar,
      body: body,
      floatingActionButton: floatingActionButton,
      floatingActionButtonLocation: floatingActionButtonLocation,
      bottomNavigationBar: bottomNavigationBar,
      bottomSheet: bottomSheet,
      drawer: drawer,
      endDrawer: endDrawer,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      extendBody: extendBody,
      extendBodyBehindAppBar: extendBodyBehindAppBar,
    );

    if (hasBg && appBar != null) {
      scaffold = Theme(
        data: baseTheme.copyWith(
          appBarTheme: baseTheme.appBarTheme.copyWith(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
          ),
        ),
        child: scaffold,
      );
    }

    return ColoredBox(
      color: backgroundColor ?? p.surfacePage,
      child: PrismSkinBackgroundLayer(
        page: skinPage,
        child: scaffold,
      ),
    );
  }
}
