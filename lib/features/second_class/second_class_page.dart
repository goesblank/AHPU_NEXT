import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/auth/auth_exceptions.dart';
import '../../core/design/prism.dart';
import 'second_class_controller.dart';
import 'second_class_detail_page.dart';
import 'second_class_models.dart';
import 'second_class_widgets.dart';

/// 安徽工程大学第二课堂（`2ndc`）全原生主页面。
///
/// 完整对齐原项目全部功能模块：
/// 1. 学分总览：累计学时/已获项目/组织清单、重算学分、三宫格（二课成绩单/审批中心/预警详情）、
///    学年与毕业双预警卡片（含缺口一键寻课与自定义标准）、五育筛选、可折叠系统通知与学期明细；
/// 2. 活动广场：5 官方榜单（最新/可报名/正在报名/最热/关注）、官方课程分类弹窗、全校搜索、
///    五育筛选、隐藏已结束、分页加载更多与单条活动加入课表日程；
/// 3. 我的活动：个人/团队切换、状态筛选、课表日程总开关与一键直达完整详情页。
class SecondClassPage extends StatefulWidget {
  const SecondClassPage({super.key, required this.controller});

  final SecondClassController controller;

  @override
  State<SecondClassPage> createState() => _SecondClassPageState();
}

class _SecondClassPageState extends State<SecondClassPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  final TextEditingController _searchCtrl = TextEditingController();

  FiveEduCategory? _selectedCat;
  String? _selectedTerm;
  bool _noticesExpanded = false;

  SecondClassChannel _channel = SecondClassChannel.latest;
  String _topicValue = '';
  String _topicLabel = '';
  FiveEduCategory? _squareCatFilter;
  bool _hideEndedSquare = false;

  bool _myTeam = false;
  SecondClassActivityStatus? _myStatusFilter;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(_onTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.controller.overview == null) {
        unawaited(widget.controller.refreshOverview());
      }
      unawaited(widget.controller.loadTopics());
    });
  }

  void _onTabChanged() {
    if (_tabs.indexIsChanging) return;
    if (_tabs.index == 1 && widget.controller.squareActivities.isEmpty) {
      unawaited(_reloadSquare());
    } else if (_tabs.index == 2 && widget.controller.myActivities.isEmpty) {
      unawaited(widget.controller.loadMyActivities(isTeam: _myTeam));
    }
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reloadSquare() {
    return widget.controller.loadSquare(
      channel: _channel,
      keyword: _searchCtrl.text,
      topicValue: _topicValue,
    );
  }

  void _jumpToFindGapCategory(FiveEduCategory cat) {
    setState(() {
      _squareCatFilter = cat;
      _hideEndedSquare = true;
      _channel = SecondClassChannel.eligible;
      _topicValue = '';
      _topicLabel = '';
      _searchCtrl.clear();
    });
    _tabs.animateTo(1);
    unawaited(_reloadSquare());
  }

  void _openDetail(SecondClassActivity activity) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SecondClassDetailPage(
          controller: widget.controller,
          activity: activity,
        ),
      ),
    );
  }

  void _openWeb({String? hashRoute}) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SecondClassWebPage(postLoginHashRoute: hashRoute),
      ),
    );
  }

  void _openTranscript() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            _SecondClassTranscriptPage(controller: widget.controller),
      ),
    );
  }

  void _openApprovals() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            _SecondClassApprovalPage(controller: widget.controller),
      ),
    );
  }

  void _openWarningDetail() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext detailCtx) => _SecondClassWarningDetailPage(
          controller: widget.controller,
          onEditConfig: _showWarningConfigSheet,
          onTapGap: (FiveEduCategory cat) {
            Navigator.of(detailCtx).pop();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _jumpToFindGapCategory(cat);
            });
          },
        ),
      ),
    );
  }

  Future<void> _recount() async {
    try {
      await widget.controller.recountScore();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已触发学分重算并刷新最新成绩单')),
      );
    } on CampusException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('学分重算失败，请稍后重试')));
      }
    }
  }

  Future<void> _togglePin(SecondClassActivity act) async {
    final bool added = await widget.controller.togglePinToTimetable(act);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            added
                ? (act.isLongTerm
                      ? '已加入课表（长期活动仅显示在表头圆点，不占正课格）'
                      : '已加入课表日程')
                : '已从课表移出',
          ),
        ),
      );
  }

  void _showOrgsSheet(List<SecondClassOrg> orgs) {
    showPrismSheet<void>(
      context: context,
      title: '已加入组织（${orgs.length}）',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        return ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          itemCount: orgs.length,
          separatorBuilder: (_, _) => Divider(height: 12, color: p.divider),
          itemBuilder: (_, int i) {
            final SecondClassOrg org = orgs[i];
            return Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        org.name,
                        style: PrismTypography.subheadline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                      if (org.category.isNotEmpty)
                        Text(
                          org.category,
                          style: PrismTypography.caption1.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                if (org.isManager)
                  PrismStatusChip(
                    label: '管理员',
                    backgroundColor: p.accentContainer,
                    foregroundColor: p.onAccentContainer,
                  ),
              ],
            );
          },
        );
      },
    );
  }

  void _showTopicPicker() {
    final List<SecondClassTopic> topics = widget.controller.topics;
    showPrismSheet<void>(
      context: context,
      title: '按课程内容分类筛选',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              PrismStatusChip(
                label: '全部分类',
                backgroundColor: _topicValue.isEmpty
                    ? p.accent
                    : p.surfaceBlock,
                foregroundColor: _topicValue.isEmpty
                    ? p.onAccent
                    : p.textPrimary,
                onTap: () {
                  Navigator.of(ctx).pop();
                  setState(() {
                    _topicValue = '';
                    _topicLabel = '';
                  });
                  unawaited(_reloadSquare());
                },
              ),
              ...topics.map((SecondClassTopic t) {
                final bool sel = _topicValue == t.value;
                return PrismStatusChip(
                  label: t.label,
                  backgroundColor: sel ? p.accent : p.surfaceBlock,
                  foregroundColor: sel ? p.onAccent : p.textPrimary,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    setState(() {
                      _topicValue = t.value;
                      _topicLabel = t.label;
                      _searchCtrl.clear();
                    });
                    unawaited(_reloadSquare());
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }

  void _showWarningConfigSheet() {
    final SecondClassWarningConfig cur = widget.controller.warningConfig;

    showPrismSheet<void>(
      context: context,
      title: '自定义预警标准',
      builder: (BuildContext ctx) {
        return PrismDisposableScope<
          ({
            TextEditingController total,
            TextEditingController term,
            Map<FiveEduCategory, TextEditingController> cats,
          })
        >(
          create: () => (
            total: TextEditingController(
              text: formatSecondClassHours(cur.totalTarget),
            ),
            term: TextEditingController(
              text: formatSecondClassHours(cur.termTarget),
            ),
            cats: <FiveEduCategory, TextEditingController>{
              for (final FiveEduCategory c in FiveEduCategory.values)
                c: TextEditingController(
                  text: formatSecondClassHours(cur.categoryTargets[c] ?? 0),
                ),
            },
          ),
          onDispose: (ctrls) {
            ctrls.total.dispose();
            ctrls.term.dispose();
            for (final TextEditingController c in ctrls.cats.values) {
              c.dispose();
            }
          },
          builder: (BuildContext ctx, ctrls) {
            final PrismPalette p = PrismPalette.of(ctx);
            return StatefulBuilder(
              builder: (BuildContext ctx, StateSetter setSheetState) {
                final double totalVal =
                    double.tryParse(ctrls.total.text.trim()) ?? cur.totalTarget;
                double catSum = 0;
                for (final FiveEduCategory c in FiveEduCategory.values) {
                  catSum +=
                      double.tryParse(ctrls.cats[c]!.text.trim()) ??
                      (cur.categoryTargets[c] ?? 0);
                }
                final bool aligned = (catSum - totalVal).abs() < 0.01;

                Widget labeledField({
                  required String label,
                  required TextEditingController controller,
                  Color? dotColor,
                }) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          if (dotColor != null) ...<Widget>[
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: dotColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PrismTypography.caption1.copyWith(
                                color: p.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: controller,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setSheetState(() {}),
                        style: PrismTypography.metric(
                          15,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          suffixText: '学时',
                          suffixStyle: PrismTypography.caption1.copyWith(
                            color: p.textTertiary,
                          ),
                        ),
                      ),
                    ],
                  );
                }

                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      PrismBlock(
                        color: aligned ? p.accentContainer : p.warningContainer,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        radius: PrismRadius.sm,
                        child: Row(
                          children: <Widget>[
                            Icon(
                              aligned
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.info_outline_rounded,
                              size: 16,
                              color: aligned
                                  ? p.onAccentContainer
                                  : p.onWarningContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                aligned
                                    ? '五育分项合计 ${formatSecondClassHours(catSum)} 学时，与毕业总目标一致'
                                    : '五育分项合计 ${formatSecondClassHours(catSum)} 学时（毕业总目标 ${formatSecondClassHours(totalVal)} 学时）',
                                style: PrismTypography.caption1.copyWith(
                                  color: aligned
                                      ? p.onAccentContainer
                                      : p.onWarningContainer,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '毕业与学年目标',
                        style: PrismTypography.subheadline.copyWith(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: labeledField(
                              label: '毕业总学时标准',
                              controller: ctrls.total,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: labeledField(
                              label: '每学年学时标准',
                              controller: ctrls.term,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '五育分项最低标准',
                        style: PrismTypography.subheadline.copyWith(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      LayoutBuilder(
                        builder: (BuildContext context, BoxConstraints cons) {
                          final double itemWidth = (cons.maxWidth - 12) / 2;
                          return Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: FiveEduCategory.values.map((
                              FiveEduCategory c,
                            ) {
                              return SizedBox(
                                width: itemWidth,
                                child: labeledField(
                                  label: c.label,
                                  controller: ctrls.cats[c]!,
                                  dotColor: c.color,
                                ),
                              );
                            }).toList(growable: false),
                          );
                        },
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                Navigator.of(ctx).pop();
                                unawaited(
                                  widget.controller.updateWarningConfig(
                                    const SecondClassWarningConfig(),
                                  ),
                                );
                              },
                              child: const Text(
                                '恢复学校默认',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: () {
                                double parseNonNeg(
                                  String raw,
                                  double fallback,
                                ) {
                                  final double? v = double.tryParse(raw.trim());
                                  if (v == null || !v.isFinite || v < 0) {
                                    return fallback;
                                  }
                                  return v;
                                }

                                final double total = parseNonNeg(
                                  ctrls.total.text,
                                  cur.totalTarget,
                                );
                                final double term = parseNonNeg(
                                  ctrls.term.text,
                                  cur.termTarget,
                                );
                                final Map<FiveEduCategory, double> cats =
                                    <FiveEduCategory, double>{
                                      for (final FiveEduCategory c
                                          in FiveEduCategory.values)
                                        c: parseNonNeg(
                                          ctrls.cats[c]!.text,
                                          cur.categoryTargets[c] ?? 0,
                                        ),
                                    };
                                Navigator.of(ctx).pop();
                                unawaited(
                                  widget.controller.updateWarningConfig(
                                    SecondClassWarningConfig(
                                      totalTarget: total,
                                      termTarget: term,
                                      categoryTargets: cats,
                                    ),
                                  ),
                                );
                              },
                              child: const Text(
                                '保存标准',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _openNoticeDetail(SecondClassNotice notice) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _SecondClassNoticeDetailPage(
          controller: widget.controller,
          notice: notice,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismPageScaffold(
      skinPage: PrismSkinPage.secondClass,
      appBar: AppBar(
        title: const Text('第二课堂'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新当前页',
            onPressed: () {
              if (_tabs.index == 0) {
                unawaited(widget.controller.refreshOverview());
              } else if (_tabs.index == 1) {
                unawaited(_reloadSquare());
              } else {
                unawaited(widget.controller.loadMyActivities(isTeam: _myTeam));
              }
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: PrismStatusChip(
                label: '网页版',
                icon: Icons.language_rounded,
                backgroundColor: p.surfaceBlock,
                foregroundColor: p.textPrimary,
                onTap: () => _openWeb(),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SecondClassPillTabBar(
              controller: _tabs,
              labels: const <String>['学分总览', '活动广场', '我的活动'],
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (BuildContext context, _) {
                return TabBarView(
                  controller: _tabs,
                  children: <Widget>[
                    _buildOverviewTab(p),
                    _buildSquareTab(p),
                    _buildMineTab(p),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(
    PrismPalette p,
    String err,
    VoidCallback onRetry,
  ) {
    final bool needWebAuth =
        err.contains('验证码') || err.contains('网页') || err.contains('认证');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PrismCard(
        color: p.dangerContainer,
        elevated: false,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                err,
                style: PrismTypography.footnote.copyWith(
                  color: p.onDangerContainer,
                ),
              ),
            ),
            if (needWebAuth)
              TextButton(
                onPressed: () => context.push('/settings/portal?web=1'),
                child: const Text('网页补签'),
              ),
            TextButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }

  Widget _buildOverviewTab(PrismPalette p) {
    final SecondClassOverview? ov = widget.controller.overview;
    final SecondClassWarningConfig cfg = widget.controller.warningConfig;
    final Map<FiveEduCategory, double> byCat =
        ov?.hoursByCategory ??
        <FiveEduCategory, double>{
          for (final FiveEduCategory c in FiveEduCategory.values) c: 0.0,
        };
    final List<String> terms = ov?.terms ?? const <String>[];
    final String? activeTerm =
        _selectedTerm != null && terms.contains(_selectedTerm)
        ? _selectedTerm
        : null;
    final List<SecondClassCreditItem> filtered = (ov?.items ?? const [])
        .where(
          (SecondClassCreditItem e) =>
              (_selectedCat == null || e.category == _selectedCat) &&
              (activeTerm == null || e.term == activeTerm),
        )
        .toList(growable: false);
    final bool hasWarn = ov != null && ov.hasWarning(cfg);

    return RefreshIndicator(
      color: p.accent,
      onRefresh: widget.controller.refreshOverview,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: <Widget>[
          if (widget.controller.loadingOverview) ...<Widget>[
            LinearProgressIndicator(minHeight: 2, color: p.accent),
            const SizedBox(height: 10),
          ],
          if (widget.controller.overviewError != null)
            _buildErrorBanner(
              p,
              widget.controller.overviewError!,
              widget.controller.refreshOverview,
            ),

          // 1. 学分与毕业进度核心 Bento 卡（整合累计学时 / 项目与组织 / 毕业与学年进度 / 缺口找活动）
          SecondClassHeroDashboardCard(
            overview: ov,
            config: cfg,
            recounting: widget.controller.recounting,
            onRecount: _recount,
            onTapOrgs: (ov?.profile.orgs.isNotEmpty ?? false)
                ? () => _showOrgsSheet(ov!.profile.orgs)
                : null,
            onTapWarningDetail: _openWarningDetail,
            onEditConfig: _showWarningConfigSheet,
            onTapGapCategory: _jumpToFindGapCategory,
          ),
          const SizedBox(height: 12),

          // 2. 紧凑三栏快捷工具条（二课成绩单 / 审批中心 / 预警详情）
          SecondClassUtilityStrip(
            pendingApprovals: ov?.pendingApprovals ?? 0,
            hasWarning: hasWarn,
            onOpenTranscript: _openTranscript,
            onOpenApprovals: _openApprovals,
            onOpenWarningDetail: _openWarningDetail,
          ),
          const SizedBox(height: 12),

          // 3. 交互式五育分项卡（点选筛选明细）
          SecondClassFiveEduCard(
            hoursByCategory: byCat,
            config: cfg,
            selectedCategory: _selectedCat,
            onSelectCategory: (FiveEduCategory? c) =>
                setState(() => _selectedCat = c),
          ),

          // 4. 紧凑单行系统通知条
          if (ov != null && ov.notices.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            SecondClassNoticeStrip(
              notices: ov.notices,
              expanded: _noticesExpanded,
              onToggle: () =>
                  setState(() => _noticesExpanded = !_noticesExpanded),
              onOpenNotice: _openNoticeDetail,
            ),
          ],

          // 5. 学时明细统一分组卡片（带学期筛选）
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Text(
                '学时明细（${filtered.length}）',
                style: PrismTypography.headline.copyWith(color: p.textPrimary),
              ),
              const Spacer(),
              if (terms.isNotEmpty)
                GestureDetector(
                  onTap: () {
                    showPrismSheet<void>(
                      context: context,
                      title: '按学期筛选明细',
                      builder: (BuildContext ctx) => ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        children: <Widget>[
                          PrismListGroup(
                            children: <Widget>[
                              PrismListTile(
                                title: '全部学期',
                                showChevron: false,
                                trailing: activeTerm == null
                                    ? const Icon(Icons.check_rounded, size: 18)
                                    : null,
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  setState(() => _selectedTerm = null);
                                },
                              ),
                              ...terms.map(
                                (String t) => PrismListTile(
                                  title: t,
                                  showChevron: false,
                                  trailing: activeTerm == t
                                      ? const Icon(
                                          Icons.check_rounded,
                                          size: 18,
                                        )
                                      : null,
                                  onTap: () {
                                    Navigator.of(ctx).pop();
                                    setState(() => _selectedTerm = t);
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                  child: PrismStatusChip(
                    label: activeTerm ?? '全部学期 ▾',
                    backgroundColor: p.surfaceCard,
                    foregroundColor: p.accent,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (filtered.isEmpty)
            PrismCard(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 22),
                  child: Text(
                    ov == null ? '下拉刷新同步第二课堂学分明细' : '当前筛选条件下暂无学时明细',
                    style: PrismTypography.footnote.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                ),
              ),
            )
          else
            SecondClassCreditLedgerCard(items: filtered),
        ],
      ),
    );
  }

  Widget _buildSquareTab(PrismPalette p) {
    final List<SecondClassActivity> all = widget.controller.squareActivities;
    final List<SecondClassActivity> list = all
        .where((SecondClassActivity a) {
          if (_squareCatFilter != null && a.category != _squareCatFilter) {
            return false;
          }
          if (_hideEndedSquare &&
              a.statusAt() == SecondClassActivityStatus.ended) {
            return false;
          }
          return true;
        })
        .toList(growable: false);

    return RefreshIndicator(
      color: p.accent,
      onRefresh: _reloadSquare,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: <Widget>[
          // 胶囊搜索框（集成官方分类筛选图标按钮）
          TextField(
            controller: _searchCtrl,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              setState(() {
                _topicValue = '';
                _topicLabel = '';
              });
              unawaited(_reloadSquare());
            },
            decoration: InputDecoration(
              hintText: _topicLabel.isNotEmpty
                  ? '当前分类：$_topicLabel（可输入搜索）'
                  : '搜索全校第二课堂活动',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (_searchCtrl.text.isNotEmpty)
                    IconButton(
                      tooltip: '清空搜索',
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {});
                        unawaited(_reloadSquare());
                      },
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  if (widget.controller.topics.isNotEmpty)
                    IconButton(
                      tooltip: '按课程分类筛选',
                      onPressed: _showTopicPicker,
                      icon: Icon(
                        Icons.tune_rounded,
                        size: 19,
                        color: _topicValue.isNotEmpty
                            ? p.accent
                            : p.textSecondary,
                      ),
                    )
                  else if (_searchCtrl.text.isEmpty)
                    IconButton(
                      tooltip: '搜索',
                      onPressed: () => unawaited(_reloadSquare()),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                    ),
                ],
              ),
              filled: true,
              fillColor: p.surfaceCard,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(PrismRadius.full),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 5 官方频道榜单（柔和右边缘渐隐，彻底消除生硬硬切）
          PrismFadeEdgeScroll(
            child: Row(
              children: <Widget>[
                ...SecondClassChannel.values.map((SecondClassChannel ch) {
                  final bool sel =
                      _topicValue.isEmpty &&
                      _searchCtrl.text.trim().isEmpty &&
                      _channel == ch;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: PrismStatusChip(
                      label: ch.label,
                      backgroundColor: sel ? p.accent : p.surfaceCard,
                      foregroundColor: sel ? p.onAccent : p.textPrimary,
                      onTap: () {
                        setState(() {
                          _channel = ch;
                          _topicValue = '';
                          _topicLabel = '';
                          _searchCtrl.clear();
                        });
                        unawaited(_reloadSquare());
                      },
                    ),
                  );
                }),
                if (_topicLabel.isNotEmpty)
                  PrismStatusChip(
                    label: '分类: $_topicLabel ×',
                    backgroundColor: p.accentContainer,
                    foregroundColor: p.onAccentContainer,
                    onTap: () {
                      setState(() {
                        _topicValue = '';
                        _topicLabel = '';
                      });
                      unawaited(_reloadSquare());
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // 紧凑单字五育快筛 + 仅看未结束切换
          PrismFadeEdgeScroll(
            child: Row(
              children: <Widget>[
                PrismStatusChip(
                  label: '全部',
                  backgroundColor: _squareCatFilter == null
                      ? p.accentContainer
                      : p.surfaceBlock,
                  foregroundColor: _squareCatFilter == null
                      ? p.onAccentContainer
                      : p.textSecondary,
                  onTap: () => setState(() => _squareCatFilter = null),
                ),
                const SizedBox(width: 6),
                ...FiveEduCategory.values.map((FiveEduCategory c) {
                  final bool sel = _squareCatFilter == c;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: PrismStatusChip(
                      label: c.shortLabel,
                      backgroundColor: sel
                          ? c.color.withValues(alpha: 0.2)
                          : p.surfaceBlock,
                      foregroundColor: sel ? c.color : p.textSecondary,
                      onTap: () => setState(() {
                        _squareCatFilter = sel ? null : c;
                      }),
                    ),
                  );
                }),
                PrismStatusChip(
                  label: _hideEndedSquare ? '✓ 仅看未结束' : '仅看未结束',
                  dotColor: _hideEndedSquare ? p.success : p.textTertiary,
                  backgroundColor: _hideEndedSquare
                      ? p.successContainer
                      : p.surfaceBlock,
                  foregroundColor: _hideEndedSquare
                      ? p.onSuccessContainer
                      : p.textSecondary,
                  onTap: () =>
                      setState(() => _hideEndedSquare = !_hideEndedSquare),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          if (widget.controller.isSquareSearchMode &&
              !widget.controller.loadingSquare) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
              child: Text(
                '搜索「${widget.controller.squareKeyword}」· 共 ${list.length} 条（已按最新时间排序，含活动名/主办班级）',
                style: PrismTypography.caption2.copyWith(
                  color: p.textSecondary,
                ),
              ),
            ),
          ],
          if (widget.controller.loadingSquare) ...<Widget>[
            LinearProgressIndicator(minHeight: 2, color: p.accent),
            const SizedBox(height: 10),
          ],
          if (widget.controller.squareError != null)
            _buildErrorBanner(p, widget.controller.squareError!, _reloadSquare),

          if (list.isEmpty && !widget.controller.loadingSquare)
            PrismCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 22),
                child: Column(
                  children: <Widget>[
                    Text(
                      all.isEmpty
                          ? (widget.controller.isSquareSearchMode
                                ? '未找到与「${widget.controller.squareKeyword}」相关的活动，可尝试缩短关键词（如班级简称）或前往「网页版」核对'
                                : (_channel == SecondClassChannel.eligible
                                      ? '当前暂无符合本账号报名条件的活动'
                                      : '当前榜单暂无活动，试试切换其他榜单或搜索关键词'))
                          : '当前五育/状态筛选下暂无匹配活动',
                      textAlign: TextAlign.center,
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: <Widget>[
                        if (widget.controller.isSquareSearchMode)
                          PrismStatusChip(
                            label: '清空搜索',
                            onTap: () {
                              _searchCtrl.clear();
                              setState(() {});
                              unawaited(_reloadSquare());
                            },
                          ),
                        if (_squareCatFilter != null)
                          PrismStatusChip(
                            label: '查看全部五育',
                            onTap: () =>
                                setState(() => _squareCatFilter = null),
                          ),
                        if (_channel == SecondClassChannel.eligible)
                          PrismStatusChip(
                            label: '查看全部正在报名',
                            backgroundColor: p.surfaceBlock,
                            foregroundColor: p.textPrimary,
                            onTap: () {
                              setState(() {
                                _channel = SecondClassChannel.enrolling;
                                _hideEndedSquare = false;
                              });
                              unawaited(_reloadSquare());
                            },
                          ),
                        if (_channel != SecondClassChannel.latest)
                          PrismStatusChip(
                            label: '切换最新活动',
                            backgroundColor: p.surfaceBlock,
                            foregroundColor: p.textPrimary,
                            onTap: () {
                              setState(() {
                                _channel = SecondClassChannel.latest;
                                _hideEndedSquare = false;
                              });
                              unawaited(_reloadSquare());
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          else ...<Widget>[
            ...list.map(
              (SecondClassActivity a) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SecondClassActivityCard(
                  activity: a,
                  pinned: widget.controller.isPinnedToTimetable(a.id),
                  onTap: () => _openDetail(a),
                  onTogglePin: () => _togglePin(a),
                ),
              ),
            ),
            if (widget.controller.hasMoreSquare)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size.fromHeight(44),
                  ),
                  onPressed: widget.controller.loadingMoreSquare
                      ? null
                      : widget.controller.loadMoreSquare,
                  child: Text(
                    widget.controller.loadingMoreSquare ? '正在加载更多…' : '加载更多活动',
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildMineTab(PrismPalette p) {
    final List<SecondClassActivity> allMine = widget.controller.myActivities;
    final Map<SecondClassActivityStatus, int> statusCounts =
        <SecondClassActivityStatus, int>{};
    for (final SecondClassActivity a in allMine) {
      final SecondClassActivityStatus st = a.statusAt();
      statusCounts[st] = (statusCounts[st] ?? 0) + 1;
    }
    final List<SecondClassActivity> list = allMine
        .where((SecondClassActivity a) {
          if (_myStatusFilter != null && a.statusAt() != _myStatusFilter) {
            return false;
          }
          return true;
        })
        .toList(growable: false);

    return RefreshIndicator(
      color: p.accent,
      onRefresh: () => widget.controller.loadMyActivities(isTeam: _myTeam),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        children: <Widget>[
          // 个人/团队分段控制（对齐 Prism Morphing 风格）
          PrismMorphingSegmentedControl<bool>(
            height: 38,
            selected: _myTeam,
            onChanged: (bool v) {
              setState(() => _myTeam = v);
              unawaited(widget.controller.loadMyActivities(isTeam: v));
            },
            items: const <PrismSegmentItem<bool>>[
              PrismSegmentItem<bool>(value: false, label: '个人活动'),
              PrismSegmentItem<bool>(value: true, label: '团队活动'),
            ],
          ),
          const SizedBox(height: 10),

          // 状态筛选胶囊（附实时数量 + 渐隐右边缘）
          PrismFadeEdgeScroll(
            child: Row(
              children: <Widget>[
                PrismStatusChip(
                  label: allMine.isEmpty ? '全部状态' : '全部 ${allMine.length}',
                  backgroundColor: _myStatusFilter == null
                      ? p.accent
                      : p.surfaceCard,
                  foregroundColor: _myStatusFilter == null
                      ? p.onAccent
                      : p.textPrimary,
                  onTap: () => setState(() => _myStatusFilter = null),
                ),
                const SizedBox(width: 6),
                ...SecondClassActivityStatus.values.map((
                  SecondClassActivityStatus st,
                ) {
                  final bool sel = _myStatusFilter == st;
                  final int count = statusCounts[st] ?? 0;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: PrismStatusChip(
                      label: count > 0 ? '${st.label} $count' : st.label,
                      backgroundColor: sel ? p.accent : p.surfaceCard,
                      foregroundColor: sel ? p.onAccent : p.textPrimary,
                      onTap: () =>
                          setState(() => _myStatusFilter = sel ? null : st),
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // 紧凑课表轻量联动条
          SecondClassMineSyncBanner(
            enabled: widget.controller.syncToTimetable,
            pinnedCount: widget.controller.pinnedEvents.length,
            onChanged: (bool v) =>
                unawaited(widget.controller.setSyncToTimetable(v)),
          ),
          const SizedBox(height: 10),

          if (widget.controller.loadingMine) ...<Widget>[
            LinearProgressIndicator(minHeight: 2, color: p.accent),
            const SizedBox(height: 10),
          ],
          if (widget.controller.mineError != null)
            _buildErrorBanner(
              p,
              widget.controller.mineError!,
              () => widget.controller.loadMyActivities(isTeam: _myTeam),
            ),
          if (list.isEmpty && !widget.controller.loadingMine)
            PrismCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 26),
                child: Column(
                  children: <Widget>[
                    Text(
                      allMine.isEmpty
                          ? '暂无报名记录，去活动广场逛逛吧'
                          : '当前状态筛选下暂无报名活动',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (allMine.isEmpty)
                      FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          shape: const StadiumBorder(),
                        ),
                        onPressed: () => _tabs.animateTo(1),
                        child: const Text('去活动广场'),
                      )
                    else
                      PrismStatusChip(
                        label: '查看全部活动',
                        backgroundColor: p.accentContainer,
                        foregroundColor: p.onAccentContainer,
                        onTap: () => setState(() => _myStatusFilter = null),
                      ),
                  ],
                ),
              ),
            )
          else ...<Widget>[
            ...list.map(
              (SecondClassActivity a) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SecondClassActivityCard(
                  activity: a,
                  pinned: widget.controller.isPinnedToTimetable(a.id),
                  isMineTab: true,
                  onTap: () => _openDetail(a),
                  onTogglePin: () => _togglePin(a),
                ),
              ),
            ),
            if (widget.controller.hasMoreMine)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size.fromHeight(44),
                  ),
                  onPressed: widget.controller.loadingMoreMine
                      ? null
                      : widget.controller.loadMoreMyActivities,
                  child: Text(
                    widget.controller.loadingMoreMine
                        ? '正在加载更多…'
                        : '加载更多报名记录',
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _MetricBlock extends StatelessWidget {
  const _MetricBlock({
    required this.value,
    required this.label,
  });

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(value, style: PrismTypography.metric(26, color: p.textPrimary)),
        const SizedBox(height: 2),
        Text(
          label,
          style: PrismTypography.caption1.copyWith(color: p.textSecondary),
        ),
      ],
    );
  }
}

/// 二课成绩单页（基础/发展学时拆分、五育分布与官方 PDF 一键导出）。
class _SecondClassTranscriptPage extends StatefulWidget {
  const _SecondClassTranscriptPage({required this.controller});

  final SecondClassController controller;

  @override
  State<_SecondClassTranscriptPage> createState() =>
      _SecondClassTranscriptPageState();
}

class _SecondClassTranscriptPageState
    extends State<_SecondClassTranscriptPage> {
  bool _exporting = false;

  Future<void> _exportPdf() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final File pdf = await widget.controller.downloadOfficialTranscriptPdf(
        email: widget.controller.overview?.profile.email ?? '',
      );
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(pdf.path, mimeType: 'application/pdf')],
          subject: '安徽工程大学第二课堂成绩单',
        ),
      );
    } on CampusException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('导出官方 PDF 成绩单失败，请稍后重试')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) {
        final SecondClassOverview? ov = widget.controller.overview;
        final Map<FiveEduCategory, double> byCat =
            ov?.hoursByCategory ?? const {};

        return PrismPageScaffold(
          skinPage: PrismSkinPage.secondClass,
          appBar: AppBar(
            title: const Text('第二课堂成绩单'),
            actions: <Widget>[
              TextButton.icon(
                onPressed: _exporting ? null : _exportPdf,
                icon: _exporting
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('导出 PDF'),
              ),
            ],
          ),
          body: ov == null
              ? const Center(child: Text('请先在学分总览页同步数据'))
              : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: <Widget>[
                PrismCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        ov.profile.name.isEmpty ? '我的第二课堂成绩单' : ov.profile.name,
                        style: PrismTypography.title3.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                      if (ov.profile.subtitle.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          ov.profile.subtitle,
                          style: PrismTypography.footnote.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _MetricBlock(
                              value: formatSecondClassHours(ov.totalHours),
                              label: '总学时',
                            ),
                          ),
                          Expanded(
                            child: _MetricBlock(
                              value: formatSecondClassHours(ov.totalBaseHours),
                              label: '基础学时',
                            ),
                          ),
                          Expanded(
                            child: _MetricBlock(
                              value: formatSecondClassHours(
                                ov.totalDevelopmentHours,
                              ),
                              label: '发展学时',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                PrismCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '五育分项汇总',
                        style: PrismTypography.headline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ...FiveEduCategory.values.map((FiveEduCategory c) {
                        final SecondClassCategoryBreakdown? bd =
                            ov.profile.categoryBreakdown[c.shortLabel];
                        final double total = bd?.totalHours ?? (byCat[c] ?? 0);
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            children: <Widget>[
                              Text(
                                c.label,
                                style: PrismTypography.subheadline.copyWith(
                                  color: c.color,
                                ),
                              ),
                              const Spacer(),
                              if (bd != null)
                                Text(
                                  '基础 ${formatSecondClassHours(bd.baseHours)} · 发展 ${formatSecondClassHours(bd.developmentHours)}  ',
                                  style: PrismTypography.caption1.copyWith(
                                    color: p.textSecondary,
                                  ),
                                ),
                              Text(
                                '${formatSecondClassHours(total)} 学时',
                                style: PrismTypography.headline.copyWith(
                                  color: p.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
        );
      },
    );
  }
}

/// 审批中心页（待办 / 已通过 / 未通过 + 同意/退回提交）。
class _SecondClassApprovalPage extends StatefulWidget {
  const _SecondClassApprovalPage({required this.controller});

  final SecondClassController controller;

  @override
  State<_SecondClassApprovalPage> createState() =>
      _SecondClassApprovalPageState();
}

class _SecondClassApprovalPageState extends State<_SecondClassApprovalPage> {
  int _spzt = 0;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(widget.controller.loadApprovals(spzt: _spzt));
    });
  }

  Future<void> _handleReview(SecondClassApproval item, int status) async {
    if (_submitting) return;
    final String? advice = await showDialog<String>(
      context: context,
      builder: (BuildContext ctx) =>
          PrismDisposableScope<TextEditingController>(
            create: () => TextEditingController(text: status == 1 ? '同意' : ''),
            onDispose: (TextEditingController c) => c.dispose(),
            builder: (BuildContext ctx, TextEditingController ctrl) =>
                AlertDialog(
                  title: Text(status == 1 ? '同意审批' : '退回审批'),
                  content: TextField(
                    controller: ctrl,
                    decoration: const InputDecoration(labelText: '审批意见'),
                  ),
                  actions: <Widget>[
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(ctrl.text),
                      child: const Text('确认提交'),
                    ),
                  ],
                ),
          ),
    );
    if (advice == null || !mounted) return;
    setState(() => _submitting = true);
    try {
      final String msg = await widget.controller.submitApproval(
        item: item,
        status: status,
        advice: advice,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      await widget.controller.loadApprovals(spzt: _spzt);
    } on CampusException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('提交审批失败，请稍后重试')));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismPageScaffold(
      skinPage: PrismSkinPage.secondClass,
      appBar: AppBar(title: const Text('审批中心')),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, _) {
          final List<SecondClassApproval> items = widget.controller.approvals;
          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: PrismSegmentedControl<int>(
                  height: 36,
                  selected: _spzt,
                  onChanged: (int v) {
                    setState(() => _spzt = v);
                    unawaited(widget.controller.loadApprovals(spzt: v));
                  },
                  items: const <PrismSegmentItem<int>>[
                    PrismSegmentItem<int>(value: 0, label: '待审批'),
                    PrismSegmentItem<int>(value: 1, label: '已通过'),
                    PrismSegmentItem<int>(value: 2, label: '未通过'),
                  ],
                ),
              ),
              Expanded(
                child: widget.controller.loadingApprovals
                    ? const Center(child: CircularProgressIndicator())
                    : items.isEmpty
                    ? Center(
                        child: Text(
                          '当前分类下暂无审批事项',
                          style: PrismTypography.footnote.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, int i) {
                          final SecondClassApproval a = items[i];
                          return PrismCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Text(
                                        a.title,
                                        style: PrismTypography.headline
                                            .copyWith(color: p.textPrimary),
                                      ),
                                    ),
                                    PrismStatusChip(
                                      label: a.statusLabel,
                                      backgroundColor: a.statusCode == 1
                                          ? p.successContainer
                                          : (a.statusCode == 2
                                                ? p.dangerContainer
                                                : p.warningContainer),
                                      foregroundColor: a.statusCode == 1
                                          ? p.onSuccessContainer
                                          : (a.statusCode == 2
                                                ? p.onDangerContainer
                                                : p.onWarningContainer),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  <String>[
                                    if (a.applicant.isNotEmpty) a.applicant,
                                    if (a.typeLabel.isNotEmpty) a.typeLabel,
                                    if (a.submitTime.isNotEmpty) a.submitTime,
                                  ].join(' · '),
                                  style: PrismTypography.caption1.copyWith(
                                    color: p.textSecondary,
                                  ),
                                ),
                                if (_spzt == 0) ...<Widget>[
                                  const SizedBox(height: 10),
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: OutlinedButton(
                                          onPressed: _submitting
                                              ? null
                                              : () => _handleReview(a, 2),
                                          child: const Text('退回'),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: FilledButton(
                                          onPressed: _submitting
                                              ? null
                                              : () => _handleReview(a, 1),
                                          child: const Text('同意'),
                                        ),
                                      ),
                                    ],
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

/// 预警详情独立页（学年预警 + 毕业预警 + 五育缺口明细与一键寻课）。
class _SecondClassWarningDetailPage extends StatelessWidget {
  const _SecondClassWarningDetailPage({
    required this.controller,
    required this.onEditConfig,
    required this.onTapGap,
  });

  final SecondClassController controller;
  final VoidCallback onEditConfig;
  final ValueChanged<FiveEduCategory> onTapGap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, _) {
        final SecondClassOverview? ov = controller.overview;
        final SecondClassWarningConfig cfg = controller.warningConfig;
        final Map<FiveEduCategory, double> byCat =
            ov?.hoursByCategory ?? const {};
        final Map<FiveEduCategory, double> gaps = ov?.gapsFor(cfg) ?? const {};

        return PrismPageScaffold(
          skinPage: PrismSkinPage.secondClass,
          appBar: AppBar(
            title: const Text('预警详情'),
            actions: <Widget>[
              TextButton(onPressed: onEditConfig, child: const Text('设置标准')),
            ],
          ),
          body: ov == null
              ? const Center(child: Text('请先同步学分总览数据'))
              : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: <Widget>[
                if (ov.stageWarnings.isNotEmpty) ...<Widget>[
                  PrismCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '官方阶段预警核算',
                          style: PrismTypography.headline.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ...ov.sortedStageWarnings.map((
                          SecondClassStageWarning w,
                        ) {
                          final double ratio = w.targetHours > 0
                              ? (w.totalHours / w.targetHours).clamp(0.0, 1.0)
                              : (w.qualified ? 1.0 : 0.0);
                          final double diff = w.targetHours - w.totalHours;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: PrismBlock(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: Text(
                                          w.displayTitle,
                                          style: PrismTypography.subheadline
                                              .copyWith(
                                                color: p.textPrimary,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      PrismStatusChip(
                                        label: w.qualified ? '已达标' : '预警',
                                        backgroundColor: w.qualified
                                            ? p.successContainer
                                            : p.dangerContainer,
                                        foregroundColor: w.qualified
                                            ? p.onSuccessContainer
                                            : p.onDangerContainer,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '已修 ${formatSecondClassHours(w.totalHours)} / ${formatSecondClassHours(w.targetHours)} 学时（基础 ${formatSecondClassHours(w.baseHours)} · 发展 ${formatSecondClassHours(w.devHours)}）',
                                    style: PrismTypography.caption1.copyWith(
                                      color: p.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: LinearProgressIndicator(
                                      minHeight: 5,
                                      value: ratio,
                                      backgroundColor: p.surfaceInset,
                                      color: w.qualified ? p.success : p.danger,
                                    ),
                                  ),
                                  if (!w.qualified && diff > 0) ...<Widget>[
                                    const SizedBox(height: 5),
                                    Text(
                                      '距该阶段要求还差 ${formatSecondClassHours(diff)} 学时',
                                      style: PrismTypography.caption2.copyWith(
                                        color: p.danger,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                PrismCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '五育分项达标核算',
                        style: PrismTypography.headline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ...FiveEduCategory.values.map((FiveEduCategory c) {
                        final double got = byCat[c] ?? 0;
                        final double target = cfg.categoryTargets[c] ?? 0;
                        final double? gap = gaps[c];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            children: <Widget>[
                              Text(
                                c.label,
                                style: PrismTypography.subheadline.copyWith(
                                  color: c.color,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${formatSecondClassHours(got)} / ${formatSecondClassHours(target)} 学时',
                                  style: PrismTypography.footnote.copyWith(
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              if (gap != null)
                                PrismStatusChip(
                                  label:
                                      '差 ${formatSecondClassHours(gap)} · 找活动 ›',
                                  backgroundColor: p.dangerContainer,
                                  foregroundColor: p.onDangerContainer,
                                  onTap: () => onTapGap(c),
                                )
                              else
                                PrismStatusChip(
                                  label: '已达标',
                                  backgroundColor: p.successContainer,
                                  foregroundColor: p.onSuccessContainer,
                                ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
        );
      },
    );
  }
}

/// 系统通知正文阅读页。
class _SecondClassNoticeDetailPage extends StatefulWidget {
  const _SecondClassNoticeDetailPage({
    required this.controller,
    required this.notice,
  });

  final SecondClassController controller;
  final SecondClassNotice notice;

  @override
  State<_SecondClassNoticeDetailPage> createState() =>
      _SecondClassNoticeDetailPageState();
}

class _SecondClassNoticeDetailPageState
    extends State<_SecondClassNoticeDetailPage> {
  String? _body;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final String text = await widget.controller.fetchNoticeContent(
        widget.notice,
      );
      if (!mounted) return;
      setState(() {
        _body = text.isEmpty ? '暂无详细正文' : text;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _body = '通知正文加载失败，请稍后重试';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismPageScaffold(
      skinPage: PrismSkinPage.secondClass,
      appBar: AppBar(title: const Text('系统通知')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: <Widget>[
          PrismCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  widget.notice.title,
                  style: PrismTypography.title3.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  <String>[
                    if (widget.notice.sender.isNotEmpty) widget.notice.sender,
                    if (widget.notice.time.isNotEmpty) widget.notice.time,
                  ].join(' · '),
                  style: PrismTypography.caption1.copyWith(
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                Divider(height: 1, color: p.divider),
                const SizedBox(height: 14),
                if (_loading)
                  const Center(child: CircularProgressIndicator())
                else
                  SelectableText(
                    _body ?? '',
                    style: PrismTypography.body.copyWith(
                      color: p.textPrimary,
                      height: 1.6,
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
