import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/auth/auth_exceptions.dart';
import '../../core/auth/campus_services.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/net/html_parser.dart';
import '../../core/storage/hot_cache.dart';
import 'academic_models.dart';

/// 学业概览与全学期成绩统一控制器（单飞合流拉取，避免教务防抖限流）。
class AcademicController extends ChangeNotifier {
  AcademicController({
    AhpuAuthEngine? auth,
    HotCache? cache,
    this.rateLimitRetryDelay = const Duration(milliseconds: 1600),
  }) : _auth = auth ?? AhpuAuthEngine.instance,
       _cache = cache ?? HotCache.instance;

  static final AcademicController instance = AcademicController();
  static final ScopedLogger _log = AppLog.logger('features.academic');

  static const String _planPath = '/ahpu/myPlanCompl.action';
  static const String _gradeEntryPath = '/ahpu/teach/grade/course/person.action';
  static const String _gradeHistoryMajorPath =
      '/ahpu/teach/grade/course/person!historyCourseGrade.action?projectType=MAJOR';
  static const String _gradeHistoryAllPath =
      '/ahpu/teach/grade/course/person!historyCourseGrade.action';
  static const String _gradeSearchPath =
      '/ahpu/teach/grade/course/person!search.action';

  static const JwxtContract _planContract = JwxtContract(
    moduleId: 'academic',
    refererPath: '/ahpu/homeExt!newMain.action',
  );
  static const JwxtContract _gradeContract = JwxtContract(
    moduleId: 'academic',
    entryPath: _gradeEntryPath,
    refererPath: _gradeEntryPath,
  );

  static const String _seenScoreKeysKey = 'seen_score_keys';
  static const String _prevGpaKey = 'prev_gpa';

  final AhpuAuthEngine _auth;
  final HotCache _cache;
  final Duration rateLimitRetryDelay;

  AcademicSnapshot? _snapshot;
  bool _loading = false;
  String? _error;
  Set<String> _seenScoreKeys = <String>{};
  bool _seenKeysInitialized = false;
  double? _prevGpa;
  Set<String> _newlyPublishedKeys = <String>{};
  double? _gpaDelta;

  AcademicSnapshot? get snapshot => _snapshot;
  bool get loading => _loading;
  String? get error => _error;
  Set<String> get newlyPublishedKeys =>
      Set<String>.unmodifiable(_newlyPublishedKeys);
  double? get gpaDelta => _gpaDelta;

  /// 判断单门成绩是否为本次新发布的未阅成绩。
  bool isNewScore(ScoreRecord s) => _newlyPublishedKeys.contains(s.stableKey);

  /// 从热缓存同步预热学业与成绩快照，以及已阅成绩基准键集与上一次 GPA。
  void hydrateSync() {
    final Object? raw = _cache.getSync<Object>('academic', 'snapshot');
    if (raw is Map) {
      try {
        _snapshot = AcademicSnapshot.fromJson(Map<String, dynamic>.from(raw));
      } catch (_) {}
    }
    final Object? rawSeen = _cache.getSync<Object>(
      'academic',
      _seenScoreKeysKey,
    );
    if (rawSeen is List) {
      _seenScoreKeys = <String>{
        for (final Object? item in rawSeen)
          if (item != null && item.toString().isNotEmpty) item.toString(),
      };
      _seenKeysInitialized = _seenScoreKeys.isNotEmpty;
    }
    final Object? rawPrevGpa = _cache.getSync<Object>('academic', _prevGpaKey);
    if (rawPrevGpa is num) {
      _prevGpa = rawPrevGpa.toDouble();
    } else if (rawPrevGpa is String) {
      _prevGpa = double.tryParse(rawPrevGpa);
    }
  }

