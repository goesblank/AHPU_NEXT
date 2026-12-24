import 'package:flutter/foundation.dart';

import '../../core/logging/app_log.dart';
import '../../core/storage/hot_cache.dart';
import 'timetable_addons_models.dart';

/// 课表增强轻量化状态仓库（独立于 `TimetableController` 避免主控制器膨胀）。
///
/// 管理两项课表衍生能力并持久化至 `HotCache` 的 `timetable` 分区：
/// - `timetable/course_todos`：课程作业 DDL 与课堂随手记；
/// - `timetable/countdowns`：校园重要倒计时墙。
class TimetableAddonsStore extends ChangeNotifier {
  TimetableAddonsStore({HotCache? cache}) : _cache = cache ?? HotCache.instance;

  static final TimetableAddonsStore instance = TimetableAddonsStore();
  static final ScopedLogger _log = AppLog.logger('features.timetable.addons');

  static const String _partition = 'timetable';
  static const String _todosKey = 'course_todos';
  static const String _countdownsKey = 'countdowns';

  final HotCache _cache;

  List<CourseTodoItem> _todos = <CourseTodoItem>[];
  List<CampusCountdownItem> _countdowns = <CampusCountdownItem>[];
  bool _hydrated = false;
  int _seq = 0;

  /// 同步从热缓存预热课程待办与校园倒计时（可安全重复调用，不触发 `notifyListeners`）。
  void hydrateSync() {
    _hydrated = true;
    final Object? rawTodos = _cache.getSync<Object>(_partition, _todosKey);
    if (rawTodos is List) {
      final List<CourseTodoItem> parsed = <CourseTodoItem>[];
      for (final Object? entry in rawTodos) {
        if (entry is! Map) continue;
        try {
          final CourseTodoItem item = CourseTodoItem.fromJson(
            Map<String, dynamic>.from(entry),
          );
          if (item.id.isNotEmpty && item.title.isNotEmpty) {
            parsed.add(item);
          }
        } catch (error, stackTrace) {
          _log.warning(
            'todos.hydrate_item_skipped',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      _todos = parsed;
    }

    final Object? rawCountdowns = _cache.getSync<Object>(
      _partition,
      _countdownsKey,
    );
    if (rawCountdowns is List) {
      final List<CampusCountdownItem> parsed = <CampusCountdownItem>[];
      for (final Object? entry in rawCountdowns) {
        if (entry is! Map) continue;
        try {
          final CampusCountdownItem item = CampusCountdownItem.fromJson(
            Map<String, dynamic>.from(entry),
          );
          if (item.id.isNotEmpty && item.title.isNotEmpty) {
            parsed.add(item);
          }
        } catch (error, stackTrace) {
          _log.warning(
            'countdowns.hydrate_item_skipped',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
      _countdowns = parsed;
    }
  }

  void _ensureHydrated() {
    if (!_hydrated) {
      hydrateSync();
    }
  }

  String _nextId(String prefix) {
    _seq++;
    return '${prefix}_${DateTime.now().millisecondsSinceEpoch}_$_seq';
  }

  // ---------------------------------------------------------------------------
  // 课程作业 DDL & 课堂随手记 CRUD
  // ---------------------------------------------------------------------------

  /// 全部课程待办条目（不可变视图）。
  List<CourseTodoItem> get todos {
    _ensureHydrated();
    return List<CourseTodoItem>.unmodifiable(_todos);
  }

  /// 查询指定课程下的待办与笔记（未完成优先，按截止时间由近到远，无截止日排后）。
  List<CourseTodoItem> todosForCourse(String courseName) {
    _ensureHydrated();
    final String normalized = courseName.trim();
    final List<CourseTodoItem> matched = _todos
        .where((CourseTodoItem item) => item.courseName.trim() == normalized)
        .toList();
    matched.sort(_compareCourseTodos);
    return List<CourseTodoItem>.unmodifiable(matched);
  }

  /// 近期未完成待办（按最早 `dueAt` 优先，无截止日期 `dueAt == null` 排最后）。
  List<CourseTodoItem> upcomingTodos({DateTime? now, int limit = 5}) {
    _ensureHydrated();
    final List<CourseTodoItem> pending = _todos
        .where((CourseTodoItem item) => !item.done)
        .toList();
    pending.sort(_compareUrgency);
    if (limit > 0 && pending.length > limit) {
      return List<CourseTodoItem>.unmodifiable(pending.sublist(0, limit));
    }
    return List<CourseTodoItem>.unmodifiable(pending);
  }

  /// 新增课程待办或课堂随手记并落盘。
  Future<CourseTodoItem> addCourseTodo({
    required String courseName,
    required String title,
    String note = '',
    DateTime? dueAt,
    DateTime? createdAt,
    String? id,
  }) async {
    _ensureHydrated();
    final String cleanTitle = title.trim();
    final String cleanCourse = courseName.trim();
    final CourseTodoItem item = CourseTodoItem(
      id: (id != null && id.trim().isNotEmpty) ? id.trim() : _nextId('todo'),
      courseName: cleanCourse.isEmpty ? '通用课程' : cleanCourse,
      title: cleanTitle,
      note: note.trim(),
      dueAt: dueAt,
      done: false,
      createdAt: createdAt ?? DateTime.now(),
    );
    _todos = <CourseTodoItem>[
      ..._todos.where((CourseTodoItem existing) => existing.id != item.id),
      item,
    ];
    notifyListeners();
    await _persistTodos();
    return item;
  }

  /// 切换指定待办的完成状态并落盘。
  Future<void> toggleCourseTodo(String id) async {
    _ensureHydrated();
    bool changed = false;
    final List<CourseTodoItem> next = <CourseTodoItem>[];
    for (final CourseTodoItem item in _todos) {
      if (item.id == id) {
        changed = true;
        next.add(item.copyWith(done: !item.done));
      } else {
        next.add(item);
      }
    }
    if (!changed) return;
    _todos = next;
    notifyListeners();
    await _persistTodos();
  }

  /// 删除指定课程待办并落盘。
  Future<void> deleteCourseTodo(String id) async {
    _ensureHydrated();
    final int before = _todos.length;
    _todos = _todos
        .where((CourseTodoItem item) => item.id != id)
        .toList(growable: false);
    if (_todos.length == before) return;
    notifyListeners();
    await _persistTodos();
  }

  Future<void> _persistTodos() {
    return _cache.put(
      _partition,
      _todosKey,
      _todos.map((CourseTodoItem e) => e.toJson()).toList(growable: false),
    );
  }

  static int _compareCourseTodos(CourseTodoItem a, CourseTodoItem b) {
    if (a.done != b.done) return a.done ? 1 : -1;
    return _compareUrgency(a, b);
  }

  static int _compareUrgency(CourseTodoItem a, CourseTodoItem b) {
    final DateTime? da = a.dueAt;
    final DateTime? db = b.dueAt;
    if (da != null && db != null) {
      final int cmp = da.compareTo(db);
      if (cmp != 0) return cmp;
    } else if (da != null) {
      return -1;
    } else if (db != null) {
      return 1;
    }
    return a.createdAt.compareTo(b.createdAt);
  }

  // ---------------------------------------------------------------------------
  // 校园重要倒计时墙 CRUD
  // ---------------------------------------------------------------------------

  /// 全部校园倒计时条目（不可变视图）。
  List<CampusCountdownItem> get countdowns {
    _ensureHydrated();
    return List<CampusCountdownItem>.unmodifiable(_countdowns);
  }

  /// 未过期的校园倒计时列表（按距今天数由近到远排序）。
  List<CampusCountdownItem> upcomingCountdowns({DateTime? now}) {
    _ensureHydrated();
    final DateTime ref = now ?? DateTime.now();
    final List<CampusCountdownItem> upcoming = _countdowns
        .where((CampusCountdownItem item) => item.daysLeftAt(ref) >= 0)
        .toList();
    upcoming.sort((CampusCountdownItem a, CampusCountdownItem b) {
      final int cmp = a.daysLeftAt(ref).compareTo(b.daysLeftAt(ref));
      if (cmp != 0) return cmp;
      return a.title.compareTo(b.title);
    });
    return List<CampusCountdownItem>.unmodifiable(upcoming);
  }

  /// 新增一条校园倒计时并落盘。
  Future<CampusCountdownItem> addCountdown({
    required String title,
    required DateTime targetDate,
    int accentHex = CampusCountdownItem.defaultAccentHex,
    bool isPreset = false,
    String? id,
  }) async {
    _ensureHydrated();
    final DateTime normalizedDate = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
    );
    final CampusCountdownItem item = CampusCountdownItem(
      id: (id != null && id.trim().isNotEmpty) ? id.trim() : _nextId('cd'),
      title: title.trim(),
      targetDate: normalizedDate,
      accentHex: accentHex,
      isPreset: isPreset,
    );
    _countdowns = <CampusCountdownItem>[
      ..._countdowns.where(
        (CampusCountdownItem existing) => existing.id != item.id,
      ),
      item,
    ];
    notifyListeners();
    await _persistCountdowns();
    return item;
  }

  /// 更新已有校园倒计时并落盘。
  Future<void> updateCountdown(CampusCountdownItem updated) async {
    _ensureHydrated();
    final CampusCountdownItem normalized = updated.copyWith(
      title: updated.title.trim(),
      targetDate: DateTime(
        updated.targetDate.year,
        updated.targetDate.month,
        updated.targetDate.day,
      ),
    );
    bool changed = false;
    final List<CampusCountdownItem> next = <CampusCountdownItem>[];
    for (final CampusCountdownItem item in _countdowns) {
      if (item.id == normalized.id) {
        changed = true;
        next.add(normalized);
      } else {
        next.add(item);
      }
    }
    if (!changed) return;
    _countdowns = next;
    notifyListeners();
    await _persistCountdowns();
  }

  /// 删除指定校园倒计时并落盘。
  Future<void> deleteCountdown(String id) async {
    _ensureHydrated();
    final int before = _countdowns.length;
    _countdowns = _countdowns
        .where((CampusCountdownItem item) => item.id != id)
        .toList(growable: false);
    if (_countdowns.length == before) return;
    notifyListeners();
    await _persistCountdowns();
  }

  Future<void> _persistCountdowns() {
    return _cache.put(
      _partition,
      _countdownsKey,
      _countdowns
          .map((CampusCountdownItem e) => e.toJson())
          .toList(growable: false),
    );
  }

  /// 清空全部待办与倒计时（供单元测试隔离单例状态）。
  @visibleForTesting
  Future<void> clearAllForTesting() async {
    _todos = <CourseTodoItem>[];
    _countdowns = <CampusCountdownItem>[];
    _hydrated = true;
    notifyListeners();
    await Future.wait<void>(<Future<void>>[
      _cache.remove(_partition, _todosKey),
      _cache.remove(_partition, _countdownsKey),
    ]);
  }
}
