import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueNotifier, kDebugMode;
import 'package:path_provider/path_provider.dart';

/// 诊断日志级别。
enum LogLevel {
  debug('DEBUG'),
  info('INFO'),
  warning('WARN'),
  error('ERROR');

  const LogLevel(this.tag);
  final String tag;
}

/// 单条结构化脱敏诊断日志。
class LogEntry {
  const LogEntry({
    required this.timestamp,
    required this.level,
    required this.scope,
    required this.event,
    this.traceId,
    this.fields = const <String, Object?>{},
    this.error,
    this.stackTrace,
  });

  final DateTime timestamp;
  final LogLevel level;
  final String scope;
  final String event;
  final String? traceId;
  final Map<String, Object?> fields;
  final String? error;
  final String? stackTrace;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'ts': timestamp.toIso8601String(),
      'level': level.tag,
      'scope': scope,
      'event': event,
      'trace': ?traceId,
      if (fields.isNotEmpty) 'fields': fields,
      'error': ?error,
      'stack': ?stackTrace,
    };
  }

  String toLine() => jsonEncode(toJson());
}

/// 响应正文预览采集结果（保留完整性标记，绝不静默丢弃）。
class RedactedBodyPreview {
  const RedactedBodyPreview({
    required this.text,
    required this.totalLength,
    required this.truncated,
  });

  final String text;
  final int totalLength;
  final bool truncated;
}

/// 统一脱敏器：在日志落盘与控制台输出前定点遮蔽敏感凭据与个人标识。
abstract final class DiagnosticRedactor {
  static const Set<String> _sensitiveKeys = <String>{
    'password',
    'passwd',
    'pwd',
    'cookie',
    'set-cookie',
    'authorization',
    'token',
    'accesstoken',
    'entoken',
    'ticket',
    'jsessionid',
    'castgc',
    'guestsessionid',
    'jwt',
    'pin',
    'signature',
    'privatekey',
    'studentid',
    'username',
    'userid',
    'xh',
    'xm',
    'name',
    'realname',
    'phone',
    'mobile',
    'idcard',
    'cardno',
    'roomno',
    'dorm',
    'email',
  };

  static final RegExp _ticketRe = RegExp(
    r'(ticket|accessToken|access_token|entoken|token|userId|yb_uid|openId|verify_request|lt|execution|CASTGC|JSESSIONID|GUESTSESSIONID|password|pwd|roomNo|room|email|idCard)(=|%3D)([^&\s;"\x27]+)',
    caseSensitive: false,
  );
  static final RegExp _bearerRe = RegExp(
    r'(Bearer\s+)[A-Za-z0-9._~+/=-]+',
    caseSensitive: false,
  );
  static final RegExp _jwtRe = RegExp(
    r'\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b',
  );
  // 匹配 12 位学号（首数字 1-9），避免误伤 13 位毫秒级时间戳
  static final RegExp _studentIdRe = RegExp(r'\b([1-9]\d{3})\d{4}(\d{4})\b');
  // 匹配 10 位安工程学号（3xxxxxxxxx，避免误伤 17xxxxxxxx 秒级 Unix 时间戳）
  static final RegExp _ahpu10IdRe = RegExp(r'\b(3\d{2})\d{4}(\d{3})\b');
  // 匹配 11 位手机号（1[3-9]xxxxxxxxx）
  static final RegExp _mobileRe = RegExp(r'\b(1[3-9]\d)\d{4}(\d{4})\b');
  static final RegExp _shortIdRe = RegExp(
    r'((?:username|xh|userId|cardNumber|studentId)["\x27=: ]+)(\d{3,4})\d{2,4}(\d{3,4})',
    caseSensitive: false,
  );
  static final RegExp _jsonPersonalRe = RegExp(
    r'("(?:xm|name|realName|phone|mobile|studentId|xh|userId|yb_uid|openId|room|roomNo|dorm|email|idCard|cardNo|token|access_token|password|pwd)"\s*:\s*")([^"]{1,64})(")',
    caseSensitive: false,
  );

  /// 对字符串中的票据、令牌、JWT、学号、手机号与姓名进行定点脱敏。
  static String redactText(String raw) {
    if (raw.isEmpty) return raw;
    var out = raw.replaceAllMapped(
      _ticketRe,
      (Match m) => '${m.group(1)}${m.group(2)}***',
    );
    out = out.replaceAllMapped(_bearerRe, (Match m) => '${m.group(1)}***');
    out = out.replaceAll(_jwtRe, 'eyJ***');
    out = out.replaceAllMapped(
      _studentIdRe,
      (Match m) => '${m.group(1)}****${m.group(2)}',
    );
    out = out.replaceAllMapped(
      _ahpu10IdRe,
      (Match m) => '${m.group(1)}****${m.group(2)}',
    );
    out = out.replaceAllMapped(
      _mobileRe,
      (Match m) => '${m.group(1)}****${m.group(2)}',
    );
    out = out.replaceAllMapped(
      _shortIdRe,
      (Match m) => '${m.group(1)}${m.group(2)}****${m.group(3)}',
    );
    out = out.replaceAllMapped(
      _jsonPersonalRe,
      (Match m) => '${m.group(1)}***${m.group(3)}',
    );
    return out;
  }