  /// 将当前已同步的全部成绩标记为已阅，刷新基准键集与基准 GPA 并清除 NEW 提示。
  Future<void> markNewScoresSeen() async {
    final AcademicSnapshot? snap = _snapshot;
    final bool hasScores = snap != null && snap.scores.isNotEmpty;
    if (hasScores) {
      _seenScoreKeys = <String>{
        ..._seenScoreKeys,
        for (final ScoreRecord s in snap.scores) s.stableKey,
      };
      _seenKeysInitialized = true;
      final double? currentGpa = _resolveNumericGpa(snap);
      if (currentGpa != null) {
        _prevGpa = currentGpa;
      }
    }
    _newlyPublishedKeys = <String>{};
    _gpaDelta = null;
    notifyListeners();

    if (hasScores) {
      await _cache.put(
        'academic',
        _seenScoreKeysKey,
        _seenScoreKeys.toList(growable: false),
      );
      if (_prevGpa != null) {
        await _cache.put('academic', _prevGpaKey, _prevGpa);
      }
    }
  }

  /// 同步培养方案学分进度与全学期官方绩点/成绩明细（支持多级接口兜底与缓存保护）。
  Future<void> refresh() async {
    if (_loading) return;
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final String base = 'http://${CampusHosts.jwxt}';
      final Response<dynamic> planRes = await _auth.execute(
        _planContract,
        () => RequestOptions(
          path: '$base$_planPath',
          method: 'GET',
          headers: const <String, dynamic>{
            'Accept': 'text/html,application/xhtml+xml,*/*',
          },
        ),
      );
      ServiceContract.requireOk(
        planRes,
        service: _planContract.id,
        endpoint: _planPath,
      );
      final String planHtml = '${planRes.data ?? ''}';

      bool anyRateLimited = false;
      bool anyStageFailed = false;
      String? fallbackTerm;
      AcademicSnapshot? bestParsed;

      Future<bool> tryGradeStage(
        String stage,
        String path, {
        bool isAjax = true,
      }) async {
        final _GradeFetchAttempt attempt = await _fetchGradeHtmlWithRetry(
          base: base,
          path: path,
          stage: stage,
          isAjax: isAjax,
        );
        if (attempt.rateLimited) anyRateLimited = true;
        if (attempt.failed) anyStageFailed = true;
        if (attempt.html.isEmpty || attempt.rateLimited) return false;

        final AcademicSnapshot candidate = parseAcademicBundle(
          planHtml: planHtml,
          gradeHistoryHtml: attempt.html,
          fallbackTerm: fallbackTerm,
        );
        if (candidate.scores.isNotEmpty) {
          bestParsed = candidate;
          _log.info(
            'academic.grade_stage.hit',
            fields: <String, Object?>{
              'stage': stage,
              'scores': candidate.scores.length,
              'terms': candidate.termStats.length,
            },
          );
          return true;
        }
        // 记录诊断表头信息便于定位新表型
        final List<String> sampleHeaders = _sampleTableHeaders(attempt.html);
        _log.info(
          'academic.grade_stage.empty',
          fields: <String, Object?>{
            'stage': stage,
            'status': attempt.statusCode,
            'htmlLen': attempt.html.length,
            'headers': sampleHeaders.join('|'),
          },
        );
        if (bestParsed == null ||
            candidate.termStats.length > bestParsed!.termStats.length) {
          bestParsed = candidate;
        }
        return false;
      }

      // ① 优先尝试主修历年成绩（教务队列会自动保证与 myPlanCompl.action 间隔 ≥ 1.15s）
      bool foundScores = await tryGradeStage(
        'history_major',
        _gradeHistoryMajorPath,
      );

      // ② 若未拿到明细，先访问 person.action 预热会话并提取当前默认 semesterId / 学期名
      String? semesterId;
      if (!foundScores) {
        final _GradeFetchAttempt entryRes = await _fetchGradeHtmlWithRetry(
          base: base,
          path: _gradeEntryPath,
          stage: 'entry_warmup',
          isAjax: false,
        );
        if (entryRes.rateLimited) anyRateLimited = true;
        if (entryRes.failed) anyStageFailed = true;
        if (entryRes.html.isNotEmpty && !entryRes.rateLimited) {
          final ({String? semesterId, String? termLabel}) hint =
              extractSemesterHint(entryRes.html);
          semesterId = hint.semesterId;
          fallbackTerm = hint.termLabel;
          _log.info(
            'academic.grade_warmup',
            fields: <String, Object?>{
              'hasSemesterId': semesterId != null,
              'termLabel': fallbackTerm ?? '',
            },
          );
        }

        // ③ 尝试不带 projectType 参数的历年成绩接口（兼容未分大类/双专业账号）
        foundScores = await tryGradeStage(
          'history_all',
          _gradeHistoryAllPath,
        );
      }

      // ④ 兜底尝试当期单学期查询接口 person!search.action?semesterId=<id>
      if (!foundScores && semesterId != null && semesterId.isNotEmpty) {
        foundScores = await tryGradeStage(
          'term_search',
          '$_gradeSearchPath?semesterId=$semesterId',
        );
      }

      final AcademicSnapshot rawParsed =
          bestParsed ??
          parseAcademicBundle(
            planHtml: planHtml,
            gradeHistoryHtml: '',
            fallbackTerm: fallbackTerm,
          );

      final double earnedNum = double.tryParse(rawParsed.earnedCredits) ?? 0;
      final bool hasOfficialGpa =
          rawParsed.overallGpa.isNotEmpty && rawParsed.overallGpa != '--';
      final bool expectsGrades =
          earnedNum > 0 ||
          hasOfficialGpa ||
          rawParsed.termStats.isNotEmpty ||
          anyRateLimited ||
          anyStageFailed;

      AcademicSnapshot finalSnap;
      if (rawParsed.scores.isEmpty && expectsGrades) {
        final String warning = anyRateLimited
            ? '教务成绩页触发访问频率限制，请稍后点击「重试同步成绩」'
            : '已获取学分与绩点概况，但课程成绩明细暂未同步成功，请点击「重试同步成绩」';
        final AcademicSnapshot? prev = _snapshot;
        if (prev != null && prev.scores.isNotEmpty) {
          // 绝不用空表覆盖已缓存的历史成绩明细，仅更新培养方案学分与警示文案
          finalSnap = prev.copyWith(
            overallGpa: rawParsed.overallGpa.isNotEmpty &&
                    rawParsed.overallGpa != '--'
                ? rawParsed.overallGpa
                : prev.overallGpa,
            requiredCredits: rawParsed.requiredCredits.isNotEmpty
                ? rawParsed.requiredCredits
                : prev.requiredCredits,
            earnedCredits: rawParsed.earnedCredits.isNotEmpty
                ? rawParsed.earnedCredits
                : prev.earnedCredits,
            fetchedAt: rawParsed.fetchedAt,
            gradeSyncWarning: warning,
            hasGradeDetails: true,
          );
        } else {
          finalSnap = rawParsed.copyWith(
            gradeSyncWarning: warning,
            hasGradeDetails: false,
          );
        }
        _error = warning;
        _log.warning(
          'academic.grades_incomplete',
          fields: <String, Object?>{
            'rateLimited': anyRateLimited,
            'stageFailed': anyStageFailed,
            'earnedCredits': rawParsed.earnedCredits,
            'preservedScores': finalSnap.scores.length,
          },
        );
      } else {
        finalSnap = rawParsed.copyWith(
          clearGradeSyncWarning: true,
          hasGradeDetails: rawParsed.scores.isNotEmpty,
        );
      }

      _snapshot = finalSnap;
      await _cache.put('academic', 'snapshot', finalSnap.toJson());
      if (rawParsed.scores.isNotEmpty) {
        await _reconcileNewScoresDiff(finalSnap);
      }
      _log.info(
        'academic.refreshed',
        fields: <String, Object?>{
          'terms': finalSnap.termStats.length,
          'scores': finalSnap.scores.length,
          'newScores': _newlyPublishedKeys.length,
          'hasWarning': finalSnap.isGradeSyncIncomplete,
        },
      );
    } on CampusException catch (e, st) {
      _error = e.message;
      _log.warning(
        'academic.campus_error',
        fields: <String, Object?>{
          'code': e.code,
          'stage': e.stage,
          'status': e.statusCode,
        },
        error: e.cause ?? e,
        stackTrace: e.originalStackTrace ?? st,
      );
    } catch (error, stackTrace) {
      _error = '学业与成绩同步失败，请稍后重试';
      _log.warning(
        'academic.refresh_failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> _reconcileNewScoresDiff(AcademicSnapshot snap) async {
    if (!_seenKeysInitialized) {
      final Object? cachedSeen = await _cache.get<Object>(
        'academic',
        _seenScoreKeysKey,
      );
      if (cachedSeen is List) {
        _seenScoreKeys = <String>{
          for (final Object? item in cachedSeen)
            if (item != null && item.toString().isNotEmpty) item.toString(),
        };
        _seenKeysInitialized = _seenScoreKeys.isNotEmpty;
      }
    }
    if (_prevGpa == null) {
      final Object? cachedPrevGpa = await _cache.get<Object>(
        'academic',
        _prevGpaKey,
      );
      if (cachedPrevGpa is num) {
        _prevGpa = cachedPrevGpa.toDouble();
      } else if (cachedPrevGpa is String) {
        _prevGpa = double.tryParse(cachedPrevGpa);
      }
    }

    final double? currentGpa = _resolveNumericGpa(snap);

    if (!_seenKeysInitialized) {
      // 首次同步静默种入历史成绩键集与基准 GPA，避免将全部历史成绩刷屏标为 NEW
      _seenScoreKeys = <String>{
        for (final ScoreRecord s in snap.scores) s.stableKey,
      };
      _seenKeysInitialized = _seenScoreKeys.isNotEmpty;
      _prevGpa = currentGpa;
      _newlyPublishedKeys = <String>{};
      _gpaDelta = null;
      await _cache.put(
        'academic',
        _seenScoreKeysKey,
        _seenScoreKeys.toList(growable: false),
      );
      if (_prevGpa != null) {
        await _cache.put('academic', _prevGpaKey, _prevGpa);
      }
      return;
    }

    final Set<String> newKeys = <String>{
      for (final ScoreRecord s in snap.scores)
        if (!_seenScoreKeys.contains(s.stableKey)) s.stableKey,
    };
    _newlyPublishedKeys = newKeys;
    if (newKeys.isNotEmpty && currentGpa != null && _prevGpa != null) {
      _gpaDelta = currentGpa - _prevGpa!;
    } else {
      _gpaDelta = null;
    }
    if (newKeys.isEmpty && _prevGpa == null && currentGpa != null) {
      _prevGpa = currentGpa;
      await _cache.put('academic', _prevGpaKey, _prevGpa);
    }
  }

  static double? _resolveNumericGpa(AcademicSnapshot snap) {
    final double? direct = double.tryParse(snap.overallGpa.trim());
    if (direct != null) return direct;
    if (snap.scores.isEmpty) return null;
    final List<SimulatedCourse> courses = <SimulatedCourse>[
      for (int i = 0; i < snap.scores.length; i++)
        SimulatedCourse.fromScoreRecord(snap.scores[i], id: 's_$i'),
    ];
    final GpaCalculationResult computed = GpaCalculator.compute(courses);
    return computed.totalCredits > 0 ? computed.gpa : null;
  }

  Future<_GradeFetchAttempt> _fetchGradeHtmlWithRetry({
    required String base,
    required String path,
    required String stage,
    required bool isAjax,
  }) async {
    int? lastStatus;
    String lastHtml = '';
    bool lastRateLimited = false;
    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        final Response<dynamic> res = await _auth.execute(
          _gradeContract,
          () => RequestOptions(
            path: '$base$path',
            method: 'GET',
            headers: <String, dynamic>{
              'Accept': 'text/html,application/xhtml+xml,*/*',
              if (isAjax) 'X-Requested-With': 'XMLHttpRequest',
            },
          ),
        );
        lastStatus = res.statusCode;
        ServiceContract.requireOk(
          res,
          service: _gradeContract.id,
          endpoint: path,
        );
        lastHtml = '${res.data ?? ''}';
        lastRateLimited = isRateLimitedHtml(lastHtml);
        if (!lastRateLimited) {
          return _GradeFetchAttempt(
            html: lastHtml,
            statusCode: lastStatus,
            rateLimited: false,
            failed: false,
          );
        }
        _log.warning(
          'academic.grade_rate_limited',
          fields: <String, Object?>{
            'stage': stage,
            'attempt': attempt,
            'status': lastStatus,
          },
        );
        if (attempt == 0 && rateLimitRetryDelay > Duration.zero) {
          await Future<void>.delayed(rateLimitRetryDelay);
        }
      } on CampusCredentialError {
        rethrow;
      } on CampusAuthError {
        rethrow;
      } catch (error, stackTrace) {
        _log.warning(
          'academic.grade_stage_failed',
          fields: <String, Object?>{'stage': stage, 'attempt': attempt},
          error: error,
          stackTrace: stackTrace,
        );
        return _GradeFetchAttempt(
          html: '',
          statusCode: lastStatus,
          rateLimited: false,
          failed: true,
        );
      }
    }
    return _GradeFetchAttempt(
      html: lastHtml,
      statusCode: lastStatus,
      rateLimited: lastRateLimited,
      failed: lastRateLimited,
    );
  }

  static List<String> _sampleTableHeaders(String html) {
    final List<String> out = <String>[];
    for (final List<List<String>> rows in extractAllRawTables(html)) {
      if (rows.isEmpty) continue;
      final String joined = rows.first.take(8).join(',');
      if (joined.isNotEmpty) out.add(joined);
      if (out.length >= 3) break;
    }
    return out;
  }

  /// 从教务成绩入口页 `person.action` 提取默认 `semesterId` 与学期文本。
  static ({String? semesterId, String? termLabel}) extractSemesterHint(
    String html,
  ) {
    if (html.isEmpty) return (semesterId: null, termLabel: null);
    String? semesterId;
    String? termLabel;

    final List<RegExp> selectedOptionPatterns = <RegExp>[
      RegExp(
        r'''<option[^>]*selected[^>]*value=["'](\d+)["'][^>]*>([^<]*)</option>''',
        caseSensitive: false,
      ),
      RegExp(
        r'''<option[^>]*value=["'](\d+)["'][^>]*selected[^>]*>([^<]*)</option>''',
        caseSensitive: false,
      ),
    ];
    for (final RegExp re in selectedOptionPatterns) {
      final RegExpMatch? m = re.firstMatch(html);
      if (m != null) {
        semesterId = m.group(1)?.trim();
        final String rawLabel = stripHtmlText(m.group(2) ?? '');
        if (rawLabel.isNotEmpty) termLabel = normalizeEamsTerm(rawLabel);
        break;
      }
    }

    semesterId ??=
        RegExp(
          r'''(?:name=["']semester(?:\.id|Id)["'][^>]*value=["'](\d+)["']|semesterId\s*[:=]\s*["']?(\d+)["']?)''',
          caseSensitive: false,
        ).firstMatch(html)?.group(1) ??
        RegExp(
          r'''semesterId\s*[:=]\s*["']?(\d+)["']?''',
          caseSensitive: false,
        ).firstMatch(html)?.group(1);

    if (semesterId == null) {
      final RegExpMatch? opt = RegExp(
        r'''<option[^>]*value=["'](\d+)["'][^>]*>([^<]*\d{4}-\d{4}[^<]*)</option>''',
        caseSensitive: false,
      ).firstMatch(html);
      if (opt != null) {
        semesterId = opt.group(1)?.trim();
        termLabel ??= normalizeEamsTerm(stripHtmlText(opt.group(2) ?? ''));
      }
    }

    if (termLabel == null || termLabel.isEmpty) {
      final RegExpMatch? termMatch = RegExp(
        r'(\d{4}-\d{4}\s*(?:[-/]|学年|第|\s)+\s*\d+)',
      ).firstMatch(html);
      if (termMatch != null) {
        termLabel = normalizeEamsTerm(termMatch.group(1)!);
      }
    }

    return (
      semesterId: (semesterId == null || semesterId.isEmpty)
          ? null
          : semesterId,
      termLabel: (termLabel == null || termLabel.isEmpty) ? null : termLabel,
    );
  }

  static bool isRateLimitedHtml(String html) =>
      (html.contains('请不要过快点击') || html.contains('操作过于频繁')) &&
      !html.contains('课程名称');

  /// 纯函数解析并合并培养方案页面与全学期/单学期成绩页面。
  static AcademicSnapshot parseAcademicBundle({
    required String planHtml,
    required String gradeHistoryHtml,
    String? fallbackTerm,
    String? gradeSyncWarning,
    DateTime? fetchedAt,
  }) {
    final Map<String, String> info = parseHtmlInfoTable(planHtml);
    String requiredCredits = '';
    String earnedCredits = '';
    String planGpa = '';

    for (final MapEntry<String, String> e in info.entries) {
      if (e.key.startsWith('要求学分/实修学分')) {
        final RegExpMatch? m = RegExp(
          r'([0-9]+(?:\.[0-9]+)?)\s*/\s*([0-9]+(?:\.[0-9]+)?)',
        ).firstMatch(e.value);
        if (m != null) {
          requiredCredits = m.group(1)!;
          earnedCredits = m.group(2)!;
        }
      } else if (e.key.startsWith('平均学分绩点')) {
        planGpa = e.value.trim();
      }
    }

    // 解析历年成绩页中的：1) 官方分学期绩点汇总表；2) 全部课程明细表
    final Map<String, ({int count, String credits, String gpa})> officialByTerm =
        <String, ({int count, String credits, String gpa})>{};
    String overallGpa = planGpa;
    String overallGradedCredits = '';
    final List<ScoreRecord> scores = <ScoreRecord>[];

    if (gradeHistoryHtml.isNotEmpty) {
      final List<List<List<String>>> tables = extractAllRawTables(
        gradeHistoryHtml,
      );
      for (final List<List<String>> rows in tables) {
        if (rows.length < 2) continue;
        final List<String> headers = rows.first;

        // 1) 官方分学期绩点汇总表
        final int yearCol = headers.indexWhere((String h) => h.contains('学年度'));
        final int semCol = headers.indexWhere(
          (String h) => h == '学期' || h.endsWith('学期'),
        );
        final int gpaCol = headers.indexWhere((String h) => h.contains('平均绩点'));
        if (yearCol >= 0 && semCol >= 0 && gpaCol >= 0) {
          final int countCol = headers.indexWhere((String h) => h.contains('门数'));
          final int creditCol = headers.indexWhere((String h) => h.contains('学分'));
          for (int i = 1; i < rows.length; i++) {
            final List<String> cells = rows[i];
            if (cells.isEmpty) continue;
            final String first = cells.first.trim();
            if (first.contains('在校汇总') || first.contains('总计') || first == '合计') {
              if (creditCol >= 0 && creditCol < cells.length) {
                overallGradedCredits = cells[creditCol].trim();
              } else if (cells.length >= 4) {
                overallGradedCredits = cells[2].trim();
              }
              if (gpaCol >= 0 && gpaCol < cells.length && cells[gpaCol].trim().isNotEmpty) {
                overallGpa = cells[gpaCol].trim();
              } else if (cells.length >= 4 && cells[3].trim().isNotEmpty) {
                overallGpa = cells[3].trim();
              }
              continue;
            }
            if (yearCol >= cells.length ||
                semCol >= cells.length ||
                gpaCol >= cells.length) {
              continue;
            }
            final String year = cells[yearCol].trim();
            final String sem = cells[semCol].trim();
            if (!RegExp(r'^\d{4}-\d{4}$').hasMatch(year) || sem.isEmpty) {
              continue;
            }
            final String term = '$year-$sem';
            officialByTerm[term] = (
              count: countCol >= 0 && countCol < cells.length
                  ? int.tryParse(cells[countCol].trim()) ?? 0
                  : 0,
              credits: creditCol >= 0 && creditCol < cells.length
                  ? cells[creditCol].trim()
                  : '',
              gpa: cells[gpaCol].trim(),
            );
          }
          continue;
        }

        // 2) 课程成绩明细表（兼容全学期表与缺少「学年学期」列的单学期查询表）
        final int termCol = _firstCol(headers, const <String>['学年学期', '学期']);
        final int nameCol = _firstCol(headers, const <String>['课程名称', '课程']);
        final int creditCol = _firstCol(headers, const <String>['学分']);
        final int finalCol = _firstScoreCol(headers);
        if (nameCol >= 0 && (creditCol >= 0 || finalCol >= 0)) {
          final int codeCol = _firstCol(headers, const <String>[
            '课程代码',
            '课程序号',
          ]);
          final int usualCol = headers.indexWhere((String h) => h.contains('平时成绩'));
          final int examCol = headers.indexWhere((String h) => h.contains('期末成绩'));
          final int gpCol = headers.indexWhere(
            (String h) => h == '绩点' || h.endsWith('绩点'),
          );
          final int catCol = headers.indexWhere((String h) => h.contains('课程类别'));
          final String resolvedFallbackTerm = normalizeEamsTerm(
            (fallbackTerm != null && fallbackTerm.trim().isNotEmpty)
                ? fallbackTerm
                : (officialByTerm.length == 1 ? officialByTerm.keys.first : ''),
          );

          for (int i = 1; i < rows.length; i++) {
            final List<String> cells = rows[i];
            if (nameCol >= cells.length) continue;
            final String courseName = cells[nameCol].trim();
            if (courseName.isEmpty || _isSummaryRowName(courseName)) {
              continue;
            }
            final String rawTerm =
                (termCol >= 0 && termCol < cells.length) ? cells[termCol] : '';
            final String term = normalizeEamsTerm(
              rawTerm.trim().isNotEmpty ? rawTerm : resolvedFallbackTerm,
            );
            final String scoreText =
                finalCol >= 0 && finalCol < cells.length
                ? cells[finalCol].trim()
                : '';
            final String gpText =
                gpCol >= 0 && gpCol < cells.length ? cells[gpCol].trim() : '';
            final String creditText =
                creditCol >= 0 && creditCol < cells.length
                ? cells[creditCol].trim()
                : '';
            final double? numScore = parseScoreNumber(scoreText);
            final double? numGp = double.tryParse(gpText);
            scores.add(
              ScoreRecord(
                term: term,
                courseName: courseName,
                courseCode: codeCol >= 0 && codeCol < cells.length
                    ? cells[codeCol].trim()
                    : '',
                score: scoreText,
                credit: creditText,
                gradePoint: gpText,
                usualScore: usualCol >= 0 && usualCol < cells.length
                    ? cells[usualCol].trim()
                    : '',
                finalScore: examCol >= 0 && examCol < cells.length
                    ? cells[examCol].trim()
                    : '',
                category: catCol >= 0 && catCol < cells.length
                    ? cells[catCol].trim()
                    : '',
                passed: isScorePassed(
                  scoreText: scoreText,
                  numericScore: numScore,
                  gradePoint: numGp,
                ),
              ),
            );
          }
        }
      }
    }

    // 按学期与全局聚合统计指标
    final _StatsAcc totalAcc = _StatsAcc();
    final Map<String, _StatsAcc> byTermAcc = <String, _StatsAcc>{};
    for (final ScoreRecord s in scores) {
      totalAcc.add(s);
      if (s.term.isNotEmpty) {
        byTermAcc.putIfAbsent(s.term, _StatsAcc.new).add(s);
      }
    }

    final Set<String> allTerms = <String>{
      ...officialByTerm.keys,
      ...byTermAcc.keys,
    };
    final List<String> sortedTerms = allTerms.toList()
      ..sort((String a, String b) => b.compareTo(a));

    final List<TermAcademicStats> termStats = <TermAcademicStats>[];
    for (final String term in sortedTerms) {
      final official = officialByTerm[term];
      final _StatsAcc? acc = byTermAcc[term];
      termStats.add(
        TermAcademicStats(
          term: term,
          gpa: (official != null && official.gpa.isNotEmpty)
              ? official.gpa
              : (acc?.computedGpa ?? '--'),
          weightedAvg: acc?.weightedAvg ?? '--',
          arithmeticAvg: acc?.arithmeticAvg ?? '--',
          courseCount: acc?.count ?? official?.count ?? 0,
          passedCount: acc?.passed ?? official?.count ?? 0,
          credits: (official != null && official.credits.isNotEmpty)
              ? official.credits
              : (acc?.creditsText ?? '--'),
        ),
      );
    }

    return AcademicSnapshot(
      overallGpa: overallGpa.isNotEmpty ? overallGpa : totalAcc.computedGpa,
      weightedAvg: totalAcc.weightedAvg,
      arithmeticAvg: totalAcc.arithmeticAvg,
      requiredCredits: requiredCredits,
      earnedCredits: earnedCredits,
      gradedCredits: overallGradedCredits.isNotEmpty
          ? overallGradedCredits
          : totalAcc.creditsText,
      courseCount: totalAcc.count,
      passedCount: totalAcc.passed,
      termStats: List<TermAcademicStats>.unmodifiable(termStats),
      scores: List<ScoreRecord>.unmodifiable(scores),
      fetchedAt: fetchedAt ?? DateTime.now(),
      gradeSyncWarning: gradeSyncWarning,
      hasGradeDetails: scores.isNotEmpty,
    );
  }

  static int _firstCol(List<String> headers, List<String> candidates) {
    for (final String c in candidates) {
      final int exact = headers.indexWhere((String h) => h == c);
      if (exact >= 0) return exact;
    }
    for (final String c in candidates) {
      final int partial = headers.indexWhere((String h) => h.contains(c));
      if (partial >= 0) return partial;
    }
    return -1;
  }

  static int _firstScoreCol(List<String> headers) {
    const List<String> preferred = <String>[
      '最终',
      '最终成绩',
      '总评成绩',
      '总评',
      '综合成绩',
      '期末成绩',
    ];
    final int idx = _firstCol(headers, preferred);
    if (idx >= 0) return idx;
    return headers.indexWhere(
      (String h) =>
          h.contains('成绩') &&
          !h.contains('平时') &&
          !h.contains('实验') &&
          !h.contains('期中'),
    );
  }

  static bool _isSummaryRowName(String name) =>
      name == '课程名称' ||
      name == '合计' ||
      name == '总计' ||
      name == '小计' ||
      name.contains('在校汇总') ||
      name.startsWith('总计') ||
      name.startsWith('合计');
}

