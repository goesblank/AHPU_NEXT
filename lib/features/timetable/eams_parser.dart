import 'dart:math' as math;

import '../../core/net/html_parser.dart';
import 'timetable_models.dart';

/// 教务课表/考试入口页上下文参数。
class EamsPageContext {
  const EamsPageContext({
    required this.ids,
    required this.currentSemesterId,
    required this.tagId,
    required this.examBatches,
  });

  final String ids;
  final String currentSemesterId;
  final String tagId;
  final List<({String id, String name})> examBatches;
}

/// 安徽工程大学树维 EAMS 课表与考试纯函数解析器。
///
/// 内置 4 级教师名解析链路：
/// 1) `new TaskActivity(...)` 第 2 参数为干净字面量时直接采用；
/// 2) 当参数为 `actTeacherName.join(',')` 等 JS 表达式时，回溯解析紧邻上文的
///    `var actTeachers = [...]`（缺省回退 `var teachers = [...]`）对象数组中的 `name`；
/// 3) 回退到底部课程表 HTML 的「教师 / 任课教师 / 授课教师 / 主讲教师」列；
/// 4) 全链路经过 [sanitizeTeacherName] 过滤，彻底杜绝 JS 表达式字面量泄漏到 UI。
abstract final class EamsParser {
  /// 从 `/ahpu/courseTableForStd.action` 或 `/ahpu/stdExamTable.action` 提取上下文。
  static EamsPageContext parsePageContext(String html) {
    final String ids =
        _extractInput(html, 'ids') ??
        RegExp(
          r'''addInput\([^,]+,\s*["']ids["']\s*,\s*["'](\d+)["']\)''',
        ).firstMatch(html)?.group(1) ??
        RegExp(
          r'''["']ids["']\s*[,:=]\s*["'](\d+)["']''',
        ).firstMatch(html)?.group(1) ??
        RegExp(r'[?&]ids=(\d+)').firstMatch(html)?.group(1) ??
        '';
    final String semId =
        _extractInput(html, 'semesterCalendar_target') ??
        _extractInput(html, 'semester.id') ??
        RegExp(
          r'''semester\.id["']?\s*[:=]\s*["']?(\d+)''',
        ).firstMatch(html)?.group(1) ??
        RegExp(
          r'''value\s*:\s*["']?(\d+)["']?\s*,\s*empty''',
        ).firstMatch(html)?.group(1) ??
        '';
    final String tagId =
        RegExp(r'semesterBar\d+Semester').firstMatch(html)?.group(0) ?? '';

    final List<({String id, String name})> batches =
        <({String id, String name})>[];
    final RegExpMatch? selectMatch = RegExp(
      r'''<select\b[^>]*(?:name|id)\s*=\s*["']examBatch\.id["'][^>]*>([\s\S]*?)</select>''',
      caseSensitive: false,
    ).firstMatch(html);
    if (selectMatch != null) {
      final Set<String> seen = <String>{};
      final RegExp optRe = RegExp(
        r'''<option\b[^>]*value\s*=\s*["']([^"']*)["'][^>]*>([\s\S]*?)</option>''',
        caseSensitive: false,
      );
      for (final RegExpMatch m in optRe.allMatches(selectMatch.group(1)!)) {
        final String id = m.group(1)!.trim();
        final String name = stripHtmlText(m.group(2)!);
        if (id.isNotEmpty && id != '-1' && seen.add(id)) {
          batches.add((id: id, name: name));
        }
      }
    }

    return EamsPageContext(
      ids: ids,
      currentSemesterId: semId,
      tagId: tagId,
      examBatches: batches,
    );
  }

