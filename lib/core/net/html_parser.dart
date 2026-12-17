/// 轻量 HTML 表格与键值信息表解析器（供教务课表、考试、学业与成绩模块共用）。
library;

/// 解析后的单张 HTML 表格数据。
class HtmlTableData {
  const HtmlTableData({
    required this.headers,
    required this.rows,
  });

  final List<String> headers;
  final List<List<String>> rows;

  /// 将每行数据映射为 `表头名 -> 单元格文本` 字典列表。
  List<Map<String, String>> toMaps() {
    final List<Map<String, String>> result = <Map<String, String>>[];
    for (final List<String> row in rows) {
      final Map<String, String> map = <String, String>{};
      for (int i = 0; i < headers.length && i < row.length; i++) {
        final String key = headers[i].trim();
        if (key.isNotEmpty) {
          map[key] = row[i].trim();
        }
      }
      if (map.isNotEmpty) result.add(map);
    }
    return result;
  }
}

/// 清理 HTML 标签、实体并折叠多余空白。
String stripHtmlText(String raw) {
  if (raw.isEmpty) return '';
  return raw
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

final RegExp _tableRe = RegExp(
  r'<table\b[^>]*>([\s\S]*?)</table>',
  caseSensitive: false,
);
final RegExp _rowRe = RegExp(
  r'<tr\b[^>]*>([\s\S]*?)</tr>',
  caseSensitive: false,
);
final RegExp _cellRe = RegExp(
  r'<t[hd]\b[^>]*>([\s\S]*?)</t[hd]>',
  caseSensitive: false,
);

/// 提取 HTML 中全部 `<table>` 的原始二维单元格行（兼容 `<th>` 与 `<td>` 表头）。
List<List<List<String>>> extractAllRawTables(String html) {
  final List<List<List<String>>> tables = <List<List<String>>>[];
  for (final RegExpMatch tm in _tableRe.allMatches(html)) {
    final String tableBody = tm.group(1) ?? '';
    final List<List<String>> rows = <List<String>>[];
    for (final RegExpMatch rm in _rowRe.allMatches(tableBody)) {
      final String rowBody = rm.group(1) ?? '';
      final List<String> cells = <String>[
        for (final RegExpMatch cm in _cellRe.allMatches(rowBody))
          stripHtmlText(cm.group(1) ?? ''),
      ];
      if (cells.isNotEmpty) rows.add(cells);
    }
    if (rows.isNotEmpty) tables.add(rows);
  }
  return tables;
}

/// 提取全部标准数据表（首行作为表头，其余行作为数据行）。
List<HtmlTableData> parseAllHtmlTables(String html) {
  final List<HtmlTableData> out = <HtmlTableData>[];
  for (final List<List<String>> rawRows in extractAllRawTables(html)) {
    if (rawRows.length < 2) continue;
    out.add(
      HtmlTableData(
        headers: rawRows.first,
        rows: rawRows.sublist(1),
      ),
    );
  }
  return out;
}

/// 从树维 EAMS 信息表（相邻 `label:` / `value` 成对单元格）提取键值映射。
Map<String, String> parseHtmlInfoTable(String html) {
  final Map<String, String> result = <String, String>{};
  for (final List<List<String>> table in extractAllRawTables(html)) {
    for (final List<String> row in table) {
      for (int i = 0; i + 1 < row.length; i += 2) {
        final String key = row[i].replaceAll(RegExp(r'[:：]\s*$'), '').trim();
        final String value = row[i + 1].trim();
        if (key.isNotEmpty && value.isNotEmpty) {
          result.putIfAbsent(key, () => value);
        }
      }
    }
  }
  return result;
}
