import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 校园地图地点分类。
enum PlaceCategory {
  study('study', '教学科研'),
  food('food', '食堂餐饮'),
  sports('sports', '运动场馆'),
  services('services', '校门生活');

  const PlaceCategory(this.id, this.label);
  final String id;
  final String label;

  static PlaceCategory? fromId(String? id) {
    for (final PlaceCategory c in values) {
      if (c.id == id) return c;
    }
    return null;
  }
}

/// 经纬度点。
@immutable
class GeoPoint {
  const GeoPoint(this.lng, this.lat);

  final double lng;
  final double lat;
}

/// 校区基础元数据与地理边界。
@immutable
class CampusMeta {
  const CampusMeta({
    required this.id,
    required this.name,
    required this.shortName,
    required this.address,
    required this.minLng,
    required this.minLat,
    required this.maxLng,
    required this.maxLat,
    required this.geoJsonAsset,
  });

  final String id;
  final String name;
  final String shortName;
  final String address;
  final double minLng;
  final double minLat;
  final double maxLng;
  final double maxLat;
  final String geoJsonAsset;
}

/// 校园兴趣点（楼宇/食堂/运动场/校门等）。
@immutable
class CampusPlace {
  const CampusPlace({
    required this.id,
    required this.campusId,
    required this.name,
    required this.subtitle,
    required this.description,
    required this.center,
    this.category,
    this.buildingType,
    this.kind,
    this.priority = 2,
  });

  final String id;
  final String campusId;
  final String name;
  final String subtitle;
  final String description;
  final GeoPoint center;
  final PlaceCategory? category;
  final String? buildingType;
  final String? kind;
  final int priority;
}

/// 离线 GeoJSON 矢量多边形/折线要素。
@immutable
class VectorFeature {
  const VectorFeature({
    required this.layer,
    required this.isPolygon,
    required this.points,
  });

  final String layer;
  final bool isPolygon;
  final List<GeoPoint> points;
}

/// 离线校园步行路网图（支持 A* 最短步行路线规划）。
class CampusRoadGraph {
  const CampusRoadGraph({
    required this.nodes,
    required this.adjacency,
  });

  final List<GeoPoint> nodes;
  final Map<int, List<({int to, double distMeters})>> adjacency;

  /// 计算两点间的 A* 最短步行路径与总距离（米）。
  ({List<GeoPoint> path, double distanceMeters})? shortestPath(
    GeoPoint from,
    GeoPoint to,
  ) {
    if (nodes.isEmpty || adjacency.isEmpty) return null;
    final int startIdx = _nearestNode(from);
    final int goalIdx = _nearestNode(to);
    if (startIdx < 0 || goalIdx < 0) return null;
    if (startIdx == goalIdx) {
      return (path: <GeoPoint>[from, nodes[startIdx], to], distanceMeters: haversineMeters(from, to));
    }

    final Map<int, double> gScore = <int, double>{startIdx: 0.0};
    final Map<int, int> cameFrom = <int, int>{};
    final Set<int> openSet = <int>{startIdx};
    final Map<int, double> fScore = <int, double>{
      startIdx: haversineMeters(nodes[startIdx], nodes[goalIdx]),
    };

    while (openSet.isNotEmpty) {
      int current = openSet.first;
      double bestF = fScore[current] ?? double.infinity;
      for (final int n in openSet) {
        final double f = fScore[n] ?? double.infinity;
        if (f < bestF) {
          bestF = f;
          current = n;
        }
      }
      if (current == goalIdx) {
        final ListQueue<GeoPoint> path = ListQueue<GeoPoint>();
        int? cur = current;
        while (cur != null) {
          path.addFirst(nodes[cur]);
          cur = cameFrom[cur];
        }
        final List<GeoPoint> out = <GeoPoint>[from, ...path, to];
        return (
          path: out,
          distanceMeters:
              (gScore[goalIdx] ?? 0) +
              haversineMeters(from, nodes[startIdx]) +
              haversineMeters(nodes[goalIdx], to),
        );
      }

      openSet.remove(current);
      final double curG = gScore[current] ?? double.infinity;
      for (final edge in adjacency[current] ?? const <({int to, double distMeters})>[]) {
        final double tentativeG = curG + edge.distMeters;
        if (tentativeG < (gScore[edge.to] ?? double.infinity)) {
          cameFrom[edge.to] = current;
          gScore[edge.to] = tentativeG;
          fScore[edge.to] =
              tentativeG + haversineMeters(nodes[edge.to], nodes[goalIdx]);
          openSet.add(edge.to);
        }
      }
    }
    return null;
  }