  /// 对 HTTP 请求/响应头做安全脱敏：保留 Cookie/Set-Cookie 名称与 Path 便于排错，遮蔽值本体。
  static Map<String, Object?> redactHeaders(Map<String, dynamic> rawHeaders) {
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<String, dynamic> entry in rawHeaders.entries) {
      final String key = entry.key;
      final String lower = key.toLowerCase();
      if (lower == 'cookie') {
        out[key] = _redactCookieHeader(entry.value);
        continue;
      }
      if (lower == 'set-cookie') {
        out[key] = _redactSetCookieHeader(entry.value);
        continue;
      }
      if (lower == 'authorization' || lower.contains('token')) {
        out[key] = '***';
        continue;
      }
      out[key] = _redactValue(entry.value);
    }
    return out;
  }

  static String _redactCookieHeader(Object? value) {
    final String raw = value is Iterable ? value.join('; ') : '${value ?? ''}';
    if (raw.trim().isEmpty) return '';
    final List<String> names = <String>[];
    for (final String part in raw.split(';')) {
      final String trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      final int eq = trimmed.indexOf('=');
      final String name = eq > 0 ? trimmed.substring(0, eq).trim() : trimmed;
      if (name.isNotEmpty) names.add('$name=***');
    }
    return names.join('; ');
  }

  static List<String> _redactSetCookieHeader(Object? value) {
    final List<String> items = value is Iterable
        ? value.map<String>((dynamic e) => '$e').toList()
        : <String>['${value ?? ''}'];
    return items.map<String>((String raw) {
      final List<String> parts = raw.split(';');
      if (parts.isEmpty) return '***';
      final String first = parts.first.trim();
      final int eq = first.indexOf('=');
      final String maskedFirst =
          eq > 0 ? '${first.substring(0, eq).trim()}=***' : '***';
      final List<String> attrs = <String>[maskedFirst];
      for (int i = 1; i < parts.length; i++) {
        final String attr = parts[i].trim();
        if (attr.isNotEmpty) attrs.add(redactText(attr));
      }
      return attrs.join('; ');
    }).toList(growable: false);
  }

  /// 对响应正文进行脱敏与可控预览提取（附带总长度与是否截断标记）。
  static RedactedBodyPreview previewBody(
    Object? data, {
    int maxChars = 6000,
  }) {
    if (data == null) {
      return const RedactedBodyPreview(
        text: '',
        totalLength: 0,
        truncated: false,
      );
    }
    String raw;
    if (data is String) {
      raw = data;
    } else if (data is List<int>) {
      return RedactedBodyPreview(
        text: '<binary ${data.length} bytes>',
        totalLength: data.length,
        truncated: false,
      );
    } else {
      try {
        raw = jsonEncode(data);
      } catch (_) {
        raw = '$data';
      }
    }
    final int total = raw.length;
    final bool truncated = total > maxChars;
    final String slice = truncated ? raw.substring(0, maxChars) : raw;
    return RedactedBodyPreview(
      text: redactText(slice),
      totalLength: total,
      truncated: truncated,
    );
  }

  /// 对结构化日志字段递归脱敏。
  static Map<String, Object?> redactMap(Map<String, Object?> input) {
    final Map<String, Object?> result = <String, Object?>{};
    for (final MapEntry<String, Object?> entry in input.entries) {
      final String lowerKey = entry.key.toLowerCase();
      if (_sensitiveKeys.contains(lowerKey)) {
        result[entry.key] = '***';
        continue;
      }
      result[entry.key] = _redactValue(entry.value);
    }
    return result;
  }

  static Object? _redactValue(Object? value) {
    if (value == null || value is num || value is bool) return value;
    if (value is String) return redactText(value);
    if (value is Map) {
      return redactMap(
        value.map<String, Object?>(
          (dynamic k, dynamic v) => MapEntry<String, Object?>('$k', v),
        ),
      );
    }
    if (value is Iterable) {
      return value.map<Object?>(_redactValue).toList(growable: false);
    }
    return redactText('$value');
  }
}

/// 全局脱敏诊断日志中心。
///
/// 仅在本地环形缓冲区与缓存目录中按容量轮转保存，绝不自动上传；
/// 业务代码一律使用 [AppLog.logger]，禁止直接调用 `print` / `debugPrint`。
class AppLog {
  AppLog._();

