import 'package:flutter/foundation.dart';

/// 楼宇/校区/房间下拉选项。
@immutable
class ElecOption {
  const ElecOption({required this.name, required this.value});

  final String name;
  final String value;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'value': value,
  };

  factory ElecOption.fromJson(Map<String, dynamic> json) => ElecOption(
    name: '${json['name'] ?? ''}',
    value: '${json['value'] ?? ''}',
  );

  @override
  bool operator ==(Object other) =>
      other is ElecOption && other.name == name && other.value == value;

  @override
  int get hashCode => Object.hash(name, value);
}

/// 已选定的宿舍房间信息。
@immutable
class ElecRoom {
  const ElecRoom({
    required this.campus,
    required this.building,
    required this.roomNo,
  });

  final ElecOption campus;
  final ElecOption building;
  final String roomNo;

  String get displayLabel => '${campus.name} · ${building.name} · $roomNo';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'campus': campus.toJson(),
    'building': building.toJson(),
    'roomNo': roomNo,
  };

  factory ElecRoom.fromJson(Map<String, dynamic> json) => ElecRoom(
    campus: ElecOption.fromJson(
      Map<String, dynamic>.from(json['campus'] as Map<dynamic, dynamic>),
    ),
    building: ElecOption.fromJson(
      Map<String, dynamic>.from(json['building'] as Map<dynamic, dynamic>),
    ),
    roomNo: '${json['roomNo'] ?? ''}',
  );
}

/// 单条电费余额采样记录（单位：元）。
@immutable
class ElecRecord {
  const ElecRecord({
    required this.balanceYuan,
    required this.recordedAt,
  });

  final double balanceYuan;
  final DateTime recordedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'balanceYuan': balanceYuan,
    'recordedAt': recordedAt.toIso8601String(),
  };

  factory ElecRecord.fromJson(Map<String, dynamic> json) => ElecRecord(
    balanceYuan: (json['balanceYuan'] as num).toDouble(),
    recordedAt: DateTime.parse('${json['recordedAt']}'),
  );
}

/// 按自然日聚合的电费趋势点（近 7 天 / 近 30 天）。
@immutable
class DailyElecPoint {
  const DailyElecPoint({
    required this.date,
    required this.balanceYuan,
  });

  final DateTime date;
  final double balanceYuan;
}

/// 历史趋势统计区间。
enum ElecHistoryRange {
  days7(7, '近 7 天'),
  days30(30, '近 30 天');

  const ElecHistoryRange(this.days, this.label);
  final int days;
  final String label;
}

/// 安徽工程大学已核验的 43 栋宿舍楼宇清单（新中新 `buildingid`）。
abstract final class AhpuDormCatalog {
  static const ElecOption defaultCampus = ElecOption(
    name: '安徽工程大学',
    value: '安徽工程大学',
  );

  static const String aid = '0030000000002501';

  static const List<ElecOption> buildings = <ElecOption>[
    ElecOption(name: '男25#楼', value: '6'),
    ElecOption(name: '男22#楼', value: '4'),
    ElecOption(name: '男21#楼', value: '2'),
    ElecOption(name: '男20#楼', value: '8'),
    ElecOption(name: '男19#楼', value: '10'),
    ElecOption(name: '男18#楼', value: '12'),
    ElecOption(name: '男17#楼', value: '14'),
    ElecOption(name: '男16#楼', value: '52'),
    ElecOption(name: '男15#楼', value: '50'),
    ElecOption(name: '男14#楼', value: '49'),
    ElecOption(name: '男12#楼', value: '44'),
    ElecOption(name: '男11#楼', value: '42'),
    ElecOption(name: '男06#楼', value: '21'),
    ElecOption(name: '男05#楼', value: '25'),
    ElecOption(name: '女13#楼', value: '61'),
    ElecOption(name: '女12#楼', value: '60'),
    ElecOption(name: '女11#楼', value: '19'),
    ElecOption(name: '女10#楼', value: '38'),
    ElecOption(name: '女09#楼', value: '57'),
    ElecOption(name: '女08#楼', value: '17'),
    ElecOption(name: '女07#楼', value: '36'),
    ElecOption(name: '女06#楼', value: '56'),
    ElecOption(name: '女05#楼', value: '34'),
    ElecOption(name: '女04#楼', value: '32'),
    ElecOption(name: '女03#楼', value: '30'),
    ElecOption(name: '女02#楼', value: '28'),
    ElecOption(name: '女01#楼', value: '26'),
    ElecOption(name: '研05#楼', value: '63'),
    ElecOption(name: '研04#楼', value: '16'),
    ElecOption(name: '研03#楼', value: '15'),
    ElecOption(name: '研02#楼', value: '38'),
    ElecOption(name: '研01#楼', value: '37'),
    ElecOption(name: '梦溪7-1栋', value: '65'),
    ElecOption(name: '梦溪7-2栋', value: '66'),
    ElecOption(name: '梦溪7-3栋', value: '67'),
    ElecOption(name: '梦溪7-4栋', value: '68'),
    ElecOption(name: '梦溪7-5栋', value: '69'),
    ElecOption(name: '梦溪7-6栋', value: '70'),
    ElecOption(name: '梦溪7-7栋', value: '71'),
    ElecOption(name: '梦溪7-8栋', value: '72'),
    ElecOption(name: '梦溪7-9-A栋', value: '74'),
    ElecOption(name: '梦溪7-9-B栋', value: '73'),
    ElecOption(name: '梦溪7-9-C栋', value: '75'),
  ];

  /// 将采样历史按自然日去重聚合（每天保留最晚一次读数），截取最近 [days] 天。
  static List<DailyElecPoint> aggregateDaily(
    List<ElecRecord> records, {
    required int days,
    DateTime? now,
  }) {
    if (records.isEmpty) return const <DailyElecPoint>[];
    final DateTime ref = now ?? DateTime.now();
    final DateTime cutoff = DateTime(ref.year, ref.month, ref.day).subtract(
      Duration(days: days - 1),
    );
    final Map<DateTime, ElecRecord> latestByDay = <DateTime, ElecRecord>{};
    for (final ElecRecord r in records) {
      final DateTime day = DateTime(
        r.recordedAt.year,
        r.recordedAt.month,
        r.recordedAt.day,
      );
      if (day.isBefore(cutoff)) continue;
      final ElecRecord? prev = latestByDay[day];
      if (prev == null || r.recordedAt.isAfter(prev.recordedAt)) {
        latestByDay[day] = r;
      }
    }
    final List<DateTime> sortedDays = latestByDay.keys.toList()..sort();
    return sortedDays
        .map(
          (DateTime d) => DailyElecPoint(
            date: d,
            balanceYuan: latestByDay[d]!.balanceYuan,
          ),
        )
        .toList(growable: false);
  }
}