  int _nearestNode(GeoPoint p) {
    int best = -1;
    double bestDist = double.infinity;
    for (int i = 0; i < nodes.length; i++) {
      final double d = haversineMeters(p, nodes[i]);
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return best;
  }

  static double haversineMeters(GeoPoint a, GeoPoint b) {
    const double r = 6371000.0;
    final double dLat = (b.lat - a.lat) * math.pi / 180.0;
    final double dLng = (b.lng - a.lng) * math.pi / 180.0;
    final double lat1 = a.lat * math.pi / 180.0;
    final double lat2 = b.lat * math.pi / 180.0;
    final double h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) * math.cos(lat2) * math.sin(dLng / 2) * math.sin(dLng / 2);
    return 2 * r * math.asin(math.sqrt(h.clamp(0.0, 1.0)));
  }
}

/// 离线双校区地图数据包。
class CampusMapBundle {
  const CampusMapBundle({
    required this.campuses,
    required this.places,
    required this.roadGraphs,
  });

  final List<CampusMeta> campuses;
  final List<CampusPlace> places;
  final Map<String, CampusRoadGraph> roadGraphs;

  List<CampusPlace> placesForCampus(String campusId) => places
      .where((CampusPlace p) => p.campusId == campusId)
      .toList(growable: false);

  static CampusMapBundle? _cached;
  static final Map<String, List<VectorFeature>> _vectorCache =
      <String, List<VectorFeature>>{};