  /// 解析 `POST /ahpu/dataQuery.action` 返回的树维 `semesterCalendar` 学期列表。
  static List<EamsTermOption> parseSemesters(String raw) {
    final RegExp re = RegExp(
      r'''\{\s*["']?id["']?\s*:\s*["']?(\d+)["']?\s*,\s*["']?schoolYear["']?\s*:\s*["'](\d{4}-\d{4})["']\s*,\s*["']?name["']?\s*:\s*["']([^"']+)["']''',
    );
    final Map<String, EamsTermOption> byCode = <String, EamsTermOption>{};
    for (final RegExpMatch m in re.allMatches(raw)) {
      final String id = m.group(1)!;
      final String year = m.group(2)!;
      final String term = m.group(3)!.trim();
      final String code = '$year-$term';
      final String display = switch (term) {
        '1' => '$year 第一学期',
        '2' => '$year 第二学期',
        '3' => '$year 第三学期',
        _ => '$year $term',
      };
      byCode[code] = EamsTermOption(
        semesterId: id,
        termCode: code,
        displayName: display,
      );
    }
    final List<EamsTermOption> list = byCode.values.toList()
      ..sort((EamsTermOption a, EamsTermOption b) => b.termCode.compareTo(a.termCode));
    return list;
  }

  /// 解析树维 `/ahpu/courseTableForStd!courseTable.action` HTML 为课程列表。
  static List<CourseItem> parseCourseTableHtml(
    String html, {
    int units = 12,
    int maxWeeks = 24,
  }) {
    // 1. 解析底部课程明细表：提取学分、课程代码以及兜底教师名
    final Map<String, double> creditByClassId = <String, double>{};
    final Map<String, String> codeByClassId = <String, String>{};
    final Map<String, String> teacherByClassId = <String, String>{};
    final Map<String, double> creditByName = <String, double>{};
    final Map<String, String> codeByName = <String, String>{};
    final Map<String, String> teacherByName = <String, String>{};

    for (final HtmlTableData table in parseAllHtmlTables(html)) {
      if (!table.headers.any((String h) => h.contains('课程名称'))) continue;
      for (final Map<String, String> row in table.toMaps()) {
        final String name = (row['课程名称'] ?? '').trim();
        final String code = (row['课程代码'] ?? '').trim();
        final String classId = (row['课程序号'] ?? '').trim();
        final double? credit = double.tryParse((row['学分'] ?? '').trim());
        final String teacher = sanitizeTeacherName(
          _firstNonEmpty(<String?>[
            row['教师'],
            row['任课教师'],
            row['授课教师'],
            row['主讲教师'],
            row['教师姓名'],
          ]),
        );
        if (classId.isNotEmpty) {
          if (credit != null) creditByClassId[classId] = credit;
          if (code.isNotEmpty) codeByClassId[classId] = code;
          if (teacher.isNotEmpty) teacherByClassId[classId] = teacher;
        }
        if (name.isNotEmpty) {
          if (credit != null) creditByName[name] = credit;
          if (code.isNotEmpty) codeByName[name] = code;
          if (teacher.isNotEmpty) teacherByName[name] = teacher;
        }
      }
    }

    // 2. 扫描全部 `new TaskActivity(...)` 语句
    final List<({int start, int end, String rawArgs})> activities =
        _scanTaskActivities(html);

    final Map<String, ({String name, String code, double? credit})> courseMeta =
        <String, ({String name, String code, double? credit})>{};
    final Map<
      String,
      Map<({int day, String weeksKey, String teacher, String room, String remark}), Set<int>>
    >
    groupedNodes =
        <
          String,
          Map<
            ({
              int day,
              String weeksKey,
              String teacher,
              String room,
              String remark,
            }),
            Set<int>
          >
        >{};

    for (int i = 0; i < activities.length; i++) {
      final act = activities[i];
      final List<String> args = _splitJsArgs(act.rawArgs);
      if (args.length < 7) continue;

      final String rawCourseId = _unquoteArg(args[2]);
      final String rawCourseName = _unquoteArg(args[3]);
      final String room = _unquoteArg(args[5]);
      final String rawValidWeeks = _unquoteArg(args[6]);
      final String remark = args.length > 8 ? _unquoteArg(args[8]) : '';

      final (String displayName, String classId) = _splitCourseName(
        rawCourseName,
      );
      if (displayName.isEmpty) continue;

      // 4 级教师名解析：字面量 -> 上文 actTeachers/teachers 数组 -> 底部 HTML 表格
      final int prefixStart = i > 0
          ? activities[i - 1].end
          : math.max(0, act.start - 2048);
      final String prefixScript = html.substring(prefixStart, act.start);

      final String teacher = _resolveTeacherName(
        rawTeacherArg: args[1],
        prefixScript: prefixScript,
        fallbackByClassId: teacherByClassId[classId],
        fallbackByName: teacherByName[displayName],
      );

      final String code =
          codeByClassId[classId] ?? codeByName[displayName] ?? rawCourseId;
      final double? credit =
          creditByClassId[classId] ?? creditByName[displayName];
      final String key = code.isNotEmpty ? '$code::$displayName' : displayName;
      courseMeta.putIfAbsent(
        key,
        () => (name: displayName, code: code, credit: credit),
      );

      final List<int> weeks = parseValidWeeksBitstring(
        rawValidWeeks,
        maxWeeks: maxWeeks,
      );
      if (weeks.isEmpty) continue;
      final String weeksKey = weeks.join(',');

      final int segEnd = i + 1 < activities.length
          ? activities[i + 1].start
          : math.min(html.length, act.end + 4096);
      final String seg = html.substring(act.end, segEnd);

      for (final (int day, int node) in _extractPlacements(seg, units: units)) {
        final slotKey = (
          day: day,
          weeksKey: weeksKey,
          teacher: teacher,
          room: room,
          remark: remark,
        );
        groupedNodes
            .putIfAbsent(key, () => <({int day, String weeksKey, String teacher, String room, String remark}), Set<int>>{})
            .putIfAbsent(slotKey, () => <int>{})
            .add(node);
      }
    }

    // 3. 合并连续节次，生成 CourseItem 列表
    final List<CourseItem> courses = <CourseItem>[];
    for (final MapEntry<String, ({String name, String code, double? credit})> e
        in courseMeta.entries) {
      final meta = e.value;
      final List<CourseSlot> slots = <CourseSlot>[];
      final slotMap = groupedNodes[e.key] ?? const <({int day, String weeksKey, String teacher, String room, String remark}), Set<int>>{};

      for (final entry in slotMap.entries) {
        final k = entry.key;
        final List<int> nodes = entry.value.toList()..sort();
        if (nodes.isEmpty) continue;
        final List<int> weeks = k.weeksKey
            .split(',')
            .map(int.parse)
            .toList(growable: false);

        int start = nodes.first;
        int prev = nodes.first;
        for (int idx = 1; idx < nodes.length; idx++) {
          if (nodes[idx] == prev + 1) {
            prev = nodes[idx];
          } else {
            slots.add(
              CourseSlot(
                dayOfWeek: k.day,
                startNode: start,
                endNode: prev,
                weeks: weeks,
                teacher: k.teacher,
                room: k.room,
                remark: k.remark,
              ),
            );
            start = prev = nodes[idx];
          }
        }
        slots.add(
          CourseSlot(
            dayOfWeek: k.day,
            startNode: start,
            endNode: prev,
            weeks: weeks,
            teacher: k.teacher,
            room: k.room,
            remark: k.remark,
          ),
        );
      }

      if (slots.isNotEmpty) {
        courses.add(
          CourseItem(
            id: e.key,
            name: meta.name,
            code: meta.code,
            credit: meta.credit,
            slots: List<CourseSlot>.unmodifiable(slots),
          ),
        );
      }
    }

    return courses;
  }

