import 'dart:convert';

import 'package:dio/dio.dart';

import '../config/campus_config.dart';
import '../storage/hot_cache.dart';
import 'ahpu_auth_engine.dart';
import 'auth_exceptions.dart';
import 'campus_services.dart';

/// 微校园服务大厅单个微应用条目。
class WxsmartAppItem {
  const WxsmartAppItem({
    required this.category,
    required this.functionCode,
    required this.functionName,
    required this.webUrl,
    this.iconUrl = '',
  });

  final String category;
  final String functionCode;
  final String functionName;
  final String webUrl;
  final String iconUrl;

  Uri? get resolvedUri {
    final String trimmed = webUrl.trim();
    if (trimmed.isEmpty ||
        trimmed == '#' ||
        trimmed.toLowerCase() == 'null' ||
        trimmed.toLowerCase().startsWith('javascript:')) {
      return null;
    }
    final Uri? parsed = Uri.tryParse(trimmed);
    if (parsed == null) return null;
    final Uri absolute = parsed.hasScheme
        ? parsed
        : WxsmartHallClient.hallIndexUri.resolveUri(parsed);
    final String scheme = absolute.scheme.toLowerCase();
    if ((scheme != 'http' && scheme != 'https') || absolute.host.isEmpty) {
      return null;
    }
    return absolute;
  }

  bool get hasUsableUrl => resolvedUri != null;
}

/// 微校园微应用目录快照。
class WxsmartCatalog {
  const WxsmartCatalog({
    required this.items,
    required this.fetchedAt,
    this.identity,
  });

  final List<WxsmartAppItem> items;
  final DateTime fetchedAt;
  final String? identity;

  List<WxsmartAppItem> get usableItems => items
      .where((WxsmartAppItem e) => e.hasUsableUrl)
      .toList(growable: false);

  Map<String, List<WxsmartAppItem>> get usableByCategory {
    final Map<String, List<WxsmartAppItem>> map = <String, List<WxsmartAppItem>>{};
    for (final WxsmartAppItem item in usableItems) {
      final String cat = item.category.trim().isEmpty
          ? '校园服务'
          : item.category.trim();
      (map[cat] ??= <WxsmartAppItem>[]).add(item);
    }
    return map;
  }
}

/// 面向具体功能的微校园入口匹配预设。
class WxsmartPreset {
  const WxsmartPreset({
    required this.slotId,
    required this.displayName,
    this.exactNames = const <String>[],
    this.nameKeywords = const <String>[],
    this.excludeNameKeywords = const <String>[],
    this.urlKeywords = const <String>[],
    this.excludeUrlKeywords = const <String>[],
  });

  final String slotId;
  final String displayName;
  final List<String> exactNames;
  final List<String> nameKeywords;
  final List<String> excludeNameKeywords;
  final List<String> urlKeywords;
  final List<String> excludeUrlKeywords;

  static const WxsmartPreset mobileJwxt = WxsmartPreset(
    slotId: 'mobile-jwxt',
    displayName: '移动教务',
    exactNames: <String>['移动教务', '掌上教务', '微教务'],
    nameKeywords: <String>['移动教务', '掌上教务', '微教务', '空教室', '教务'],
    excludeNameKeywords: <String>['教务处', '通知', '公告', '新闻', '指南'],
    urlKeywords: <String>['yd.xjwxt', '/app-web', '/app-ws'],
  );

  static const WxsmartPreset librarySeat = WxsmartPreset(
    slotId: 'library-seat',
    displayName: '图书馆座位预约',
    exactNames: <String>['座位预约', '图书馆座位预约', '图书座位预约', '图书馆选座', '空间预约'],
    nameKeywords: <String>['座位预约', '图书馆座位', '选座', '研习间', '研修间', '空间预约', '座位'],
    excludeNameKeywords: <String>['馆藏', '书目', '借阅', '电子资源', '期刊', '检索'],
    urlKeywords: <String>['seat', 'ic.', 'reserve', 'studyroom', 'kjyy', 'zwyy'],
    excludeUrlKeywords: <String>['opac.'],
  );

