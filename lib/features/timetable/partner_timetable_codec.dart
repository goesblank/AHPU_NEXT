import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

import '../../core/calendar/ahpu_calendar.dart';
import '../../core/logging/app_log.dart';
import '../../core/storage/hot_cache.dart';
import 'timetable_models.dart';

/// 搭子/伴侣课表中的单个脱敏排课时间段。
///
/// 仅包含课程名、教室、星期、起止节次与生效周次，绝不包含学号、教师、考试或备注等隐私信息。
@immutable
class PartnerCourseSlot {
  const PartnerCourseSlot({
    required this.name,
    this.room = '',
    required this.dayOfWeek,
    required this.startNode,
    required this.endNode,
    required this.weeks,
  });

  final String name;
  final String room;

  /// 星期 1..7（1 = 周一，7 = 周日）。
  final int dayOfWeek;

  /// 开始节次（1..12）。
  final int startNode;

  /// 结束节次（1..12）。
  final int endNode;

  /// 生效教学周（1-based）。
  final List<int> weeks;

  int get span => (endNode - startNode + 1).clamp(1, 12);

  bool occursInWeek(int week) => weeks.contains(week);

  /// 格式化起止节次范围（如 `第 1-2 节`）。
  String get nodeRangeLabel =>
      startNode == endNode ? '第 $startNode 节' : '第 $startNode-$endNode 节';

  /// 格式化该课程对应的作息时钟范围（如 `08:00-09:35`）。
  String get clockRangeLabel {
    final int sIdx = (startNode - 1).clamp(
      0,
      AhpuCalendar.standardPeriods.length - 1,
    );
    final int eIdx = (endNode - 1).clamp(
      0,
      AhpuCalendar.standardPeriods.length - 1,
    );
    return '${AhpuCalendar.standardPeriods[sIdx].start}-'
        '${AhpuCalendar.standardPeriods[eIdx].end}';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'room': room,
    'dayOfWeek': dayOfWeek,
    'startNode': startNode,
    'endNode': endNode,
    'weeks': weeks,
  };

  factory PartnerCourseSlot.fromJson(Map<String, dynamic> json) {
    final int day = ((json['dayOfWeek'] as num?)?.toInt() ?? 1).clamp(1, 7);
    final int start = ((json['startNode'] as num?)?.toInt() ?? 1).clamp(1, 12);
    final int end = ((json['endNode'] as num?)?.toInt() ?? start).clamp(
      start,
      12,
    );
    final List<int> weeks = <int>[
      for (final Object? w
          in (json['weeks'] as List<dynamic>? ?? const <dynamic>[]))
        if (w is num && w.toInt() >= 1 && w.toInt() <= 30) w.toInt(),
    ]..sort();
    return PartnerCourseSlot(
      name: '${json['name'] ?? ''}'.trim(),
      room: '${json['room'] ?? ''}'.trim(),
      dayOfWeek: day,
      startNode: start,
      endNode: end,
      weeks: List<int>.unmodifiable(weeks),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PartnerCourseSlot &&
        other.name == name &&
        other.room == room &&
        other.dayOfWeek == dayOfWeek &&
        other.startNode == startNode &&
        other.endNode == endNode &&
        listEquals(other.weeks, weeks);
  }

  @override
  int get hashCode =>
      Object.hash(name, room, dayOfWeek, startNode, endNode, Object.hashAll(weeks));
}

/// 已导入的一位搭子/伴侣的脱敏课表快照。
@immutable
class PartnerTimetable {
  const PartnerTimetable({
    required this.id,
    required this.label,
    required this.termCode,
    required this.sharedAt,
    required this.slots,
  });

  final String id;
  final String label;
  final String termCode;
  final DateTime sharedAt;
  final List<PartnerCourseSlot> slots;

