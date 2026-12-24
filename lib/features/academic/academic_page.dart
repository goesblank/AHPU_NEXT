import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/prism.dart';
import 'academic_controller.dart';
import 'academic_models.dart';
import 'gpa_simulator_page.dart';

/// 学业概览详情页（按 Stitch Bento 设计重塑：实时联动学期条、核心学业汇总、绩点趋势、档位分布与高分亮点）。
class AcademicPage extends StatefulWidget {
  const AcademicPage({super.key, required this.controller});

  final AcademicController controller;

  @override
  State<AcademicPage> createState() => _AcademicPageState();
}

class _AcademicPageState extends State<AcademicPage> {
  final PageController _pageCtrl = PageController();
  String _selectedScope = 'all';

  @override
  void initState() {
    super.initState();
    if (widget.controller.snapshot == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(widget.controller.refresh());
      });
    }
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _selectScope(String scope, List<String> scopes) {
    final int idx = scopes.indexOf(scope);
    if (idx < 0) return;
    if (_selectedScope != scope) {
      setState(() => _selectedScope = scope);
    }
    if (_pageCtrl.hasClients && _pageCtrl.page?.round() != idx) {
      _pageCtrl.animateToPage(
        idx,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _openScoresPage({String? initialTerm}) {
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ScoresPage(
            controller: widget.controller,
            initialTerm: initialTerm,
          ),
        ),
      ),
    );
  }

  void _openGpaSimulator() {
    _pushGpaSimulator(context, widget.controller);
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismPageScaffold(
      skinPage: PrismSkinPage.academic,
      appBar: AppBar(
        title: const Text('学业概览'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(
              child: PrismStatusChip(
                label: '成绩单',
                icon: Icons.receipt_long_rounded,
                backgroundColor: p.accentContainer,
                foregroundColor: p.onAccentContainer,
                onTap: () => _openScoresPage(
                  initialTerm: _selectedScope == 'all' ? null : _selectedScope,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'GPA 模拟沙盒',
            onPressed: _openGpaSimulator,
            icon: const Icon(Icons.calculate_rounded),
          ),
          IconButton(
            tooltip: '刷新学业数据',
            onPressed: widget.controller.loading
                ? null
                : widget.controller.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, _) {
          final AcademicSnapshot? snap = widget.controller.snapshot;
          if (snap == null) {
            return _AcademicEmptyScaffold(
              loading: widget.controller.loading,
              error: widget.controller.error,
              emptyHint: '下拉同步教务系统学业完成情况与各学期绩点',
              onRefresh: widget.controller.refresh,
            );
          }

          final List<String> scopes = <String>[
            'all',
            for (final TermAcademicStats t in snap.termStats) t.term,
          ];
          final String activeScope = scopes.contains(_selectedScope)
              ? _selectedScope
              : 'all';
          final int activeIndex = math.max(0, scopes.indexOf(activeScope));

          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  PrismSpacing.pageHorizontal,
                  PrismSpacing.xs,
                  PrismSpacing.pageHorizontal,
                  PrismSpacing.cardGap,
                ),
                child: _LiveSyncPillRail(
                  items: scopes,
                  labelBuilder: (String s) => s == 'all' ? '总绩点' : s,
                  pageController: _pageCtrl,
                  activeIndex: activeIndex,
                  onSelect: (int idx) => _selectScope(scopes[idx], scopes),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pageCtrl,
                  itemCount: scopes.length,
                  onPageChanged: (int idx) {
                    if (idx >= 0 &&
                        idx < scopes.length &&
                        _selectedScope != scopes[idx]) {
                      setState(() => _selectedScope = scopes[idx]);
                    }
                  },
                  itemBuilder: (BuildContext context, int pageIdx) {
                    final String scope = scopes[pageIdx];
                    final TermAcademicStats? termStats = scope == 'all'
                        ? null
                        : snap.statsForTerm(scope);
                    final List<ScoreRecord> scopedScores = scope == 'all'
                        ? snap.scores
                        : snap.scoresForTerm(scope);
                    final _ScoreTierSummary tiers = _ScoreTierSummary.from(
                      scopedScores,
                    );
                    final List<ScoreRecord> topCourses = _pickTopCourses(
                      scopedScores,
                      limit: 4,
                    );
                    final String? gpaDeltaBadge = _computeTermGpaDelta(
                      snap.termStats,
                      scope,
                    );

                    return RefreshIndicator(
                      color: p.accent,
                      onRefresh: widget.controller.refresh,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(
                          PrismSpacing.pageHorizontal,
                          0,
                          PrismSpacing.pageHorizontal,
                          PrismSpacing.xxl,
                        ),
                        children: <Widget>[
                          if (widget.controller.newlyPublishedKeys.isNotEmpty) ...<Widget>[
                            _NewScoresAlertBanner(
                              newCount:
                                  widget.controller.newlyPublishedKeys.length,
                              gpaDelta: widget.controller.gpaDelta,
                              onMarkSeen: () => unawaited(
                                widget.controller.markNewScoresSeen(),
                              ),
                            ),
                            const SizedBox(height: PrismSpacing.cardGap),
                          ],
                          if (widget.controller.error != null ||
                              snap.gradeSyncWarning != null) ...<Widget>[
                            _GradeSyncWarningBanner(
                              message:
                                  snap.gradeSyncWarning ??
                                  widget.controller.error!,
                              loading: widget.controller.loading,
                              onRetry: widget.controller.refresh,
                            ),
                            const SizedBox(height: PrismSpacing.cardGap),
                          ],
                          // 1) 核心学业汇总 Bento 卡片
                          _AcademicHeroCard(
                            snap: snap,
                            termStats: termStats,
                            deltaBadge: gpaDeltaBadge,
                          ),
                          const SizedBox(height: PrismSpacing.cardGap),
                          // 1.5) GPA 模拟沙盒快捷入口卡片
                          _GpaSimulatorEntryCard(onTap: _openGpaSimulator),
                          const SizedBox(height: PrismSpacing.cardGap),
                          // 2) 各学期绩点趋势卡片（点击柱条直接切对应学期）
                          if (snap.termStats.isNotEmpty) ...<Widget>[
                            _SemesterGpaTrendCard(
                              termStats: snap.termStats,
                              overallGpa: snap.overallGpa,
                              activeScope: scope,
                              onSelectTerm: (String term) =>
                                  _selectScope(term, scopes),
                            ),
                            const SizedBox(height: PrismSpacing.cardGap),
                          ],
                          // 3) 成绩档位分布卡片
                          if (scopedScores.isNotEmpty) ...<Widget>[
                            _ScoreTierDistributionCard(
                              title: scope == 'all' ? '全学期成绩档位分布' : '$scope 成绩档位分布',
                              summary: tiers,
                            ),
                            const SizedBox(height: PrismSpacing.cardGap),
                          ],
                          // 4) 高分课程亮点与快捷跳转成绩单卡片
                          _TopCoursesHighlightCard(
                            title: scope == 'all' ? '高分课程亮点' : '$scope 核心课程亮点',
                            courses: topCourses,
                            totalCount: scopedScores.length,
                            emptyHint: snap.showsPendingCourses
                                ? '成绩明细暂未同步完成，点击上方重试获取'
                                : '当前范围暂无已发布课程成绩',
                            onOpenAllScores: () => _openScoresPage(
                              initialTerm: scope == 'all' ? null : scope,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

enum _ScoreFilterMode { all, excellent, failed }

enum _ScoreSortMode { original, scoreDesc, creditDesc, gpaDesc }

/// 成绩查询页（按 Stitch Bento 设计重塑：实时联动学期条、学期概览卡、即时搜索筛选排序与分级成绩卡片）。
class ScoresPage extends StatefulWidget {
  const ScoresPage({
    super.key,
    required this.controller,
    this.initialTerm,
  });

  final AcademicController controller;
  final String? initialTerm;

  @override
  State<ScoresPage> createState() => _ScoresPageState();
}

class _ScoresPageState extends State<ScoresPage> {
  late final PageController _pageCtrl;
  final TextEditingController _searchCtrl = TextEditingController();
  String? _selectedTerm;
  String _query = '';
  _ScoreFilterMode _filter = _ScoreFilterMode.all;
  _ScoreSortMode _sort = _ScoreSortMode.original;

  @override
  void initState() {
    super.initState();
    final List<String> terms =
        widget.controller.snapshot?.availableTerms ?? const <String>[];
    int initialIdx = 0;
    if (widget.initialTerm != null && terms.contains(widget.initialTerm)) {
      _selectedTerm = widget.initialTerm;
      initialIdx = terms.indexOf(widget.initialTerm!);
    }
    _pageCtrl = PageController(initialPage: initialIdx);
    if (widget.controller.snapshot == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(widget.controller.refresh());
      });
    }
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _selectTerm(String term, List<String> terms) {
    final int idx = terms.indexOf(term);
    if (idx < 0) return;
    if (_selectedTerm != term) {
      setState(() => _selectedTerm = term);
    }
    if (_pageCtrl.hasClients && _pageCtrl.page?.round() != idx) {
      _pageCtrl.animateToPage(
        idx,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  List<ScoreRecord> _applyFilterAndSort(List<ScoreRecord> raw) {
    final String q = _query.trim().toLowerCase();
    final List<ScoreRecord> out = raw.where((ScoreRecord r) {
      if (_filter == _ScoreFilterMode.excellent) {
        final double? n = r.numericScore;
        if (n == null || n < 90.0) return false;
      } else if (_filter == _ScoreFilterMode.failed) {
        if (r.passed) return false;
      }
      if (q.isNotEmpty) {
        final bool hitName = r.courseName.toLowerCase().contains(q);
        final bool hitCode = r.courseCode.toLowerCase().contains(q);
        final bool hitCat = r.category.toLowerCase().contains(q);
        if (!hitName && !hitCode && !hitCat) return false;
      }
      return true;
    }).toList();

    switch (_sort) {
      case _ScoreSortMode.original:
        break;
      case _ScoreSortMode.scoreDesc:
        out.sort(
          (ScoreRecord a, ScoreRecord b) =>
              (b.numericScore ?? -1).compareTo(a.numericScore ?? -1),
        );
      case _ScoreSortMode.creditDesc:
        out.sort(
          (ScoreRecord a, ScoreRecord b) =>
              b.numericCredit.compareTo(a.numericCredit),
        );
      case _ScoreSortMode.gpaDesc:
        out.sort(
          (ScoreRecord a, ScoreRecord b) =>
              (b.numericGpa ?? -1).compareTo(a.numericGpa ?? -1),
        );
    }
    return out;
  }

  void _showCourseDetailSheet(ScoreRecord r) {
    final PrismPalette p = PrismPalette.of(context);
    final _ScoreBadgeVisual badge = _ScoreBadgeVisual.of(r, p);
    unawaited(
      showPrismSheet<void>(
        context: context,
        title: r.courseName,
        builder: (BuildContext ctx) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    PrismStatusChip(
                      label: r.term.isEmpty ? '本学期' : r.term,
                      backgroundColor: p.surfaceBlock,
                      foregroundColor: p.textSecondary,
                    ),
                    if (r.category.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 8),
                      Flexible(
                        child: PrismStatusChip(
                          label: r.category,
                          backgroundColor: p.accentContainer,
                          foregroundColor: p.onAccentContainer,
                        ),
                      ),
                    ],
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: ShapeDecoration(
                        color: badge.bg,
                        shape: PrismShape.rounded(PrismRadius.sm),
                      ),
                      child: Text(
                        r.score.isEmpty ? '--' : r.score,
                        style: PrismTypography.metric(20, color: badge.fg),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                PrismBlock(
                  child: Column(
                    children: <Widget>[
                      _DetailKvRow(
                        label: '课程代码',
                        value: r.courseCode.isEmpty ? '--' : r.courseCode,
                      ),
                      Divider(height: 16, color: p.divider),
                      _DetailKvRow(
                        label: '学分 / 绩点',
                        value:
                            '${r.credit.isEmpty ? '--' : r.credit} 学分 · 绩点 ${r.gradePoint.isEmpty ? '--' : r.gradePoint}',
                      ),
                      Divider(height: 16, color: p.divider),
                      _DetailKvRow(
                        label: '平时成绩',
                        value: r.usualScore.isEmpty ? '教务未单列' : r.usualScore,
                      ),
                      Divider(height: 16, color: p.divider),
                      _DetailKvRow(
                        label: '期末成绩',
                        value: r.finalScore.isEmpty ? '教务未单列' : r.finalScore,
                      ),
                      Divider(height: 16, color: p.divider),
                      _DetailKvRow(
                        label: '修读状态',
                        value: r.passed ? '已通过' : '未通过（需关注补考/重修）',
                        valueColor: r.passed ? p.success : p.danger,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismPageScaffold(
      skinPage: PrismSkinPage.academic,
      appBar: AppBar(
        title: const Text('成绩查询'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(
              child: PrismStatusChip(
                label: 'GPA 模拟沙盒',
                icon: Icons.calculate_rounded,
                backgroundColor: p.accentContainer,
                foregroundColor: p.onAccentContainer,
                onTap: () => _pushGpaSimulator(context, widget.controller),
              ),
            ),
          ),
          IconButton(
            tooltip: '刷新成绩',
            onPressed: widget.controller.loading
                ? null
                : widget.controller.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, _) {
          final AcademicSnapshot? snap = widget.controller.snapshot;
          final List<String> terms = snap?.availableTerms ?? const <String>[];
          if (snap == null || terms.isEmpty) {
            return _AcademicEmptyScaffold(
              loading: widget.controller.loading,
              error: widget.controller.error ?? snap?.gradeSyncWarning,
              emptyHint: '下拉同步教务系统全部学期成绩',
              onRefresh: widget.controller.refresh,
            );
          }

          final String activeTerm =
              (_selectedTerm != null && terms.contains(_selectedTerm))
              ? _selectedTerm!
              : terms.first;
          final int activeIndex = math.max(0, terms.indexOf(activeTerm));

          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  PrismSpacing.pageHorizontal,
                  PrismSpacing.xs,
                  PrismSpacing.pageHorizontal,
                  PrismSpacing.cardGap,
                ),
                child: _LiveSyncPillRail(
                  items: terms,
                  labelBuilder: (String t) => t,
                  pageController: _pageCtrl,
                  activeIndex: activeIndex,
                  onSelect: (int idx) => _selectTerm(terms[idx], terms),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pageCtrl,
                  itemCount: terms.length,
                  onPageChanged: (int idx) {
                    if (idx >= 0 &&
                        idx < terms.length &&
                        _selectedTerm != terms[idx]) {
                      setState(() => _selectedTerm = terms[idx]);
                    }
                  },
                  itemBuilder: (BuildContext context, int pageIdx) {
                    final String term = terms[pageIdx];
                    final List<ScoreRecord> allTermRecords = snap.scoresForTerm(
                      term,
                    );
                    final TermAcademicStats? termStats = snap.statsForTerm(
                      term,
                    );
                    final _ScoreTierSummary tiers = _ScoreTierSummary.from(
                      allTermRecords,
                    );
                    final List<ScoreRecord> filtered = _applyFilterAndSort(
                      allTermRecords,
                    );
                    final bool hasFailed = allTermRecords.any(
                      (ScoreRecord r) => !r.passed,
                    );

                    return RefreshIndicator(
                      color: p.accent,
                      onRefresh: widget.controller.refresh,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(
                          PrismSpacing.pageHorizontal,
                          0,
                          PrismSpacing.pageHorizontal,
                          PrismSpacing.xxl,
                        ),
                        children: <Widget>[
                          if (widget.controller.newlyPublishedKeys.isNotEmpty) ...<Widget>[
                            _NewScoresAlertBanner(
                              newCount:
                                  widget.controller.newlyPublishedKeys.length,
                              gpaDelta: widget.controller.gpaDelta,
                              onMarkSeen: () => unawaited(
                                widget.controller.markNewScoresSeen(),
                              ),
                            ),
                            const SizedBox(height: PrismSpacing.cardGap),
                          ],
                          if (widget.controller.error != null ||
                              snap.gradeSyncWarning != null) ...<Widget>[
                            _GradeSyncWarningBanner(
                              message:
                                  snap.gradeSyncWarning ??
                                  widget.controller.error!,
                              loading: widget.controller.loading,
                              onRetry: widget.controller.refresh,
                            ),
                            const SizedBox(height: PrismSpacing.cardGap),
                          ],
                          // 1) 学期成绩概览 Bento 卡片
                          if (termStats != null) ...<Widget>[
                            _ScoresTermSummaryCard(
                              termStats: termStats,
                              courseCount: allTermRecords.length,
                              tiers: tiers,
                            ),
                            const SizedBox(height: PrismSpacing.cardGap),
                          ],
                          // 2) 搜索与快捷筛选排序栏
                          if (allTermRecords.isNotEmpty) ...<Widget>[
                            _ScoresSearchFilterBar(
                              controller: _searchCtrl,
                              query: _query,
                              filter: _filter,
                              sort: _sort,
                              hasFailed: hasFailed,
                              onQueryChanged: (String v) =>
                                  setState(() => _query = v),
                              onFilterChanged: (_ScoreFilterMode m) =>
                                  setState(() => _filter = m),
                              onSortChanged: (_ScoreSortMode s) =>
                                  setState(() => _sort = s),
                            ),
                            const SizedBox(height: PrismSpacing.cardGap),
                          ],
                          // 3) 课程成绩卡片列表
                          Padding(
                            padding: const EdgeInsets.only(
                              left: 4,
                              right: 4,
                              bottom: 8,
                            ),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    '$term 课程成绩',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PrismTypography.caption1.copyWith(
                                      color: p.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Text(
                                  filtered.length == allTermRecords.length
                                      ? '共 ${allTermRecords.length} 门'
                                      : '筛选 ${filtered.length} / ${allTermRecords.length} 门',
                                  style: PrismTypography.caption2.copyWith(
                                    color: p.textTertiary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (filtered.isEmpty)
                            PrismCard(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 22,
                                ),
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      if (PrismThemeSkin.of(context)
                                              .buildEmptyStateArt(
                                                context,
                                                PrismEmptyScene.noSearchResult,
                                              )
                                          case final Widget art) ...<Widget>[
                                        art,
                                        const SizedBox(height: 10),
                                      ],
                                      Text(
                                        allTermRecords.isEmpty
                                            ? (snap.gradeSyncWarning ??
                                                  '该学期暂无已发布成绩')
                                            : '没有符合当前搜索或筛选条件的课程',
                                        textAlign: TextAlign.center,
                                        style: PrismTypography.footnote
                                            .copyWith(color: p.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          else
                            for (int i = 0; i < filtered.length; i++) ...<Widget>[
                              if (i > 0) const SizedBox(height: 10),
                              _ScoreCourseCard(
                                record: filtered[i],
                                isNew: widget.controller.isNewScore(
                                  filtered[i],
                                ),
                                onTap: () =>
                                    _showCourseDetailSheet(filtered[i]),
                              ),
                            ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 与 `PageView` 帧级实时联动的横向学期胶囊栏：
///
/// - 手指刚拖动页面时，胶囊底色与文字即按连续页码进度平滑插值；
/// - 顶部横向滚动条同步实时计算相邻胶囊中心并平滑居中跟进，彻底解决长学期列表切页不跟手的问题。
class _LiveSyncPillRail extends StatefulWidget {
  const _LiveSyncPillRail({
    required this.items,
    required this.labelBuilder,
    required this.pageController,
    required this.activeIndex,
    required this.onSelect,
  });

  final List<String> items;
  final String Function(String item) labelBuilder;
  final PageController pageController;
  final int activeIndex;
  final ValueChanged<int> onSelect;

  @override
  State<_LiveSyncPillRail> createState() => _LiveSyncPillRailState();
}

class _LiveSyncPillRailState extends State<_LiveSyncPillRail> {
  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _rowKey = GlobalKey();
  List<GlobalKey> _itemKeys = <GlobalKey>[];

  @override
  void initState() {
    super.initState();
    _syncKeys();
    widget.pageController.addListener(_onPageScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToPagePosition(widget.activeIndex.toDouble(), animate: false);
    });
  }

  @override
  void didUpdateWidget(covariant _LiveSyncPillRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageController != widget.pageController) {
      oldWidget.pageController.removeListener(_onPageScroll);
      widget.pageController.addListener(_onPageScroll);
    }
    if (oldWidget.items.length != widget.items.length) {
      _syncKeys();
    }
    if (oldWidget.activeIndex != widget.activeIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final double? curPage = widget.pageController.hasClients
            ? widget.pageController.page
            : null;
        if (curPage == null || (curPage - widget.activeIndex).abs() < 0.05) {
          _scrollToPagePosition(widget.activeIndex.toDouble(), animate: true);
        }
      });
    }
  }

  void _syncKeys() {
    _itemKeys = List<GlobalKey>.generate(
      widget.items.length,
      (_) => GlobalKey(),
    );
  }

  @override
  void dispose() {
    widget.pageController.removeListener(_onPageScroll);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onPageScroll() {
    if (!mounted || !widget.pageController.hasClients) return;
    final double? page = widget.pageController.page;
    if (page == null) return;
    _scrollToPagePosition(page, animate: false);
  }

  double? _centerXOfItem(int index) {
    if (index < 0 || index >= _itemKeys.length) return null;
    final BuildContext? itemCtx = _itemKeys[index].currentContext;
    final BuildContext? rowCtx = _rowKey.currentContext;
    if (itemCtx == null || rowCtx == null) return null;
    final RenderObject? itemRo = itemCtx.findRenderObject();
    final RenderObject? rowRo = rowCtx.findRenderObject();
    if (itemRo is! RenderBox || rowRo is! RenderBox) return null;
    if (!itemRo.attached || !rowRo.attached) return null;
    final Offset topLeft = itemRo.localToGlobal(Offset.zero, ancestor: rowRo);
    return topLeft.dx + itemRo.size.width / 2;
  }

  void _scrollToPagePosition(double page, {required bool animate}) {
    if (!_scrollCtrl.hasClients || widget.items.isEmpty) return;
    final double maxExtent = _scrollCtrl.position.maxScrollExtent;
    if (maxExtent <= 0) return;

    final int maxIdx = widget.items.length - 1;
    final double clampedPage = page.clamp(0.0, maxIdx.toDouble());
    final int floorIdx = clampedPage.floor();
    final int ceilIdx = clampedPage.ceil();
    final double frac = clampedPage - floorIdx;

    final double? c1 = _centerXOfItem(floorIdx);
    final double? c2 = _centerXOfItem(ceilIdx);
    if (c1 == null) return;
    final double centerX = (c2 != null && ceilIdx != floorIdx)
        ? (lerpDouble(c1, c2, frac) ?? c1)
        : c1;

    final double viewport = _scrollCtrl.position.viewportDimension;
    final double target = (centerX - viewport / 2).clamp(0.0, maxExtent);
    if ((target - _scrollCtrl.offset).abs() < 0.5) return;

    if (animate) {
      _scrollCtrl.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scrollCtrl.jumpTo(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return AnimatedBuilder(
      animation: widget.pageController,
      builder: (BuildContext context, _) {
        final double page =
            widget.pageController.hasClients &&
                widget.pageController.page != null
            ? widget.pageController.page!
            : widget.activeIndex.toDouble();

        return PrismFadeEdgeScroll(
          controller: _scrollCtrl,
          child: Row(
            key: _rowKey,
            children: <Widget>[
              for (int i = 0; i < widget.items.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 8),
                Builder(
                  key: _itemKeys[i],
                  builder: (BuildContext context) {
                    final double proximity = (1.0 - (page - i).abs()).clamp(
                      0.0,
                      1.0,
                    );
                    final Color bg = Color.lerp(
                      p.surfaceCard,
                      p.accent,
                      proximity,
                    )!;
                    final Color fg = Color.lerp(
                      p.textSecondary,
                      p.onAccent,
                      proximity,
                    )!;
                    return PrismPressSurface(
                      radius: PrismRadius.full,
                      onTap: () => widget.onSelect(i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 7,
                        ),
                        decoration: ShapeDecoration(
                          color: bg,
                          shape: PrismShape.pill(
                            side: BorderSide(
                              color: Color.lerp(
                                p.hairline,
                                p.accent,
                                proximity,
                              )!,
                            ),
                          ),
                        ),
                        child: Text(
                          widget.labelBuilder(widget.items[i]),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTypography.caption1.copyWith(
                            color: fg,
                            fontWeight: proximity > 0.45
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _AcademicHeroCard extends StatelessWidget {
  const _AcademicHeroCard({
    required this.snap,
    required this.termStats,
    this.deltaBadge,
  });

  final AcademicSnapshot snap;
  final TermAcademicStats? termStats;
  final String? deltaBadge;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final bool isAll = termStats == null;
    final String gpaText = termStats?.gpa ?? snap.overallGpa;
    final String weightedText = termStats?.weightedAvg ?? snap.weightedAvg;
    final String courseText = (isAll && snap.showsPendingCourses)
        ? '待同步'
        : '${termStats?.courseCount ?? snap.courseCount} 门';
    final String passRate = termStats?.passRateText ?? snap.passRateText;
    final PrismThemeSkin skin = PrismThemeSkin.of(context);

    return PrismCard(
      radius: PrismRadius.heroCard,
      topMascot: skin.buildHeroCardMascot(context),
      cornerSticker: skin.buildCardSticker(
        context,
        PrismCardStickerSlot.academic,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      isAll ? '总绩点 (GPA)' : '${termStats!.term} 绩点',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      gpaText.isEmpty ? '--' : gpaText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTypography.metric(36, color: p.accent),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        PrismStatusChip(
                          label: '通过率 $passRate',
                          backgroundColor: p.successContainer,
                          foregroundColor: p.onSuccessContainer,
                        ),
                        if (deltaBadge != null)
                          PrismStatusChip(
                            label: deltaBadge!,
                            backgroundColor: deltaBadge!.contains('-')
                                ? p.warningContainer
                                : p.accentContainer,
                            foregroundColor: deltaBadge!.contains('-')
                                ? p.onWarningContainer
                                : p.onAccentContainer,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 4,
                child: Column(
                  children: <Widget>[
                    PrismBlock(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      radius: PrismRadius.md,
                      child: _CompactHeroStat(
                        label: '加权平均分',
                        value: weightedText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    PrismBlock(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      radius: PrismRadius.md,
                      child: _CompactHeroStat(
                        label: isAll ? '已修课程' : '当期课程',
                        value: courseText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: PrismSpacing.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Expanded(
                child: Text(
                  '培养计划学分进度 · 已获 ${snap.earnedCredits.isEmpty ? '--' : snap.earnedCredits} / 应修 ${snap.requiredCredits.isEmpty ? '--' : snap.requiredCredits}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.caption1.copyWith(
                    color: p.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${(snap.creditProgress * 100).toStringAsFixed(1)}%',
                style: PrismTypography.metric(13, color: p.accent),
              ),
            ],
          ),
          const SizedBox(height: 8),
          PrismWavyProgress(value: snap.creditProgress),
          const SizedBox(height: PrismSpacing.md),
          PrismBlock(
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _SmallMetric(
                    label: '算术平均分',
                    value: termStats?.arithmeticAvg ?? snap.arithmeticAvg,
                  ),
                ),
                Expanded(
                  child: _SmallMetric(
                    label: isAll ? '绩点学分' : '当期学分',
                    value: isAll ? snap.gradedCredits : termStats!.credits,
                  ),
                ),
                Expanded(
                  child: _SmallMetric(
                    label: isAll ? '待修学分' : '已通过',
                    value: isAll
                        ? snap.remainingCreditsText
                        : '${termStats!.passedCount}/${termStats!.courseCount}',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactHeroStat extends StatelessWidget {
  const _CompactHeroStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PrismTypography.caption2.copyWith(color: p.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          value.isEmpty ? '--' : value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PrismTypography.metric(18, color: p.textPrimary),
        ),
      ],
    );
  }
}

/// 各学期绩点柱状趋势卡（按时间正序排列，点击柱条即刻跳至对应学期页）。
class _SemesterGpaTrendCard extends StatelessWidget {
  const _SemesterGpaTrendCard({
    required this.termStats,
    required this.overallGpa,
    required this.activeScope,
    required this.onSelectTerm,
  });

  final List<TermAcademicStats> termStats;
  final String overallGpa;
  final String activeScope;
  final ValueChanged<String> onSelectTerm;

  String _shortTermLabel(String term) {
    final RegExpMatch? m = RegExp(r'^20(\d{2})-20(\d{2})-(\d+)$').firstMatch(term);
    if (m != null) {
      return '${m.group(1)}-${m.group(2)}·${m.group(3)}';
    }
    return term.length > 8 ? term.substring(term.length - 8) : term;
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final List<TermAcademicStats> chronological = termStats.reversed.toList(
      growable: false,
    );
    final List<double> values = chronological
        .map((TermAcademicStats t) => double.tryParse(t.gpa) ?? 0.0)
        .toList(growable: false);
    final double maxVal = math.max(
      4.0,
      values.fold<double>(0.0, (double a, double b) => math.max(a, b)),
    );
    final double? avgVal = double.tryParse(overallGpa);

    return PrismCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '各学期绩点趋势',
                  style: PrismTypography.headline.copyWith(
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (avgVal != null && avgVal > 0)
                PrismStatusChip(
                  label: '均线 ${avgVal.toStringAsFixed(2)}',
                  backgroundColor: p.surfaceBlock,
                  foregroundColor: p.textSecondary,
                ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 126,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints box) {
                const double barAreaHeight = 82.0;
                final double? avgRatio = (avgVal != null && avgVal > 0)
                    ? (avgVal / maxVal).clamp(0.0, 1.0)
                    : null;
                return Stack(
                  children: <Widget>[
                    if (avgRatio != null)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 22 + barAreaHeight * (1.0 - avgRatio),
                        child: IgnorePointer(
                          child: CustomPaint(
                            size: Size(box.maxWidth, 1),
                            painter: _DashedLinePainter(
                              color: p.accent.withValues(alpha: 0.35),
                            ),
                          ),
                        ),
                      ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        for (int i = 0; i < chronological.length; i++)
                          Expanded(
                            child: _TrendBarColumn(
                              term: chronological[i],
                              shortLabel: _shortTermLabel(
                                chronological[i].term,
                              ),
                              gpaValue: values[i],
                              maxVal: maxVal,
                              barAreaHeight: barAreaHeight,
                              selected: activeScope == chronological[i].term,
                              allMode: activeScope == 'all',
                              onTap: () => onSelectTerm(chronological[i].term),
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '点击任意学期柱条可快速切换查看当期学业概况',
            style: PrismTypography.caption2.copyWith(color: p.textTertiary),
          ),
        ],
      ),
    );
  }
}

class _TrendBarColumn extends StatelessWidget {
  const _TrendBarColumn({
    required this.term,
    required this.shortLabel,
    required this.gpaValue,
    required this.maxVal,
    required this.barAreaHeight,
    required this.selected,
    required this.allMode,
    required this.onTap,
  });

  final TermAcademicStats term;
  final String shortLabel;
  final double gpaValue;
  final double maxVal;
  final double barAreaHeight;
  final bool selected;
  final bool allMode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final double ratio = maxVal > 0 ? (gpaValue / maxVal).clamp(0.08, 1.0) : 0.1;
    final double barHeight = math.max(10.0, barAreaHeight * ratio);
    final Color barColor = selected
        ? p.accent
        : (allMode
              ? p.accent.withValues(alpha: 0.55)
              : p.accent.withValues(alpha: 0.26));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: <Widget>[
          Text(
            term.gpa.isEmpty ? '--' : term.gpa,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PrismTypography.metric(
              11,
              color: selected ? p.accent : p.textSecondary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          const SizedBox(height: 5),
          SizedBox(
            height: barAreaHeight,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedContainer(
                duration: PrismDurations.fast,
                curve: PrismCurves.snappy,
                width: selected ? 26 : 20,
                height: barHeight,
                decoration: ShapeDecoration(
                  color: barColor,
                  shape: PrismShape.rounded(PrismRadius.xs),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            shortLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              color: selected ? p.accent : p.textTertiary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1.1;
    const double dash = 5;
    const double gap = 4;
    double x = 0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(math.min(x + dash, size.width), 0),
        paint,
      );
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ScoreTierSummary {
  const _ScoreTierSummary({
    required this.excellent,
    required this.good,
    required this.medium,
    required this.pass,
    required this.failed,
    required this.total,
  });

  final int excellent;
  final int good;
  final int medium;
  final int pass;
  final int failed;
  final int total;

  static _ScoreTierSummary from(List<ScoreRecord> records) {
    int ex = 0;
    int gd = 0;
    int md = 0;
    int ps = 0;
    int fl = 0;
    for (final ScoreRecord r in records) {
      if (!r.passed) {
        fl++;
        continue;
      }
      final double? n = r.numericScore;
      if (n == null) {
        ps++;
      } else if (n >= 90) {
        ex++;
      } else if (n >= 80) {
        gd++;
      } else if (n >= 70) {
        md++;
      } else {
        ps++;
      }
    }
    return _ScoreTierSummary(
      excellent: ex,
      good: gd,
      medium: md,
      pass: ps,
      failed: fl,
      total: records.length,
    );
  }

  List<PrismProportionSegment> toSegments(PrismPalette p) =>
      <PrismProportionSegment>[
        PrismProportionSegment(value: excellent.toDouble(), color: p.accent),
        PrismProportionSegment(value: good.toDouble(), color: p.success),
        PrismProportionSegment(value: medium.toDouble(), color: p.info),
        PrismProportionSegment(value: pass.toDouble(), color: p.warning),
        PrismProportionSegment(value: failed.toDouble(), color: p.danger),
      ];
}

class _ScoreTierDistributionCard extends StatelessWidget {
  const _ScoreTierDistributionCard({
    required this.title,
    required this.summary,
  });

  final String title;
  final _ScoreTierSummary summary;

  String _pct(int count) => summary.total == 0
      ? '0%'
      : '${(count / summary.total * 100).round()}%';

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final List<({String label, int count, Color color})> items =
        <({String label, int count, Color color})>[
          (label: '90+ 优秀', count: summary.excellent, color: p.accent),
          (label: '80-89 良好', count: summary.good, color: p.success),
          (label: '70-79 中等', count: summary.medium, color: p.info),
          (label: '60-69 及格', count: summary.pass, color: p.warning),
          if (summary.failed > 0)
            (label: '未通过', count: summary.failed, color: p.danger),
        ];

    return PrismCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: PrismTypography.headline.copyWith(
                    color: p.textPrimary,
                  ),
                ),
              ),
              Text(
                '共 ${summary.total} 门',
                style: PrismTypography.caption1.copyWith(
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          PrismProportionBar(segments: summary.toSegments(p), height: 10),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final ({String label, int count, Color color}) item in items)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: ShapeDecoration(
                    color: p.surfaceBlock,
                    shape: PrismShape.rounded(PrismRadius.sm),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: item.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        item.label,
                        style: PrismTypography.caption2.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${item.count}门 (${_pct(item.count)})',
                        style: PrismTypography.caption2.copyWith(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TopCoursesHighlightCard extends StatelessWidget {
  const _TopCoursesHighlightCard({
    required this.title,
    required this.courses,
    required this.totalCount,
    required this.emptyHint,
    required this.onOpenAllScores,
  });

  final String title;
  final List<ScoreRecord> courses;
  final int totalCount;
  final String emptyHint;
  final VoidCallback onOpenAllScores;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  style: PrismTypography.headline.copyWith(
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (totalCount > 0)
                Text(
                  'Top ${courses.length}',
                  style: PrismTypography.caption2.copyWith(
                    color: p.textTertiary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (courses.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                emptyHint,
                style: PrismTypography.footnote.copyWith(
                  color: p.textSecondary,
                ),
              ),
            )
          else
            for (int i = 0; i < courses.length; i++) ...<Widget>[
              if (i > 0) Divider(height: 16, color: p.divider),
              Builder(
                builder: (BuildContext context) {
                  final ScoreRecord r = courses[i];
                  final _ScoreBadgeVisual badge = _ScoreBadgeVisual.of(r, p);
                  final String meta = <String>[
                    if (r.credit.isNotEmpty) '${r.credit} 学分',
                    if (r.gradePoint.isNotEmpty) '绩点 ${r.gradePoint}',
                    if (r.term.isNotEmpty) r.term,
                  ].join(' · ');
                  return Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              r.courseName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PrismTypography.subheadline.copyWith(
                                color: p.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (meta.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 2),
                              Text(
                                meta,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PrismTypography.caption2.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: ShapeDecoration(
                          color: badge.bg,
                          shape: PrismShape.rounded(PrismRadius.sm),
                        ),
                        child: Text(
                          r.score.isEmpty ? '--' : r.score,
                          style: PrismTypography.metric(15, color: badge.fg),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          const SizedBox(height: 14),
          FilledButton.tonalIcon(
            onPressed: onOpenAllScores,
            icon: const Icon(Icons.arrow_forward_rounded, size: 17),
            label: const Text(
              '查看全部学期成绩明细',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _ScoresTermSummaryCard extends StatelessWidget {
  const _ScoresTermSummaryCard({
    required this.termStats,
    required this.courseCount,
    required this.tiers,
  });

  final TermAcademicStats termStats;
  final int courseCount;
  final _ScoreTierSummary tiers;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final String summaryText = <String>[
      if (tiers.excellent > 0) '优秀 ${tiers.excellent} 门',
      if (tiers.good > 0) '良好 ${tiers.good} 门',
      '通过率 ${termStats.passRateText}',
    ].join(' · ');

    final PrismThemeSkin skin = PrismThemeSkin.of(context);
    return PrismCard(
      radius: PrismRadius.heroCard,
      cornerSticker: skin.buildCardSticker(
        context,
        PrismCardStickerSlot.academic,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: _BigMetric(
                  value: termStats.gpa,
                  label: '学期绩点',
                  highlight: true,
                ),
              ),
              Expanded(
                child: _BigMetric(
                  value: termStats.weightedAvg,
                  label: '加权均分',
                ),
              ),
              Expanded(
                child: _BigMetric(
                  value: termStats.credits,
                  label: '当期学分',
                ),
              ),
              Expanded(
                child: _BigMetric(
                  value: '$courseCount 门',
                  label: '课程数',
                ),
              ),
            ],
          ),
          if (tiers.total > 0) ...<Widget>[
            const SizedBox(height: 12),
            PrismProportionBar(segments: tiers.toSegments(p), height: 7),
            const SizedBox(height: 8),
            Text(
              summaryText,
              style: PrismTypography.caption2.copyWith(color: p.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScoresSearchFilterBar extends StatelessWidget {
  const _ScoresSearchFilterBar({
    required this.controller,
    required this.query,
    required this.filter,
    required this.sort,
    required this.hasFailed,
    required this.onQueryChanged,
    required this.onFilterChanged,
    required this.onSortChanged,
  });

  final TextEditingController controller;
  final String query;
  final _ScoreFilterMode filter;
  final _ScoreSortMode sort;
  final bool hasFailed;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<_ScoreFilterMode> onFilterChanged;
  final ValueChanged<_ScoreSortMode> onSortChanged;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          controller: controller,
          onChanged: onQueryChanged,
          textInputAction: TextInputAction.search,
          style: PrismTypography.footnote.copyWith(color: p.textPrimary),
          decoration: InputDecoration(
            hintText: '搜索课程名称、代码或类别',
            hintStyle: PrismTypography.footnote.copyWith(color: p.textTertiary),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 19,
              color: p.textSecondary,
            ),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: '清除搜索',
                    onPressed: () {
                      controller.clear();
                      onQueryChanged('');
                    },
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: p.textSecondary,
                    ),
                  ),
            isDense: true,
            filled: true,
            fillColor: p.surfaceCard,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 11,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(PrismRadius.full),
              borderSide: BorderSide(color: p.hairline),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(PrismRadius.full),
              borderSide: BorderSide(color: p.hairline),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(PrismRadius.full),
              borderSide: BorderSide(color: p.accent, width: 1.3),
            ),
          ),
        ),
        const SizedBox(height: 10),
        PrismFadeEdgeScroll(
          child: Row(
            children: <Widget>[
              _FilterChipPill(
                label: '全部',
                selected:
                    filter == _ScoreFilterMode.all &&
                    sort == _ScoreSortMode.original,
                onTap: () {
                  onFilterChanged(_ScoreFilterMode.all);
                  onSortChanged(_ScoreSortMode.original);
                },
              ),
              const SizedBox(width: 8),
              _FilterChipPill(
                label: '90+ 优秀',
                selected: filter == _ScoreFilterMode.excellent,
                onTap: () => onFilterChanged(
                  filter == _ScoreFilterMode.excellent
                      ? _ScoreFilterMode.all
                      : _ScoreFilterMode.excellent,
                ),
              ),
              if (hasFailed) ...<Widget>[
                const SizedBox(width: 8),
                _FilterChipPill(
                  label: '未通过',
                  selected: filter == _ScoreFilterMode.failed,
                  danger: true,
                  onTap: () => onFilterChanged(
                    filter == _ScoreFilterMode.failed
                        ? _ScoreFilterMode.all
                        : _ScoreFilterMode.failed,
                  ),
                ),
              ],
              const SizedBox(width: 8),
              _FilterChipPill(
                label: '按成绩',
                selected: sort == _ScoreSortMode.scoreDesc,
                onTap: () => onSortChanged(
                  sort == _ScoreSortMode.scoreDesc
                      ? _ScoreSortMode.original
                      : _ScoreSortMode.scoreDesc,
                ),
              ),
              const SizedBox(width: 8),
              _FilterChipPill(
                label: '按学分',
                selected: sort == _ScoreSortMode.creditDesc,
                onTap: () => onSortChanged(
                  sort == _ScoreSortMode.creditDesc
                      ? _ScoreSortMode.original
                      : _ScoreSortMode.creditDesc,
                ),
              ),
              const SizedBox(width: 8),
              _FilterChipPill(
                label: '按绩点',
                selected: sort == _ScoreSortMode.gpaDesc,
                onTap: () => onSortChanged(
                  sort == _ScoreSortMode.gpaDesc
                      ? _ScoreSortMode.original
                      : _ScoreSortMode.gpaDesc,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.danger = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final Color bg = selected
        ? (danger ? p.dangerContainer : p.accent)
        : p.surfaceCard;
    final Color fg = selected
        ? (danger ? p.onDangerContainer : p.onAccent)
        : (danger ? p.danger : p.textSecondary);
    return PrismStatusChip(
      label: label,
      backgroundColor: bg,
      foregroundColor: fg,
      onTap: onTap,
    );
  }
}

class _ScoreCourseCard extends StatelessWidget {
  const _ScoreCourseCard({
    required this.record,
    required this.onTap,
    this.isNew = false,
  });

  final ScoreRecord record;
  final VoidCallback onTap;
  final bool isNew;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final _ScoreBadgeVisual badge = _ScoreBadgeVisual.of(record, p);
    final String breakdown = <String>[
      if (record.usualScore.isNotEmpty) '平时 ${record.usualScore}',
      if (record.finalScore.isNotEmpty) '期末 ${record.finalScore}',
      if (record.gradePoint.isNotEmpty) '绩点 ${record.gradePoint}',
    ].join(' · ');

    return PrismCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      radius: PrismRadius.listGroup,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        record.courseName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTypography.subheadline.copyWith(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (isNew) ...<Widget>[
                      const SizedBox(width: 6),
                      PrismStatusChip(
                        label: 'NEW',
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: <Widget>[
                    if (record.credit.isNotEmpty)
                      _MiniCourseTag(
                        label: '${record.credit} 学分',
                        bg: p.surfaceBlock,
                        fg: p.textSecondary,
                      ),
                    if (record.category.isNotEmpty)
                      _MiniCourseTag(
                        label: record.category,
                        bg: p.accentContainer.withValues(alpha: 0.6),
                        fg: p.onAccentContainer,
                      ),
                    if (!record.passed)
                      _MiniCourseTag(
                        label: '未通过',
                        bg: p.dangerContainer,
                        fg: p.onDangerContainer,
                      ),
                  ],
                ),
                if (breakdown.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    breakdown,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PrismTypography.caption2.copyWith(
                      color: p.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            constraints: const BoxConstraints(minWidth: 54),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: ShapeDecoration(
              color: badge.bg,
              shape: PrismShape.rounded(PrismRadius.md),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  record.score.isEmpty ? '--' : record.score,
                  textAlign: TextAlign.center,
                  style: PrismTypography.metric(18, color: badge.fg),
                ),
                Text(
                  badge.tierLabel,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: badge.fg.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniCourseTag extends StatelessWidget {
  const _MiniCourseTag({
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: ShapeDecoration(
        color: bg,
        shape: PrismShape.rounded(PrismRadius.xs),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

class _ScoreBadgeVisual {
  const _ScoreBadgeVisual({
    required this.bg,
    required this.fg,
    required this.tierLabel,
  });

  final Color bg;
  final Color fg;
  final String tierLabel;

  static _ScoreBadgeVisual of(ScoreRecord r, PrismPalette p) {
    final String rawScore = r.score.trim();
    final bool isChineseTier =
        rawScore == '优秀' ||
        rawScore == '良好' ||
        rawScore == '中等' ||
        rawScore == '及格' ||
        rawScore == '不及格' ||
        rawScore == '通过' ||
        rawScore == '合格' ||
        rawScore == '不合格';
    if (!r.passed) {
      return _ScoreBadgeVisual(
        bg: p.dangerContainer,
        fg: p.onDangerContainer,
        tierLabel: isChineseTier ? '未通过' : '预警',
      );
    }
    final double? n = r.numericScore;
    if (n != null && n >= 90) {
      return _ScoreBadgeVisual(
        bg: p.accentContainer,
        fg: p.onAccentContainer,
        tierLabel: isChineseTier ? '等级制' : '优秀',
      );
    }
    if (n != null && n >= 80) {
      return _ScoreBadgeVisual(
        bg: p.successContainer,
        fg: p.onSuccessContainer,
        tierLabel: isChineseTier ? '等级制' : '良好',
      );
    }
    if (n != null && n >= 70) {
      return _ScoreBadgeVisual(
        bg: p.infoContainer,
        fg: p.onInfoContainer,
        tierLabel: isChineseTier ? '等级制' : '中等',
      );
    }
    return _ScoreBadgeVisual(
      bg: p.surfaceBlock,
      fg: p.textPrimary,
      tierLabel: isChineseTier ? '等级制' : '通过',
    );
  }
}

class _DetailKvRow extends StatelessWidget {
  const _DetailKvRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Text(
          label,
          style: PrismTypography.footnote.copyWith(color: p.textSecondary),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: PrismTypography.footnote.copyWith(
              color: valueColor ?? p.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _AcademicEmptyScaffold extends StatelessWidget {
  const _AcademicEmptyScaffold({
    required this.loading,
    required this.error,
    required this.emptyHint,
    required this.onRefresh,
  });

  final bool loading;
  final String? error;
  final String emptyHint;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return RefreshIndicator(
      color: p.accent,
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          PrismSpacing.pageHorizontal,
          PrismSpacing.xs,
          PrismSpacing.pageHorizontal,
          PrismSpacing.xxl,
        ),
        children: <Widget>[
          if (error != null) ...<Widget>[
            _GradeSyncWarningBanner(
              message: error!,
              loading: loading,
              onRetry: onRefresh,
            ),
            const SizedBox(height: PrismSpacing.cardGap),
          ],
          PrismCard(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: loading
                    ? const CircularProgressIndicator()
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (PrismThemeSkin.of(context).buildEmptyStateArt(
                                context,
                                PrismEmptyScene.noSearchResult,
                              )
                              case final Widget art) ...<Widget>[
                            art,
                            const SizedBox(height: 10),
                          ],
                          Text(
                            emptyHint,
                            textAlign: TextAlign.center,
                            style: PrismTypography.footnote.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GradeSyncWarningBanner extends StatelessWidget {
  const _GradeSyncWarningBanner({
    required this.message,
    required this.loading,
    required this.onRetry,
  });

  final String message;
  final bool loading;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismCard(
      color: p.warningContainer,
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            message,
            style: PrismTypography.footnote.copyWith(
              color: p.onWarningContainer,
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: PrismStatusChip(
              label: loading ? '正在同步…' : '重试同步成绩',
              backgroundColor: p.accent,
              foregroundColor: p.onAccent,
              onTap: loading ? null : onRetry,
            ),
          ),
        ],
      ),
    );
  }
}

class _BigMetric extends StatelessWidget {
  const _BigMetric({
    required this.value,
    required this.label,
    this.highlight = false,
  });

  final String value;
  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          value.isEmpty ? '--' : value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PrismTypography.metric(
            20,
            color: highlight ? p.accent : p.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PrismTypography.caption2.copyWith(color: p.textSecondary),
        ),
      ],
    );
  }
}

class _SmallMetric extends StatelessWidget {
  const _SmallMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PrismTypography.caption2.copyWith(color: p.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          value.isEmpty ? '--' : value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PrismTypography.metric(16, color: p.textPrimary),
        ),
      ],
    );
  }
}

List<ScoreRecord> _pickTopCourses(List<ScoreRecord> records, {int limit = 4}) {
  final List<ScoreRecord> list = List<ScoreRecord>.of(records);
  list.sort((ScoreRecord a, ScoreRecord b) {
    final int scoreCmp = (b.numericScore ?? -1).compareTo(a.numericScore ?? -1);
    if (scoreCmp != 0) return scoreCmp;
    final int gpCmp = (b.numericGpa ?? -1).compareTo(a.numericGpa ?? -1);
    if (gpCmp != 0) return gpCmp;
    return b.numericCredit.compareTo(a.numericCredit);
  });
  return list.take(limit).toList(growable: false);
}

String? _computeTermGpaDelta(List<TermAcademicStats> termStats, String scope) {
  if (scope == 'all' || termStats.length < 2) return null;
  final int idx = termStats.indexWhere(
    (TermAcademicStats t) => t.term == scope,
  );
  // termStats 按最新学期降序，下一位即“上一学期”
  if (idx < 0 || idx + 1 >= termStats.length) return null;
  final double? cur = double.tryParse(termStats[idx].gpa);
  final double? prev = double.tryParse(termStats[idx + 1].gpa);
  if (cur == null || prev == null) return null;
  final double diff = cur - prev;
  if (diff.abs() < 0.005) return '较上期持平';
  final String sign = diff > 0 ? '+' : '';
  return '较上期 $sign${diff.toStringAsFixed(2)}';
}

void _pushGpaSimulator(BuildContext context, AcademicController controller) {
  if (GoRouter.maybeOf(context) != null) {
    unawaited(context.push('/apps/gpa-simulator'));
    return;
  }
  unawaited(
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => GpaSimulatorPage(controller: controller),
      ),
    ),
  );
}

class _NewScoresAlertBanner extends StatelessWidget {
  const _NewScoresAlertBanner({
    required this.newCount,
    required this.gpaDelta,
    required this.onMarkSeen,
  });

  final int newCount;
  final double? gpaDelta;
  final VoidCallback onMarkSeen;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final bool isDrop = gpaDelta != null && gpaDelta! <= -0.005;
    final bool isGain = gpaDelta != null && gpaDelta! >= 0.005;
    final Color bg = isGain
        ? p.successContainer
        : (isDrop ? p.warningContainer : p.accentContainer);
    final Color fg = isGain
        ? p.onSuccessContainer
        : (isDrop ? p.onWarningContainer : p.onAccentContainer);

    final String deltaSuffix;
    if (gpaDelta == null) {
      deltaSuffix = '';
    } else if (gpaDelta!.abs() < 0.005) {
      deltaSuffix = ' · GPA 持平';
    } else {
      final String sign = gpaDelta! > 0 ? '+' : '';
      deltaSuffix = ' · GPA 变化 $sign${gpaDelta!.toStringAsFixed(2)}';
    }

    return PrismCard(
      color: bg,
      elevated: false,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: <Widget>[
          Icon(Icons.auto_awesome_rounded, size: 20, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '本次新出 $newCount 门成绩$deltaSuffix',
              style: PrismTypography.footnote.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          PrismStatusChip(
            label: '全部标为已阅',
            backgroundColor: p.accent,
            foregroundColor: p.onAccent,
            onTap: onMarkSeen,
          ),
        ],
      ),
    );
  }
}

class _GpaSimulatorEntryCard extends StatelessWidget {
  const _GpaSimulatorEntryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      radius: PrismRadius.listGroup,
      onTap: onTap,
      child: Row(
        children: <Widget>[
          PrismIconTile(
            icon: Icons.calculate_rounded,
            tint: p.accent,
            size: 38,
            iconSize: 20,
            radius: PrismRadius.sm,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'GPA 模拟沙盒',
                  style: PrismTypography.subheadline.copyWith(
                    color: p.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '安工程 5.0 / 标准 4.0 制换算 · 虚拟加课与目标绩点反推',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.caption2.copyWith(
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded, size: 20, color: p.textTertiary),
        ],
      ),
    );
  }
}
