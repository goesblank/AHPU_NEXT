import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/design/prism.dart';
import 'second_class_controller.dart';
import 'second_class_models.dart';

enum _SecondClassTab { overview, square, mine }

/// 安徽工程大学全原生第二课堂（Prism 全面换装版）。
class SecondClassPage extends StatefulWidget {
  const SecondClassPage({super.key, required this.controller});

  final SecondClassController controller;

  @override
  State<SecondClassPage> createState() => _SecondClassPageState();
}

class _SecondClassPageState extends State<SecondClassPage> {
  _SecondClassTab _tab = _SecondClassTab.overview;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.controller.overview == null) {
      widget.controller.refreshOverview();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openWebUrl(String title, Uri uri) {
    final WebViewController web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..loadRequest(uri);
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: WebViewWidget(controller: web),
        ),
      ),
    );
  }

  void _openWarningStandardSheet() {
    final GraduationWarningConfig cur = widget.controller.warningConfig;
    final TextEditingController totalCtrl = TextEditingController(
      text: cur.totalTarget.toStringAsFixed(0),
    );
    final TextEditingController deCtrl = TextEditingController(
      text: cur.deTarget.toStringAsFixed(0),
    );
    final TextEditingController laoCtrl = TextEditingController(
      text: cur.laoTarget.toStringAsFixed(0),
    );

    showPrismSheet<void>(
      context: context,
      title: '自定义毕业预警标准（学时）',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextField(
                controller: totalCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: '毕业总学时目标',
                  filled: true,
                  fillColor: p.surfaceBlock,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(PrismRadius.md),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: deCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: '德育目标',
                        filled: true,
                        fillColor: p.surfaceBlock,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(PrismRadius.md),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: laoCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: '劳育目标',
                        filled: true,
                        fillColor: p.surfaceBlock,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(PrismRadius.md),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: PrismSpacing.md),
              FilledButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  widget.controller.updateWarningConfig(
                    GraduationWarningConfig(
                      totalTarget: double.tryParse(totalCtrl.text) ?? 160,
                      deTarget: double.tryParse(deCtrl.text) ?? 40,
                      laoTarget: double.tryParse(laoCtrl.text) ?? 40,
                      zhiTarget: cur.zhiTarget,
                      tiTarget: cur.tiTarget,
                      meiTarget: cur.meiTarget,
                    ),
                  );
                },
                child: const Text('保存标准'),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openActivityDetail(SecondClassActivity activity) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _ActivityDetailPage(
          activity: activity,
          controller: widget.controller,
          onOpenWeb: () => _openWebUrl('活动详情（网页版）', activity.officialWebDetailUri),
        ),
      ),
    );
  }

  void _openApprovalsSheet() {
    showPrismSheet<void>(
      context: context,
      title: '审批中心',
      builder: (BuildContext ctx) {
        final PrismPalette p = PrismPalette.of(ctx);
        final List<SecondClassApproval> items = widget.controller.approvals;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: items.isEmpty
              ? PrismBlock(
                  child: Text(
                    '当前暂无待审批事项',
                    style: PrismTypography.footnote.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: items
                      .take(15)
                      .map(
                        (SecondClassApproval a) => PrismListTile(
                          title: a.title,
                          subtitle: '${a.applicant} · ${a.submitTime}',
                          showChevron: false,
                          trailing: PrismStatusChip(label: a.statusLabel),
                        ),
                      )
                      .toList(growable: false),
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
            tooltip: '刷新',
            onPressed: () {
              switch (_tab) {
                case _SecondClassTab.overview:
                  widget.controller.refreshOverview();
                case _SecondClassTab.square:
                  widget.controller.loadSquare();
                case _SecondClassTab.mine:
                  widget.controller.loadMyActivities();
              }
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
          TextButton(
            onPressed: () =>
                _openWebUrl('第二课堂网页版', SecondClassController.webEntryUri),
            child: const Text('网页版'),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: PrismSegmentedControl<_SecondClassTab>(
              selected: _tab,
              onChanged: (_SecondClassTab next) {
                setState(() => _tab = next);
                if (next == _SecondClassTab.square &&
                    widget.controller.squareActivities.isEmpty) {
                  widget.controller.loadSquare();
                } else if (next == _SecondClassTab.mine &&
                    widget.controller.myActivities.isEmpty) {
                  widget.controller.loadMyActivities();
                }
              },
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
                  _SecondClassTab.overview => _buildOverview(p),
                  _SecondClassTab.square => _buildSquare(p),
                  _SecondClassTab.mine => _buildMine(p),
                };
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverview(PrismPalette p) {
    final SecondClassOverview? ov = widget.controller.overview;
    final GraduationWarningConfig cfg = widget.controller.warningConfig;

    return RefreshIndicator(
      color: p.accent,
      onRefresh: widget.controller.refreshOverview,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
        children: <Widget>[
          if (widget.controller.error != null) ...<Widget>[
            PrismCard(
              color: p.warningContainer,
              elevated: false,
              child: Text(
                widget.controller.error!,
                style: PrismTypography.footnote.copyWith(
                  color: p.onWarningContainer,
                ),
              ),
            ),
            const SizedBox(height: PrismSpacing.cardGap),
          ],
          if (ov == null)
            PrismCard(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: widget.controller.loadingOverview
                      ? const CircularProgressIndicator()
                      : Text(
                          '下拉同步第二课堂五育学时、毕业预警与活动记录',
                          style: PrismTypography.footnote.copyWith(
                            color: p.textSecondary,
                          ),
                        ),
                ),
              ),
            )
          else ...<Widget>[
            // 学分总览主卡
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
                      PrismStatusChip(
                        label: '重算学分',
                        icon: Icons.refresh_rounded,
                        onTap: widget.controller.recountScore,
                      ),
                    ],
                  ),
                  const SizedBox(height: PrismSpacing.md),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _Kpi(
                          value: ov.totalHours.toStringAsFixed(0),
                          label: '累计学时',
                        ),
                      ),
                      Expanded(
                        child: _Kpi(
                          value: '${ov.items.length}',
                          label: '已获项目',
                        ),
                      ),
                      Expanded(
                        child: _Kpi(
                          value: '${ov.orgCount}',
                          label: '加入组织',
                        ),
                      ),
                    ],
                  ),
                  if (ov.majorLabel.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      ov.majorLabel,
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: PrismSpacing.cardGap),

            // 快捷入口（成绩单 / 审批中心 / 系统通知）
            Row(
              children: <Widget>[
                Expanded(
                  child: PrismCard(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    radius: PrismRadius.block,
                    onTap: () => _openWebUrl(
                      '二课成绩单',
                      SecondClassController.webEntryUri,
                    ),
                    child: Column(
                      children: <Widget>[
                        Icon(Icons.description_outlined, color: p.accent),
                        const SizedBox(height: 6),
                        Text(
                          '二课成绩单',
                          style: PrismTypography.caption1.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PrismCard(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    radius: PrismRadius.block,
                    onTap: _openApprovalsSheet,
                    child: Column(
                      children: <Widget>[
                        Icon(Icons.fact_check_outlined, color: p.warning),
                        const SizedBox(height: 6),
                        Text(
                          ov.pendingApprovals > 0
                              ? '审批 (${ov.pendingApprovals})'
                              : '审批中心',
                          style: PrismTypography.caption1.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PrismCard(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    radius: PrismRadius.block,
                    onTap: _openWarningStandardSheet,
                    child: Column(
                      children: <Widget>[
                        Icon(Icons.shield_outlined, color: p.danger),
                        const SizedBox(height: 6),
                        Text(
                          '预警标准',
                          style: PrismTypography.caption1.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: PrismSpacing.cardGap),

            // 学期与毕业预警卡片
            Builder(
              builder: (BuildContext context) {
                final warn = ov.evaluateWarning(cfg);
                final double ratio =
                    (ov.totalHours / cfg.totalTarget).clamp(0.0, 1.0);
                return PrismCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '毕业与五育预警',
                              style: PrismTypography.headline.copyWith(
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          PrismStatusChip(
                            label: warn.hasWarning ? '存在缺口' : '已达标',
                            backgroundColor: warn.hasWarning
                                ? p.dangerContainer
                                : p.successContainer,
                            foregroundColor: warn.hasWarning
                                ? p.onDangerContainer
                                : p.onSuccessContainer,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '毕业累计 ${ov.totalHours.toStringAsFixed(0)} / ${cfg.totalTarget.toStringAsFixed(0)} 学时',
                        style: PrismTypography.subheadline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      PrismWavyProgress(
                        value: ratio,
                        color: warn.hasWarning ? p.danger : p.success,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        warn.headline,
                        style: PrismTypography.footnote.copyWith(
                          color: warn.hasWarning ? p.danger : p.success,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (warn.gaps.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: warn.gaps.entries.map((
                            MapEntry<FiveEduCategory, double> e,
                          ) {
                            return PrismStatusChip(
                              label:
                                  '${e.key.label}差 ${e.value.toStringAsFixed(0)} 学时 · 找活动',
                              backgroundColor: p.dangerContainer,
                              foregroundColor: p.onDangerContainer,
                              onTap: () {
                                setState(() => _tab = _SecondClassTab.square);
                                widget.controller.loadSquare(
                                  channel: SecondClassChannel.eligible,
                                );
                              },
                            );
                          }).toList(growable: false),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: PrismSpacing.cardGap),

            // 五育比例条与各分项进度
            PrismCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '五育分项分布',
                    style: PrismTypography.headline.copyWith(
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: PrismSpacing.sm),
                  PrismProportionBar(
                    segments: FiveEduCategory.values
                        .map(
                          (FiveEduCategory c) => PrismProportionSegment(
                            value: ov.byCategory[c] ?? 0,
                            color: c.color,
                          ),
                        )
                        .toList(growable: false),
                  ),
                  const SizedBox(height: PrismSpacing.md),
                  for (final FiveEduCategory c in FiveEduCategory.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: <Widget>[
                          SizedBox(
                            width: 34,
                            child: Text(
                              c.label,
                              style: PrismTypography.caption1.copyWith(
                                color: c.color,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                minHeight: 7,
                                value: ((ov.byCategory[c] ?? 0) /
                                        cfg.targetFor(c))
                                    .clamp(0.0, 1.0),
                                color: c.color,
                                backgroundColor: p.surfaceInset,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 62,
                            child: Text(
                              '${(ov.byCategory[c] ?? 0).toStringAsFixed(0)}/${cfg.targetFor(c).toStringAsFixed(0)}',
                              textAlign: TextAlign.end,
                              style: PrismTypography.metric(
                                12,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSquare(PrismPalette p) {
    final List<SecondClassActivity> list = widget.controller.squareActivities;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: SecondClassChannel.values.map((SecondClassChannel ch) {
                final bool active = ch == widget.controller.channel;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: PrismStatusChip(
                    label: ch.label,
                    backgroundColor: active ? p.accent : p.surfaceCard,
                    foregroundColor: active ? p.onAccent : p.textSecondary,
                    onTap: () => widget.controller.loadSquare(channel: ch),
                  ),
                );
              }).toList(growable: false),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _searchCtrl,
            textInputAction: TextInputAction.search,
            onSubmitted: (String q) => widget.controller.loadSquare(keyword: q),
            decoration: InputDecoration(
              hintText: '搜索活动名称',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: p.surfaceCard,
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(PrismRadius.full),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: p.accent,
            onRefresh: () => widget.controller.loadSquare(),
            child: widget.controller.loadingSquare && list.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: <Widget>[
                      PrismCard(
                        child: Center(
                          child: Text(
                            widget.controller.error ?? '暂无活动数据，下拉刷新',
                            style: PrismTypography.footnote.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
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

  Widget _buildMine(PrismPalette p) {
    final List<SecondClassActivity> list = widget.controller.myActivities;
    return RefreshIndicator(
      color: p.accent,
      onRefresh: widget.controller.loadMyActivities,
      child: widget.controller.loadingMine && list.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : list.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                PrismCard(
                  child: Center(
                    child: Text(
                      '暂无已报名或历史活动记录',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, int i) => _ActivityCard(
                activity: list[i],
                onTap: () => _openActivityDetail(list[i]),
              ),
            ),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.value, required this.label});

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
          style: PrismTypography.caption2.copyWith(color: p.textSecondary),
        ),
      ],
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
      padding: const EdgeInsets.all(16),
      radius: PrismRadius.listGroup,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              if (activity.statusText.isNotEmpty)
                PrismStatusChip(label: activity.statusText),
              if (cat != null)
                PrismStatusChip(
                  label: cat.label,
                  dotColor: cat.color,
                  backgroundColor: p.surfaceBlock,
                  foregroundColor: p.textPrimary,
                ),
              if (activity.hoursText.isNotEmpty)
                PrismStatusChip(
                  label: '${activity.hoursText} 学时',
                  backgroundColor: p.successContainer,
                  foregroundColor: p.onSuccessContainer,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            activity.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: PrismTypography.headline.copyWith(color: p.textPrimary),
          ),
          const SizedBox(height: 4),
          if (activity.organizer.isNotEmpty)
            Text(
              '主办：${activity.organizer}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTypography.caption1.copyWith(color: p.textSecondary),
            ),
          if (activity.startTime.isNotEmpty)
            Text(
              '时间：${activity.startTime}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTypography.caption1.copyWith(color: p.textTertiary),
            ),
        ],
      ),
    );
  }
}

class _ActivityDetailPage extends StatefulWidget {
  const _ActivityDetailPage({
    required this.activity,
    required this.controller,
    required this.onOpenWeb,
  });

  final SecondClassActivity activity;
  final SecondClassController controller;
  final VoidCallback onOpenWeb;

  @override
  State<_ActivityDetailPage> createState() => _ActivityDetailPageState();
}

class _ActivityDetailPageState extends State<_ActivityDetailPage> {
  bool _busy = false;

  Future<void> _toggleEnrol() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (widget.activity.isEnrolled) {
        await widget.controller.cancelEnrol(widget.activity.id);
      } else {
        await widget.controller.enrolActivity(widget.activity.id);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(widget.activity.isEnrolled ? '已取消报名' : '报名成功'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openEvaluationSheet() {
    int stars = 10;
    final TextEditingController ctrl = TextEditingController();
    showPrismSheet<void>(
      context: context,
      title: '活动评价（10 星制）',
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setSheetState) {
            final PrismPalette p = PrismPalette.of(ctx);
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Text(
                        '综合评分',
                        style: PrismTypography.headline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        '$stars / 10 分',
                        style: PrismTypography.metric(18, color: p.accent),
                      ),
                    ],
                  ),
                  Slider(
                    value: stars.toDouble(),
                    min: 1,
                    max: 10,
                    divisions: 9,
                    onChanged: (double v) =>
                        setSheetState(() => stars = v.round()),
                  ),
                  TextField(
                    controller: ctrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: '填写活动收获与评价内容',
                      filled: true,
                      fillColor: p.surfaceBlock,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(PrismRadius.md),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: PrismSpacing.md),
                  FilledButton(
                    onPressed: () async {
                      final String text = ctrl.text.trim();
                      Navigator.of(ctx).pop();
                      await widget.controller.submitEvaluation(
                        activityId: widget.activity.id,
                        score: stars,
                        comment: text.isEmpty ? '活动组织有序，收获颇丰' : text,
                      );
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已提交活动评价')),
                      );
                    },
                    child: const Text('提交评价'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final SecondClassActivity a = widget.activity;
    return Scaffold(
      appBar: AppBar(
        title: const Text('活动详情'),
        actions: <Widget>[
          IconButton(
            tooltip: '课程评价',
            onPressed: _openEvaluationSheet,
            icon: const Icon(Icons.rate_review_outlined),
          ),
          TextButton(
            onPressed: widget.onOpenWeb,
            child: const Text('网页版'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
        children: <Widget>[
          PrismCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  a.title,
                  style: PrismTypography.title3.copyWith(color: p.textPrimary),
                ),
                if (a.organizer.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    '主办单位：${a.organizer}',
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
                const SizedBox(height: 10),
                if (a.startTime.isNotEmpty)
                  _InfoRow(label: '活动时间', value: '${a.startTime} ~ ${a.endTime}'),
                if (a.enrolStart.isNotEmpty)
                  _InfoRow(label: '报名时间', value: '${a.enrolStart} ~ ${a.enrolEnd}'),
                if (a.location.isNotEmpty)
                  _InfoRow(label: '活动地点', value: a.location),
                if (a.categoryName.isNotEmpty)
                  _InfoRow(label: '课程类别', value: a.categoryName),
                _InfoRow(
                  label: '报名情况',
                  value: a.capacity > 0
                      ? '已报名 ${a.enrolledCount} / ${a.capacity} 人'
                      : '已报名 ${a.enrolledCount} 人（不限人数）',
                ),
                if (a.creditTiers.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    '多重学时认定档位',
                    style: PrismTypography.caption1.copyWith(
                      color: p.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final CreditTierInfo t in a.creditTiers)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: PrismBlock(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Text(
                              '${t.categoryLabel}${t.roleLabel.isEmpty ? '' : ' · ${t.roleLabel}'}',
                              style: PrismTypography.footnote.copyWith(
                                color: p.textPrimary,
                              ),
                            ),
                            Text(
                              '${t.hoursText} 学时',
                              style: PrismTypography.metric(
                                13,
                                color: p.accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _busy ? null : _toggleEnrol,
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(a.isEnrolled ? '取消报名' : '立即报名'),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: PrismTypography.footnote.copyWith(color: p.textSecondary),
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
