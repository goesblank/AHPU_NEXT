import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/auth/campus_services.dart';
import '../../core/design/prism.dart';
import 'second_class_controller.dart';
import 'second_class_models.dart';

enum _SecondClassTab { overview, square, mine }

/// 安徽工程大学全原生第二课堂（完整对齐原生功能 + Prism 视觉动效）。
class SecondClassPage extends StatefulWidget {
  const SecondClassPage({super.key, required this.controller});

  final SecondClassController controller;

  @override
  State<SecondClassPage> createState() => _SecondClassPageState();
}

class _SecondClassPageState extends State<SecondClassPage> {
  _SecondClassTab _tab = _SecondClassTab.overview;
  SecondClassChannel _channel = SecondClassChannel.latest;
  FiveEduCategory? _categoryFilter;
  String _selectedTopic = '';
  bool _mineTeamMode = false;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(widget.controller.refreshOverview());
      unawaited(widget.controller.loadTopics());
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _switchTab(_SecondClassTab next) {
    setState(() => _tab = next);
    if (next == _SecondClassTab.square &&
        widget.controller.squareActivities.isEmpty) {
      unawaited(widget.controller.loadSquare(channel: _channel));
    } else if (next == _SecondClassTab.mine &&
        widget.controller.myActivities.isEmpty) {
      unawaited(widget.controller.loadMyActivities(isTeam: _mineTeamMode));
    }
  }