  WxsmartAppItem? match(
    Iterable<WxsmartAppItem> items, {
    String? preferredCode,
  }) {
    final List<WxsmartAppItem> usable = items
        .where((WxsmartAppItem e) => e.hasUsableUrl)
        .toList(growable: false);
    if (preferredCode != null && preferredCode.isNotEmpty) {
      for (final WxsmartAppItem item in usable) {
        if (item.functionCode == preferredCode) return item;
      }
    }
    WxsmartAppItem? best;
    int bestScore = 0;
    for (final WxsmartAppItem item in usable) {
      final int score = _score(item);
      if (score > bestScore) {
        bestScore = score;
        best = item;
      }
    }
    return bestScore >= 30 ? best : null;
  }

  int _score(WxsmartAppItem item) {
    final String name = item.functionName.trim().toLowerCase();
    final String url = (item.resolvedUri?.toString() ?? '').toLowerCase();
    for (final String exact in exactNames) {
      if (name == exact.toLowerCase()) return 120;
    }
    for (final String ex in excludeNameKeywords) {
      if (name.contains(ex.toLowerCase())) return 0;
    }
    for (final String ex in excludeUrlKeywords) {
      if (url.contains(ex.toLowerCase())) return 0;
    }
    int score = 0;
    for (int i = 0; i < nameKeywords.length; i++) {
      if (name.contains(nameKeywords[i].toLowerCase())) {
        score += (60 - i * 6).clamp(20, 60);
        break;
      }
    }
    for (int i = 0; i < urlKeywords.length; i++) {
      if (url.contains(urlKeywords[i].toLowerCase())) {
        score += (55 - i * 5).clamp(20, 55);
        break;
      }
    }
    return score;
  }
}

/// 微校园服务大厅目录客户端（单飞并发 + 10 分钟内存热缓存）。
class WxsmartHallClient {
  WxsmartHallClient({
    AhpuAuthEngine? auth,
    HotCache? cache,
  }) : _auth = auth ?? AhpuAuthEngine.instance,
       _cache = cache ?? HotCache.instance;

  static final WxsmartHallClient instance = WxsmartHallClient();
  static const WxsmartContract _contract = WxsmartContract();
  static const Duration cacheTtl = Duration(minutes: 10);

  static Uri get hallIndexUri =>
      Uri.parse('http://${CampusHosts.wxsmart}/newpage/html/index.html');
  static Uri get userInfoUri =>
      Uri.parse('http://${CampusHosts.wxsmart}/microcampus/api/getUserInfo');
  static Uri get functionListUri =>
      Uri.parse('http://${CampusHosts.wxsmart}/microcampus/api/functionList');

  final AhpuAuthEngine _auth;
  final HotCache _cache;
  WxsmartCatalog? _cached;
  Future<WxsmartCatalog>? _inflight;
  int _cacheEpoch = 0;
  String? _lastStudentId;

  void _syncAccountScope() {
    final String? sid = _auth.credential.value?.studentId;
    if (sid != _lastStudentId) {
      _lastStudentId = sid;
      clearMemoryCache();
    }
  }

  Future<WxsmartCatalog> loadCatalog({bool forceRefresh = false}) {
    _syncAccountScope();
    final WxsmartCatalog? cached = _cached;
    if (!forceRefresh &&
        cached != null &&
        DateTime.now().difference(cached.fetchedAt) < cacheTtl) {
      return Future<WxsmartCatalog>.value(cached);
    }
    if (_inflight != null) {
      return _inflight!;
    }
    final int epoch = _cacheEpoch;
    late final Future<WxsmartCatalog> task;
    task = _fetchCatalog(epoch).whenComplete(() {
      if (identical(_inflight, task)) _inflight = null;
    });
    _inflight = task;
    return task;
  }

  Future<String?> readPreferredCode(String slotId) =>
      _cache.get<String>('wxsmart', 'pref_$slotId');

  Future<void> savePreferredCode(String slotId, String code) =>
      _cache.put('wxsmart', 'pref_$slotId', code);

  void clearMemoryCache() {
    _cacheEpoch++;
    _cached = null;
    _inflight = null;
  }

