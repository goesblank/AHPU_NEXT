import 'package:flutter/material.dart';

import '../../core/design/prism.dart';
import 'campus_map_data.dart';

enum _MapRenderMode { illustrated, vector }

/// 纯 Flutter 双校区离线校园地图（高清手绘导览 + GeoJSON 矢量图层 + 离线 A* 步行寻路）。
///
/// 彻底摆脱重型 MapLibre GL 依赖，冷开 < 100ms，缩放流畅零掉帧。
class CampusMapPage extends StatefulWidget {
  const CampusMapPage({super.key});

  @override
  State<CampusMapPage> createState() => _CampusMapPageState();
}

class _CampusMapPageState extends State<CampusMapPage> {
  final TransformationController _transform = TransformationController();
  final TextEditingController _searchCtrl = TextEditingController();

  CampusMapBundle? _bundle;
  List<VectorFeature> _vectors = const <VectorFeature>[];
  String _campusId = 'main';
  _MapRenderMode _mode = _MapRenderMode.illustrated;
  PlaceCategory? _category;
  String _query = '';
  CampusPlace? _selected;
  CampusPlace? _routeStart;
  ({List<GeoPoint> path, double distanceMeters})? _route;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  @override
  void dispose() {
    _transform.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    final CampusMapBundle bundle = await CampusMapBundle.load();
    if (!mounted) return;
    setState(() => _bundle = bundle);
    await _loadVectorsFor(_campusId);
  }

  Future<void> _loadVectorsFor(String campusId) async {
    final CampusMapBundle? b = _bundle;
    if (b == null) return;
    final CampusMeta meta = b.campuses.firstWhere(
      (CampusMeta c) => c.id == campusId,
      orElse: () => b.campuses.first,
    );
    final List<VectorFeature> features =
        await CampusMapBundle.loadVectorFeatures(meta.geoJsonAsset);
    if (!mounted || _campusId != campusId) return;
    setState(() => _vectors = features);
  }

  void _switchCampus(String nextId) {
    if (_campusId == nextId) return;
    setState(() {
      _campusId = nextId;
      _selected = null;
      _routeStart = null;
      _route = null;
      _transform.value = Matrix4.identity();
    });
    _loadVectorsFor(nextId);
  }

  void _planRouteTo(CampusPlace destination) {
    final CampusMapBundle? b = _bundle;
    if (b == null) return;
    final CampusRoadGraph? graph = b.roadGraphs[_campusId];
    if (graph == null) return;

    // 默认起点为对应校区南正门（或用户指定起点）
    final CampusPlace origin =
        _routeStart ??
        b.placesForCampus(_campusId).firstWhere(
          (CampusPlace p) => p.kind == 'gate',
          orElse: () => destination,
        );
    final route = graph.shortestPath(origin.center, destination.center);
    setState(() {
      _routeStart = origin;
      _route = route;
      _mode = _MapRenderMode.vector;
    });
  }

