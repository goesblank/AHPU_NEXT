/// 追踪 WebView 逻辑浏览栈，吸收入口自动重定向并阻断「返回 → 反弹」死循环。
///
/// 供微校园服务页、第二课堂网页版及体测网页承载页共用，避免跨 feature 依赖。
class WebViewBackStackTracker {
  WebViewBackStackTracker({
    this.autoRedirectWindow = const Duration(milliseconds: 1600),
    this.bounceWindow = const Duration(milliseconds: 1800),
  });

  final Duration autoRedirectWindow;
  final Duration bounceWindow;

  final List<String> _stack = <String>[];
  DateTime? _lastFinishedAt;
  bool _settled = false;
  bool _pendingBack = false;
  bool _absorbNextNav = false;
  String? _lastBackFrom;
  DateTime? _lastBackAt;

  bool get canGoBack => _stack.length > 1;
  String? get currentUrl => _stack.isEmpty ? null : _stack.last;

  /// 为新入口地址重置逻辑栈。
  void resetForEntry(String url) {
    final String key = _norm(url);
    _stack.clear();
    if (key.isNotEmpty) _stack.add(key);
    _lastFinishedAt = null;
    _settled = false;
    _pendingBack = false;
    _absorbNextNav = false;
    _lastBackFrom = null;
    _lastBackAt = null;
  }

  /// 标记下一次由客户端主动触发的落地跳转（如登录后 hash 直达或 PC 页纠偏）
  /// 应作为入口重定向吸收，不产生额外的可回退历史层。
  void absorbNextNavigation() {
    _absorbNextNav = true;
  }

  /// 记录一次即将执行的网页返回；若短时间内因反弹重复触发则返回 `true` 表示直接退出页面。
  bool recordBackAttempt({DateTime? at}) {
    final DateTime now = at ?? DateTime.now();
    final String? cur = currentUrl;
    if (cur != null &&
        _lastBackFrom == cur &&
        _lastBackAt != null &&
        now.difference(_lastBackAt!) <= bounceWindow) {
      _stack
        ..clear()
        ..add(cur);
      _pendingBack = false;
      _absorbNextNav = false;
      _lastBackFrom = null;
      _lastBackAt = null;
      return true;
    }
    _pendingBack = true;
    _lastBackFrom = cur;
    _lastBackAt = now;
    return false;
  }

  /// 记录一次导航变化；若检测到返回反弹死循环，返回 `true` 并清空虚假历史栈。
  bool onNavigated(String url, {DateTime? at}) {
    final String key = _norm(url);
    if (key.isEmpty) return false;
    final DateTime now = at ?? DateTime.now();
    if (_stack.isEmpty) {
      _stack.add(key);
      _absorbNextNav = false;
      return false;
    }
    if (_absorbNextNav) {
      _absorbNextNav = false;
      if (_stack.length <= 1) {
        _stack
          ..clear()
          ..add(key);
      } else {
        _stack[_stack.length - 1] = key;
      }
      _lastFinishedAt = null;
      return false;
    }
    if (!_pendingBack &&
        _lastBackFrom != null &&
        _lastBackAt != null &&
        now.difference(_lastBackAt!) <= bounceWindow &&
        key == _lastBackFrom) {
      final int idx = _stack.indexOf(key);
      if (idx >= 0) {
        _stack.removeRange(0, idx);
      } else {
        _stack
          ..clear()
          ..add(key);
      }
      _lastBackFrom = null;
      _lastBackAt = null;
      return true;
    }
    if (_pendingBack) {
      _pendingBack = false;
      final int existing = _stack.lastIndexOf(key);
      if (existing >= 0) {
        _stack.removeRange(existing + 1, _stack.length);
      } else if (_stack.length > 1) {
        _stack.removeLast();
        _stack.add(key);
      } else {
        _stack[0] = key;
      }
      return false;
    }
    if (_stack.last == key) return false;
    final bool isEntryRedirect =
        _stack.length == 1 &&
        (!_settled ||
            (_lastFinishedAt != null &&
                now.difference(_lastFinishedAt!) <= autoRedirectWindow));
    if (isEntryRedirect) {
      _stack[0] = key;
      _lastFinishedAt = null;
      return false;
    }
    final int prev = _stack.lastIndexOf(key);
    if (prev >= 0) {
      _stack.removeRange(prev + 1, _stack.length);
      return false;
    }
    _stack.add(key);
    return false;
  }

  void onPageFinished(String url, {DateTime? at}) {
    final String key = _norm(url);
    if (key.isEmpty) return;
    if (_stack.isEmpty) {
      _stack.add(key);
    } else if (_stack.length == 1 && !_settled) {
      _stack[0] = key;
    }
    _lastFinishedAt = at ?? DateTime.now();
    _settled = true;
  }

  static String _norm(String raw) {
    final String t = raw.trim();
    if (t.isEmpty || t == 'about:blank') return '';
    return t;
  }
}