  /// 获取某教学周某天（1..7）的全部课程槽，按起始节次升序排列。
  List<PartnerCourseSlot> slotsOn({
    required int week,
    required int dayOfWeek,
  }) {
    final List<PartnerCourseSlot> out = <PartnerCourseSlot>[
      for (final PartnerCourseSlot slot in slots)
        if (slot.dayOfWeek == dayOfWeek && slot.occursInWeek(week)) slot,
    ];
    out.sort(
      (PartnerCourseSlot a, PartnerCourseSlot b) =>
          a.startNode.compareTo(b.startNode),
    );
    return out;
  }

  PartnerTimetable copyWith({
    String? id,
    String? label,
    String? termCode,
    DateTime? sharedAt,
    List<PartnerCourseSlot>? slots,
  }) {
    return PartnerTimetable(
      id: id ?? this.id,
      label: label ?? this.label,
      termCode: termCode ?? this.termCode,
      sharedAt: sharedAt ?? this.sharedAt,
      slots: slots ?? this.slots,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'label': label,
    'termCode': termCode,
    'sharedAt': sharedAt.toIso8601String(),
    'slots': <Map<String, dynamic>>[
      for (final PartnerCourseSlot s in slots) s.toJson(),
    ],
  };

  factory PartnerTimetable.fromJson(Map<String, dynamic> json) {
    final DateTime sharedAt =
        DateTime.tryParse('${json['sharedAt'] ?? ''}') ?? DateTime.now();
    return PartnerTimetable(
      id: '${json['id'] ?? ''}'.trim().isEmpty
          ? 'partner_${sharedAt.millisecondsSinceEpoch}'
          : '${json['id']}'.trim(),
      label: '${json['label'] ?? 'TA'}'.trim().isEmpty
          ? 'TA'
          : '${json['label']}'.trim(),
      termCode: '${json['termCode'] ?? ''}'.trim(),
      sharedAt: sharedAt,
      slots: List<PartnerCourseSlot>.unmodifiable(<PartnerCourseSlot>[
        for (final Object? item
            in (json['slots'] as List<dynamic>? ?? const <dynamic>[]))
          if (item is Map)
            PartnerCourseSlot.fromJson(Map<String, dynamic>.from(item)),
      ]),
    );
  }
}

/// 隐私脱敏的双人课表口令编解码器（`AHPU-TT1:<base64Url(gzip(json))>`）。
///
/// 安全与隐私约束：
/// - 编码时彻底剥离学号、教师、考试、学分、课程号及备注，仅保留课程名、教室与节次/周次；
/// - 解码前校验口令体积上限（40 KB）与 GZip 解压上限（128 KB），拦截压缩炸弹与畸形数据；
/// - 支持直接从 QQ/微信聊天记录中自动提取 `AHPU-TT1:...` 有效口令。
abstract final class PartnerTimetableCodec {
  static const String prefix = 'AHPU-TT1:';
  static const int schemaVersion = 1;

  /// 口令编码文本长度上限（40 KB）。
  static const int maxEncodedLength = 40 * 1024;

  /// GZip 解压后字节上限（128 KB，防 zip-bomb）。
  static const int maxDecompressedBytes = 128 * 1024;

  /// 单份课表最多允许的时间槽数量。
  static const int maxSlotCount = 400;

  static final RegExp _tokenPattern = RegExp(
    r'AHPU-TT1:[A-Za-z0-9_\-]+={0,2}',
  );

  /// 从任意剪贴板或聊天文本中提取首个 `AHPU-TT1:` 口令；未命中返回 `null`。
  static String? extractTokenFromText(String text) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final RegExpMatch? match = _tokenPattern.firstMatch(trimmed);
    return match?.group(0);
  }