  static final AppLog instance = AppLog._();

  static const int _maxMemoryEntries = 1200;
  static const int _maxDiskBytes = 4 * 1024 * 1024;
  static const String enabledCacheKey = 'diagnostics_enabled';
  static int _traceSeq = 0;

  final ListQueue<LogEntry> _entries = ListQueue<LogEntry>(_maxMemoryEntries);
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// 诊断日志总开关（默认关闭；关于页连点版本号 5 次可开启/关闭，状态持久化至本机设置）。
  final ValueNotifier<bool> diagnosticsEnabled = ValueNotifier<bool>(false);

  /// 当前是否已开启诊断日志功能。
  bool get isEnabled => diagnosticsEnabled.value;

  /// 控制台详细输出开关（随诊断日志模式联动）。
  bool verboseConsole = false;

  /// 是否在诊断日志中记录完整脱敏请求/响应正文（仅调试模式默认开启，正式包默认关闭以减小泄露面）。
  bool captureBodies = kDebugMode;

  /// 启动期加载持久化开关状态（不产生额外日志）。
  void loadEnabledState(bool enabled) {
    diagnosticsEnabled.value = enabled;
    verboseConsole = enabled;
  }

  /// 切换诊断日志开关（开启后立即开始记录脱敏诊断事件；关闭后停止记录并隐藏入口）。
  void setDiagnosticsEnabled(bool enabled) {
    if (diagnosticsEnabled.value == enabled) return;
    diagnosticsEnabled.value = enabled;
    verboseConsole = enabled;
    if (enabled) {
      record(
        level: LogLevel.info,
        scope: 'diagnostics.mode',
        event: 'diagnostics.enabled',
      );
    }
  }

  File? _logFile;
  Future<void> _writeChain = Future<void>.value();

  /// 获取模块级日志记录器。
  static ScopedLogger logger(String scope) => ScopedLogger(scope);

  /// 生成本机追踪 ID（仅本机日志关联，不外发至校园接口）。
  static String nextTraceId() {
    _traceSeq++;
    final int ms = DateTime.now().millisecondsSinceEpoch & 0xFFFFF;
    return 't${ms.toRadixString(16)}-$_traceSeq';
  }

  /// 当前内存留存日志快照（按时间正序）。
  List<LogEntry> get entries => List<LogEntry>.unmodifiable(_entries);

  /// 记录脱敏事件（诊断日志默认关闭时零开销直接跳过）。
  void record({
    required LogLevel level,
    required String scope,
    required String event,
    String? traceId,
    Map<String, Object?> fields = const <String, Object?>{},
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!diagnosticsEnabled.value) return;
    final LogEntry entry = LogEntry(
      timestamp: DateTime.now(),
      level: level,
      scope: scope,
      event: event,
      traceId: traceId,
      fields: fields.isEmpty
          ? const <String, Object?>{}
          : DiagnosticRedactor.redactMap(fields),
      error: error == null ? null : DiagnosticRedactor.redactText('$error'),
      stackTrace: stackTrace == null
          ? null
          : DiagnosticRedactor.redactText('$stackTrace'),
    );

    if (_entries.length >= _maxMemoryEntries) {
      _entries.removeFirst();
    }
    _entries.addLast(entry);
    revision.value++;

    if (kDebugMode || verboseConsole || level.index >= LogLevel.warning.index) {
      developer.log(
        '[${entry.level.tag}] ${entry.event}'
        '${entry.fields.isNotEmpty ? ' ${jsonEncode(entry.fields)}' : ''}',
        name: entry.scope,
        error: entry.error,
        stackTrace: entry.stackTrace == null
            ? null
            : StackTrace.fromString(entry.stackTrace!),
      );
    }

    _enqueueDiskWrite(entry.toLine());
  }

  void _enqueueDiskWrite(String line) {
    _writeChain = _writeChain.then((_) async {
      try {
        final File? file = await _resolveLogFile();
        if (file == null) return;
        if (await file.exists()) {
          final int len = await file.length();
          if (len > _maxDiskBytes) {
            final String content = await file.readAsString();
            final int cut = content.length ~/ 2;
            final int newline = content.indexOf('\n', cut);
            final String trimmed =
                newline >= 0 ? content.substring(newline + 1) : '';
            await file.writeAsString(trimmed, flush: false);
          }
        }
        await file.writeAsString('$line\n', mode: FileMode.append, flush: false);
      } catch (_) {
        // 测试环境无平台通道或磁盘受限时静默退化为纯内存日志
      }
    });
  }