  /// 加载双校区清单、兴趣点与步行路网。
  static Future<CampusMapBundle> load() async {
    if (_cached != null) return _cached!;
    final String raw = await rootBundle.loadString('assets/map/ahpu_campuses.json');
    final Map<String, dynamic> data =
        jsonDecode(raw) as Map<String, dynamic>;

    final List<CampusMeta> campuses = <CampusMeta>[
      for (final Object? item in (data['campuses'] as List<dynamic>? ?? const <dynamic>[]))
        if (item is Map)
          CampusMeta(
            id: '${item['id']}',
            name: '${item['name']}',
            shortName: '${item['shortName'] ?? item['name']}',
            address: '${item['address'] ?? ''}',
            minLng: ((item['bounds'] as List<dynamic>)[0] as num).toDouble(),
            minLat: ((item['bounds'] as List<dynamic>)[1] as num).toDouble(),
            maxLng: ((item['bounds'] as List<dynamic>)[2] as num).toDouble(),
            maxLat: ((item['bounds'] as List<dynamic>)[3] as num).toDouble(),
            geoJsonAsset: '${item['geoJsonAsset']}',
          ),
    ];

    final List<CampusPlace> places = <CampusPlace>[
      for (final Object? item in (data['places'] as List<dynamic>? ?? const <dynamic>[]))
        if (item is Map && item['center'] is Map)
          CampusPlace(
            id: '${item['id']}',
            campusId: '${item['campus_id'] ?? 'main'}',
            name: '${item['name']}',
            subtitle: '${item['subtitle'] ?? ''}',
            description: '${item['description'] ?? ''}',
            center: GeoPoint(
              ((item['center'] as Map<dynamic, dynamic>)['lng'] as num).toDouble(),
              ((item['center'] as Map<dynamic, dynamic>)['lat'] as num).toDouble(),
            ),
            category: PlaceCategory.fromId(item['category']?.toString()),
            buildingType: item['building_type']?.toString(),
            kind: item['kind']?.toString(),
            priority: (item['priority'] as num?)?.toInt() ?? 2,
          ),
    ];

    final Map<String, CampusRoadGraph> graphs = <String, CampusRoadGraph>{};
    final Object? rawGraphs = data['roadGraphs'];
    if (rawGraphs is Map) {
      for (final MapEntry<dynamic, dynamic> entry in rawGraphs.entries) {
        final Object? g = entry.value;
        if (g is! Map) continue;
        final List<GeoPoint> nodes = <GeoPoint>[
          for (final Object? pt in (g['nodes'] as List<dynamic>? ?? const <dynamic>[]))
            if (pt is List && pt.length >= 2)
              GeoPoint((pt[0] as num).toDouble(), (pt[1] as num).toDouble()),
        ];
        final Map<int, List<({int to, double distMeters})>> adj =
            <int, List<({int to, double distMeters})>>{};
        for (final Object? edge in (g['edges'] as List<dynamic>? ?? const <dynamic>[])) {
          if (edge is! List || edge.length < 2) continue;
          final int u = (edge[0] as num).toInt();
          final int v = (edge[1] as num).toInt();
          if (u < 0 || u >= nodes.length || v < 0 || v >= nodes.length) continue;
          final double d = edge.length >= 3 && edge[2] is num
              ? (edge[2] as num).toDouble()
              : CampusRoadGraph.haversineMeters(nodes[u], nodes[v]);
          (adj[u] ??= <({int to, double distMeters})>[]).add((to: v, distMeters: d));
          (adj[v] ??= <({int to, double distMeters})>[]).add((to: u, distMeters: d));
        }
        graphs['${entry.key}'] = CampusRoadGraph(nodes: nodes, adjacency: adj);
      }
    }

    _cached = CampusMapBundle(
      campuses: campuses,
      places: places,
      roadGraphs: graphs,
    );
    return _cached!;
  }

  /// 按需加载单个校区的离线 GeoJSON 矢量图层。
  static Future<List<VectorFeature>> loadVectorFeatures(
    String geoJsonAsset,
  ) async {
    if (_vectorCache.containsKey(geoJsonAsset)) {
      return _vectorCache[geoJsonAsset]!;
    }
    final String raw = await rootBundle.loadString(geoJsonAsset);
    final Map<String, dynamic> decoded =
        jsonDecode(raw) as Map<String, dynamic>;
    final List<VectorFeature> out = <VectorFeature>[];
    for (final Object? f in (decoded['features'] as List<dynamic>? ?? const <dynamic>[])) {
      if (f is! Map) continue;
      final Map<dynamic, dynamic> props =
          (f['properties'] as Map<dynamic, dynamic>?) ?? const <dynamic, dynamic>{};
      final Map<dynamic, dynamic>? geom =
          f['geometry'] as Map<dynamic, dynamic>?;
      if (geom == null) continue;
      final String type = '${geom['type'] ?? ''}';
      final String layer =
          '${props['layer'] ?? props['kind'] ?? props['building_type'] ?? 'other'}';
      final Object? coords = geom['coordinates'];

      if (type == 'Polygon' && coords is List && coords.isNotEmpty) {
        final List<GeoPoint> ring = _parseRing(coords.first);
        if (ring.length >= 3) {
          out.add(VectorFeature(layer: layer, isPolygon: true, points: ring));
        }
      } else if (type == 'MultiPolygon' && coords is List) {
        for (final Object? poly in coords) {
          if (poly is List && poly.isNotEmpty) {
            final List<GeoPoint> ring = _parseRing(poly.first);
            if (ring.length >= 3) {
              out.add(VectorFeature(layer: layer, isPolygon: true, points: ring));
            }
          }
        }
      } else if (type == 'LineString' && coords is List) {
        final List<GeoPoint> line = _parseRing(coords);
        if (line.length >= 2) {
          out.add(VectorFeature(layer: layer, isPolygon: false, points: line));
        }
      }
    }
    _vectorCache[geoJsonAsset] = out;
    return out;
  }