  /// 将本地完整课表快照脱敏编码为紧凑 `AHPU-TT1:` 口令。
  static String encode(
    TimetableSnapshot snapshot, {
    required String label,
    DateTime? sharedAt,
  }) {
    final String cleanLabel = label.trim().isEmpty ? '我的课表' : label.trim();
    final DateTime ts = (sharedAt ?? DateTime.now()).toUtc();
    final List<List<Object>> compactSlots = <List<Object>>[];
    for (final CourseItem course in snapshot.courses) {
      final String courseName = course.name.trim();
      if (courseName.isEmpty) continue;
      for (final CourseSlot slot in course.slots) {
        final List<int> cleanWeeks = slot.weeks
            .where((int w) => w >= 1 && w <= 30)
            .toSet()
            .toList()
          ..sort();
        if (cleanWeeks.isEmpty) continue;
        final int day = slot.dayOfWeek.clamp(1, 7);
        final int start = slot.startNode.clamp(1, 12);
        final int end = slot.endNode.clamp(start, 12);
        compactSlots.add(<Object>[
          courseName,
          slot.room.trim(),
          day,
          start,
          end,
          cleanWeeks,
        ]);
      }
    }

    final Map<String, Object> payload = <String, Object>{
      'v': schemaVersion,
      'l': cleanLabel,
      't': snapshot.termCode.trim(),
      'at': ts.millisecondsSinceEpoch ~/ 1000,
      's': compactSlots,
    };

    final List<int> jsonBytes = utf8.encode(jsonEncode(payload));
    final List<int> compressed = GZipEncoder().encode(jsonBytes);
    final String b64 = base64Url.encode(compressed);
    return '$prefix$b64';
  }

  /// 解码 `AHPU-TT1:` 口令（支持传入整段 QQ/微信聊天文本）。
  static PartnerTimetable decode(
    String raw, {
    String? overrideLabel,
    String? id,
  }) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('课表口令不能为空，请先粘贴 AHPU-TT1 口令');
    }
    final String? token = extractTokenFromText(trimmed);
    if (token == null) {
      throw const FormatException('未识别到有效的 AHPU-TT1 课表口令，请检查前缀是否完整');
    }
    if (token.length > maxEncodedLength) {
      throw const FormatException('课表口令体积超出 40 KB 上限，已拒绝解析');
    }

    final String body = token.substring(prefix.length);
    if (body.isEmpty) {
      throw const FormatException('课表口令内容为空，请让对方重新生成');
    }

    final List<int> compressed;
    try {
      compressed = base64Url.decode(base64Url.normalize(body));
    } on FormatException {
      throw const FormatException('课表口令编码已损坏，请确认已完整复制');
    }

    if (compressed.length < 18 ||
        compressed[0] != 0x1f ||
        compressed[1] != 0x8b) {
      throw const FormatException('课表口令压缩头无效，数据可能已损坏');
    }

    // 预检 GZip 尾部 4 字节 ISIZE（小端无符号 32 位原长度），提前拦截明显压缩炸弹
    final int tailOffset = compressed.length - 4;
    final int declaredUncompressedSize =
        compressed[tailOffset] |
        (compressed[tailOffset + 1] << 8) |
        (compressed[tailOffset + 2] << 16) |
        (compressed[tailOffset + 3] << 24);
    if (declaredUncompressedSize > maxDecompressedBytes) {
      throw const FormatException('课表口令解压体积超出 128 KB 安全上限，已拒绝解析');
    }

    final List<int> decompressed;
    try {
      decompressed = GZipDecoder().decodeBytes(compressed);
    } catch (_) {
      throw const FormatException('课表口令解压失败，请让对方重新复制分享');
    }