  /// 解析考试安排 HTML（仅解析「我的教学任务」考试表，彻底过滤下方「学期上课列表」）。
  static ({List<ExamItem> exams, List<UnscheduledExam> unscheduled})
  parseExamTableHtml(String html, {String defaultBatchName = ''}) {
    final List<ExamItem> exams = <ExamItem>[];
    final List<UnscheduledExam> unscheduled = <UnscheduledExam>[];

    // 教务考试页下方常附带「学期上课列表」表格，需按语义边界截断，只解析「我的教学任务」考试表
    final String examSectionHtml = _sliceMyExamTaskSection(html);

    for (final HtmlTableData table in parseAllHtmlTables(examSectionHtml)) {
      if (!table.headers.any((String h) => h.contains('课程名称'))) continue;
      final bool isExamTable = table.headers.any(
        (String h) =>
            h.contains('考试日期') ||
            h.contains('考试时间') ||
            h.contains('考试地点') ||
            h.contains('考试类型') ||
            h.contains('座位号') ||
            h.contains('考试情况') ||
            h.contains('考场'),
      );
      if (!isExamTable) continue;

      for (final Map<String, String> row in table.toMaps()) {
        final String name = (row['课程名称'] ?? '').trim();
        if (name.isEmpty) continue;
        final String code = _firstNonEmpty(<String?>[row['课程序号'], row['课程代码']]);
        final String dateRaw = _firstNonEmpty(<String?>[
          row['考试日期'],
          row['考试时间'],
        ]);
        final String timeRaw = _firstNonEmpty(<String?>[
          row['考试时间'],
          row['时间'],
        ]);
        final String room = _firstNonEmpty(<String?>[row['考试地点'], row['考场']]);
        final String seat = _firstNonEmpty(<String?>[row['座位号'], row['座号']]);
        final String examType = _firstNonEmpty(<String?>[row['考试类型']]);
        final String status = _firstNonEmpty(<String?>[
          row['考试情况'],
          row['状态'],
          examType,
        ]);
        final String rowBatch = _firstNonEmpty(<String?>[
          row['批次'],
          row['考试批次'],
          defaultBatchName,
          examType,
        ]);

        final RegExpMatch? dateMatch = RegExp(
          r'(\d{4})[-/](\d{1,2})[-/](\d{1,2})',
        ).firstMatch('$dateRaw $timeRaw');
        if (dateMatch == null) {
          unscheduled.add(
            UnscheduledExam(
              courseName: name,
              courseCode: code,
              remark: status,
            ),
          );
          continue;
        }
        final DateTime date = DateTime(
          int.parse(dateMatch.group(1)!),
          int.parse(dateMatch.group(2)!),
          int.parse(dateMatch.group(3)!),
        );
        final RegExpMatch? rangeMatch = RegExp(
          r'(\d{1,2}:\d{2})\s*[-~～]\s*(\d{1,2}:\d{2})',
        ).firstMatch('$dateRaw $timeRaw');
        final String range = rangeMatch != null
            ? '${rangeMatch.group(1)}-${rangeMatch.group(2)}'
            : timeRaw;

        exams.add(
          ExamItem(
            id: '$code::$name::${date.toIso8601String()}::$range',
            courseName: name,
            date: date,
            timeRange: range,
            room: room,
            seat: seat,
            batchName: rowBatch,
            status: status,
          ),
        );
      }
    }

    exams.sort((ExamItem a, ExamItem b) => a.date.compareTo(b.date));
    return (exams: exams, unscheduled: unscheduled);
  }

