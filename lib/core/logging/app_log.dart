import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;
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
      if (traceId != null) 'trace': traceId,
      if (fields.isNotEmpty) 'fields': fields,
      if (error != null) 'error': error,
      if (stackTrace != null) 'stack': stackTrace,
    };
  }

  String toLine() => jsonEncode(toJson());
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
    'studentid',
    'username',
    'xh',
    'xm',
    'name',
    'realname',
    'phone',
    'idcard',
  };

  static final RegExp _ticketRe = RegExp(
    r'(ticket|accessToken|entoken|CASTGC|JSESSIONID|GUESTSESSIONID)=([^&\s;"\x27]+)',
    caseSensitive: false,
  );
  static final RegExp _bearerRe = RegExp(
    r'(Bearer\s+)[A-Za-z0-9._~+/=-]+',
    caseSensitive: false,
  );
  static final RegExp _studentIdRe = RegExp(r'\b(20\d{2})\d{4}(\d{4})\b');

  /// 对字符串中的票据、令牌与 12 位学号进行定点脱敏。
  static String redactText(String raw) {
    if (raw.isEmpty) return raw;
    var out = raw.replaceAllMapped(
      _ticketRe,
      (Match m) => '${m.group(1)}=***',
    );
    out = out.replaceAllMapped(_bearerRe, (Match m) => '${m.group(1)}***');
    out = out.replaceAllMapped(
      _studentIdRe,
      (Match m) => '${m.group(1)}****${m.group(2)}',
    );
    return out;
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

/// 全局轻量脱敏诊断日志中心。
///
/// 仅在本地环形缓冲区与缓存目录中按容量轮转保存，绝不自动上传；
/// 业务代码一律使用 [AppLog.logger]，禁止直接调用 `print` / `debugPrint`。
class AppLog {
  AppLog._();

  static final AppLog instance = AppLog._();

  static const int _maxMemoryEntries = 400;
  static const int _maxDiskBytes = 512 * 1024;
  static int _traceSeq = 0;

  final ListQueue<LogEntry> _entries = ListQueue<LogEntry>(_maxMemoryEntries);
  bool verboseConsole = false;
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

  /// 记录脱敏事件。
  void record({
    required LogLevel level,
    required String scope,
    required String event,
    String? traceId,
    Map<String, Object?> fields = const <String, Object?>{},
    Object? error,
    StackTrace? stackTrace,
  }) {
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

    if (kDebugMode || verboseConsole || level.index >= LogLevel.warning.index) {
      developer.log(
        '[${entry.level.tag}] ${entry.event}'
        '${entry.fields.isNotEmpty ? ' ${jsonEncode(entry.fields)}' : ''}',
        name: entry.scope,
        error: entry.error,
        stackTrace: stackTrace,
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

  /// 导出完整脱敏日志文本（优先包含磁盘留存记录）。
  Future<String> exportText() async {
    await _writeChain;
    try {
      final File? file = await _resolveLogFile();
      if (file != null && await file.exists()) {
        final String disk = await file.readAsString();
        if (disk.trim().isNotEmpty) return disk;
      }
    } catch (_) {
      // 回退至内存记录
    }
    return _entries.map((LogEntry e) => e.toLine()).join('\n');
  }

  /// 一键清空本机内存与磁盘诊断日志。
  Future<void> clear() async {
    _entries.clear();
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