    if (decompressed.length > maxDecompressedBytes) {
      throw const FormatException('课表口令解压体积超出 128 KB 安全上限，已拒绝解析');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(decompressed));
    } on FormatException {
      throw const FormatException('课表口令数据结构损坏，无法解析');
    }

    if (decoded is! Map) {
      throw const FormatException('课表口令格式异常，缺少有效根节点');
    }

    final int? version = (decoded['v'] as num?)?.toInt();
    if (version != schemaVersion) {
      throw FormatException('不支持的课表口令版本（v${version ?? '未知'}），请更新应用后重试');
    }

    final Object? rawSlots = decoded['s'];
    if (rawSlots is! List) {
      throw const FormatException('课表口令缺少课程时段列表');
    }
    if (rawSlots.length > maxSlotCount) {
      throw const FormatException('课表口令包含过多课程条目，已拒绝解析');
    }

    final List<PartnerCourseSlot> slots = <PartnerCourseSlot>[];
    for (final Object? entry in rawSlots) {
      if (entry is! List || entry.length < 6) {
        throw const FormatException('课表口令中的课程时段格式无效');
      }
      final String name = '${entry[0] ?? ''}'.trim();
      final String room = '${entry[1] ?? ''}'.trim();
      final int? day = (entry[2] as num?)?.toInt();
      final int? start = (entry[3] as num?)?.toInt();
      final int? end = (entry[4] as num?)?.toInt();
      final Object? rawWeeks = entry[5];
      if (name.isEmpty ||
          day == null ||
          day < 1 ||
          day > 7 ||
          start == null ||
          start < 1 ||
          start > 12 ||
          end == null ||
          end < start ||
          end > 12 ||
          rawWeeks is! List) {
        throw const FormatException('课表口令包含越界或非法的节次与周次信息');
      }
      final List<int> weeks = <int>[
        for (final Object? w in rawWeeks)
          if (w is num && w.toInt() >= 1 && w.toInt() <= 30) w.toInt(),
      ]..sort();
      if (weeks.isEmpty) continue;
      slots.add(
        PartnerCourseSlot(
          name: name,
          room: room,
          dayOfWeek: day,
          startNode: start,
          endNode: end,
          weeks: List<int>.unmodifiable(weeks),
        ),
      );
    }

    final String parsedLabel = '${decoded['l'] ?? ''}'.trim();
    final String finalLabel = (overrideLabel != null &&
            overrideLabel.trim().isNotEmpty)
        ? overrideLabel.trim()
        : (parsedLabel.isEmpty ? 'TA 的课表' : parsedLabel);
    final String termCode = '${decoded['t'] ?? ''}'.trim();
    final int? atSec = (decoded['at'] as num?)?.toInt();
    final DateTime sharedAt = atSec != null && atSec > 0
        ? DateTime.fromMillisecondsSinceEpoch(atSec * 1000, isUtc: true)
              .toLocal()
        : DateTime.now();

    return PartnerTimetable(
      id: id ?? 'partner_${DateTime.now().millisecondsSinceEpoch}',
      label: finalLabel,
      termCode: termCode,
      sharedAt: sharedAt,
      slots: List<PartnerCourseSlot>.unmodifiable(slots),
    );
  }
}

/// 一段双人共同空闲时间窗。
@immutable
class MutualFreeSlot {
  const MutualFreeSlot({
    required this.startNode,
    required this.endNode,
    required this.section,
    required this.timeRange,
    required this.suggestion,
  });

  final int startNode;
  final int endNode;

  /// 时段分组：`上午`、`下午` 或 `晚上`。
  final String section;

  /// 对应作息时间范围（如 `09:55-12:20`）。
  final String timeRange;

  /// 友好同行/自习建议（如 `可一起吃午饭/自习`）。
  final String suggestion;

  int get span => (endNode - startNode + 1).clamp(1, 12);

  String get nodeRangeLabel =>
      startNode == endNode ? '第 $startNode 节' : '第 $startNode-$endNode 节';

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MutualFreeSlot &&
        other.startNode == startNode &&
        other.endNode == endNode &&
        other.section == section &&
        other.timeRange == timeRange &&
        other.suggestion == suggestion;
  }

  @override
  int get hashCode =>
      Object.hash(startNode, endNode, section, timeRange, suggestion);
}

