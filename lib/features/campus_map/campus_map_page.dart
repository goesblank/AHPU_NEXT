import 'package:flutter/material.dart';

import '../../core/design/prism.dart';
import 'campus_map_data.dart';

/// 双校区离线高清手绘校园地图页。
///
/// 仅保留纯净手绘底图与双校区切换，支持双指无级缩放、自由拖拽与双击快速缩放/复位。
class CampusMapPage extends StatefulWidget {
  const CampusMapPage({super.key});

  @override
  State<CampusMapPage> createState() => _CampusMapPageState();
}

class _CampusMapPageState extends State<CampusMapPage> {
  final TransformationController _transform = TransformationController();
  String _campusId = IllustratedCampusSpec.main.campusId;
  Offset? _lastDoubleTapLocal;
  Size _viewportSize = Size.zero;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _switchCampus(String nextId) {
    if (_campusId == nextId) return;
    setState(() {
      _campusId = nextId;
      _transform.value = Matrix4.identity();
    });
  }

  void _resetView() {
    setState(() {
      _transform.value = Matrix4.identity();
    });
  }

  void _handleDoubleTap() {
    final double currentScale = _transform.value.getMaxScaleOnAxis();
    if (currentScale > 1.2) {
      _resetView();
      return;
    }
    const double targetScale = 2.6;
    final Offset tap = _lastDoubleTapLocal ?? Offset.zero;
    double dx = -tap.dx * (targetScale - 1);
    double dy = -tap.dy * (targetScale - 1);
    if (_viewportSize.width > 0 && _viewportSize.height > 0) {
      final double minDx = -_viewportSize.width * (targetScale - 1);
      final double minDy = -_viewportSize.height * (targetScale - 1);
      dx = dx.clamp(minDx, 0.0);
      dy = dy.clamp(minDy, 0.0);
    }
    setState(() {
      _transform.value = Matrix4.translationValues(dx, dy, 0)
        ..multiply(Matrix4.diagonal3Values(targetScale, targetScale, 1));
    });
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final IllustratedCampusSpec spec = IllustratedCampusSpec.forCampus(
      _campusId,
    );

    return PrismPageScaffold(
      skinPage: PrismSkinPage.home,
      appBar: AppBar(
        title: const Text('校园地图'),
        actions: <Widget>[
          IconButton(
            tooltip: '重置视图',
            onPressed: _resetView,
            icon: const Icon(Icons.center_focus_strong_outlined),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: PrismSegmentedControl<String>(
              height: 38,
              selected: _campusId,
              onChanged: _switchCampus,
              items: const <PrismSegmentItem<String>>[
                PrismSegmentItem<String>(value: 'main', label: '校本部'),
                PrismSegmentItem<String>(value: 'iec', label: '国际工程师学院'),
              ],
            ),
          ),
          Expanded(
            child: GestureDetector(
              onDoubleTapDown: (TapDownDetails d) =>
                  _lastDoubleTapLocal = d.localPosition,
              onDoubleTap: _handleDoubleTap,
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints box) {
                  final double maxW = box.maxWidth;
                  final double maxH = box.maxHeight;
                  _viewportSize = Size(maxW, maxH);
                  final double containerRatio = maxH > 0 ? maxW / maxH : 1.0;
                  final double drawW;
                  final double drawH;
                  if (spec.aspectRatio >= containerRatio) {
                    drawW = maxW;
                    drawH = maxW / spec.aspectRatio;
                  } else {
                    drawH = maxH;
                    drawW = maxH * spec.aspectRatio;
                  }
                  return InteractiveViewer(
                    transformationController: _transform,
                    minScale: 0.85,
                    maxScale: 7.0,
                    boundaryMargin: const EdgeInsets.all(140),
                    child: Center(
                      child: Image.asset(
                        spec.assetPath,
                        width: drawW,
                        height: drawH,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.high,
                        color: p.isDark ? const Color(0xFFD2D7E0) : null,
                        colorBlendMode: p.isDark ? BlendMode.modulate : null,
                        errorBuilder: (_, _, _) => Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                Icons.map_outlined,
                                size: 42,
                                color: p.textTertiary,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '手绘地图资源暂不可用',
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