  /// 截取教务考试页中的「我的教学任务」区段，排除尾部「学期上课列表」常规课程表。
  static String _sliceMyExamTaskSection(String html) {
    final int lessonListIdx = html.indexOf('学期上课列表');
    if (lessonListIdx <= 0) return html;
    final String head = html.substring(0, lessonListIdx);
    if (head.contains('<table') || head.contains('<TABLE')) {
      return head;
    }
    return html;
  }

  /// 将树维 `0111100...` 有效周位图转为 1-based 教学周号列表。
  static List<int> parseValidWeeksBitstring(
    String raw, {
    int maxWeeks = 24,
  }) {
    final String bits = raw.replaceAll(RegExp(r'[^01]'), '');
    if (bits.isEmpty) return const <int>[];
    final List<int> weeks = <int>[];
    // 树维 EAMS 位图下标 0 通常为预留位（第 0 周），下标 1..N 对应第 1..N 教学周
    final int limit = math.min(bits.length - 1, maxWeeks);
    for (int w = 1; w <= limit; w++) {
      if (bits[w] == '1') weeks.add(w);
    }
    if (weeks.isEmpty && bits[0] == '1') {
      weeks.add(1);
    }
    return weeks;
  }

  static String _resolveTeacherName({
    required String rawTeacherArg,
    required String prefixScript,
    String? fallbackByClassId,
    String? fallbackByName,
  }) {
    // Tier 1: 直接字符串字面量
    final String trimmed = rawTeacherArg.trim();
    final bool isQuotedLiteral =
        (trimmed.startsWith('"') && trimmed.endsWith('"')) ||
        (trimmed.startsWith("'") && trimmed.endsWith("'"));
    if (isQuotedLiteral) {
      final String literal = sanitizeTeacherName(_unquoteArg(trimmed));
      if (literal.isNotEmpty) return literal;
    }

    // Tier 2: 回溯紧邻上文的 `var actTeachers = [...]`（缺省回退 `var teachers = [...]`）
    final List<String> fromAct = _extractLastJsTeacherArray(
      prefixScript,
      'actTeachers',
    );
    if (fromAct.isNotEmpty) return fromAct.join('、');

    final List<String> fromTeachers = _extractLastJsTeacherArray(
      prefixScript,
      'teachers',
    );
    if (fromTeachers.isNotEmpty) return fromTeachers.join('、');

    // Tier 3: 底部 HTML 课程列表兜底
    final String fromTable = sanitizeTeacherName(
      _firstNonEmpty(<String?>[fallbackByClassId, fallbackByName]),
    );
    if (fromTable.isNotEmpty) return fromTable;

    return sanitizeTeacherName(_unquoteArg(trimmed));
  }