  static List<GeoPoint> _parseRing(Object? raw) {
    if (raw is! List) return const <GeoPoint>[];
    return <GeoPoint>[
      for (final Object? pt in raw)
        if (pt is List && pt.length >= 2)
          GeoPoint((pt[0] as num).toDouble(), (pt[1] as num).toDouble()),
    ];
  }
}

/// 经过精准标定的双校区手绘底图热区配置。
class IllustratedCampusSpec {
  const IllustratedCampusSpec({
    required this.campusId,
    required this.assetPath,
    required this.imageWidth,
    required this.imageHeight,
    required this.anchors,
  });

  final String campusId;
  final String assetPath;
  final double imageWidth;
  final double imageHeight;
  final Map<String, Offset> anchors;

  double get aspectRatio => imageWidth / imageHeight;

  static const IllustratedCampusSpec main = IllustratedCampusSpec(
    campusId: 'main',
    assetPath: 'assets/map/ahpu_main_illustrated.jpg',
    imageWidth: 4096,
    imageHeight: 2896,
    anchors: <String, Offset>{
      'feature:1008': Offset(0.378, 0.820),
      'feature:1009': Offset(0.148, 0.844),
      'feature:1011': Offset(0.184, 0.878),
      'feature:1016': Offset(0.378, 0.865),
      'main-bank': Offset(0.184, 0.838),
      'main-adpark': Offset(0.546, 0.715),
      'main-t01': Offset(0.318, 0.685),
      'main-t02': Offset(0.425, 0.655),
      'main-t03': Offset(0.406, 0.592),
      'main-t04': Offset(0.450, 0.748),
      'main-lab-hum': Offset(0.299, 0.752),
      'main-lib': Offset(0.338, 0.742),
      'main-hall-acad': Offset(0.346, 0.552),
      'main-lab-chem': Offset(0.296, 0.560),
      'main-lab-bio': Offset(0.350, 0.507),
      'feature:1006': Offset(0.483, 0.580),
      'main-b02': Offset(0.560, 0.612),
      'main-b03': Offset(0.585, 0.538),
      'main-b04': Offset(0.587, 0.462),
      'main-inc': Offset(0.100, 0.762),
      'feature:1005': Offset(0.135, 0.445),
      'feature:1001': Offset(0.394, 0.431),
      'feature:1002': Offset(0.481, 0.293),
      'feature:1003': Offset(0.390, 0.350),
      'main-indoor': Offset(0.492, 0.441),
      'main-gym': Offset(0.552, 0.363),
      'main-act': Offset(0.571, 0.191),
      'main-act-old': Offset(0.272, 0.478),
      'feature:1007': Offset(0.456, 0.220),
      'main-hosp': Offset(0.171, 0.722),
      'main-kinder': Offset(0.248, 0.550),
      'main-c02': Offset(0.269, 0.400),
      'main-c03': Offset(0.315, 0.245),
      'main-c04': Offset(0.335, 0.238),
      'main-express': Offset(0.493, 0.118),
      'feature:1012': Offset(0.312, 0.172),
      'feature:1017': Offset(0.495, 0.084),
      'main-df01': Offset(0.218, 0.368),
      'main-df02': Offset(0.216, 0.330),
      'main-df03': Offset(0.216, 0.298),
      'main-df04': Offset(0.216, 0.265),
      'main-df05': Offset(0.216, 0.235),
      'main-df06': Offset(0.278, 0.372),
      'main-df07': Offset(0.234, 0.412),
      'main-df08': Offset(0.278, 0.310),
      'main-df09': Offset(0.332, 0.320),
      'main-df10': Offset(0.332, 0.355),
      'main-df11': Offset(0.278, 0.268),
      'main-d01': Offset(0.332, 0.455),
      'main-d11': Offset(0.352, 0.178),
      'main-d12': Offset(0.402, 0.153),
      'main-d13': Offset(0.449, 0.133),
      'main-d14': Offset(0.350, 0.135),
      'main-d15': Offset(0.397, 0.116),
      'main-d16': Offset(0.442, 0.094),
      'main-dg01': Offset(0.278, 0.224),
      'main-dg02': Offset(0.278, 0.191),
      'feature:1014': Offset(0.652, 0.295),
      'main-t05': Offset(0.768, 0.348),
      'main-t06': Offset(0.695, 0.248),
      'main-t07': Offset(0.758, 0.193),
      'main-t08': Offset(0.746, 0.146),
      'main-t09': Offset(0.692, 0.175),
      'main-lab-eng': Offset(0.864, 0.446),
      'main-lab-des': Offset(0.841, 0.174),
      'main-c05': Offset(0.838, 0.113),
      'main-market-e': Offset(0.844, 0.199),
      'feature:1004': Offset(0.918, 0.292),
      'feature:1013': Offset(0.928, 0.155),
      'feature:1015': Offset(0.948, 0.268),
      'main-dg03': Offset(0.677, 0.094),
      'main-dg04': Offset(0.680, 0.131),
      'main-dg05': Offset(0.830, 0.088),
      'main-dg06': Offset(0.858, 0.259),
      'main-d17': Offset(0.739, 0.096),
      'main-d18': Offset(0.742, 0.130),
      'main-d19': Offset(0.896, 0.089),
      'main-d20': Offset(0.898, 0.132),
      'main-d21': Offset(0.904, 0.180),
      'main-d22': Offset(0.908, 0.228),
      'main-d25': Offset(0.920, 0.328),
    },
  );