  Future<WxsmartCatalog> _fetchCatalog(int epoch) async {
    final String? identity = await _fetchIdentity();
    final Response<dynamic> res = await _auth.execute(
      _contract,
      () => RequestOptions(
        path: functionListUri.toString(),
        method: 'POST',
        data: jsonEncode(<String, Object?>{
          if (identity != null && identity.isNotEmpty) 'identity': identity,
        }),
        contentType: Headers.jsonContentType,
        headers: <String, dynamic>{
          'Accept': 'application/json, text/plain, */*',
          'Referer': hallIndexUri.toString(),
          'Origin': 'http://${CampusHosts.wxsmart}',
        },
      ),
    );
    ServiceContract.requireOk(
      res,
      service: _contract.id,
      endpoint: '/microcampus/api/functionList',
    );
    final WxsmartCatalog catalog = parseCatalogResponse(
      res.data,
      identity: identity,
    );
    if (epoch == _cacheEpoch) {
      _cached = catalog;
    }
    return catalog;
  }

  Future<String?> _fetchIdentity() async {
    try {
      final Response<dynamic> res = await _auth.execute(
        _contract,
        () => RequestOptions(
          path: userInfoUri.toString(),
          method: 'POST',
          data: jsonEncode(const <String, Object?>{'type': 1}),
          contentType: Headers.jsonContentType,
          headers: <String, dynamic>{
            'Accept': 'application/json, text/plain, */*',
            'Referer': hallIndexUri.toString(),
            'Origin': 'http://${CampusHosts.wxsmart}',
          },
        ),
      );
      final Map<String, dynamic>? map = _decodeJsonMap(res.data);
      final Object? data = map?['data'];
      if (data is Map) {
        final String id = '${data['identity'] ?? ''}'.trim();
        return id.isEmpty ? null : id;
      }
      return null;
    } on CampusAuthError {
      rethrow;
    } on CampusCredentialError {
      rethrow;
    } on CampusNetworkError {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  static WxsmartCatalog parseCatalogResponse(
    Object? raw, {
    String? identity,
  }) {
    final Map<String, dynamic>? map = _decodeJsonMap(raw);
    if (map == null) {
      throw const CampusServiceError(
        '服务大厅目录响应格式异常，请稍后重试',
        code: 'wxsmart_invalid_json',
      );
    }
    final String code = '${map['code'] ?? ''}'.trim();
    if (code.isNotEmpty && code != '0000' && code != '0' && code != '200') {
      throw CampusServiceError(
        '服务大厅返回异常状态（$code）',
        code: 'wxsmart_rejected',
      );
    }
    final Object? data = map['data'];
    final List<WxsmartAppItem> items = <WxsmartAppItem>[];
    if (data is Map) {
      for (final MapEntry<dynamic, dynamic> entry in data.entries) {
        final String cat = '${entry.key}'.trim();
        if (entry.value is! List) continue;
        for (final Object? el in entry.value as List<dynamic>) {
          final WxsmartAppItem? parsed = _parseItem(el, cat);
          if (parsed != null) items.add(parsed);
        }
      }
    } else if (data is List) {
      for (final Object? el in data) {
        final WxsmartAppItem? parsed = _parseItem(el, '校园服务');
        if (parsed != null) items.add(parsed);
      }
    }
    return WxsmartCatalog(
      items: List<WxsmartAppItem>.unmodifiable(items),
      fetchedAt: DateTime.now(),
      identity: identity,
    );
  }

  static WxsmartAppItem? _parseItem(Object? raw, String category) {
    if (raw is! Map) return null;
    final String name = '${raw['functionName'] ?? raw['name'] ?? ''}'.trim();
    if (name.isEmpty) return null;
    final String code = '${raw['functionCode'] ?? raw['code'] ?? name}'.trim();
    final String webUrl = '${raw['webUrl'] ?? raw['url'] ?? ''}'.trim();
    final String iconUrl = '${raw['iconUrl'] ?? ''}'.trim();
    return WxsmartAppItem(
      category: category,
      functionCode: code,
      functionName: name,
      webUrl: webUrl,
      iconUrl: iconUrl,
    );
  }

  static Map<String, dynamic>? _decodeJsonMap(Object? raw) {
    Object? value = raw;
    if (value is String) {
      final String t = value.trim();
      if (t.isEmpty) return null;
      try {
        value = jsonDecode(t);
      } on FormatException {
        return null;
      }
    }
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }
}
