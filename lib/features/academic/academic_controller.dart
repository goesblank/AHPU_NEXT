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
  }) : _auth = auth ?? AhpuAuthEngine.instance,
       _cache = cache ?? HotCache.instance;

  static final AcademicController instance = AcademicController();
  static final ScopedLogger _log = AppLog.logger('features.academic');

  static const String _planPath = '/ahpu/myPlanCompl.action';
  static const String _gradeEntryPath = '/ahpu/teach/grade/course/person.action';
  static const String _gradeHistoryPath =
      '/ahpu/teach/grade/course/person!historyCourseGrade.action?projectType=MAJOR';

  static const JwxtContract _planContract = JwxtContract(
    moduleId: 'academic',
    refererPath: '/ahpu/homeExt!newMain.action',
  );
  static const JwxtContract _gradeContract = JwxtContract(
    moduleId: 'academic',
    entryPath: _gradeEntryPath,
    refererPath: _gradeEntryPath,
  );

  final AhpuAuthEngine _auth;
  final HotCache _cache;

  AcademicSnapshot? _snapshot;
  bool _loading = false;
  String? _error;

  AcademicSnapshot? get snapshot => _snapshot;
  bool get loading => _loading;
  String? get error => _error;

  /// 从热缓存同步预热学业与成绩快照。
  void hydrateSync() {
    final Object? raw = _cache.getSync<Object>('academic', 'snapshot');
    if (raw is Map) {
      try {
        _snapshot = AcademicSnapshot.fromJson(Map<String, dynamic>.from(raw));
      } catch (_) {}
    }
  }

  /// 同步培养方案学分进度与全学期官方绩点/成绩明细。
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

      String gradeHtml = '';
      for (int attempt = 0; attempt < 3; attempt++) {
        final Response<dynamic> gradeRes = await _auth.execute(
          _gradeContract,
          () => RequestOptions(
            path: '$base$_gradeHistoryPath',
            method: 'GET',
            headers: const <String, dynamic>{
              'Accept': 'text/html,application/xhtml+xml,*/*',
              'X-Requested-With': 'XMLHttpRequest',
            },
          ),
        );
        ServiceContract.requireOk(
          gradeRes,
          service: _gradeContract.id,
          endpoint: _gradeHistoryPath,
        );
        gradeHtml = '${gradeRes.data ?? ''}';
        if (!isRateLimitedHtml(gradeHtml) || attempt == 2) break;
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      }

      final AcademicSnapshot parsed = parseAcademicBundle(
        planHtml: planHtml,
        gradeHistoryHtml: isRateLimitedHtml(gradeHtml) ? '' : gradeHtml,
      );
      _snapshot = parsed;
      await _cache.put('academic', 'snapshot', parsed.toJson());
      _log.info(
        'academic.refreshed',
        fields: <String, Object?>{
          'terms': parsed.termStats.length,
          'scores': parsed.scores.length,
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

  static bool isRateLimitedHtml(String html) =>
      (html.contains('请不要过快点击') || html.contains('操作过于频繁')) &&
      !html.contains('课程名称');

  /// 纯函数解析并合并培养方案页面与全学期历年成绩页面。
  static AcademicSnapshot parseAcademicBundle({
    required String planHtml,
    required String gradeHistoryHtml,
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
              if (cells.length >= 4) {
                overallGradedCredits = cells[2].trim();
                if (cells[3].trim().isNotEmpty) overallGpa = cells[3].trim();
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

        // 2) 课程成绩明细表
        final int termCol = headers.indexWhere((String h) => h.contains('学年学期'));
        final int nameCol = headers.indexWhere((String h) => h.contains('课程名称'));
        final int creditCol = headers.indexWhere(
          (String h) => h == '学分' || h.contains('学分'),
        );
        if (termCol >= 0 && nameCol >= 0 && creditCol >= 0) {
          final int codeCol = headers.indexWhere(
            (String h) => h.contains('课程代码') || h.contains('课程序号'),
          );
          final int finalCol = _firstCol(headers, const <String>[
            '最终',
            '总评成绩',
            '期末成绩',
          ]);
          final int usualCol = headers.indexWhere((String h) => h.contains('平时成绩'));
          final int examCol = headers.indexWhere((String h) => h.contains('期末成绩'));
          final int gpCol = headers.indexWhere(
            (String h) => h == '绩点' || h.endsWith('绩点'),
          );
          final int catCol = headers.indexWhere((String h) => h.contains('课程类别'));

          for (int i = 1; i < rows.length; i++) {
            final List<String> cells = rows[i];
            if (nameCol >= cells.length || cells[nameCol].trim().isEmpty) {
              continue;
            }
            final String term = normalizeEamsTerm(
              termCol < cells.length ? cells[termCol] : '',
            );
            final String scoreText =
                finalCol >= 0 && finalCol < cells.length ? cells[finalCol].trim() : '';
            final String gpText =
                gpCol >= 0 && gpCol < cells.length ? cells[gpCol].trim() : '';
            final double? numScore = parseScoreNumber(scoreText);
            final double? numGp = double.tryParse(gpText);
            scores.add(
              ScoreRecord(
                term: term,
                courseName: cells[nameCol].trim(),
                courseCode: codeCol >= 0 && codeCol < cells.length
                    ? cells[codeCol].trim()
                    : '',
                score: scoreText,
                credit: creditCol < cells.length ? cells[creditCol].trim() : '',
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
    );
  }

  static int _firstCol(List<String> headers, List<String> candidates) {
    for (final String c in candidates) {
      final int idx = headers.indexWhere((String h) => h == c || h.contains(c));
      if (idx >= 0) return idx;
    }
    return -1;
  }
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