  void _openOfficialWeb(Uri uri, {String title = '第二课堂 · 网页版'}) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _SecondClassWebPage(title: title, uri: uri),
      ),
    );
  }

  void _openActivityDetail(SecondClassActivity act) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _SecondClassDetailPage(
          controller: widget.controller,
          initial: act,
          onOpenWeb: _openOfficialWeb,
        ),
      ),
    );
  }

  void _openTranscriptPage(SecondClassOverview ov) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _SecondClassTranscriptPage(
          controller: widget.controller,
          overview: ov,
        ),
      ),
    );
  }

  void _openApprovalsPage() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _SecondClassApprovalsPage(
          controller: widget.controller,
        ),
      ),
    );
  }

  void _openWarningDetail(SecondClassOverview ov) {
    final SecondClassWarningReport report = ov.evaluateWarning(
      widget.controller.warningConfig,
    );
    showPrismSheet<void>(
      context: context,
      title: '学期与毕业预警详情',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              PrismBlock(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '${report.currentTermLabel}：${report.currentTermHours.toStringAsFixed(1)} / ${report.termTarget.toStringAsFixed(0)} 学时',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '毕业累计：${report.totalHours.toStringAsFixed(1)} / ${report.totalTarget.toStringAsFixed(0)} 学时（${(report.totalTarget <= 0 ? 100 : (report.totalHours / report.totalTarget * 100).clamp(0, 100)).toStringAsFixed(0)}%）',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      report.headline,
                      style: PrismTypography.footnote.copyWith(
                        color: report.isWarning ? p.danger : p.success,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (report.categoryGaps.isNotEmpty) ...<Widget>[
                const SizedBox(height: PrismSpacing.md),
                Text(
                  '五育分项缺口（点击直达找活动）',
                  style: PrismTypography.headline.copyWith(
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: report.categoryGaps.entries
                      .map((MapEntry<FiveEduCategory, double> e) {
                        return ActionChip(
                          label: Text(
                            '${e.key.label}差 ${e.value.toStringAsFixed(0)} 学时 · 找活动',
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            setState(() {
                              _tab = _SecondClassTab.square;
                              _channel = SecondClassChannel.eligible;
                              _selectedTopic = '';
                            });
                            unawaited(
                              widget.controller.loadSquare(
                                channel: SecondClassChannel.eligible,
                              ),
                            );
                          },
                        );
                      })
                      .toList(growable: false),
                ),
              ],
              if (ov.serverWarnings.isNotEmpty) ...<Widget>[
                const SizedBox(height: PrismSpacing.md),
                Text(
                  '官方系统预警消息',
                  style: PrismTypography.headline.copyWith(
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                for (final String w in ov.serverWarnings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '• $w',
                      style: PrismTypography.footnote.copyWith(
                        color: p.warning,
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: PrismSpacing.md),
              OutlinedButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _openWarningConfigSheet();
                },
                child: const Text('自定义毕业与学期预警标准'),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openOrgsSheet(SecondClassProfile profile) {
    showPrismSheet<void>(
      context: context,
      title: '我加入的组织（${profile.orgs.length}）',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        if (profile.orgs.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              '暂未同步到已加入的社团或组织',
              style: PrismTypography.footnote.copyWith(color: p.textSecondary),
            ),
          );
        }
        return ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          itemCount: profile.orgs.length,
          separatorBuilder: (_, _) => Divider(height: 12, color: p.divider),
          itemBuilder: (_, int i) {
            final SecondClassOrg org = profile.orgs[i];
            return Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        org.name,
                        style: PrismTypography.headline.copyWith(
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

  void _openNoticeDetail(SecondClassNotice notice) {
    showPrismSheet<void>(
      context: context,
      title: notice.title,
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        return FutureBuilder<String>(
          future: widget.controller.fetchNoticeContent(notice),
          builder: (BuildContext ctx, AsyncSnapshot<String> snap) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    <String>[
                      if (notice.sender.isNotEmpty) notice.sender,
                      if (notice.time.isNotEmpty) notice.time,
                    ].join(' · '),
                    style: PrismTypography.caption1.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: PrismSpacing.md),
                  if (snap.connectionState == ConnectionState.waiting)
                    const Center(child: CircularProgressIndicator())
                  else
                    SelectableText(
                      (snap.data ?? '').isEmpty ? '暂无更多正文内容' : snap.data!,
                      style: PrismTypography.body.copyWith(
                        color: p.textPrimary,
                        height: 1.55,
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _openWarningConfigSheet() {
    final SecondClassWarningConfig cur = widget.controller.warningConfig;
    final TextEditingController totalCtrl = TextEditingController(
      text: cur.totalTarget.toStringAsFixed(0),
    );
    final TextEditingController termCtrl = TextEditingController(
      text: cur.termTarget.toStringAsFixed(0),
    );
    final Map<FiveEduCategory, TextEditingController> catCtrls =
        <FiveEduCategory, TextEditingController>{
          for (final FiveEduCategory c in FiveEduCategory.values)
            c: TextEditingController(
              text: (cur.categoryTargets[c] ?? 0).toStringAsFixed(0),
            ),
        };
    showPrismSheet<void>(
      context: context,
      title: '自定义毕业与学期预警标准',
      builder: (BuildContext ctx) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextField(
                controller: totalCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '毕业总学时标准'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: termCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '本学年/学期建议学时'),
              ),
              const SizedBox(height: 8),
              for (final FiveEduCategory c in FiveEduCategory.values) ...<Widget>[
                TextField(
                  controller: catCtrls[c],
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: '${c.label}最低学时'),
                ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () {
                  final double total =
                      double.tryParse(totalCtrl.text.trim()) ?? cur.totalTarget;
                  final double term =
                      double.tryParse(termCtrl.text.trim()) ?? cur.termTarget;
                  final Map<FiveEduCategory, double> map =
                      <FiveEduCategory, double>{
                        for (final FiveEduCategory c in FiveEduCategory.values)
                          c: double.tryParse(catCtrls[c]!.text.trim()) ??
                              (cur.categoryTargets[c] ?? 0),
                      };
                  Navigator.of(ctx).pop();
                  unawaited(
                    widget.controller.updateWarningConfig(
                      SecondClassWarningConfig(
                        totalTarget: total,
                        termTarget: term,
                        categoryTargets: map,
                      ),
                    ),
                  );
                },
                child: const Text('保存预警标准'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('第二课堂'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新数据',
            onPressed: () {
              if (_tab == _SecondClassTab.overview) {
                unawaited(widget.controller.refreshOverview());
              } else if (_tab == _SecondClassTab.square) {
                unawaited(
                  widget.controller.loadSquare(
                    channel: _channel,
                    keyword: _searchCtrl.text,
                    topicValue: _selectedTopic,
                  ),
                );
              } else {
                unawaited(
                  widget.controller.loadMyActivities(isTeam: _mineTeamMode),
                );
              }
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
          TextButton(
            onPressed: () => _openOfficialWeb(
              Uri.parse('${SecondClassController.baseUrl}/login_ahpu.jsp'),
            ),
            child: const Text('网页版'),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              PrismSpacing.pageHorizontal,
              PrismSpacing.xs,
              PrismSpacing.pageHorizontal,
              PrismSpacing.sm,
            ),
            child: PrismSegmentedControl<_SecondClassTab>(
              selected: _tab,
              onChanged: _switchTab,
              items: const <PrismSegmentItem<_SecondClassTab>>[
                PrismSegmentItem<_SecondClassTab>(
                  value: _SecondClassTab.overview,
                  label: '学分总览',
                ),
                PrismSegmentItem<_SecondClassTab>(
                  value: _SecondClassTab.square,
                  label: '活动广场',
                ),
                PrismSegmentItem<_SecondClassTab>(
                  value: _SecondClassTab.mine,
                  label: '我的活动',
                ),
              ],
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (BuildContext context, _) {
                return switch (_tab) {
                  _SecondClassTab.overview => _buildOverviewTab(p),
                  _SecondClassTab.square => _buildSquareTab(p),
                  _SecondClassTab.mine => _buildMineTab(p),
                };
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewTab(PrismPalette p) {
    final SecondClassOverview? ov = widget.controller.overview;
    final SecondClassWarningReport? warn = ov?.evaluateWarning(
      widget.controller.warningConfig,
    );
    final Map<FiveEduCategory, double> catHours =
        ov?.byCategory ?? const <FiveEduCategory, double>{};
    final List<SecondClassCreditItem> filteredItems = ov == null
        ? const <SecondClassCreditItem>[]
        : (_categoryFilter == null
              ? ov.items
              : ov.items
                    .where((SecondClassCreditItem e) => e.category == _categoryFilter)
                    .toList(growable: false));

    return RefreshIndicator(
      color: p.accent,
      onRefresh: widget.controller.refreshOverview,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          PrismSpacing.pageHorizontal,
          0,
          PrismSpacing.pageHorizontal,
          PrismSpacing.xxl,
        ),
        children: <Widget>[
          if (widget.controller.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: PrismSpacing.sm),
              child: PrismCard(
                color: p.dangerContainer,
                elevated: false,
                child: Text(
                  widget.controller.error!,
                  style: PrismTypography.footnote.copyWith(
                    color: p.onDangerContainer,
                  ),
                ),
              ),
            ),

          // 1. 学分总览主卡
          PrismCard(
            radius: PrismRadius.heroCard,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '学分总览',
                        style: PrismTypography.headline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    if (widget.controller.loadingOverview)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      TextButton.icon(
                        onPressed: () async {
                          try {
                            await widget.controller.recountScore();
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已触发服务端重算学分并刷新')),
                            );
                          } catch (_) {}
                        },
                        icon: const Icon(Icons.sync_rounded, size: 16),
                        label: const Text('重算学分'),
                      ),
                  ],
                ),
                const SizedBox(height: PrismSpacing.xs),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _BigStat(
                        value: ov == null ? '--' : ov.totalHours.toStringAsFixed(0),
                        label: '累计学时',
                      ),
                    ),
                    Expanded(
                      child: _BigStat(
                        value: ov == null ? '--' : '${ov.items.length}',
                        label: '已获项目',
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: ov == null
                            ? null
                            : () => _openOrgsSheet(ov.profile),
                        child: _BigStat(
                          value: ov == null ? '--' : '${ov.profile.orgs.length}',
                          label: '加入组织 ›',
                          highlightLabel: true,
                        ),
                      ),
                    ),
                  ],
                ),
                if (ov != null && ov.profile.subtitle.isNotEmpty) ...<Widget>[
                  const SizedBox(height: PrismSpacing.sm),
                  Text(
                    ov.profile.subtitle,
                    style: PrismTypography.footnote.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: PrismSpacing.md),
                PrismProportionBar(
                  segments: FiveEduCategory.values
                      .map(
                        (FiveEduCategory c) => PrismProportionSegment(
                          value: catHours[c] ?? 0,
                          color: c.color,
                        ),
                      )
                      .toList(growable: false),
                ),
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.cardGap),

          // 2. 三项核心原生入口（二课成绩单 / 审批中心 / 预警详情）
          Row(
            children: <Widget>[
              Expanded(
                child: _QuickActionCard(
                  icon: Icons.description_outlined,
                  tint: p.accent,
                  label: '二课成绩单',
                  onTap: ov == null ? null : () => _openTranscriptPage(ov),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _QuickActionCard(
                  icon: Icons.fact_check_outlined,
                  tint: p.warning,
                  label: '审批中心',
                  badge: ov != null && ov.pendingApprovals > 0
                      ? '${ov.pendingApprovals}'
                      : null,
                  onTap: _openApprovalsPage,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _QuickActionCard(
                  icon: Icons.shield_outlined,
                  tint: warn?.isWarning == true ? p.danger : p.success,
                  label: '预警详情',
                  showDot: warn?.isWarning == true,
                  onTap: ov == null ? null : () => _openWarningDetail(ov),
                ),
              ),
            ],
          ),
          const SizedBox(height: PrismSpacing.cardGap),

          // 3. 学期与毕业预警卡
          if (warn != null && ov != null) ...<Widget>[
            PrismCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        warn.isWarning
                            ? Icons.warning_amber_rounded
                            : Icons.verified_rounded,
                        size: 20,
                        color: warn.isWarning ? p.danger : p.success,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '学期与毕业预警',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTypography.headline.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _openWarningConfigSheet,
                        child: const Text('设置标准'),
                      ),
                    ],
                  ),
                  PrismBlock(
                    onTap: () => _openWarningDetail(ov),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${warn.currentTermLabel}：${warn.currentTermHours.toStringAsFixed(1)} / ${warn.termTarget.toStringAsFixed(0)} 学时',
                            style: PrismTypography.footnote.copyWith(
                              color: p.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '详情 ›',
                          style: PrismTypography.caption1.copyWith(
                            color: p.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: PrismSpacing.sm),
                  Text(
                    '毕业累计 ${warn.totalHours.toStringAsFixed(0)} / ${warn.totalTarget.toStringAsFixed(0)} 学时',
                    style: PrismTypography.footnote.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: warn.totalTarget <= 0
                          ? 1
                          : (warn.totalHours / warn.totalTarget).clamp(0.0, 1.0),
                      minHeight: 7,
                      backgroundColor: p.surfaceBlock,
                      color: warn.isWarning ? p.danger : p.success,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    warn.headline,
                    style: PrismTypography.footnote.copyWith(
                      color: warn.isWarning ? p.danger : p.success,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (warn.categoryGaps.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: warn.categoryGaps.entries
                          .map((MapEntry<FiveEduCategory, double> e) {
                            return ActionChip(
                              label: Text(
                                '${e.key.label}差 ${e.value.toStringAsFixed(0)} 学时 · 找活动 ›',
                              ),
                              onPressed: () {
                                setState(() {
                                  _tab = _SecondClassTab.square;
                                  _channel = SecondClassChannel.eligible;
                                  _selectedTopic = '';
                                });
                                unawaited(
                                  widget.controller.loadSquare(
                                    channel: SecondClassChannel.eligible,
                                  ),
                                );
                              },
                            );
                          })
                          .toList(growable: false),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: PrismSpacing.cardGap),
          ],

          // 4. 五育分项可点选筛选卡
          PrismCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '五育分项（点选筛选明细）',
                        style: PrismTypography.headline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    if (_categoryFilter != null)
                      TextButton(
                        onPressed: () => setState(() => _categoryFilter = null),
                        child: const Text('全部'),
                      ),
                  ],
                ),
                const SizedBox(height: PrismSpacing.xs),
                for (final FiveEduCategory c in FiveEduCategory.values)
                  _CategoryProgressRow(
                    category: c,
                    earned: catHours[c] ?? 0,
                    target: widget.controller.warningConfig.categoryTargets[c] ?? 30,
                    selected: _categoryFilter == c,
                    onTap: () => setState(
                      () => _categoryFilter = _categoryFilter == c ? null : c,
                    ),
                  ),
              ],
            ),
          ),

          // 5. 系统通知卡
          if (ov != null && ov.notices.isNotEmpty) ...<Widget>[
            const SizedBox(height: PrismSpacing.cardGap),
            PrismListGroup(
              header: '系统通知',
              children: ov.notices
                  .take(5)
                  .map(
                    (SecondClassNotice n) => PrismListTile(
                      title: n.title,
                      subtitle: <String>[
                        if (n.sender.isNotEmpty) n.sender,
                        if (n.time.isNotEmpty) n.time,
                      ].join(' · '),
                      leadingIcon: Icons.notifications_none_rounded,
                      leadingTint: p.accent,
                      onTap: () => _openNoticeDetail(n),
                    ),
                  )
                  .toList(growable: false),
            ),
          ],

          // 6. 已获学时明细（受五育筛选控制）
          if (filteredItems.isNotEmpty) ...<Widget>[
            const SizedBox(height: PrismSpacing.cardGap),
            PrismCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _categoryFilter == null
                        ? '已获学时明细（${filteredItems.length}）'
                        : '${_categoryFilter!.label}已获明细（${filteredItems.length}）',
                    style: PrismTypography.headline.copyWith(
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: PrismSpacing.sm),
                  for (int i = 0; i < filteredItems.length; i++) ...<Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                filteredItems[i].title,
                                style: PrismTypography.body.copyWith(
                                  color: p.textPrimary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                <String>[
                                  if (filteredItems[i].categoryName.isNotEmpty)
                                    filteredItems[i].categoryName,
                                  if (filteredItems[i].term.isNotEmpty)
                                    filteredItems[i].term,
                                  if (filteredItems[i].tierName.isNotEmpty)
                                    filteredItems[i].tierName,
                                  if (filteredItems[i].date.isNotEmpty)
                                    filteredItems[i].date,
                                ].join(' · '),
                                style: PrismTypography.caption1.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '+${filteredItems[i].hours.toStringAsFixed(1)}',
                          style: PrismTypography.metric(16, color: p.accent),
                        ),
                      ],
                    ),
                    if (i < filteredItems.length - 1)
                      Divider(height: 16, color: p.divider),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSquareTab(PrismPalette p) {
    final List<SecondClassActivity> list = widget.controller.squareActivities;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: PrismSpacing.pageHorizontal,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (String v) {
                    setState(() => _selectedTopic = '');
                    unawaited(
                      widget.controller.loadSquare(
                        channel: _channel,
                        keyword: v,
                      ),
                    );
                  },
                  decoration: InputDecoration(
                    hintText: '搜索全校第二课堂活动…',
                    prefixIcon: const Icon(Icons.search_rounded),
                    filled: true,
                    fillColor: p.surfaceCard,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(PrismRadius.full),
                      borderSide: BorderSide(color: p.hairline),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(PrismRadius.full),
                      borderSide: BorderSide(color: p.hairline),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: PrismSpacing.pageHorizontal,
            ),
            children: SecondClassChannel.values.map((SecondClassChannel ch) {
              final bool sel =
                  _selectedTopic.isEmpty &&
                  _searchCtrl.text.trim().isEmpty &&
                  _channel == ch;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(ch.label),
                  selected: sel,
                  onSelected: (_) {
                    _searchCtrl.clear();
                    setState(() {
                      _channel = ch;
                      _selectedTopic = '';
                    });
                    unawaited(widget.controller.loadSquare(channel: ch));
                  },
                ),
              );
            }).toList(growable: false),
          ),
        ),
        if (widget.controller.topics.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          SizedBox(
            height: 32,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: PrismSpacing.pageHorizontal,
              ),
              children: widget.controller.topics.map((SecondClassTopic t) {
                final bool sel = _selectedTopic == t.value;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: Text(t.label, style: const TextStyle(fontSize: 12)),
                    selected: sel,
                    onSelected: (_) {
                      _searchCtrl.clear();
                      final String next = sel ? '' : t.value;
                      setState(() => _selectedTopic = next);
                      unawaited(
                        widget.controller.loadSquare(
                          channel: _channel,
                          topicValue: next,
                        ),
                      );
                    },
                  ),
                );
              }).toList(growable: false),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Expanded(
          child: widget.controller.loadingSquare && list.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : list.isEmpty
              ? Center(
                  child: Text(
                    widget.controller.error ?? '暂无匹配的第二课堂活动',
                    style: PrismTypography.footnote.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                )
              : RefreshIndicator(
                  color: p.accent,
                  onRefresh: () => widget.controller.loadSquare(
                    channel: _channel,
                    keyword: _searchCtrl.text,
                    topicValue: _selectedTopic,
                  ),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      PrismSpacing.pageHorizontal,
                      0,
                      PrismSpacing.pageHorizontal,
                      PrismSpacing.xxl,
                    ),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, int i) => _ActivityCard(
                      activity: list[i],
                      onTap: () => _openActivityDetail(list[i]),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildMineTab(PrismPalette p) {
    final List<SecondClassActivity> list = widget.controller.myActivities;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(
            PrismSpacing.pageHorizontal,
            0,
            PrismSpacing.pageHorizontal,
            8,
          ),
          child: PrismSegmentedControl<bool>(
            height: 36,
            selected: _mineTeamMode,
            onChanged: (bool isTeam) {
              setState(() => _mineTeamMode = isTeam);
              unawaited(widget.controller.loadMyActivities(isTeam: isTeam));
            },
            items: const <PrismSegmentItem<bool>>[
              PrismSegmentItem<bool>(value: false, label: '个人活动'),
              PrismSegmentItem<bool>(value: true, label: '团队活动'),
            ],
          ),
        ),
        Expanded(
          child: widget.controller.loadingMine && list.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  color: p.accent,
                  onRefresh: () =>
                      widget.controller.loadMyActivities(isTeam: _mineTeamMode),
                  child: list.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: <Widget>[
                            const SizedBox(height: 80),
                            Center(
                              child: Text(
                                widget.controller.error ?? '暂无已报名的活动',
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(
                            PrismSpacing.pageHorizontal,
                            0,
                            PrismSpacing.pageHorizontal,
                            PrismSpacing.xxl,
                          ),
                          itemCount: list.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, int i) => _ActivityCard(
                            activity: list[i],
                            onTap: () => _openActivityDetail(list[i]),
                          ),
                        ),
                ),
        ),
      ],
    );
  }
}

class _BigStat extends StatelessWidget {
  const _BigStat({
    required this.value,
    required this.label,
    this.highlightLabel = false,
  });

  final String value;
  final String label;
  final bool highlightLabel;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(value, style: PrismTypography.metric(28, color: p.textPrimary)),
        const SizedBox(height: 2),
        Text(
          label,
          style: PrismTypography.caption1.copyWith(
            color: highlightLabel ? p.accent : p.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({
    required this.icon,
    required this.tint,
    required this.label,
    this.badge,
    this.showDot = false,
    this.onTap,
  });

  final IconData icon;
  final Color tint;
  final String label;
  final String? badge;
  final bool showDot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      child: Column(
        children: <Widget>[
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Icon(icon, size: 22, color: tint),
              if (badge != null)
                Positioned(
                  right: -12,
                  top: -6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: p.danger,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      badge!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                )
              else if (showDot)
                Positioned(
                  right: -3,
                  top: -2,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: p.danger,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PrismTypography.caption1.copyWith(
              color: p.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryProgressRow extends StatelessWidget {
  const _CategoryProgressRow({
    required this.category,
    required this.earned,
    required this.target,
    required this.selected,
    required this.onTap,
  });

  final FiveEduCategory category;
  final double earned;
  final double target;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final double ratio = target <= 0 ? 1.0 : (earned / target).clamp(0.0, 1.0);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(PrismRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: selected
            ? BoxDecoration(
                color: category.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(PrismRadius.sm),
              )
            : null,
        child: Row(
          children: <Widget>[
            Container(
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: category.color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                category.shortLabel,
                style: TextStyle(
                  color: category.color,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 7,
                  backgroundColor: p.surfaceBlock,
                  color: category.color,
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 58,
              child: Text(
                '${earned.toStringAsFixed(0)}/${target.toStringAsFixed(0)}',
                textAlign: TextAlign.end,
                style: PrismTypography.caption1.copyWith(
                  color: earned >= target ? p.success : p.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.activity, required this.onTap});

  final SecondClassActivity activity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final FiveEduCategory? cat = activity.category;
    return PrismCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: <Widget>[
              if (activity.statusText.isNotEmpty)
                PrismStatusChip(label: activity.statusText),
              if (cat != null)
                PrismStatusChip(
                  label: cat.label,
                  backgroundColor: cat.color.withValues(alpha: 0.14),
                  foregroundColor: cat.color,
                ),
              if (activity.level.isNotEmpty)
                PrismStatusChip(label: activity.level),
              if (activity.hoursText.isNotEmpty)
                PrismStatusChip(
                  label: '${activity.hoursText} 学时',
                  backgroundColor: p.accentContainer,
                  foregroundColor: p.onAccentContainer,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            activity.title,
            style: PrismTypography.headline.copyWith(color: p.textPrimary),
          ),
          const SizedBox(height: 4),
          if (activity.organizer.isNotEmpty)
            Text(
              '主办：${activity.organizer}',
              style: PrismTypography.caption1.copyWith(color: p.textSecondary),
            ),
          if (activity.startTime.isNotEmpty)
            Text(
              '时间：${activity.startTime}',
              style: PrismTypography.caption1.copyWith(color: p.textSecondary),
            ),
          if (activity.location.isNotEmpty)
            Text(
              '地点：${activity.location}',
              style: PrismTypography.caption1.copyWith(color: p.textSecondary),
            ),
          if (activity.enrolledCount > 0 || activity.capacity > 0)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                activity.capacity > 0
                    ? '已报名 ${activity.enrolledCount} / ${activity.capacity} 人'
                    : '已报名 ${activity.enrolledCount} 人（不限人数）',
                style: PrismTypography.caption2.copyWith(color: p.textTertiary),
              ),
            ),
        ],
      ),
    );
  }
}

/// 活动详情页（支持多重学时认定、报名/退报、收藏、课程记录、课程评价、同步课表开关与免登网页版）。
class _SecondClassDetailPage extends StatefulWidget {
  const _SecondClassDetailPage({
    required this.controller,
    required this.initial,
    required this.onOpenWeb,
  });

  final SecondClassController controller;
  final SecondClassActivity initial;
  final void Function(Uri uri, {String title}) onOpenWeb;

  @override
  State<_SecondClassDetailPage> createState() => _SecondClassDetailPageState();
}

class _SecondClassDetailPageState extends State<_SecondClassDetailPage> {
  late SecondClassActivity _act;
  bool _loadingDetail = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _act = widget.initial;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadFullDetail());
  }

  Future<void> _loadFullDetail() async {
    try {
      final SecondClassActivity full = await widget.controller
          .fetchActivityDetail(_act);
      if (mounted) {
        setState(() {
          _act = full;
          _loadingDetail = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingDetail = false);
    }
  }

  Future<void> _toggleEnrol() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final String msg = _act.isEnrolled
          ? await widget.controller.cancelEnrol(_act.id)
          : await widget.controller.enrolActivity(_act.id);
      if (!mounted) return;
      setState(() => _act = _act.copyWith(isEnrolled: !_act.isEnrolled));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('操作未成功：$e')));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _toggleCollect() async {
    final bool next = !_act.collected;
    try {
      await widget.controller.toggleCollect(_act.id, collect: next);
      if (!mounted) return;
      setState(() => _act = _act.copyWith(collected: next));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(next ? '已收藏该活动' : '已取消收藏')),
      );
    } catch (_) {}
  }

  void _openRecordsSheet() {
    int recordTab = 0;
    showPrismSheet<void>(
      context: context,
      title: '课程记录',
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setSheetState) {
            final PrismPalette p = PrismPalette.of(ctx);
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  PrismSegmentedControl<int>(
                    height: 36,
                    selected: recordTab,
                    onChanged: (int v) => setSheetState(() => recordTab = v),
                    items: const <PrismSegmentItem<int>>[
                      PrismSegmentItem<int>(value: 0, label: '报名名单'),
                      PrismSegmentItem<int>(value: 1, label: '签到记录'),
                      PrismSegmentItem<int>(value: 2, label: '成绩公示'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 300,
                    child: FutureBuilder<List<SecondClassActivityRecord>>(
                      key: ValueKey<int>(recordTab),
                      future: widget.controller.fetchActivityRecords(
                        acid: _act.id,
                        orgCode: _act.orgCode,
                        tab: recordTab,
                      ),
                      builder: (
                        BuildContext ctx,
                        AsyncSnapshot<List<SecondClassActivityRecord>> snap,
                      ) {
                        if (snap.connectionState == ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        final List<SecondClassActivityRecord> list =
                            snap.data ?? const <SecondClassActivityRecord>[];
                        if (list.isEmpty) {
                          return Center(
                            child: Text(
                              '暂无相关记录',
                              style: PrismTypography.footnote.copyWith(
                                color: p.textSecondary,
                              ),
                            ),
                          );
                        }
                        return ListView.separated(
                          itemCount: list.length,
                          separatorBuilder: (_, _) =>
                              Divider(height: 12, color: p.divider),
                          itemBuilder: (_, int i) {
                            final SecondClassActivityRecord r = list[i];
                            return Row(
                              children: <Widget>[
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        r.title,
                                        style: PrismTypography.body.copyWith(
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      if (r.subtitle.isNotEmpty)
                                        Text(
                                          r.subtitle,
                                          style: PrismTypography.caption1
                                              .copyWith(color: p.textSecondary),
                                        ),
                                    ],
                                  ),
                                ),
                                if (r.badge.isNotEmpty)
                                  PrismStatusChip(label: r.badge),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _openEvaluationSheet() {
    int stars = 10;
    final TextEditingController contentCtrl = TextEditingController();
    final Set<String> chosenTags = <String>{};
    showPrismSheet<void>(
      context: context,
      title: '课程评价',
      builder: (BuildContext ctx) {
        return FutureBuilder<
          ({List<SecondClassEvaluation> items, List<SecondClassEvalTag> tags})
        >(
          future: widget.controller.fetchEvaluationsAndTags(_act.id),
          builder: (BuildContext ctx, snap) {
            final PrismPalette p = PrismPalette.of(ctx);
            final List<SecondClassEvaluation> items =
                snap.data?.items ?? const <SecondClassEvaluation>[];
            final List<SecondClassEvalTag> tags =
                snap.data?.tags ?? const <SecondClassEvalTag>[];
            return StatefulBuilder(
              builder: (BuildContext ctx, StateSetter setSheetState) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        '我的评分：$stars / 10 分',
                        style: PrismTypography.headline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                      Slider(
                        value: stars.toDouble(),
                        min: 2,
                        max: 10,
                        divisions: 8,
                        label: '$stars 分',
                        onChanged: (double v) =>
                            setSheetState(() => stars = v.round()),
                      ),
                      if (tags.isNotEmpty) ...<Widget>[
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: tags.map((SecondClassEvalTag t) {
                            final bool sel = chosenTags.contains(t.key);
                            return FilterChip(
                              label: Text(t.label),
                              selected: sel,
                              onSelected: (_) => setSheetState(() {
                                if (sel) {
                                  chosenTags.remove(t.key);
                                } else {
                                  chosenTags.add(t.key);
                                }
                              }),
                            );
                          }).toList(growable: false),
                        ),
                        const SizedBox(height: 10),
                      ],
                      TextField(
                        controller: contentCtrl,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: '课程评价内容',
                          hintText: '写下你的活动收获与建议…',
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () async {
                          try {
                            await widget.controller.submitEvaluation(
                              acid: _act.id,
                              star: stars,
                              content: contentCtrl.text.trim().isEmpty
                                  ? '活动很有收获'
                                  : contentCtrl.text.trim(),
                              tagKeys: chosenTags.toList(growable: false),
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('课程评价已提交')),
                            );
                          } catch (e) {
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('提交失败：$e')),
                            );
                          }
                        },
                        child: const Text('提交课程评价'),
                      ),
                      if (items.isNotEmpty) ...<Widget>[
                        const SizedBox(height: PrismSpacing.md),
                        Text(
                          '同学评价（${items.length}）',
                          style: PrismTypography.headline.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        for (final SecondClassEvaluation e in items.take(8))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: PrismBlock(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '${e.author.isEmpty ? '同学' : e.author} · ${e.star} 分',
                                    style: PrismTypography.caption1.copyWith(
                                      color: p.accent,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    e.content,
                                    style: PrismTypography.footnote.copyWith(
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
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

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final FiveEduCategory? cat = _act.category;
    return Scaffold(
      appBar: AppBar(
        title: const Text('活动详情'),
        actions: <Widget>[
          IconButton(
            tooltip: '课程记录',
            onPressed: _openRecordsSheet,
            icon: const Icon(Icons.list_alt_rounded),
          ),
          IconButton(
            tooltip: _act.collected ? '取消收藏' : '收藏活动',
            onPressed: _toggleCollect,
            icon: Icon(
              _act.collected
                  ? Icons.bookmark_rounded
                  : Icons.bookmark_border_rounded,
            ),
          ),
          TextButton(
            onPressed: () => widget.onOpenWeb(
              _act.officialWebDetailUri,
              title: '活动详情 · 网页版',
            ),
            child: const Text('网页版'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          PrismSpacing.pageHorizontal,
          PrismSpacing.xs,
          PrismSpacing.pageHorizontal,
          100,
        ),
        children: <Widget>[
          if (_loadingDetail)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          PrismCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    if (_act.statusText.isNotEmpty)
                      PrismStatusChip(label: _act.statusText),
                    if (cat != null)
                      PrismStatusChip(
                        label: cat.label,
                        backgroundColor: cat.color.withValues(alpha: 0.14),
                        foregroundColor: cat.color,
                      ),
                    if (_act.level.isNotEmpty)
                      PrismStatusChip(label: _act.level),
                    if (_act.creditTiers.length > 1)
                      PrismStatusChip(
                        label: '${_act.creditTiers.length} 档认定',
                        backgroundColor: p.successContainer,
                        foregroundColor: p.onSuccessContainer,
                      )
                    else if (_act.hoursText.isNotEmpty)
                      PrismStatusChip(
                        label: '${_act.hoursText} 学时',
                        backgroundColor: p.accentContainer,
                        foregroundColor: p.onAccentContainer,
                      ),
                  ],
                ),
                const SizedBox(height: PrismSpacing.sm),
                Text(
                  _act.title,
                  style: PrismTypography.title3.copyWith(color: p.textPrimary),
                ),
                if (_act.organizer.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    '主办单位：${_act.organizer}',
                    style: PrismTypography.footnote.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.cardGap),
          PrismCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '活动信息',
                  style: PrismTypography.headline.copyWith(
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: PrismSpacing.sm),
                if (_act.startTime.isNotEmpty)
                  _InfoRow(
                    '活动时间',
                    '${_act.startTime}${_act.endTime.isNotEmpty ? ' ~ ${_act.endTime}' : ''}',
                  ),
                if (_act.enrolStart.isNotEmpty)
                  _InfoRow(
                    '报名时间',
                    '${_act.enrolStart}${_act.enrolEnd.isNotEmpty ? ' ~ ${_act.enrolEnd}' : ''}',
                  ),
                if (_act.location.isNotEmpty) _InfoRow('活动地点', _act.location),
                if (_act.campus.isNotEmpty) _InfoRow('适用校区', _act.campus),
                if (_act.audience.isNotEmpty) _InfoRow('面向组织', _act.audience),
                if (_act.signType.isNotEmpty) _InfoRow('签到方式', _act.signType),
                if (_act.advisor.isNotEmpty) _InfoRow('指导老师', _act.advisor),
                _InfoRow(
                  '报名情况',
                  _act.capacity > 0
                      ? '已报名 ${_act.enrolledCount} / ${_act.capacity} 人'
                      : '已报名 ${_act.enrolledCount} 人（不限人数）',
                ),
                if (_act.enrolStatusText.isNotEmpty)
                  _InfoRow('我的状态', _act.enrolStatusText),
              ],
            ),
          ),
          if (_act.creditTiers.isNotEmpty) ...<Widget>[
            const SizedBox(height: PrismSpacing.cardGap),
            PrismCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '多重学时认定标准',
                    style: PrismTypography.headline.copyWith(
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final CreditTierInfo t in _act.creditTiers)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: PrismBlock(
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                '${t.roleLabel.isEmpty ? '参与认定' : t.roleLabel} · ${t.categoryLabel}',
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                            Text(
                              '${t.hoursText} 学时',
                              style: PrismTypography.headline.copyWith(
                                color: p.accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (_act.description.isNotEmpty) ...<Widget>[
            const SizedBox(height: PrismSpacing.cardGap),
            PrismCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '活动介绍',
                    style: PrismTypography.headline.copyWith(
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _act.description,
                    style: PrismTypography.body.copyWith(
                      color: p.textSecondary,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: PrismSpacing.cardGap),
          PrismCard(
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '二课活动同步课表日程',
                        style: PrismTypography.headline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        '默认关闭，开启后以轻量角标联动，不破坏原课表布局',
                        style: PrismTypography.caption1.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: widget.controller.syncToTimetable,
                  onChanged: (bool v) {
                    unawaited(widget.controller.setSyncToTimetable(v));
                    setState(() {});
                  },
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: _openEvaluationSheet,
                icon: const Icon(Icons.rate_review_outlined, size: 18),
                label: const Text('评价'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _submitting ? null : _toggleEnrol,
                  icon: Icon(
                    _act.isEnrolled
                        ? Icons.cancel_outlined
                        : Icons.check_circle_outline_rounded,
                    size: 18,
                  ),
                  label: Text(
                    _submitting
                        ? '提交中…'
                        : (_act.isEnrolled ? '取消报名' : '立即报名'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: PrismTypography.caption1.copyWith(color: p.textTertiary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: PrismTypography.footnote.copyWith(color: p.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

/// 第二课堂成绩单页（按学期汇总 + 一键生成并分享官方 PDF 成绩单）。
class _SecondClassTranscriptPage extends StatefulWidget {
  const _SecondClassTranscriptPage({
    required this.controller,
    required this.overview,
  });

  final SecondClassController controller;
  final SecondClassOverview overview;

  @override
  State<_SecondClassTranscriptPage> createState() =>
      _SecondClassTranscriptPageState();
}

class _SecondClassTranscriptPageState
    extends State<_SecondClassTranscriptPage> {
  bool _exportingPdf = false;

  Future<void> _exportOfficialPdf() async {
    if (_exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      final File pdf = await widget.controller.downloadOfficialTranscriptPdf();
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(pdf.path, mimeType: 'application/pdf')],
          subject: '安徽工程大学第二课堂官方成绩单',
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('导出官方成绩单失败：$e')));
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final Map<String, List<SecondClassCreditItem>> byTerm =
        widget.overview.itemsByTerm;
    return Scaffold(
      appBar: AppBar(
        title: const Text('二课成绩单'),
        actions: <Widget>[
          TextButton.icon(
            onPressed: _exportingPdf ? null : _exportOfficialPdf,
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
            label: Text(_exportingPdf ? '生成中…' : '导出 PDF'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          PrismSpacing.pageHorizontal,
          PrismSpacing.xs,
          PrismSpacing.pageHorizontal,
          PrismSpacing.xxl,
        ),
        children: <Widget>[
          PrismCard(
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '累计 ${widget.overview.totalHours.toStringAsFixed(1)} 学时 · ${widget.overview.items.length} 项',
                        style: PrismTypography.headline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                      if (widget.overview.profile.subtitle.isNotEmpty)
                        Text(
                          widget.overview.profile.subtitle,
                          style: PrismTypography.caption1.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: _exportingPdf ? null : _exportOfficialPdf,
                  icon: const Icon(Icons.ios_share_rounded, size: 16),
                  label: const Text('官方 PDF'),
                ),
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.cardGap),
          for (final MapEntry<String, List<SecondClassCreditItem>> entry
              in byTerm.entries) ...<Widget>[
            PrismCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          entry.key,
                          style: PrismTypography.headline.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        '${entry.value.fold<double>(0, (double s, SecondClassCreditItem e) => s + e.hours).toStringAsFixed(1)} 学时',
                        style: PrismTypography.caption1.copyWith(
                          color: p.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (int i = 0; i < entry.value.length; i++) ...<Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                entry.value[i].title,
                                style: PrismTypography.body.copyWith(
                                  color: p.textPrimary,
                                ),
                              ),
                              Text(
                                '${entry.value[i].categoryName} · ${entry.value[i].date}',
                                style: PrismTypography.caption2.copyWith(
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '+${entry.value[i].hours.toStringAsFixed(1)}',
                          style: PrismTypography.headline.copyWith(
                            color: p.accent,
                          ),
                        ),
                      ],
                    ),
                    if (i < entry.value.length - 1)
                      Divider(height: 14, color: p.divider),
                  ],
                ],
              ),
            ),
            const SizedBox(height: PrismSpacing.cardGap),
          ],
        ],
      ),
    );
  }
}

/// 二课审批中心（待办 / 已通过 / 未通过，支持原生同意/退回）。
class _SecondClassApprovalsPage extends StatefulWidget {
  const _SecondClassApprovalsPage({required this.controller});

  final SecondClassController controller;

  @override
  State<_SecondClassApprovalsPage> createState() =>
      _SecondClassApprovalsPageState();
}

class _SecondClassApprovalsPageState extends State<_SecondClassApprovalsPage> {
  int _spzt = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.controller.loadApprovals(spzt: _spzt));
    });
  }

  void _openActionSheet(SecondClassApproval item) {
    final TextEditingController adviceCtrl = TextEditingController();
    showPrismSheet<void>(
      context: context,
      title: item.title,
      builder: (BuildContext ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextField(
                controller: adviceCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: '审批意见（退回时必填）',
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        if (adviceCtrl.text.trim().isEmpty) return;
                        try {
                          final String msg = await widget.controller
                              .submitApproval(
                                item: item,
                                status: 2,
                                advice: adviceCtrl.text,
                              );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (!mounted) return;
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(msg)));
                          unawaited(
                            widget.controller.loadApprovals(spzt: _spzt),
                          );
                        } catch (e) {
                          if (!mounted) return;
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text('提交失败：$e')));
                        }
                      },
                      child: const Text('退回'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () async {
                        try {
                          final String msg = await widget.controller
                              .submitApproval(
                                item: item,
                                status: 1,
                                advice: adviceCtrl.text.trim().isEmpty
                                    ? '同意'
                                    : adviceCtrl.text.trim(),
                              );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (!mounted) return;
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(msg)));
                          unawaited(
                            widget.controller.loadApprovals(spzt: _spzt),
                          );
                        } catch (e) {
                          if (!mounted) return;
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text('提交失败：$e')));
                        }
                      },
                      child: const Text('同意'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('审批中心')),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              PrismSpacing.pageHorizontal,
              PrismSpacing.xs,
              PrismSpacing.pageHorizontal,
              PrismSpacing.sm,
            ),
            child: PrismSegmentedControl<int>(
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
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (BuildContext context, _) {
                final List<SecondClassApproval> list =
                    widget.controller.approvals;
                if (widget.controller.loadingApprovals && list.isEmpty) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (list.isEmpty) {
                  return Center(
                    child: Text(
                      '当前暂无审批记录',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    PrismSpacing.pageHorizontal,
                    0,
                    PrismSpacing.pageHorizontal,
                    PrismSpacing.xxl,
                  ),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, int i) {
                    final SecondClassApproval a = list[i];
                    return PrismCard(
                      onTap: _spzt == 0 ? () => _openActionSheet(a) : null,
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  a.title,
                                  style: PrismTypography.headline.copyWith(
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 3),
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
                              ],
                            ),
                          ),
                          PrismStatusChip(label: a.statusLabel),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 第二课堂官方网页版兜底页（打开前自动同步统一身份认证与 2ndc Cookie，免二次登录）。
class _SecondClassWebPage extends StatefulWidget {
  const _SecondClassWebPage({required this.title, required this.uri});

  final String title;
  final Uri uri;

  @override
  State<_SecondClassWebPage> createState() => _SecondClassWebPageState();
}

class _SecondClassWebPageState extends State<_SecondClassWebPage> {
  WebViewController? _web;

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    await AhpuAuthEngine.instance.syncCookiesToWebView(
      extraUris: <Uri>[widget.uri],
      ensureWebVpn: false,
    );
    final WebViewController ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(SecondClassContract.mobileUserAgent);
    await ctrl.loadRequest(widget.uri);
    if (mounted) setState(() => _web = ctrl);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '关闭',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded),
        ),
        title: Text(widget.title),
      ),
      body: _web == null
          ? const Center(child: CircularProgressIndicator())
          : WebViewWidget(controller: _web!),
    );
  }
}
