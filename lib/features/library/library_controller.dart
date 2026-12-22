import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/net/http_pool.dart';

/// 馆藏检索字段。
enum LibrarySearchField {
  keyword('keyWord', '关键词'),
  title('title', '题名'),
  author('author', '作者'),
  isbn('isbn', 'ISBN');

  const LibrarySearchField(this.apiKey, this.label);
  final String apiKey;
  final String label;
}

/// 馆藏书目摘要。
@immutable
class LibraryBook {
  const LibraryBook({
    required this.recordId,
    required this.title,
    this.author = '',
    this.publisher = '',
    this.publishYear = '',
    this.callNo = '',
    this.isbn = '',
    this.availableCount = 0,
    this.totalCount = 0,
  });

  final String recordId;
  final String title;
  final String author;
  final String publisher;
  final String publishYear;
  final String callNo;
  final String isbn;
  final int availableCount;
  final int totalCount;
}

/// 超星图星 OPAC 图书馆馆藏检索控制器（直连公网，零门户依赖）。
class LibraryController extends ChangeNotifier {
  LibraryController({HttpPool? pool}) : _pool = pool ?? HttpPool.instance;

  static final LibraryController instance = LibraryController();
  static final ScopedLogger _log = AppLog.logger('features.library');

  static const String _groupCode = '800604';
  static Uri get searchUri =>
      Uri.https(CampusHosts.opac, '/find/unify/search');
  static Uri get personalCenterUri =>
      Uri.parse('https://${CampusHosts.opac}/#/personalCenter');

  final HttpPool _pool;

  List<LibraryBook> _books = <LibraryBook>[];
  bool _loading = false;
  int _reqSeq = 0;
  String _lastQuery = '';
  LibrarySearchField _lastField = LibrarySearchField.keyword;
  int _page = 1;
  String? _error;
  int _total = 0;

  List<LibraryBook> get books => List<LibraryBook>.unmodifiable(_books);
  bool get loading => _loading;
  String? get error => _error;
  int get total => _total;
  bool get hasMore => _books.length < _total && _lastQuery.isNotEmpty;

  Future<void> loadMore() async {
    if (_loading || !hasMore) return;
    await search(_lastQuery, field: _lastField, page: _page + 1);
  }

  Future<void> retry() async {
    if (_lastQuery.isEmpty) return;
    await search(_lastQuery, field: _lastField, page: 1);
  }

  Future<void> search(
    String keyword, {
    LibrarySearchField field = LibrarySearchField.keyword,
    int page = 1,
  }) async {
    final String q = keyword.trim();
    if (q.isEmpty) return;
    if (page > 1 && _loading) return;

    final int mySeq = ++_reqSeq;
    _lastQuery = q;
    _lastField = field;
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final Response<dynamic> res = await _pool.publicDio.post<dynamic>(
        searchUri.toString(),
        data: <String, Object?>{
          'searchField': field.apiKey,
          'searchFieldContent': q,
          'page': page,
          'rows': 20,
          'sortField': 'relevance',
          'sortClause': 'asc',
          'matchMode': '2',
          'resourceType': const <String>[],
        },
        options: Options(
          contentType: Headers.jsonContentType,
          headers: <String, dynamic>{
            'Accept': 'application/json, text/plain, */*',
            'groupcode': _groupCode,
            'x-lang': 'CHI',
            'Referer': 'https://${CampusHosts.opac}/',
            'Origin': 'https://${CampusHosts.opac}',
          },
        ),
      );
      if (mySeq != _reqSeq) return;
      final parsed = parseChaoxingSearch(res.data);
      _books = page == 1 ? parsed.books : <LibraryBook>[..._books, ...parsed.books];
      _total = parsed.total;
      _page = page;
    } catch (error, stackTrace) {
      if (mySeq != _reqSeq) return;
      _error = '馆藏检索失败，请稍后重试';
      _log.warning('library.search_failed', error: error, stackTrace: stackTrace);
    } finally {
      if (mySeq == _reqSeq) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// 纯函数解析超星 OPAC `/find/unify/search` JSON 响应。
  static ({List<LibraryBook> books, int total}) parseChaoxingSearch(Object? raw) {
    final Object? decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! Map || decoded['success'] != true) {
      throw const FormatException('OPAC 馆藏检索响应异常');
    }
    final Object? data = decoded['data'];
    if (data is! Map) {
      return (books: const <LibraryBook>[], total: 0);
    }
    final int total = int.tryParse('${data['numFound'] ?? 0}') ?? 0;
    final List<dynamic> list =
        (data['searchResult'] as List<dynamic>?) ?? const <dynamic>[];
    final List<LibraryBook> books = <LibraryBook>[];
    for (final Object? item in list) {
      if (item is! Map) continue;
      final String title = '${item['title'] ?? ''}'.trim();
      if (title.isEmpty) continue;
      books.add(
        LibraryBook(
          recordId: '${item['recordId'] ?? item['id'] ?? ''}',
          title: title,
          author: '${item['author'] ?? ''}'.trim(),
          publisher: '${item['publisher'] ?? ''}'.trim(),
          publishYear: '${item['publishYear'] ?? ''}'.trim(),
          callNo: '${item['callNoOne'] ?? item['callNo'] ?? ''}'.trim(),
          isbn: '${item['isbn'] ?? ''}'.trim(),
          availableCount:
              int.tryParse('${item['onShelfCountI'] ?? item['availableCount'] ?? 0}') ?? 0,
          totalCount:
              int.tryParse('${item['physicalCount'] ?? item['totalCount'] ?? 0}') ?? 0,
        ),
      );
    }
    return (books: books, total: total);
  }
}