  static const IllustratedCampusSpec iec = IllustratedCampusSpec(
    campusId: 'iec',
    assetPath: 'assets/map/ahpu_iec_illustrated.jpg',
    imageWidth: 1230,
    imageHeight: 1456,
    anchors: <String, Offset>{
      'feature:2010': Offset(0.540, 0.045),
      'feature:2011': Offset(0.256, 0.204),
      'iec-b21': Offset(0.170, 0.204),
      'iec-b22': Offset(0.440, 0.142),
      'iec-b04': Offset(0.398, 0.254),
      'iec-b23': Offset(0.546, 0.175),
      'iec-b14': Offset(0.683, 0.122),
      'iec-b13': Offset(0.683, 0.202),
      'iec-b12': Offset(0.683, 0.277),
      'iec-b03': Offset(0.813, 0.116),
      'iec-b15': Offset(0.824, 0.230),
      'feature:2015': Offset(0.524, 0.330),
      'feature:2014': Offset(0.414, 0.392),
      'feature:2008': Offset(0.440, 0.460),
      'iec-b10': Offset(0.556, 0.394),
      'iec-b09': Offset(0.546, 0.476),
      'iec-b11': Offset(0.687, 0.373),
      'iec-b08': Offset(0.687, 0.451),
      'iec-b07': Offset(0.687, 0.528),
      'iec-b24': Offset(0.826, 0.508),
      'iec-b05': Offset(0.540, 0.586),
      'feature:2013': Offset(0.615, 0.622),
      'iec-b06': Offset(0.694, 0.624),
      'feature:2001': Offset(0.895, 0.630),
      'feature:2012': Offset(0.255, 0.460),
      'iec-b25': Offset(0.244, 0.519),
      'iec-b19': Offset(0.225, 0.639),
      'iec-b18': Offset(0.322, 0.586),
      'iec-b17': Offset(0.322, 0.633),
      'iec-b16': Offset(0.315, 0.720),
      'iec-b01': Offset(0.672, 0.770),
      'iec-b02': Offset(0.822, 0.754),
      'feature:2002': Offset(0.540, 0.855),
      'feature:2009': Offset(0.720, 0.934),
    },
  );

  static IllustratedCampusSpec forCampus(String id) =>
      id == 'iec' ? iec : main;
}