/// 计算单日 1..12 节中双人共同空闲的时间段（按上午 1..5 / 下午 6..9 / 晚上 10..12 自然分组）。
List<MutualFreeSlot> computeMutualFreeSlots({
  required List<ScheduledClass> myDay,
  required List<PartnerCourseSlot> partnerDay,
}) {
  final List<bool> busy = List<bool>.filled(13, false);
  for (final ScheduledClass sc in myDay) {
    final int s = sc.slot.startNode.clamp(1, 12);
    final int e = sc.slot.endNode.clamp(s, 12);
    for (int n = s; n <= e; n++) {
      busy[n] = true;
    }
  }
  for (final PartnerCourseSlot ps in partnerDay) {
    final int s = ps.startNode.clamp(1, 12);
    final int e = ps.endNode.clamp(s, 12);
    for (int n = s; n <= e; n++) {
      busy[n] = true;
    }
  }

  const List<({String section, int from, int to})> bands =
      <({String section, int from, int to})>[
        (section: '上午', from: 1, to: 5),
        (section: '下午', from: 6, to: 9),
        (section: '晚上', from: 10, to: 12),
      ];

  final List<MutualFreeSlot> results = <MutualFreeSlot>[];
  for (final ({String section, int from, int to}) band in bands) {
    int? runStart;
    for (int n = band.from; n <= band.to; n++) {
      if (!busy[n]) {
        runStart ??= n;
      } else if (runStart != null) {
        results.add(_buildFreeSlot(runStart, n - 1, band.section));
        runStart = null;
      }
    }
    if (runStart != null) {
      results.add(_buildFreeSlot(runStart, band.to, band.section));
    }
  }
  return List<MutualFreeSlot>.unmodifiable(results);
}

MutualFreeSlot _buildFreeSlot(int startNode, int endNode, String section) {
  final String startClock = AhpuCalendar.standardPeriods[startNode - 1].start;
  final String endClock = AhpuCalendar.standardPeriods[endNode - 1].end;
  final String suggestion = switch (section) {
    '上午' when startNode == 1 && endNode == 5 => '上午全空 · 可约早饭/图书馆自习与午饭',
    '上午' when endNode == 5 => '可一起吃午饭/自习',
    '上午' when startNode == 1 => '无早八 · 可一起吃早饭/自习',
    '上午' => '上午共同空课 · 适合去图书馆自习',
    '下午' when startNode == 6 && endNode == 9 => '下午全空 · 适合自习/喝奶茶/约饭',
    '下午' when endNode == 9 => '可一起自习/提前吃晚饭',
    '下午' => '下午共同空课 · 适合图书馆自习',
    _ when startNode == 10 && endNode == 12 => '晚间全空 · 可约晚饭/操场散步/自习',
    _ => '晚间共同空课 · 适合自习或校园散步',
  };
  return MutualFreeSlot(
    startNode: startNode,
    endNode: endNode,
    section: section,
    timeRange: '$startClock-$endClock',
    suggestion: suggestion,
  );
}

/// 搭子此刻实时状态阶段。
enum PartnerLiveStatusPhase { inClass, upcoming, free }

/// 搭子在指定时刻的实时状态快照。
@immutable
class PartnerLiveStatus {
  const PartnerLiveStatus({
    required this.phase,
    required this.summary,
    required this.detail,
    this.currentSlot,
    this.nextSlot,
  });

  final PartnerLiveStatusPhase phase;

  /// 顶部状态横幅主文案（如 `上课中 · 高等数学 @ 2教305` / `下节 14:30 · 大学物理` / `此刻空闲`）。
  final String summary;

  /// 辅助细节（节次与时间或今日余课说明）。
  final String detail;

  final PartnerCourseSlot? currentSlot;
  final PartnerCourseSlot? nextSlot;
}

