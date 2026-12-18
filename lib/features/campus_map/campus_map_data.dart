import 'package:flutter/foundation.dart';

/// 双校区高清手绘地图配置。
@immutable
class IllustratedCampusSpec {
  const IllustratedCampusSpec({
    required this.campusId,
    required this.label,
    required this.assetPath,
    required this.imageWidth,
    required this.imageHeight,
  });

  final String campusId;
  final String label;
  final String assetPath;
  final double imageWidth;
  final double imageHeight;

  double get aspectRatio => imageWidth / imageHeight;

  static const IllustratedCampusSpec main = IllustratedCampusSpec(
    campusId: 'main',
    label: '校本部',
    assetPath: 'assets/map/ahpu_main_illustrated.jpg',
    imageWidth: 4096,
    imageHeight: 2896,
  );

  static const IllustratedCampusSpec iec = IllustratedCampusSpec(
    campusId: 'iec',
    label: '国际工程师学院',
    assetPath: 'assets/map/ahpu_iec_illustrated.jpg',
    imageWidth: 1230,
    imageHeight: 1456,
  );

  static const List<IllustratedCampusSpec> all = <IllustratedCampusSpec>[
    main,
    iec,
  ];

  static IllustratedCampusSpec forCampus(String id) =>
      id == 'iec' ? iec : main;
}
