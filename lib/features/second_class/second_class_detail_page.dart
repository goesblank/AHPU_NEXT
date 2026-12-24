import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/auth/auth_exceptions.dart';
import '../../core/auth/campus_services.dart';
import '../../core/config/campus_config.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../core/net/webview_back_stack.dart';
import '../../core/net/webvpn_codec.dart';
import 'second_class_controller.dart';
import 'second_class_models.dart';

/// 第二课堂活动原生详情页。
///
/// 完整展示官方全部 15+ 项活动属性、多档学时认定信息表格、预计成果、
/// 课表日程单条加入/移出、收藏、课程记录（报名名单/签到记录/成绩公示）、
/// 10 星课程评价及直达活动详情的网页版入口。
class SecondClassDetailPage extends StatefulWidget {
  const SecondClassDetailPage({
    super.key,
    required this.controller,
    required this.activity,
  });

  final SecondClassController controller;
  final SecondClassActivity activity;

  @override
  State<SecondClassDetailPage> createState() => _SecondClassDetailPageState();
}

class _SecondClassDetailPageState extends State<SecondClassDetailPage> {
  late SecondClassActivity _act = widget.activity;
  bool _loadingDetail = false;
  bool _submitting = false;
  int _detailSeq = 0;
  int _actionVersion = 0;
  String? _detailHint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_loadDetail());
    });
  }

  Future<void> _loadDetail() async {
    if (_act.id.isEmpty) return;
    final int mySeq = ++_detailSeq;
    final int myActionVer = _actionVersion;
    setState(() {
      _loadingDetail = true;
      _detailHint = null;
    });
    try {
      final SecondClassActivity fetched = await widget.controller
          .fetchActivityDetail(_act);
      if (!mounted || mySeq != _detailSeq) return;
      if (myActionVer != _actionVersion) return;
      setState(() => _act = fetched);
    } catch (_) {
      if (mounted && mySeq == _detailSeq) {
        setState(() => _detailHint = '未能拉取完整详情，已展示基础信息');
      }
    } finally {
      if (mounted && mySeq == _detailSeq) {
        setState(() => _loadingDetail = false);
      }
    }
  }

  Future<void> _togglePin() async {
    if (_submitting) return;
    final bool added = await widget.controller.togglePinToTimetable(_act);
    if (!mounted) return;
    _toast(
      added
          ? (_act.isLongTerm
                ? '已加入课表（长期活动仅显示在表头圆点，不占正课格）'
                : '已加入课表日程')
          : '已从课表移出',
    );
  }

  Future<void> _toggleCollect() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final bool next = !_act.collected;
      await widget.controller.toggleCollect(_act.id, collect: next);
      if (!mounted) return;
      _actionVersion++;
      final SecondClassActivity nextAct = _act.copyWith(collected: next);
      setState(() => _act = nextAct);
      widget.controller.updateCachedActivity(nextAct);
      _toast(next ? '已收藏活动' : '已取消收藏');
    } catch (_) {
      if (mounted) _toast('收藏状态更新失败，请重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _enrol() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final String msg = await widget.controller.enrolActivity(_act.id);
      if (!mounted) return;
      _actionVersion++;
      final SecondClassActivity nextAct = _act.copyWith(
        isEnrolled: true,
        enrolStatusText: msg,
        enrolledCount: _act.enrolledCount + 1,
      );
      setState(() => _act = nextAct);
      widget.controller.updateCachedActivity(nextAct);
      _toast(msg);
    } on CampusException catch (e) {
      if (mounted) _toast(e.message);
    } catch (_) {
      if (mounted) _toast('报名失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _cancelEnrol() async {
    if (_submitting) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('取消活动报名'),
        content: Text('确认取消「${_act.title}」的报名吗？取消后名额可能被其他同学占用。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('再想想'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认取消'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _submitting = true);
    try {
      final String msg = await widget.controller.cancelEnrol(_act.id);
      if (!mounted) return;
      _actionVersion++;
      final SecondClassActivity nextAct = _act.copyWith(
        isEnrolled: false,
        enrolStatusText: '',
        enrolledCount: _act.enrolledCount > 0 ? _act.enrolledCount - 1 : 0,
      );
      setState(() => _act = nextAct);
      widget.controller.updateCachedActivity(nextAct);
      _toast(msg);
    } on CampusException catch (e) {
      if (mounted) _toast(e.message);
    } catch (_) {
      if (mounted) _toast('取消报名失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _openWeb() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SecondClassWebPage(
          title: '活动网页版',
          postLoginHashRoute: _act.officialWebHashRoute,
        ),
      ),
    );
  }

  void _openRecords(int tab, String title) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _SecondClassRecordsPage(
          controller: widget.controller,
          activity: _act,
          tab: tab,
          title: title,
        ),
      ),
    );
  }

  void _openEvaluation() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _SecondClassEvaluationPage(
          controller: widget.controller,
          activity: _act,
        ),
      ),
    );
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  static String _formatRange(String s, String e) {
    if (s.isEmpty && e.isEmpty) return '待定';
    return '${s.isEmpty ? '待定' : s} ～\n${e.isEmpty ? '待定' : e}';
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, _) {
        final SecondClassActivityStatus status = _act.statusAt();
        final bool isEnded = status == SecondClassActivityStatus.ended;
        final String blockReason = _act.enrolBlockReason;
        final bool canPin =
            !isEnded && _act.id.isNotEmpty && _act.startTime.isNotEmpty;
        final bool pinned =
            canPin && widget.controller.isPinnedToTimetable(_act.id);
        final String creditBadge = _act.creditSummaryBadge;
        final String? longLabel = _act.longTermBadgeLabel;
        final String capacityText = _act.capacity > 0
            ? '${_act.enrolledCount} / ${_act.capacity} 人'
            : '已报名 ${_act.enrolledCount} 人（不限人数）';
        final String? signLimitText = _act.signInLimit == null
            ? null
            : (_act.signInLimit == 0 ? '无限制' : '${_act.signInLimit} 次');

        return PrismPageScaffold(
          skinPage: PrismSkinPage.secondClass,
          appBar: AppBar(
            title: const Text('活动详情'),
            actions: <Widget>[
              if (canPin)
                IconButton(
                  tooltip: pinned ? '移出课表日程' : '加入课表日程',
                  onPressed: _submitting ? null : _togglePin,
                  icon: Icon(
                    pinned
                        ? Icons.event_available_rounded
                        : Icons.event_note_outlined,
                    color: pinned ? p.accent : null,
                  ),
                ),
              IconButton(
                tooltip: _act.collected ? '取消收藏' : '收藏活动',
                onPressed: _submitting ? null : _toggleCollect,
                icon: Icon(
                  _act.collected
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  color: _act.collected ? p.accent : null,
                ),
              ),
              TextButton(onPressed: _openWeb, child: const Text('网页版')),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: <Widget>[
              if (_loadingDetail) ...<Widget>[
                LinearProgressIndicator(minHeight: 2, color: p.accent),
                const SizedBox(height: 10),
              ],
              // 1. 顶部标签与标题卡
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        PrismStatusChip(
                          label: isEnded
                              ? '已结束'
                              : (_act.enrolStatusText.isNotEmpty
                                    ? _act.enrolStatusText
                                    : status.label),
                          backgroundColor: isEnded
                              ? p.surfaceBlock
                              : (_act.isEnrolled
                                    ? p.successContainer
                                    : (status ==
                                              SecondClassActivityStatus.enrolling
                                          ? p.accentContainer
                                          : p.warningContainer)),
                          foregroundColor: isEnded
                              ? p.textSecondary
                              : (_act.isEnrolled
                                    ? p.onSuccessContainer
                                    : (status ==
                                              SecondClassActivityStatus.enrolling
                                          ? p.onAccentContainer
                                          : p.onWarningContainer)),
                        ),
                        if (_act.category != null)
                          PrismStatusChip(
                            label: _act.category!.label,
                            backgroundColor: _act.category!.color.withValues(
                              alpha: 0.14,
                            ),
                            foregroundColor: _act.category!.color,
                          ),
                        if (_act.level.isNotEmpty)
                          PrismStatusChip(
                            label: _act.level,
                            backgroundColor: p.accentContainer,
                            foregroundColor: p.onAccentContainer,
                          ),
                        if (creditBadge.isNotEmpty)
                          PrismStatusChip(
                            label: creditBadge,
                            backgroundColor: p.successContainer,
                            foregroundColor: p.onSuccessContainer,
                          ),
                        if (longLabel != null)
                          PrismStatusChip(
                            label: longLabel,
                            backgroundColor: p.surfaceBlock,
                            foregroundColor: p.textSecondary,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _act.title,
                      style: PrismTypography.title3.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    if (_act.organizer.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        '主办单位：${_act.organizer}',
                        style: PrismTypography.footnote.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                    if (_detailHint != null) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        _detailHint!,
                        style: PrismTypography.caption1.copyWith(
                          color: p.textTertiary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2. 完整活动信息卡（对齐官方全字段）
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
                    const SizedBox(height: 12),
                    _InfoRow(
                      icon: Icons.schedule_rounded,
                      label: '活动时间',
                      value: _formatRange(_act.startTime, _act.endTime),
                    ),
                    if (_act.enrolStart.isNotEmpty || _act.enrolEnd.isNotEmpty)
                      _InfoRow(
                        icon: Icons.how_to_reg_outlined,
                        label: '报名时间',
                        value: _formatRange(_act.enrolStart, _act.enrolEnd),
                      ),
                    if (_act.location.isNotEmpty)
                      _InfoRow(
                        icon: Icons.location_on_outlined,
                        label: '活动地点',
                        value: _act.location,
                      ),
                    if (_act.activityForm.isNotEmpty)
                      _InfoRow(
                        icon: Icons.category_outlined,
                        label: '课程形式',
                        value: _act.activityForm,
                      ),
                    if (_act.courseTypeText.isNotEmpty)
                      _InfoRow(
                        icon: Icons.label_outline_rounded,
                        label: '课程类型',
                        value: _act.courseTypeText,
                      ),
                    if (_act.topicLabel.isNotEmpty)
                      _InfoRow(
                        icon: Icons.sell_outlined,
                        label: '分类',
                        value: _act.topicLabel,
                      ),
                    if (_act.campus.isNotEmpty)
                      _InfoRow(
                        icon: Icons.location_city_outlined,
                        label: '校区',
                        value: _act.campus,
                      ),
                    _InfoRow(
                      icon: Icons.people_outline_rounded,
                      label: '报名情况',
                      value: capacityText,
                    ),
                    if (signLimitText != null)
                      _InfoRow(
                        icon: Icons.fact_check_outlined,
                        label: '签到次数',
                        value: signLimitText,
                      ),
                    if (_act.signType.isNotEmpty)
                      _InfoRow(
                        icon: Icons.qr_code_scanner_rounded,
                        label: '签到方式',
                        value: _act.signType,
                      ),
                    if (_act.requiredPoints.isNotEmpty)
                      _InfoRow(
                        icon: Icons.stars_outlined,
                        label: '所需积分',
                        value: _act.requiredPoints,
                      ),
                    if (_act.audience.isNotEmpty)
                      _InfoRow(
                        icon: Icons.groups_outlined,
                        label: '面向组织',
                        value: _act.audience,
                      ),
                    if (_act.advisor.isNotEmpty)
                      _InfoRow(
                        icon: Icons.school_outlined,
                        label: '指导老师',
                        value: _act.advisor,
                      ),
                    if (_act.initiators.isNotEmpty)
                      _InfoRow(
                        icon: Icons.badge_outlined,
                        label: '发起人',
                        value: _act.initiators,
                      ),
                    if (_act.contact.isNotEmpty)
                      _InfoRow(
                        icon: Icons.person_outline_rounded,
                        label: '负责人',
                        value: _act.contact,
                      ),
                    if (_act.contactPhone.isNotEmpty)
                      _InfoRow(
                        icon: Icons.phone_outlined,
                        label: '联系电话',
                        value: _act.contactPhone,
                      ),
                  ],
                ),
              ),

              // 3. 多重学时认定信息表格卡（对齐用户截图 3：认定等次 / 基础学时 / 发展学时）
              if (_act.creditTiers.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                PrismCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Text(
                            '认定信息',
                            style: PrismTypography.headline.copyWith(
                              color: p.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '共 ${_act.creditTiers.length} 档',
                            style: PrismTypography.caption1.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(PrismRadius.sm),
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: p.hairline),
                            borderRadius: BorderRadius.circular(PrismRadius.sm),
                          ),
                          child: Column(
                            children: <Widget>[
                              Container(
                                color: p.surfaceBlock,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    Expanded(
                                      flex: 4,
                                      child: Text(
                                        '认定等次',
                                        textAlign: TextAlign.center,
                                        style: PrismTypography.caption1
                                            .copyWith(color: p.textSecondary),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 3,
                                      child: Text(
                                        '基础学时',
                                        textAlign: TextAlign.center,
                                        style: PrismTypography.caption1
                                            .copyWith(color: p.textSecondary),
                                      ),
                                    ),
                                    Expanded(
                                      flex: 3,
                                      child: Text(
                                        '发展学时',
                                        textAlign: TextAlign.center,
                                        style: PrismTypography.caption1
                                            .copyWith(color: p.textSecondary),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              for (
                                int i = 0;
                                i < _act.creditTiers.length;
                                i++
                              ) ...<Widget>[
                                Divider(height: 1, color: p.hairline),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 11,
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      Expanded(
                                        flex: 4,
                                        child: Text(
                                          _act.creditTiers[i].name,
                                          textAlign: TextAlign.center,
                                          style: PrismTypography.footnote
                                              .copyWith(color: p.textPrimary),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 3,
                                        child: Text(
                                          formatSecondClassHours(
                                            _act.creditTiers[i].baseHours,
                                          ),
                                          textAlign: TextAlign.center,
                                          style: PrismTypography.headline
                                              .copyWith(
                                                color:
                                                    _act
                                                            .creditTiers[i]
                                                            .baseHours >
                                                        0
                                                    ? p.textPrimary
                                                    : p.textTertiary,
                                              ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 3,
                                        child: Text(
                                          formatSecondClassHours(
                                            _act
                                                .creditTiers[i]
                                                .developmentHours,
                                          ),
                                          textAlign: TextAlign.center,
                                          style: PrismTypography.headline
                                              .copyWith(
                                                color:
                                                    _act
                                                            .creditTiers[i]
                                                            .developmentHours >
                                                        0
                                                    ? p.accent
                                                    : p.textTertiary,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // 4. 活动简介与预计成果卡
              const SizedBox(height: 12),
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '活动简介',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      _act.description.isNotEmpty
                          ? _act.description
                          : '暂无详细文字简介，可点击右上角「网页版」查看完整图文或签到入口。',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                        height: 1.55,
                      ),
                    ),
                    if (_act.expectedOutcome.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 14),
                      Divider(height: 1, color: p.divider),
                      const SizedBox(height: 12),
                      Text(
                        '预计成果',
                        style: PrismTypography.headline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        _act.expectedOutcome,
                        style: PrismTypography.footnote.copyWith(
                          color: p.textSecondary,
                          height: 1.55,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // 5. 课程记录（独立 3 入口）
              if (_act.id.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                PrismListGroup(
                  header: '课程记录',
                  children: <Widget>[
                    PrismListTile(
                      leadingIcon: Icons.how_to_reg_outlined,
                      leadingTint: p.accent,
                      title: '报名记录',
                      subtitle: '查看全部报名名单并支持姓名/学号搜索',
                      onTap: () => _openRecords(0, '报名记录'),
                    ),
                    PrismListTile(
                      leadingIcon: Icons.fact_check_outlined,
                      leadingTint: p.success,
                      title: '签到记录',
                      subtitle: '查看个人活动签到明细',
                      onTap: () => _openRecords(1, '签到记录'),
                    ),
                    if (_act.showGradePublicity)
                      PrismListTile(
                        leadingIcon: Icons.workspace_premium_outlined,
                        leadingTint: p.warning,
                        title: '成绩公示',
                        subtitle: '查看已公示的学时与获奖结果',
                        onTap: () => _openRecords(2, '成绩公示'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                // 6. 课程评价卡片
                PrismListGroup(
                  header: '课程评价',
                  children: <Widget>[
                    PrismListTile(
                      leadingIcon: Icons.star_rounded,
                      leadingTint: p.warning,
                      title: '评价星级与同学口碑',
                      subtitle: _act.starRating > 0
                          ? '当前综合评分 ${formatSecondClassHours(_act.starRating)} / 10 分'
                          : '点击查看全部评价或提交课程评分',
                      onTap: _openEvaluation,
                    ),
                  ],
                ),
              ],
            ],
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: p.surfaceCard,
                border: Border(top: BorderSide(color: p.hairline)),
              ),
              child: SizedBox(
                width: double.infinity,
                child: _act.isEnrolled
                    ? OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.danger,
                        ),
                        onPressed: _submitting || isEnded ? null : _cancelEnrol,
                        icon: const Icon(Icons.close_rounded, size: 18),
                        label: Text(
                          _submitting
                              ? '处理中…'
                              : isEnded
                              ? '活动已结束'
                              : _act.enrolStatusText.isNotEmpty
                              ? '取消报名（${_act.enrolStatusText}）'
                              : '取消报名',
                        ),
                      )
                    : _act.requiresMaterial
                    ? FilledButton.icon(
                        onPressed: _openWeb,
                        icon: const Icon(Icons.upload_file_outlined, size: 18),
                        label: const Text('需提交报名材料 · 前往网页版报名'),
                      )
                    : FilledButton.icon(
                        onPressed:
                            _submitting || isEnded || blockReason.isNotEmpty
                            ? null
                            : _enrol,
                        icon: Icon(
                          blockReason.isNotEmpty
                              ? Icons.block_rounded
                              : Icons.check_circle_outline_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _submitting
                              ? '提交中…'
                              : isEnded
                              ? '活动已结束'
                              : blockReason.isNotEmpty
                              ? blockReason
                              : '立即报名',
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 16, color: p.textTertiary),
          const SizedBox(width: 8),
          SizedBox(
            width: 70,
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

/// 独立课程记录页（报名记录支持姓名/学号检索、签到记录、成绩公示）。
class _SecondClassRecordsPage extends StatefulWidget {
  const _SecondClassRecordsPage({
    required this.controller,
    required this.activity,
    required this.tab,
    required this.title,
  });

  final SecondClassController controller;
  final SecondClassActivity activity;
  final int tab;
  final String title;

  @override
  State<_SecondClassRecordsPage> createState() =>
      _SecondClassRecordsPageState();
}

class _SecondClassRecordsPageState extends State<_SecondClassRecordsPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  late final PageController _pageCtrl;
  late int _activeTab;
  bool _loading = true;
  bool _loadingMore = false;
  bool _searching = false;
  int _scanProgress = 0;
  bool _hasMore = false;
  int _page = 0;
  int? _mySignInCount;
  List<SecondClassActivityRecord> _records = <SecondClassActivityRecord>[];
  final Map<int, List<SecondClassActivityRecord>> _allCacheByTab =
      <int, List<SecondClassActivityRecord>>{};
  final Map<int, bool> _cacheCompleteByTab = <int, bool>{};
  String? _error;

  static const List<String> _tabLabels = <String>['报名名单', '签到记录', '成绩公示'];

  int _recordsReqSeq = 0;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.tab.clamp(0, 2);
    _pageCtrl = PageController(initialPage: _activeTab);
    unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({required bool reset}) async {
    final String query = _searchCtrl.text.trim();
    if (reset && query.isNotEmpty) {
      await _runSearch(query);
      return;
    }
    if (reset) {
      setState(() {
        _loading = true;
        _loadingMore = false;
        _searching = false;
        _scanProgress = 0;
        _page = 0;
        _error = null;
      });
    } else {
      if (_loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    }
    final int targetTab = _activeTab;
    final int targetPage = reset ? 0 : _page + 1;
    final int myReq = ++_recordsReqSeq;
    try {
      final SecondClassRecordsPage res = await widget.controller
          .fetchActivityRecordsPage(
            acid: widget.activity.id,
            orgCode: widget.activity.orgCode,
            tab: targetTab,
            page: targetPage,
          );
      if (!mounted || targetTab != _activeTab || myReq != _recordsReqSeq) return;
      final List<SecondClassActivityRecord> nextList = reset
          ? res.records
          : <SecondClassActivityRecord>[..._records, ...res.records];
      _allCacheByTab[targetTab] = nextList;
      _cacheCompleteByTab[targetTab] = !res.hasMore;
      setState(() {
        _records = nextList;
        _page = targetPage;
        _hasMore = res.hasMore;
        if (res.mySignInCount != null) {
          _mySignInCount = res.mySignInCount;
        }
        _loading = false;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || targetTab != _activeTab || myReq != _recordsReqSeq) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (reset) {
          _error = '加载${_tabLabels[targetTab]}失败，请稍后重试';
        }
      });
    }
  }

  Future<void> _runSearch(String query) async {
    final String q = query.trim();
    if (q.isEmpty) {
      await _load(reset: true);
      return;
    }
    final int targetTab = _activeTab;
    final int myReq = ++_recordsReqSeq;
    final List<SecondClassActivityRecord> cached =
        _allCacheByTab[targetTab] ?? const <SecondClassActivityRecord>[];
    final bool complete = _cacheCompleteByTab[targetTab] == true;

    setState(() {
      _searching = true;
      _loading = !complete && cached.isEmpty;
      _loadingMore = false;
      _scanProgress = cached.length;
      _error = null;
      if (cached.isNotEmpty) {
        _records = cached
            .where((SecondClassActivityRecord r) => r.matchesQuery(q))
            .toList(growable: false);
        _hasMore = false;
      }
    });

    try {
      final res = await widget.controller.searchActivityRecords(
        acid: widget.activity.id,
        orgCode: widget.activity.orgCode,
        tab: targetTab,
        query: q,
        cachedRecords: cached,
        cacheComplete: complete,
        onProgress: (int count) {
          if (!mounted || targetTab != _activeTab || myReq != _recordsReqSeq) {
            return;
          }
          setState(() => _scanProgress = count);
        },
      );
      if (!mounted || targetTab != _activeTab || myReq != _recordsReqSeq) return;
      if (res.scannedAll.isNotEmpty) {
        _allCacheByTab[targetTab] = res.scannedAll;
        _cacheCompleteByTab[targetTab] = res.scannedComplete;
      }
      setState(() {
        _records = res.matches;
        _hasMore = false;
        if (res.mySignInCount != null) {
          _mySignInCount = res.mySignInCount;
        }
        _loading = false;
        _searching = false;
      });
    } catch (_) {
      if (!mounted || targetTab != _activeTab || myReq != _recordsReqSeq) return;
      setState(() {
        _loading = false;
        _searching = false;
        _error = '检索${_tabLabels[targetTab]}失败，请稍后重试';
      });
    }
  }

  void _onSearchChanged(String val) {
    final String q = val.trim();
    final List<SecondClassActivityRecord>? cached = _allCacheByTab[_activeTab];
    setState(() {
      if (q.isEmpty && cached != null) {
        _records = cached;
        _hasMore = _cacheCompleteByTab[_activeTab] != true;
        _error = null;
      } else if (cached != null) {
        _records = cached
            .where((SecondClassActivityRecord r) => r.matchesQuery(q))
            .toList(growable: false);
        _hasMore = false;
      }
    });
  }

  void _switchTab(int next, {bool animatePage = true}) {
    if (next == _activeTab) return;
    _recordsReqSeq++;
    setState(() {
      _activeTab = next;
      _records = <SecondClassActivityRecord>[];
      _hasMore = false;
      _searching = false;
      _scanProgress = 0;
      _error = null;
    });
    if (animatePage && _pageCtrl.hasClients && _pageCtrl.page?.round() != next) {
      _pageCtrl.animateToPage(
        next,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
    unawaited(_load(reset: true));
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final String activeTitle = _tabLabels[_activeTab];
    final String summaryLeftLabel = switch (_activeTab) {
      0 => '活动总报名',
      1 => '本人累计签到',
      _ => '学时公示',
    };
    final String summaryLeftValue = switch (_activeTab) {
      0 => '${widget.activity.enrolledCount} 人',
      1 => '${_mySignInCount ?? 0} 次',
      _ => '${_records.length} 条',
    };
    final String summaryRightLabel = _activeTab == 0 ? '已加载记录' : '当前已加载';
    final String summaryRightValue = _activeTab == 0 && widget.activity.enrolledCount > 0
        ? '${_records.length} / ${widget.activity.enrolledCount}'
        : '${_records.length} 条';

    return PrismPageScaffold(
      skinPage: PrismSkinPage.secondClass,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '课程记录',
              style: PrismTypography.title3.copyWith(color: p.textPrimary),
            ),
            Text(
              widget.activity.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PrismTypography.caption2.copyWith(color: p.textSecondary),
            ),
          ],
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: PrismFloatingIconButton(
              icon: Icons.refresh_rounded,
              tooltip: '刷新$activeTitle',
              size: 38,
              iconSize: 18,
              loading: _loading,
              onTap: () => _load(reset: true),
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: PrismMorphingSegmentedControl<int>(
              height: 38,
              selected: _activeTab,
              unselectedColor: p.surfaceCard,
              onChanged: _switchTab,
              items: const <PrismSegmentItem<int>>[
                PrismSegmentItem<int>(value: 0, label: '报名名单'),
                PrismSegmentItem<int>(value: 1, label: '签到记录'),
                PrismSegmentItem<int>(value: 2, label: '成绩公示'),
              ],
            ),
          ),
          Expanded(
            child: PageView.builder(
              controller: _pageCtrl,
              itemCount: 3,
              onPageChanged: (int idx) => _switchTab(idx, animatePage: false),
              itemBuilder: (BuildContext context, int pageIdx) {
                if (pageIdx != _activeTab) {
                  return const Center(child: CircularProgressIndicator());
                }
                return RefreshIndicator(
                  color: p.accent,
                  onRefresh: () => _load(reset: true),
                  child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                children: <Widget>[
                  // 顶部双列微凹汇总卡 + 可选搜索框
                  PrismCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: PrismBlock(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      summaryLeftLabel,
                                      style: PrismTypography.caption2.copyWith(
                                        color: p.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      summaryLeftValue,
                                      style: PrismTypography.metric(
                                        18,
                                        color: p.accent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: PrismBlock(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      summaryRightLabel,
                                      style: PrismTypography.caption2.copyWith(
                                        color: p.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      summaryRightValue,
                                      style: PrismTypography.metric(
                                        18,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _searchCtrl,
                          textInputAction: TextInputAction.search,
                          onChanged: _onSearchChanged,
                          onSubmitted: (String v) => _runSearch(v),
                          decoration: InputDecoration(
                            hintText: _activeTab == 2
                                ? '搜索姓名或奖项关键词'
                                : '搜索姓名或学号（支持全名单检索）',
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              size: 20,
                            ),
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                if (_searchCtrl.text.isNotEmpty)
                                  IconButton(
                                    tooltip: '清空',
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      _onSearchChanged('');
                                    },
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                    ),
                                  ),
                                IconButton(
                                  tooltip: '全名单检索',
                                  onPressed: _searching
                                      ? null
                                      : () => _runSearch(_searchCtrl.text),
                                  icon: _searching
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.arrow_forward_rounded,
                                          size: 18,
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_searching) ...<Widget>[
                          const SizedBox(height: 8),
                          Row(
                            children: <Widget>[
                              const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _scanProgress > 0
                                    ? '正在检索全名单…已扫描 $_scanProgress 条'
                                    : '正在检索$activeTitle…',
                                style: PrismTypography.caption2.copyWith(
                                  color: p.accent,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_error != null)
                    PrismCard(
                      child: Column(
                        children: <Widget>[
                          Text(
                            _error!,
                            style: PrismTypography.footnote.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton(
                            onPressed: () => _load(reset: true),
                            child: const Text('重新加载'),
                          ),
                        ],
                      ),
                    )
                  else if (_records.isEmpty)
                    PrismCard(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            _searchCtrl.text.trim().isNotEmpty
                                ? '未找到匹配「${_searchCtrl.text.trim()}」的$activeTitle'
                                : '暂无$activeTitle',
                            style: PrismTypography.footnote.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    )
                  else ...<Widget>[
                    // FlClash 风格单一大圆角分组白卡（告别浮空大胶囊堆叠）
                    PrismListGroup(
                      children: _records.map((SecondClassActivityRecord r) {
                        final String initial = r.title.isNotEmpty
                            ? r.title.substring(0, 1)
                            : '记';
                        final bool isPositive =
                            r.badge.contains('同意') ||
                            r.badge.contains('已签到') ||
                            r.badge.contains('学时');
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: p.accentContainer,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  initial,
                                  style: PrismTypography.subheadline.copyWith(
                                    color: p.onAccentContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        Flexible(
                                          child: Text(
                                            r.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: PrismTypography.subheadline
                                                .copyWith(
                                                  color: p.textPrimary,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ),
                                        if (r
                                            .studentIdMasked
                                            .isNotEmpty) ...<Widget>[
                                          const SizedBox(width: 6),
                                          Text(
                                            r.studentIdMasked,
                                            style: PrismTypography.caption2
                                                .copyWith(
                                                  color: p.textTertiary,
                                                ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    if (r.subtitle.isNotEmpty) ...<Widget>[
                                      const SizedBox(height: 3),
                                      Text(
                                        r.subtitle,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: PrismTypography.caption1
                                            .copyWith(color: p.textSecondary),
                                      ),
                                    ],
                                    if (r.extraMeta.isNotEmpty) ...<Widget>[
                                      const SizedBox(height: 2),
                                      Text(
                                        r.extraMeta,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PrismTypography.caption2
                                            .copyWith(color: p.textTertiary),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (r.badge.isNotEmpty) ...<Widget>[
                                const SizedBox(width: 8),
                                PrismStatusChip(
                                  label: r.badge,
                                  backgroundColor: isPositive
                                      ? p.successContainer
                                      : p.accentContainer,
                                  foregroundColor: isPositive
                                      ? p.onSuccessContainer
                                      : p.onAccentContainer,
                                ),
                              ],
                            ],
                          ),
                        );
                      }).toList(growable: false),
                    ),
                    if (_hasMore) ...<Widget>[
                      const SizedBox(height: 14),
                      Center(
                        child: OutlinedButton.icon(
                          onPressed: _loadingMore
                              ? null
                              : () => _load(reset: false),
                          icon: _loadingMore
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.expand_more_rounded, size: 18),
                          label: Text(
                            _loadingMore
                                ? '正在加载下一页…'
                                : '加载更多记录（已加载 ${_records.length} 条）',
                          ),
                        ),
                      ),
                    ] else if (_records.length >= 20) ...<Widget>[
                      const SizedBox(height: 12),
                      Center(
                        child: Text(
                          '已加载全部 ${_records.length} 条$activeTitle',
                          style: PrismTypography.caption2.copyWith(
                            color: p.textTertiary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// 独立课程评价页（10 星可视化评分 + 官方评价标签 + 全部同学评价列表）。
class _SecondClassEvaluationPage extends StatefulWidget {
  const _SecondClassEvaluationPage({
    required this.controller,
    required this.activity,
  });

  final SecondClassController controller;
  final SecondClassActivity activity;

  @override
  State<_SecondClassEvaluationPage> createState() =>
      _SecondClassEvaluationPageState();
}

class _SecondClassEvaluationPageState
    extends State<_SecondClassEvaluationPage> {
  final TextEditingController _ctrl = TextEditingController();
  bool _loading = true;
  bool _submitting = false;
  int _star = 10;
  final Set<String> _selectedTags = <String>{};
  List<SecondClassEvaluation> _items = <SecondClassEvaluation>[];
  List<SecondClassEvalTag> _tags = <SecondClassEvalTag>[];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String? _loadError;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final res = await widget.controller.fetchEvaluationsAndTags(
        widget.activity.id,
      );
      if (!mounted) return;
      setState(() {
        _items = res.items;
        _tags = res.tags;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadError = '课程评价加载失败，请稍后重试';
        _loading = false;
      });
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await widget.controller.submitEvaluation(
        acid: widget.activity.id,
        star: _star,
        content: _ctrl.text.trim().isEmpty ? '活动组织有序，收获颇丰' : _ctrl.text,
        tagKeys: _selectedTags.toList(growable: false),
      );
      if (!mounted) return;
      _ctrl.clear();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('课程评价已提交')));
      await _load();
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
        ).showSnackBar(const SnackBar(content: Text('提交评价失败，请稍后重试')));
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
      appBar: AppBar(title: const Text('课程评价')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(_loadError!),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _load,
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: <Widget>[
                PrismCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Text(
                            '发表课程评价',
                            style: PrismTypography.headline.copyWith(
                              color: p.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '$_star / 10 分',
                            style: PrismTypography.headline.copyWith(
                              color: p.warning,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: _star.toDouble(),
                        min: 1,
                        max: 10,
                        divisions: 9,
                        label: '$_star 分',
                        onChanged: (double v) =>
                            setState(() => _star = v.round()),
                      ),
                      if (_tags.isNotEmpty) ...<Widget>[
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _tags
                              .map(
                                (SecondClassEvalTag t) => FilterChip(
                                  label: Text(t.label),
                                  selected: _selectedTags.contains(t.key),
                                  onSelected: (bool v) {
                                    setState(() {
                                      if (v) {
                                        _selectedTags.add(t.key);
                                      } else {
                                        _selectedTags.remove(t.key);
                                      }
                                    });
                                  },
                                ),
                              )
                              .toList(growable: false),
                        ),
                        const SizedBox(height: 10),
                      ],
                      TextField(
                        controller: _ctrl,
                        maxLines: 3,
                        decoration: InputDecoration(
                          hintText: '写下你的活动体验与建议…',
                          filled: true,
                          fillColor: p.surfaceBlock,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(PrismRadius.md),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _submitting ? null : _submit,
                          child: Text(_submitting ? '提交中…' : '提交评价'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '全部评价（${_items.length}）',
                  style: PrismTypography.headline.copyWith(
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                if (_items.isEmpty)
                  PrismCard(
                    child: Text(
                      '暂无其他同学评价',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  )
                else
                  ..._items.map(
                    (SecondClassEvaluation e) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: PrismCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Text(
                                  e.author.isEmpty ? '匿名同学' : e.author,
                                  style: PrismTypography.subheadline.copyWith(
                                    color: p.textPrimary,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '${e.star}/10 分',
                                  style: PrismTypography.caption1.copyWith(
                                    color: p.warning,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              e.content,
                              style: PrismTypography.footnote.copyWith(
                                color: p.textSecondary,
                              ),
                            ),
                            if (e.time.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 4),
                              Text(
                                e.time,
                                style: PrismTypography.caption2.copyWith(
                                  color: p.textTertiary,
                                ),
                              ),
                            ],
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

/// 第二课堂官方网页版承载页：先预建立 `2ndc` 会话并注入全部 Cookie，
/// 经 `/login_ahpu.jsp` 自动登录并等待前端 `localStorage.userInfo` 就绪后再跳转到
/// 指定 `postLoginHashRoute`（优先 `uni.navigateTo`，兜底 `location.hash` 并带防覆盖复检），
/// 同时接入 [WebViewBackStackTracker] 与防循环熔断，彻底解决详情不跳转与无法返回退出的问题。
class SecondClassWebPage extends StatefulWidget {
  const SecondClassWebPage({
    super.key,
    this.title = '第二课堂网页版',
    this.postLoginHashRoute,
  });

  final String title;
  final String? postLoginHashRoute;

  /// 提取 hash 路由的路径部分（不含 `#` 与 query），用于判断是否已成功落地目标页。
  static String extractRoutePath(String hashRoute) {
    final String stripped = hashRoute.trim().replaceFirst(RegExp(r'^#+'), '');
    final int qIdx = stripped.indexOf('?');
    return qIdx >= 0 ? stripped.substring(0, qIdx) : stripped;
  }

  /// 构造等待 `/yb/` 前端完成 `userId`/`userInfo` 落地后再安全跳转目标 hash 路由的脚本。
  static String buildPostLoginHashScript(String hashRoute) {
    final String cleanRoute = hashRoute.trim().replaceFirst(RegExp(r'^#+'), '');
    final String normalized = '#$cleanRoute';
    final String routePath = extractRoutePath(cleanRoute);
    final String targetJson = jsonEncode(normalized);
    final String routeJson = jsonEncode(cleanRoute);
    final String pathJson = jsonEncode(routePath);
    return '''
(function() {
  var target = $targetJson;
  var route = $routeJson;
  var routePath = $pathJson;
  if (!target || !route) return;
  function isOnTarget() {
    var h = window.location.hash || '';
    if (h === target) return true;
    return routePath && h.indexOf(routePath) !== -1;
  }
  if (isOnTarget()) return;
  var token = Date.now() + '_' + Math.random();
  window.__ahpuPostLoginNavToken = token;
  var startedAt = Date.now();
  var initialHash = window.location.hash || '';
  var hasAuthQuery = initialHash.indexOf('yb_uid=') !== -1 || window.location.search.indexOf('yb_uid=') !== -1;
  var minWaitMs = hasAuthQuery ? 650 : 250;
  var recheckCount = 0;
  function hasValidSession() {
    try {
      var uid = window.localStorage && window.localStorage.getItem('userId');
      if (!uid) return false;
      var rawInfo = window.localStorage.getItem('userInfo');
      if (!rawInfo) return false;
      var parsed = JSON.parse(rawInfo);
      return !!(parsed && (parsed.data || parsed.xh || parsed.xm || parsed.id));
    } catch (_) {
      return false;
    }
  }
  function hasUserIdOnly() {
    try {
      return !!(window.localStorage && window.localStorage.getItem('userId'));
    } catch (_) {
      return false;
    }
  }
  function applyRoute() {
    if (isOnTarget()) return;
    try {
      if (window.uni && typeof window.uni.hideLoading === 'function') {
        window.uni.hideLoading();
      }
    } catch (_) {}
    try {
      if (window.uni && typeof window.uni.navigateTo === 'function') {
        window.uni.navigateTo({
          url: route,
          fail: function() {
            if (!isOnTarget()) window.location.hash = target;
          }
        });
        window.setTimeout(function() {
          if (!isOnTarget()) window.location.hash = target;
        }, 260);
        return;
      }
    } catch (_) {}
    window.location.hash = target;
  }
  function scheduleRecheck() {
    if (recheckCount >= 2) {
      if (window.__ahpuPostLoginNavToken === token) {
        window.__ahpuPostLoginNavToken = '';
      }
      return;
    }
    recheckCount++;
    window.setTimeout(function() {
      if (window.__ahpuPostLoginNavToken !== token) return;
      if (!isOnTarget()) {
        applyRoute();
        scheduleRecheck();
      } else {
        window.__ahpuPostLoginNavToken = '';
      }
    }, 850);
  }
  function navigate() {
    if (window.__ahpuPostLoginNavToken !== token) return;
    applyRoute();
    scheduleRecheck();
  }
  function tick() {
    if (window.__ahpuPostLoginNavToken !== token) return;
    if (isOnTarget()) {
      window.__ahpuPostLoginNavToken = '';
      return;
    }
    var elapsed = Date.now() - startedAt;
    if (elapsed >= minWaitMs && hasValidSession()) {
      navigate();
      return;
    }
    if (elapsed >= 3800 && hasUserIdOnly()) {
      navigate();
      return;
    }
    if (elapsed >= 7000) {
      navigate();
      return;
    }
    window.setTimeout(tick, 220);
  }
  window.setTimeout(tick, minWaitMs);
})();
''';
  }

  @override
  State<SecondClassWebPage> createState() => _SecondClassWebPageState();
}

class _SecondClassWebPageState extends State<SecondClassWebPage> {
  static final ScopedLogger _log = AppLog.logger('features.second_class.web');

  final WebViewBackStackTracker _backTracker = WebViewBackStackTracker();
  WebViewController? _web;
  bool _preparing = true;
  bool _reachedTarget = false;
  int _jumpAttempts = 0;
  bool _canGoBack = false;
  double _progress = 0;
  String? _error;
  int _rapidNavCount = 0;
  DateTime _lastNavAt = DateTime.fromMillisecondsSinceEpoch(0);

  String get _targetRoutePath {
    final String? h = widget.postLoginHashRoute;
    if (h == null || h.trim().isEmpty) return '';
    return SecondClassWebPage.extractRoutePath(h);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _refreshBackState() async {
    final WebViewController? c = _web;
    if (c == null) return;
    try {
      final bool webCan = await c.canGoBack();
      final bool can = webCan && _backTracker.canGoBack && _error == null;
      if (mounted && can != _canGoBack) {
        setState(() => _canGoBack = can);
      }
    } catch (_) {}
  }

  String _sanitizeUrlForLog(String raw) {
    final Uri? u = Uri.tryParse(raw);
    if (u == null) return '';
    final String fragPath = u.fragment.split('?').first;
    return '${u.host}${u.path}${fragPath.isEmpty ? '' : '#$fragPath'}';
  }

  void _maybeNavigateToPostHash(WebViewController ctrl, String url) {
    final String? hash = widget.postLoginHashRoute;
    if (hash == null || hash.trim().isEmpty) return;
    if (!url.contains('/yb/') || url.contains('/authserver/')) return;
    final String targetPath = _targetRoutePath;
    if (targetPath.isNotEmpty && url.contains(targetPath)) {
      if (!_reachedTarget) {
        _reachedTarget = true;
        // 首次成功落地目标详情页时，吸收前置登录与首页栈，使第一次系统返回即可直接退出网页版
        _backTracker.resetForEntry(url);
        _backTracker.onPageFinished(url);
        if (mounted && _canGoBack) {
          setState(() => _canGoBack = false);
        }
        _log.info(
          'web.target_reached',
          fields: <String, Object?>{'targetPath': targetPath},
        );
      }
      return;
    }
    if (_reachedTarget || _jumpAttempts >= 3) return;
    _jumpAttempts++;
    _backTracker.absorbNextNavigation();
    _log.debug(
      'web.hash_nav_inject',
      fields: <String, Object?>{
        'attempt': _jumpAttempts,
        'url': _sanitizeUrlForLog(url),
        'targetPath': targetPath,
      },
    );
    unawaited(
      ctrl
          .runJavaScript(SecondClassWebPage.buildPostLoginHashScript(hash))
          .catchError((_) {}),
    );
  }

  Future<void> _jumpToTargetManually() async {
    final WebViewController? ctrl = _web;
    final String? hash = widget.postLoginHashRoute;
    if (ctrl == null || hash == null || hash.trim().isEmpty) return;
    _reachedTarget = false;
    _jumpAttempts = 0;
    _backTracker.absorbNextNavigation();
    await ctrl
        .runJavaScript(SecondClassWebPage.buildPostLoginHashScript(hash))
        .catchError((_) {});
  }

  Future<void> _init() async {
    if (mounted) {
      setState(() {
        _preparing = true;
        _error = null;
        _reachedTarget = false;
        _jumpAttempts = 0;
        _canGoBack = false;
        _rapidNavCount = 0;
      });
    }
    final Uri entry = Uri.parse(
      'http://${CampusHosts.secondClass}/login_ahpu.jsp',
    );
    _backTracker.resetForEntry(entry.toString());
    try {
      await AhpuAuthEngine.instance.ensureService(const SecondClassContract());
      await AhpuAuthEngine.instance.syncCookiesToWebView(
        extraUris: <Uri>[
          Uri.parse('https://${CampusHosts.authserver}/authserver/login'),
          Uri.parse('http://${CampusHosts.secondClass}/'),
          entry,
          Uri.parse('http://${CampusHosts.secondClass}/yb/'),
        ],
        ensureWebVpn: false,
      );
    } catch (_) {}
    if (!mounted) return;

    late final WebViewController ctrl;
    ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(SecondClassContract.mobileUserAgent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int p) {
            if (mounted) setState(() => _progress = p / 100.0);
          },
          onPageStarted: (String url) {
            _backTracker.onNavigated(url);
            if (mounted &&
                (_error != null || (_canGoBack && !_backTracker.canGoBack))) {
              setState(() {
                _error = null;
                if (!_backTracker.canGoBack) _canGoBack = false;
              });
            }
            unawaited(_refreshBackState());
          },
          onUrlChange: (UrlChange change) {
            final String? url = change.url;
            if (url != null) {
              _backTracker.onNavigated(url);
              _maybeNavigateToPostHash(ctrl, url);
              if (mounted && _canGoBack && !_backTracker.canGoBack) {
                setState(() => _canGoBack = false);
              }
            }
            unawaited(_refreshBackState());
          },
          onNavigationRequest: (NavigationRequest req) {
            final Uri? uri = Uri.tryParse(req.url);
            if (uri == null ||
                (uri.scheme != 'http' && uri.scheme != 'https')) {
              return NavigationDecision.prevent;
            }
            if (!req.isMainFrame) {
              return NavigationDecision.navigate;
            }
            final DateTime now = DateTime.now();
            if (now.difference(_lastNavAt).inMilliseconds < 700) {
              _rapidNavCount++;
            } else {
              _rapidNavCount = 0;
            }
            _lastNavAt = now;
            if (_rapidNavCount >= 10) {
              _log.warning(
                'web.loop_broken',
                fields: <String, Object?>{'url': _sanitizeUrlForLog(req.url)},
              );
              if (mounted) {
                setState(() {
                  _error = '检测到二课网页端重定向异常循环，已自动停止。请先完成一次「网页补签」或点击重试。';
                });
              }
              return NavigationDecision.prevent;
            }
            if (WebVpnCodec.instance.isWebVpnUri(uri)) {
              final Uri restored = WebVpnCodec.instance.restoreUri(uri);
              if (restored.host.toLowerCase() ==
                  CampusHosts.authserver.toLowerCase()) {
                unawaited(
                  ctrl
                      .loadRequest(restored.replace(scheme: 'https'))
                      .catchError((_) {}),
                );
                return NavigationDecision.prevent;
              }
            }
            if (uri.scheme == 'http' &&
                uri.host.toLowerCase() ==
                    CampusHosts.authserver.toLowerCase()) {
              unawaited(
                ctrl
                    .loadRequest(uri.replace(scheme: 'https'))
                    .catchError((_) {}),
              );
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageFinished: (String url) {
            _backTracker.onPageFinished(url);
            _log.debug(
              'web.page_finished',
              fields: <String, Object?>{'url': _sanitizeUrlForLog(url)},
            );
            _maybeNavigateToPostHash(ctrl, url);
            unawaited(_refreshBackState());
          },
          onWebResourceError: (WebResourceError err) {
            if (err.isForMainFrame == false || !mounted) return;
            final String desc = err.description.toUpperCase();
            if (desc.contains('ERR_ABORTED') ||
                desc.contains('ERR_UNKNOWN_URL_SCHEME')) {
              return;
            }
            setState(() => _error = '第二课堂网页加载失败（${err.description}），请重试');
          },
        ),
      )
      ..loadRequest(entry);
    setState(() {
      _web = ctrl;
      _preparing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final bool canWebBack =
        _canGoBack && _backTracker.canGoBack && _error == null && !_preparing;
    final bool hasPostHash =
        widget.postLoginHashRoute != null &&
        widget.postLoginHashRoute!.trim().isNotEmpty;

    return PopScope(
      canPop: !canWebBack,
      onPopInvokedWithResult: (bool didPop, _) {
        if (didPop) return;
        final NavigatorState nav = Navigator.of(context);
        final WebViewController? ctrl = _web;
        if (ctrl == null || _error != null || !_backTracker.canGoBack) {
          setState(() => _canGoBack = false);
          nav.pop();
          return;
        }
        if (_backTracker.recordBackAttempt()) {
          setState(() => _canGoBack = false);
          nav.pop();
          return;
        }
        unawaited(() async {
          if (await ctrl.canGoBack() && _backTracker.canGoBack) {
            await ctrl.goBack();
            await _refreshBackState();
          } else if (mounted) {
            setState(() => _canGoBack = false);
            nav.pop();
          }
        }());
      },
      child: PrismPageScaffold(
        skinPage: PrismSkinPage.secondClass,
        appBar: AppBar(
          leading: IconButton(
            tooltip: '关闭网页',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
          title: Text(widget.title),
          actions: <Widget>[
            if (hasPostHash && _web != null)
              IconButton(
                tooltip: '直达当前活动',
                onPressed: _jumpToTargetManually,
                icon: const Icon(Icons.my_location_rounded),
              ),
            IconButton(
              tooltip: '重新加载',
              onPressed: _init,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: Column(
          children: <Widget>[
            if (_progress > 0 && _progress < 1.0)
              LinearProgressIndicator(
                value: _progress,
                minHeight: 2,
                color: p.accent,
              ),
            Expanded(
              child: _preparing || _web == null
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: PrismCard(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Text(
                                _error!,
                                style: PrismTypography.body.copyWith(
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: PrismSpacing.md),
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: FilledButton(
                                      onPressed: _init,
                                      child: const Text('重试加载'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () async {
                                        await context.push(
                                          '/settings/portal?web=1',
                                        );
                                        if (mounted) await _init();
                                      },
                                      child: const Text('网页补签'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : WebViewWidget(controller: _web!),
            ),
          ],
        ),
      ),
    );
  }
}