/// 推算搭子在 [now] 时刻的实时上课状态（上课中 / 下节预告 / 此刻空闲）。
PartnerLiveStatus resolvePartnerLiveStatus(
  PartnerTimetable partner,
  DateTime now,
) {
  final AhpuSemesterCalendar sem = AhpuCalendar.semesterForDate(now);
  final int week = sem.weekOf(now);
  if (week < 1 || week > sem.maxWeeks) {
    return const PartnerLiveStatus(
      phase: PartnerLiveStatusPhase.free,
      summary: '此刻空闲',
      detail: '当前处于假期或非教学周',
    );
  }

  final List<PartnerCourseSlot> todaySlots = partner.slotsOn(
    week: week,
    dayOfWeek: now.weekday,
  );
  if (todaySlots.isEmpty) {
    return const PartnerLiveStatus(
      phase: PartnerLiveStatusPhase.free,
      summary: '此刻空闲',
      detail: 'TA 今日全天无课',
    );
  }

  final int curMin = now.hour * 60 + now.minute;
  PartnerCourseSlot? nextSlot;

  for (final PartnerCourseSlot slot in todaySlots) {
    final AhpuBellPeriod startPeriod =
        AhpuCalendar.standardPeriods[(slot.startNode - 1).clamp(0, 11)];
    final AhpuBellPeriod endPeriod =
        AhpuCalendar.standardPeriods[(slot.endNode - 1).clamp(0, 11)];
    final int sMin = startPeriod.startMinutes;
    final int eMin = endPeriod.endMinutes;

    if (curMin >= sMin && curMin < eMin) {
      final int remain = eMin - curMin;
      final String roomSuffix = slot.room.isNotEmpty ? ' @ ${slot.room}' : '';
      return PartnerLiveStatus(
        phase: PartnerLiveStatusPhase.inClass,
        summary: '上课中 · ${slot.name}$roomSuffix',
        detail: '${slot.nodeRangeLabel}（${slot.clockRangeLabel}）· 距下课 $remain 分钟',
        currentSlot: slot,
      );
    }

    if (curMin < sMin && nextSlot == null) {
      nextSlot = slot;
    }
  }

  if (nextSlot != null) {
    final AhpuBellPeriod startPeriod =
        AhpuCalendar.standardPeriods[(nextSlot.startNode - 1).clamp(0, 11)];
    final String roomSuffix = nextSlot.room.isNotEmpty
        ? ' @ ${nextSlot.room}'
        : '';
    return PartnerLiveStatus(
      phase: PartnerLiveStatusPhase.upcoming,
      summary: '下节 ${startPeriod.start} · ${nextSlot.name}$roomSuffix',
      detail: '${nextSlot.nodeRangeLabel}（${nextSlot.clockRangeLabel}）',
      nextSlot: nextSlot,
    );
  }

  return const PartnerLiveStatus(
    phase: PartnerLiveStatusPhase.free,
    summary: '此刻空闲',
    detail: 'TA 今日课程已全部结束',
  );
}

/// 轻量多搭子课表持久化仓库（复用 `HotCache` 分区 `timetable`，键名 `partners`）。
class PartnerTimetableStore extends ChangeNotifier {
  PartnerTimetableStore({HotCache? cache})
      : _cache = cache ?? HotCache.instance;

  static final PartnerTimetableStore instance = PartnerTimetableStore();
  static final ScopedLogger _log = AppLog.logger('features.timetable.partner');

  static const String cachePartition = 'timetable';
  static const String cacheKey = 'partners';

  final HotCache _cache;
  List<PartnerTimetable> _partners = const <PartnerTimetable>[];
  String? _activePartnerId;

  List<PartnerTimetable> get partners =>
      List<PartnerTimetable>.unmodifiable(_partners);

  String? get activePartnerId => _activePartnerId;

  bool get isEmpty => _partners.isEmpty;

  /// 当前选中的搭子课表；若未显式选中则返回列表首位。
  PartnerTimetable? get activePartner {
    if (_partners.isEmpty) return null;
    if (_activePartnerId != null) {
      for (final PartnerTimetable item in _partners) {
        if (item.id == _activePartnerId) return item;
      }
    }
    return _partners.first;
  }