  List<CampusPlace> _filteredPlaces() {
    final CampusMapBundle? b = _bundle;
    if (b == null) return const <CampusPlace>[];
    final String q = _query.trim().toLowerCase();
    return b.placesForCampus(_campusId).where((CampusPlace p) {
      if (_category != null && p.category != _category) return false;
      if (q.isNotEmpty) {
        return p.name.toLowerCase().contains(q) ||
            p.subtitle.toLowerCase().contains(q);
      }
      return true;
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final CampusMapBundle? bundle = _bundle;
    final List<CampusPlace> places = _filteredPlaces();
    final CampusMeta? campus = bundle?.campuses.firstWhere(
      (CampusMeta c) => c.id == _campusId,
      orElse: () => bundle.campuses.first,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('校园地图'),
        actions: <Widget>[
          IconButton(
            tooltip: '重置视图',
            onPressed: () => setState(() {
              _transform.value = Matrix4.identity();
              _route = null;
            }),
            icon: const Icon(Icons.center_focus_strong_outlined),
          ),
        ],
      ),
      body: bundle == null || campus == null
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: <Widget>[
                // 底层画布（手绘高清图 / 离线 GeoJSON 矢量）
                Positioned.fill(
                  child: _mode == _MapRenderMode.illustrated
                      ? _buildIllustratedCanvas(p, places)
                      : _buildVectorCanvas(p, campus, places),
                ),

                // 顶部悬浮控制区：校区切换 + 图层切换 + 搜索与分类
                Positioned(
                  left: 14,
                  right: 14,
                  top: 10,
                  child: Column(
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: PrismSegmentedControl<String>(
                              height: 38,
                              selected: _campusId,
                              onChanged: _switchCampus,
                              items: const <PrismSegmentItem<String>>[
                                PrismSegmentItem<String>(
                                  value: 'main',
                                  label: '校本部',
                                ),
                                PrismSegmentItem<String>(
                                  value: 'iec',
                                  label: '国际工程师学院',
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          PrismStatusChip(
                            label: _mode == _MapRenderMode.illustrated
                                ? '切矢量'
                                : '切手绘',
                            icon: _mode == _MapRenderMode.illustrated
                                ? Icons.layers_outlined
                                : Icons.brush_outlined,
                            backgroundColor: p.surfaceCard,
                            foregroundColor: p.textPrimary,
                            onTap: () => setState(() {
                              _mode = _mode == _MapRenderMode.illustrated
                                  ? _MapRenderMode.vector
                                  : _MapRenderMode.illustrated;
                              _transform.value = Matrix4.identity();
                            }),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      PrismCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        radius: PrismRadius.full,
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: p.textSecondary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _searchCtrl,
                                onChanged: (String v) =>
                                    setState(() => _query = v),
                                decoration: const InputDecoration(
                                  hintText: '搜索教学楼、食堂、宿舍或校门',
                                  isDense: true,
                                  border: InputBorder.none,
                                ),
                              ),
                            ),
                            if (_query.isNotEmpty)
                              GestureDetector(
                                onTap: () {
                                  _searchCtrl.clear();
                                  setState(() => _query = '');
                                },
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: p.textTertiary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: <Widget>[
                            PrismStatusChip(
                              label: '全部',
                              backgroundColor: _category == null
                                  ? p.accent
                                  : p.surfaceCard,
                              foregroundColor: _category == null
                                  ? p.onAccent
                                  : p.textPrimary,
                              onTap: () => setState(() => _category = null),
                            ),
                            for (final PlaceCategory c in PlaceCategory.values) ...<Widget>[
                              const SizedBox(width: 6),
                              PrismStatusChip(
                                label: c.label,
                                backgroundColor: _category == c
                                    ? p.accent
                                    : p.surfaceCard,
                                foregroundColor: _category == c
                                    ? p.onAccent
                                    : p.textPrimary,
                                onTap: () => setState(() => _category = c),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // 底部地点详情与步行寻路卡片
                if (_selected != null)
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 14,
                    child: SafeArea(
                      top: false,
                      child: PrismCard(
                        radius: PrismRadius.sheet,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        _selected!.name,
                                        style: PrismTypography.title3.copyWith(
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      if (_selected!.subtitle.isNotEmpty)
                                        Text(
                                          _selected!.subtitle,
                                          style: PrismTypography.caption1
                                              .copyWith(color: p.textSecondary),
                                        ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => setState(() {
                                    _selected = null;
                                    _route = null;
                                  }),
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ],
                            ),
                            if (_selected!.description.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 6),
                              Text(
                                _selected!.description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                            if (_route != null) ...<Widget>[
                              const SizedBox(height: 8),
                              PrismStatusChip(
                                label:
                                    '步行约 ${_route!.distanceMeters.round()} 米（约 ${(_route!.distanceMeters / 75).ceil()} 分钟）',
                                icon: Icons.directions_walk_rounded,
                                backgroundColor: p.successContainer,
                                foregroundColor: p.onSuccessContainer,
                              ),
                            ],
                            const SizedBox(height: 10),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: FilledButton.icon(
                                    onPressed: () => _planRouteTo(_selected!),
                                    icon: const Icon(
                                      Icons.directions_walk_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('离线步行路线'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton(
                                  onPressed: () {
                                    setState(() => _routeStart = _selected);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          '已将「${_selected!.name}」设为步行起点',
                                        ),
                                      ),
                                    );
                                  },
                                  child: const Text('设为起点'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildIllustratedCanvas(PrismPalette p, List<CampusPlace> places) {
    final IllustratedCampusSpec spec = IllustratedCampusSpec.forCampus(
      _campusId,
    );
    final Map<String, CampusPlace> byId = <String, CampusPlace>{
      for (final CampusPlace pl in places) pl.id: pl,
    };

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final double w = box.maxWidth;
        final double h = w / spec.aspectRatio;
        return InteractiveViewer(
          transformationController: _transform,
          minScale: 0.9,
          maxScale: 7.0,
          boundaryMargin: const EdgeInsets.all(140),
          child: Center(
            child: SizedBox(
              width: w,
              height: h,
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Image.asset(
                    spec.assetPath,
                    width: w,
                    height: h,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.high,
                    color: p.isDark ? const Color(0xFFD2D7E0) : null,
                    colorBlendMode: p.isDark ? BlendMode.modulate : null,
                  ),
                  for (final MapEntry<String, Offset> entry
                      in spec.anchors.entries)
                    if (byId[entry.key] != null)
                      Positioned(
                        left: entry.value.dx * w - 11,
                        top: entry.value.dy * h - 11,
                        child: GestureDetector(
                          onTap: () =>
                              setState(() => _selected = byId[entry.key]),
                          child: Container(
                            width: _selected?.id == entry.key ? 18 : 11,
                            height: _selected?.id == entry.key ? 18 : 11,
                            decoration: BoxDecoration(
                              color: _selected?.id == entry.key
                                  ? p.accent
                                  : p.accent.withValues(alpha: 0.82),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 1.8,
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildVectorCanvas(
    PrismPalette p,
    CampusMeta campus,
    List<CampusPlace> places,
  ) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final Size size = Size(box.maxWidth, box.maxHeight);
        Offset project(GeoPoint pt) {
          final double nx =
              (pt.lng - campus.minLng) / (campus.maxLng - campus.minLng);
          final double ny =
              1.0 - (pt.lat - campus.minLat) / (campus.maxLat - campus.minLat);
          return Offset(
            24 + nx * (size.width - 48),
            148 + ny * (size.height - 220),
          );
        }

        return InteractiveViewer(
          transformationController: _transform,
          minScale: 0.9,
          maxScale: 6.0,
          boundaryMargin: const EdgeInsets.all(140),
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: Stack(
              children: <Widget>[
                CustomPaint(
                  size: size,
                  painter: _VectorCampusPainter(
                    features: _vectors,
                    routePath: _route?.path,
                    project: project,
                    palette: p,
                  ),
                ),
                for (final CampusPlace pl in places)
                  if (pl.priority <= 2 || _query.isNotEmpty || _selected?.id == pl.id)
                    Positioned(
                      left: project(pl.center).dx - 10,
                      top: project(pl.center).dy - 10,
                      child: GestureDetector(
                        onTap: () => setState(() => _selected = pl),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: ShapeDecoration(
                            color: _selected?.id == pl.id
                                ? p.accent
                                : p.surfaceCard.withValues(alpha: 0.92),
                            shape: PrismShape.pill(
                              side: BorderSide(color: p.accent, width: 1),
                            ),
                          ),
                          child: Text(
                            pl.name.length > 6
                                ? '${pl.name.substring(0, 6)}…'
                                : pl.name,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: _selected?.id == pl.id
                                  ? p.onAccent
                                  : p.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _VectorCampusPainter extends CustomPainter {
  const _VectorCampusPainter({
    required this.features,
    required this.routePath,
    required this.project,
    required this.palette,
  });

  final List<VectorFeature> features;
  final List<GeoPoint>? routePath;
  final Offset Function(GeoPoint) project;
  final PrismPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint waterPaint = Paint()
      ..color = palette.info.withValues(alpha: palette.isDark ? 0.35 : 0.28);
    final Paint greenPaint = Paint()
      ..color = palette.success.withValues(alpha: palette.isDark ? 0.22 : 0.18);
    final Paint bldgPaint = Paint()
      ..color = palette.isDark
          ? palette.surfaceInset
          : const Color(0xFFDCE3EE);
    final Paint roadPaint = Paint()
      ..color = palette.isDark ? palette.surfaceBlock : Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;

    for (final VectorFeature f in features) {
      if (f.points.length < 2) continue;
      final Path path = Path();
      final Offset first = project(f.points.first);
      path.moveTo(first.dx, first.dy);
      for (int i = 1; i < f.points.length; i++) {
        final Offset pt = project(f.points[i]);
        path.lineTo(pt.dx, pt.dy);
      }
      if (f.isPolygon) {
        path.close();
        final String l = f.layer.toLowerCase();
        if (l.contains('water')) {
          canvas.drawPath(path, waterPaint);
        } else if (l.contains('green') || l.contains('park') || l.contains('sports')) {
          canvas.drawPath(path, greenPaint);
        } else {
          canvas.drawPath(path, bldgPaint);
        }
      } else {
        canvas.drawPath(path, roadPaint);
      }
    }

    final List<GeoPoint>? route = routePath;
    if (route != null && route.length >= 2) {
      final Path rp = Path();
      final Offset s = project(route.first);
      rp.moveTo(s.dx, s.dy);
      for (int i = 1; i < route.length; i++) {
        final Offset pt = project(route[i]);
        rp.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(
        rp,
        Paint()
          ..color = palette.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(_VectorCampusPainter oldDelegate) =>
      oldDelegate.features != features ||
      oldDelegate.routePath != routePath ||
      oldDelegate.palette != palette;
}
