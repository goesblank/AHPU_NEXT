import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/net/html_parser.dart';
import '../../core/net/http_pool.dart';
import '../../core/storage/hot_cache.dart';

/// 信息公告来源通道。
enum BulletinSource {
  jwc('jwc', '教务处'),
  www('www', '学校主站');

  const BulletinSource(this.id, this.label);
  final String id;
  final String label;

  Uri get entryUri => switch (this) {
    BulletinSource.jwc => Uri.https(CampusHosts.jwc, '/'),
    BulletinSource.www => Uri.https(CampusHosts.www, '/'),
  };
}

/// 单条校园公告条目。
@immutable
class BulletinItem {
  const BulletinItem({
    required this.title,
    required this.url,
    required this.source,
    this.date = '',
  });

  final String title;
  final String url;
  final BulletinSource source;
  final String date;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'title': title,
    'url': url,
    'source': source.id,
    'date': date,
  };

  factory BulletinItem.fromJson(Map<String, dynamic> json) => BulletinItem(
    title: '${json['title'] ?? ''}',
    url: '${json['url'] ?? ''}',
    source: json['source'] == 'www' ? BulletinSource.www : BulletinSource.jwc,
    date: '${json['date'] ?? ''}',
  );
}

/// 教务处/学校主站 Webplus 公告栏与关键词订阅控制器。
class BulletinController extends ChangeNotifier {
  BulletinController({
    HttpPool? pool,
    HotCache? cache,
  }) : _pool = pool ?? HttpPool.instance,
       _cache = cache ?? HotCache.instance;

  static final BulletinController instance = BulletinController();
  static final ScopedLogger _log = AppLog.logger('features.bulletin');

  final HttpPool _pool;
  final HotCache _cache;

  List<BulletinItem> _items = <BulletinItem>[];
  List<String> _keywords = <String>[];
  bool _loading = false;
  String? _error;

  List<BulletinItem> get items => List<BulletinItem>.unmodifiable(_items);
  List<String> get keywords => List<String>.unmodifiable(_keywords);
  bool get loading => _loading;
  String? get error => _error;

  /// 命中用户订阅关键词的最新公告列表。
  List<BulletinItem> get subscribedMatches {
    if (_keywords.isEmpty) return const <BulletinItem>[];
    return _items
        .where(
          (BulletinItem item) => _keywords.any(
            (String k) => item.title.toLowerCase().contains(k.toLowerCase()),
          ),
        )
        .toList(growable: false);
  }

  void hydrateSync() {
    final Object? rawItems = _cache.getSync<Object>('bulletin', 'items');
    if (rawItems is List) {
      _items = <BulletinItem>[
        for (final Object? i in rawItems)
          if (i is Map) BulletinItem.fromJson(Map<String, dynamic>.from(i)),
      ];
    }
    final Object? rawKw = _cache.getSync<Object>('bulletin', 'keywords');
    if (rawKw is List) {
      _keywords = rawKw.map((Object? e) => '$e'.trim()).where((String e) => e.isNotEmpty).toList();
    }
  }

  Future<void> addKeyword(String keyword) async {
    final String k = keyword.trim();
    if (k.isEmpty || _keywords.contains(k)) return;
    _keywords = <String>[..._keywords, k];
    notifyListeners();
    await _cache.put('bulletin', 'keywords', _keywords);
  }

  Future<void> removeKeyword(String keyword) async {
    _keywords = _keywords.where((String k) => k != keyword).toList();
    notifyListeners();
    await _cache.put('bulletin', 'keywords', _keywords);
  }

  Future<void> refresh() async {
    if (_loading) return;
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final List<BulletinItem> merged = <BulletinItem>[];
      for (final BulletinSource src in BulletinSource.values) {
        try {
          final Response<dynamic> res = await _pool.publicDio.get<dynamic>(
            src.entryUri.toString(),
            options: Options(responseType: ResponseType.plain),
          );
          merged.addAll(
            parseWebplusListHtml('${res.data ?? ''}', baseUri: src.entryUri, source: src),
          );
        } catch (e) {
          _log.warning('bulletin.source_failed', fields: <String, Object?>{'source': src.id}, error: e);
        }
      }

      if (merged.isEmpty) {
        _error = '未能加载官网公告，请检查网络后重试';
      } else {
        merged.sort((BulletinItem a, BulletinItem b) => b.date.compareTo(a.date));
        _items = merged;
        await _cache.put(
          'bulletin',
          'items',
          merged.take(80).map((BulletinItem e) => e.toJson()).toList(),
        );
      }
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// 纯函数解析高校 Webplus 列表 HTML（支持 `/YYYY/MMDD/c...a.../page.htm` 与 `/info/.../*.htm`）。
  static List<BulletinItem> parseWebplusListHtml(
    String html, {
    required Uri baseUri,
    required BulletinSource source,
  }) {
    final RegExp anchorRe = RegExp(
      r'''<a\b[^>]*href=["']([^"']*(?:/c\d+a\d+/page\.htm|/info/[^"']+\.htm)[^"']*)["'][^>]*>([\s\S]*?)</a>''',
      caseSensitive: false,
    );
    final RegExp dateRe = RegExp(r'\b(20\d{2}-\d{2}-\d{2})\b');
    final Set<String> seenUrls = <String>{};
    final List<BulletinItem> out = <BulletinItem>[];

    for (final RegExpMatch m in anchorRe.allMatches(html)) {
      final String rawHref = m.group(1)!.trim();
      final String title = stripHtmlText(m.group(2)!);
      if (title.length < 4) continue;
      final Uri resolved;
      try {
        resolved = baseUri.resolve(rawHref);
      } on FormatException {
        continue;
      }
      final String url = resolved.toString();
      if (!seenUrls.add(url)) continue;

      final int endWindow = (m.end + 220).clamp(0, html.length);
      final String nearby = html.substring(m.start, endWindow);
      final String date = dateRe.firstMatch(nearby)?.group(1) ?? '';

      out.add(
        BulletinItem(
          title: title,
          url: url,
          source: source,
          date: date,
        ),
      );
    }
    return out;
  }
}