  /// 提取脚本片段中最后一次赋值的 `var <varName> = [ ... ]` 内的全部 `name` 字段。
  static List<String> _extractLastJsTeacherArray(
    String script,
    String varName,
  ) {
    final RegExp assignRe = RegExp(
      '(?:var\\s+)?${RegExp.escape(varName)}\\s*=\\s*\\[([\\s\\S]*?)\\]',
    );
    RegExpMatch? last;
    for (final RegExpMatch m in assignRe.allMatches(script)) {
      last = m;
    }
    if (last == null) return const <String>[];
    final String arrayBody = last.group(1) ?? '';
    final RegExp nameRe = RegExp(
      r'''["']?name["']?\s*:\s*["']([^"']+)["']''',
    );
    final List<String> names = <String>[];
    final Set<String> seen = <String>{};
    for (final RegExpMatch nm in nameRe.allMatches(arrayBody)) {
      final String n = sanitizeTeacherName(nm.group(1) ?? '');
      if (n.isNotEmpty && seen.add(n)) {
        names.add(n);
      }
    }
    return names;
  }

  static List<({int start, int end, String rawArgs})> _scanTaskActivities(
    String html,
  ) {
    final List<({int start, int end, String rawArgs})> out =
        <({int start, int end, String rawArgs})>[];
    final RegExp headRe = RegExp(r'new\s+TaskActivity\s*\(');
    for (final RegExpMatch m in headRe.allMatches(html)) {
      int depth = 1;
      String? quote;
      bool escaped = false;
      int idx = m.end;
      while (idx < html.length && depth > 0) {
        final String ch = html[idx];
        if (escaped) {
          escaped = false;
        } else if (quote != null) {
          if (ch == r'\') {
            escaped = true;
          } else if (ch == quote) {
            quote = null;
          }
        } else {
          if (ch == '"' || ch == "'") {
            quote = ch;
          } else if (ch == '(') {
            depth++;
          } else if (ch == ')') {
            depth--;
          }
        }
        idx++;
      }
      if (depth == 0) {
        out.add((
          start: m.start,
          end: idx,
          rawArgs: html.substring(m.end, idx - 1),
        ));
      }
    }
    return out;
  }