class _GradeFetchAttempt {
  const _GradeFetchAttempt({
    required this.html,
    required this.statusCode,
    required this.rateLimited,
    required this.failed,
  });

  final String html;
  final int? statusCode;
  final bool rateLimited;
  final bool failed;
}

class _StatsAcc {
  int count = 0;
  int passed = 0;
  double scoreSum = 0;
  int scoreCount = 0;
  double weightedScoreSum = 0;
  double weightedCredits = 0;
  double gpaWeightedSum = 0;
  double gpaCredits = 0;
  double totalCredits = 0;

  void add(ScoreRecord s) {
    count++;
    if (s.passed) passed++;
    final double credit = s.numericCredit;
    if (credit > 0) totalCredits += credit;
    final double? numScore = s.numericScore;
    if (numScore != null) {
      scoreSum += numScore;
      scoreCount++;
      if (credit > 0) {
        weightedScoreSum += numScore * credit;
        weightedCredits += credit;
      }
    }
    final double? gp = s.numericGpa;
    if (gp != null && credit > 0) {
      gpaWeightedSum += gp * credit;
      gpaCredits += credit;
    }
  }

  String get weightedAvg =>
      weightedCredits > 0 ? (weightedScoreSum / weightedCredits).toStringAsFixed(2) : '--';

  String get arithmeticAvg =>
      scoreCount > 0 ? (scoreSum / scoreCount).toStringAsFixed(2) : '--';

  String get computedGpa =>
      gpaCredits > 0 ? (gpaWeightedSum / gpaCredits).toStringAsFixed(2) : '--';

  String get creditsText => totalCredits > 0
      ? (totalCredits == totalCredits.roundToDouble()
            ? totalCredits.toStringAsFixed(0)
            : totalCredits.toStringAsFixed(1))
      : '--';
}