  /// 从内存热缓存同步预热（供首帧无闪烁直出）。
  void hydrateSync() {
    final Object? raw = _cache.getSync<Object>(cachePartition, cacheKey);
    _applyRaw(raw);
  }

  /// 异步确保磁盘分区已加载并更新状态。
  Future<void> load() async {
    await _cache.loadPartition(cachePartition);
    hydrateSync();
    notifyListeners();
  }

  void _applyRaw(Object? raw) {
    if (raw is Map) {
      final Object? rawItems = raw['items'];
      final List<PartnerTimetable> parsed = <PartnerTimetable>[];
      if (rawItems is List) {
        for (final Object? entry in rawItems) {
          if (entry is Map) {
            try {
              parsed.add(
                PartnerTimetable.fromJson(Map<String, dynamic>.from(entry)),
              );
            } catch (error) {
              _log.warning('partner.parse_skipped', error: error);
            }
          }
        }
      }
      _partners = List<PartnerTimetable>.unmodifiable(parsed);
      final String? savedActive = raw['activeId'] as String?;
      if (savedActive != null &&
          _partners.any((PartnerTimetable p) => p.id == savedActive)) {
        _activePartnerId = savedActive;
      } else {
        _activePartnerId = _partners.isEmpty ? null : _partners.first.id;
      }
    } else if (raw is List) {
      final List<PartnerTimetable> parsed = <PartnerTimetable>[
        for (final Object? entry in raw)
          if (entry is Map)
            PartnerTimetable.fromJson(Map<String, dynamic>.from(entry)),
      ];
      _partners = List<PartnerTimetable>.unmodifiable(parsed);
      _activePartnerId = _partners.isEmpty ? null : _partners.first.id;
    }
  }

  /// 新增或覆盖一位搭子课表，并自动切换为当前查看对象。
  Future<void> addOrUpdatePartner(PartnerTimetable partner) async {
    final List<PartnerTimetable> next = <PartnerTimetable>[
      for (final PartnerTimetable existing in _partners)
        if (existing.id != partner.id) existing,
      partner,
    ];
    _partners = List<PartnerTimetable>.unmodifiable(next);
    _activePartnerId = partner.id;
    notifyListeners();
    await _persist();
  }

  /// 重命名指定搭子的备注名（如 `对象`、`室友`）。
  Future<void> renamePartner(String id, String newLabel) async {
    final String clean = newLabel.trim();
    if (clean.isEmpty) return;
    bool changed = false;
    final List<PartnerTimetable> next = <PartnerTimetable>[
      for (final PartnerTimetable item in _partners)
        if (item.id == id)
          () {
            changed = true;
            return item.copyWith(label: clean);
          }()
        else
          item,
    ];
    if (!changed) return;
    _partners = List<PartnerTimetable>.unmodifiable(next);
    notifyListeners();
    await _persist();
  }

  /// 删除指定搭子课表。
  Future<void> removePartner(String id) async {
    final List<PartnerTimetable> next = _partners
        .where((PartnerTimetable item) => item.id != id)
        .toList(growable: false);
    if (next.length == _partners.length) return;
    _partners = List<PartnerTimetable>.unmodifiable(next);
    if (_activePartnerId == id) {
      _activePartnerId = _partners.isEmpty ? null : _partners.first.id;
    }
    notifyListeners();
    await _persist();
  }

  /// 切换当前展示的搭子。
  Future<void> selectPartner(String id) async {
    if (_activePartnerId == id) return;
    if (!_partners.any((PartnerTimetable item) => item.id == id)) return;
    _activePartnerId = id;
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    await _cache.put(cachePartition, cacheKey, <String, dynamic>{
      'activeId': _activePartnerId,
      'items': <Map<String, dynamic>>[
        for (final PartnerTimetable item in _partners) item.toJson(),
      ],
    });
  }
}