  Future<File?> _resolveLogFile() async {
    if (_logFile != null) return _logFile;
    try {
      final Directory dir = await getApplicationCacheDirectory();
      final Directory logDir = Directory(
        '${dir.path}${Platform.pathSeparator}diagnostics',
      );
      if (!await logDir.exists()) {
        await logDir.create(recursive: true);
      }
      _logFile = File(
        '${logDir.path}${Platform.pathSeparator}ahpu_next.jsonl',
      );
      return _logFile;
    } catch (_) {
      return null;
    }
  }

  /// 导出完整脱敏日志文本（含设备与环境头 + 磁盘/内存留存的全部 JSONL 记录）。
  Future<String> exportText({
    Map<String, Object?> meta = const <String, Object?>{},
  }) async {
    await _writeChain;
    String body = '';
    try {
      final File? file = await _resolveLogFile();
      if (file != null && await file.exists()) {
        final String disk = await file.readAsString();
        if (disk.trim().isNotEmpty) {
          body = disk.trimRight();
        }
      }
    } catch (_) {
      // 回退至内存记录
    }
    if (body.isEmpty && _entries.isNotEmpty) {
      body = _entries.map((LogEntry e) => e.toLine()).join('\n');
    }
    final Map<String, Object?> header = DiagnosticRedactor.redactMap(
      <String, Object?>{
        'app': 'AHPU Next',
        'exportedAt': DateTime.now().toIso8601String(),
        'os': Platform.operatingSystem,
        'osVersion': Platform.operatingSystemVersion,
        'memoryEntries': _entries.length,
        'diagnosticsEnabled': diagnosticsEnabled.value,
        'captureBodies': captureBodies,
        ...meta,
      },
    );
    final String headerLine = jsonEncode(<String, Object?>{
      'ts': DateTime.now().toIso8601String(),
      'level': 'INFO',
      'scope': 'diagnostics.export',
      'event': 'report.header',
      'fields': header,
    });
    if (body.isEmpty) return '$headerLine\n';
    return '$headerLine\n$body\n';
  }

  /// 将完整脱敏诊断日志落盘为独立 `.log` 文件，供 Android 系统分享面板一键导出。
  Future<File> writeExportFile({
    Map<String, Object?> meta = const <String, Object?>{},
  }) async {
    final String content = await exportText(meta: meta);
    final Directory cacheDir = await getApplicationCacheDirectory();
    final Directory exportDir = Directory(
      '${cacheDir.path}${Platform.pathSeparator}diagnostics'
      '${Platform.pathSeparator}exports',
    );
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    // 清理旧导出文件，仅保留最近 5 份
    try {
      final List<File> existing = exportDir
          .listSync()
          .whereType<File>()
          .toList()
        ..sort(
          (File a, File b) =>
              b.lastModifiedSync().compareTo(a.lastModifiedSync()),
        );
      for (int i = 4; i < existing.length; i++) {
        await existing[i].delete();
      }
    } catch (_) {}

    final int ts = DateTime.now().microsecondsSinceEpoch;
    final File out = File(
      '${exportDir.path}${Platform.pathSeparator}ahpu-next-diagnostics-$ts.log',
    );
    await out.writeAsString(content, flush: true);
    return out;
  }

  /// 一键清空本机内存与磁盘诊断日志。
  Future<void> clear() async {
    _entries.clear();
    revision.value++;
    await _writeChain;
    try {
      final File? file = await _resolveLogFile();
      if (file != null && await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // 忽略清理异常
    }
  }
}

/// 绑定固定模块名的结构化日志器。
class ScopedLogger {
  const ScopedLogger(this.scope);

  final String scope;

  void debug(
    String event, {
    String? traceId,
    Map<String, Object?> fields = const <String, Object?>{},
  }) {
    AppLog.instance.record(
      level: LogLevel.debug,
      scope: scope,
      event: event,
      traceId: traceId,
      fields: fields,
    );
  }

  void info(
    String event, {
    String? traceId,
    Map<String, Object?> fields = const <String, Object?>{},
  }) {
    AppLog.instance.record(
      level: LogLevel.info,
      scope: scope,
      event: event,
      traceId: traceId,
      fields: fields,
    );
  }

  void warning(
    String event, {
    String? traceId,
    Map<String, Object?> fields = const <String, Object?>{},
    Object? error,
    StackTrace? stackTrace,
  }) {
    AppLog.instance.record(
      level: LogLevel.warning,
      scope: scope,
      event: event,
      traceId: traceId,
      fields: fields,
      error: error,
      stackTrace: stackTrace,
    );
  }

  void error(
    String event, {
    String? traceId,
    Map<String, Object?> fields = const <String, Object?>{},
    Object? error,
    StackTrace? stackTrace,
  }) {
    AppLog.instance.record(
      level: LogLevel.error,
      scope: scope,
      event: event,
      traceId: traceId,
      fields: fields,
      error: error,
      stackTrace: stackTrace,
    );
  }
}