  static List<String> _splitJsArgs(String rawArgs) {
    final List<String> args = <String>[];
    final StringBuffer buf = StringBuffer();
    String? quote;
    int parenDepth = 0;
    bool escaped = false;
    for (int i = 0; i < rawArgs.length; i++) {
      final String ch = rawArgs[i];
      if (escaped) {
        buf.write(ch);
        escaped = false;
        continue;
      }
      if (quote != null) {
        buf.write(ch);
        if (ch == r'\') {
          escaped = true;
        } else if (ch == quote) {
          quote = null;
        }
        continue;
      }
      if (ch == '"' || ch == "'") {
        quote = ch;
        buf.write(ch);
      } else if (ch == '(') {
        parenDepth++;
        buf.write(ch);
      } else if (ch == ')') {
        if (parenDepth > 0) parenDepth--;
        buf.write(ch);
      } else if (ch == ',' && parenDepth == 0) {
        args.add(buf.toString().trim());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    if (buf.isNotEmpty) args.add(buf.toString().trim());
    return args;
  }

  static String _unquoteArg(String arg) {
    final String t = arg.trim();
    if (t == 'null' || t == 'undefined') return '';
    if (t.length >= 2 &&
        ((t.startsWith('"') && t.endsWith('"')) ||
            (t.startsWith("'") && t.endsWith("'")))) {
      return t
          .substring(1, t.length - 1)
          .replaceAll(r'\"', '"')
          .replaceAll(r"\'", "'")
          .trim();
    }
    return t;
  }

  static (String, String) _splitCourseName(String raw) {
    final RegExpMatch? m = RegExp(r'^(.+?)\(([^()]+)\)$').firstMatch(raw.trim());
    if (m != null) {
      return (m.group(1)!.trim(), m.group(2)!.trim());
    }
    return (raw.trim(), '');
  }

  static List<(int, int)> _extractPlacements(String segment, {int units = 12}) {
    final List<(int, int)> out = <(int, int)>[];
    final RegExp re = RegExp(r'index\s*=\s*(\d+)\s*\*\s*unitCount\s*\+\s*(\d+)');
    for (final RegExpMatch m in re.allMatches(segment)) {
      final int dayIdx = int.parse(m.group(1)!);
      final int nodeIdx = int.parse(m.group(2)!);
      final int day = dayIdx + 1;
      final int node = nodeIdx + 1;
      if (day >= 1 && day <= 7 && node >= 1 && node <= units) {
        out.add((day, node));
      }
    }
    return out;
  }

  static String? _extractInput(String html, String nameOrId) {
    final String esc = RegExp.escape(nameOrId);
    final List<RegExp> res = <RegExp>[
      RegExp(
        '''<input[^>]+(?:name|id)=["']$esc["'][^>]+value=["']([^"']*)["']''',
        caseSensitive: false,
      ),
      RegExp(
        '''<input[^>]+value=["']([^"']*)["'][^>]+(?:name|id)=["']$esc["']''',
        caseSensitive: false,
      ),
    ];
    for (final RegExp r in res) {
      final String? v = r.firstMatch(html)?.group(1);
      if (v != null && v.isNotEmpty) return v;
    }
    return null;
  }

  static String _firstNonEmpty(List<String?> items) {
    for (final String? s in items) {
      final String t = s?.trim() ?? '';
      if (t.isNotEmpty) return t;
    }
    return '';
  }
}
