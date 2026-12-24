import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/design/prism.dart';
import 'academic_controller.dart';
import 'academic_models.dart';

/// GPA 模拟沙盒页（默认依据安工程官方 4.0 制 11 档标准，支持通用 4.0 制对比、单科开关/编辑、跨档提示与目标反推）。
class GpaSimulatorPage extends StatefulWidget {
  const GpaSimulatorPage({super.key, required this.controller});

  final AcademicController controller;

  @override
  State<GpaSimulatorPage> createState() => _GpaSimulatorPageState();
}

class _GpaSimulatorPageState extends State<GpaSimulatorPage> {
  final TextEditingController _targetGpaCtrl = TextEditingController();
  final TextEditingController _remainingCreditsCtrl = TextEditingController();

  List<SimulatedCourse> _baselineCourses = <SimulatedCourse>[];
  List<SimulatedCourse> _courses = <SimulatedCourse>[];
  GpaScale _scale = GpaScale.ahpu4;
  bool _targetExpanded = true;
  bool _tiersExpanded = false;
  bool _hasUserEdited = false;
  int _virtualCounter = 0;

  @override
  void initState() {
    super.initState();
    _cloneFromController();
    _initTargetInputs();
    widget.controller.addListener(_onControllerUpdated);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerUpdated);
    _targetGpaCtrl.dispose();
    _remainingCreditsCtrl.dispose();
    super.dispose();
  }

  void _onControllerUpdated() {
    if (!mounted || _hasUserEdited || _courses.isNotEmpty) return;
    final List<ScoreRecord> scores =
        widget.controller.snapshot?.scores ?? const <ScoreRecord>[];
    if (scores.isEmpty) return;
    setState(() {
      _cloneFromController();
      _initTargetInputs();
    });
  }

  void _cloneFromController() {
    final List<ScoreRecord> scores =
        widget.controller.snapshot?.scores ?? const <ScoreRecord>[];
    final List<SimulatedCourse> cloned = <SimulatedCourse>[
      for (int i = 0; i < scores.length; i++)
        SimulatedCourse.fromScoreRecord(scores[i], id: 'real_$i'),
    ];
    _baselineCourses = List<SimulatedCourse>.unmodifiable(cloned);
    _courses = List<SimulatedCourse>.of(cloned);
  }

  void _initTargetInputs() {
    final AcademicSnapshot? snap = widget.controller.snapshot;
    final double? remaining = double.tryParse(snap?.remainingCreditsText ?? '');
    if (_remainingCreditsCtrl.text.isEmpty) {
      _remainingCreditsCtrl.text = (remaining != null && remaining > 0)
          ? _formatNumber(remaining)
          : '20';
    }
    if (_targetGpaCtrl.text.isEmpty) {
      final GpaCalculationResult base = GpaCalculator.compute(
        _baselineCourses,
        scale: _scale,
      );
      final double suggested = base.totalCredits > 0
          ? (base.gpa + 0.15).clamp(1.0, _scale.maxGpa)
          : 3.5;
      _targetGpaCtrl.text = suggested.toStringAsFixed(2);
    }
  }

  void _resetSandbox() {
    setState(() {
      _hasUserEdited = false;
      _cloneFromController();
    });
  }

  void _toggleCourse(String id, bool included) {
    setState(() {
      _hasUserEdited = true;
      _courses = <SimulatedCourse>[
        for (final SimulatedCourse c in _courses)
          if (c.id == id) c.copyWith(included: included) else c,
      ];
    });
  }

  void _deleteVirtualCourse(String id) {
    setState(() {
      _hasUserEdited = true;
      _courses = _courses
          .where((SimulatedCourse c) => c.id != id)
          .toList(growable: true);
    });
  }

  void _openEditCourseSheet(SimulatedCourse course) {
    unawaited(
      showPrismSheet<void>(
        context: context,
        title: course.isVirtual ? '编辑预期虚拟课程' : '编辑模拟成绩',
        builder: (BuildContext ctx) {
          return PrismDisposableScope<
            ({
              TextEditingController name,
              TextEditingController score,
              TextEditingController credit,
            })
          >(
            create: () => (
              name: TextEditingController(text: course.courseName),
              score: TextEditingController(text: _formatNumber(course.score)),
              credit: TextEditingController(text: _formatNumber(course.credit)),
            ),
            onDispose: (ctrls) {
              ctrls.name.dispose();
              ctrls.score.dispose();
              ctrls.credit.dispose();
            },
            builder: (BuildContext sheetCtx, ctrls) {
              return _CourseEditorSheetBody(
                nameController: ctrls.name,
                scoreController: ctrls.score,
                creditController: ctrls.credit,
                scale: _scale,
                allowEditName: course.isVirtual,
                allowDelete: course.isVirtual,
                confirmLabel: '保存修改',
                onDelete: course.isVirtual
                    ? () {
                        _deleteVirtualCourse(course.id);
                        Navigator.of(sheetCtx).pop();
                      }
                    : null,
                onSubmit: (String name, double score, double credit) {
                  setState(() {
                    _hasUserEdited = true;
                    _courses = <SimulatedCourse>[
                      for (final SimulatedCourse c in _courses)
                        if (c.id == course.id)
                          c.copyWith(
                            courseName: course.isVirtual ? name : c.courseName,
                            score: score,
                            credit: credit,
                            clearOriginalGradePoint: true,
                          )
                        else
                          c,
                    ];
                  });
                  Navigator.of(sheetCtx).pop();
                },
              );
            },
          );
        },
      ),
    );
  }

  void _openAddVirtualCourseSheet() {
    unawaited(
      showPrismSheet<void>(
        context: context,
        title: '添加预期虚拟课程',
        builder: (BuildContext ctx) {
          return PrismDisposableScope<
            ({
              TextEditingController name,
              TextEditingController score,
              TextEditingController credit,
            })
          >(
            create: () => (
              name: TextEditingController(),
              score: TextEditingController(text: '90'),
              credit: TextEditingController(text: '3'),
            ),
            onDispose: (ctrls) {
              ctrls.name.dispose();
              ctrls.score.dispose();
              ctrls.credit.dispose();
            },
            builder: (BuildContext sheetCtx, ctrls) {
              return _CourseEditorSheetBody(
                nameController: ctrls.name,
                scoreController: ctrls.score,
                creditController: ctrls.credit,
                scale: _scale,
                allowEditName: true,
                allowDelete: false,
                confirmLabel: '加入沙盒',
                onSubmit: (String name, double score, double credit) {
                  final String resolvedName = name.trim().isEmpty
                      ? '预期课程 ${_virtualCounter + 1}'
                      : name.trim();
                  setState(() {
                    _hasUserEdited = true;
                    _virtualCounter++;
                    _courses = <SimulatedCourse>[
                      SimulatedCourse(
                        id: 'virtual_$_virtualCounter',
                        courseName: resolvedName,
                        credit: credit,
                        score: score,
                        included: true,
                        isVirtual: true,
                      ),
                      ..._courses,
                    ];
                  });
                  Navigator.of(sheetCtx).pop();
                },
              );
            },
          );
        },
      ),
    );
  }

  double _resolveBaselineGpa() {
    final GpaCalculationResult base = GpaCalculator.compute(
      _baselineCourses,
      scale: _scale,
    );
    if (base.totalCredits > 0) return base.gpa;
    if (_scale == GpaScale.ahpu4) {
      return double.tryParse(widget.controller.snapshot?.overallGpa ?? '') ??
          0.0;
    }
    return 0.0;
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final GpaCalculationResult result = GpaCalculator.compute(
      _courses,
      scale: _scale,
    );
    final double baselineGpa = _resolveBaselineGpa();
    final double delta = result.gpa - baselineGpa;

    return PrismPageScaffold(
      skinPage: PrismSkinPage.academic,
      appBar: AppBar(
        title: const Text('GPA 模拟沙盒'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: PrismStatusChip(
                label: '重置沙盒',
                icon: Icons.restart_alt_rounded,
                backgroundColor: p.surfaceBlock,
                foregroundColor: p.textSecondary,
                onTap: _resetSandbox,
              ),
            ),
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
          // 1) 顶部 Bento 汇总卡片
          _SimulatorSummaryCard(
            result: result,
            totalCourses: _courses.length,
            baselineGpa: baselineGpa,
            delta: delta,
            scale: _scale,
            onScaleChanged: (GpaScale next) {
              setState(() => _scale = next);
            },
          ),
          const SizedBox(height: PrismSpacing.cardGap),
          // 1.5) 安工程官方 4.0 绩点 11 档速查卡（可折叠）
          _AhpuTierReferenceCard(
            expanded: _tiersExpanded,
            onToggleExpanded: () =>
                setState(() => _tiersExpanded = !_tiersExpanded),
          ),
          const SizedBox(height: PrismSpacing.cardGap),
          // 2) 目标绩点反推卡片
          _TargetReverseCalcCard(
            expanded: _targetExpanded,
            onToggleExpanded: () =>
                setState(() => _targetExpanded = !_targetExpanded),
            targetGpaController: _targetGpaCtrl,
            remainingCreditsController: _remainingCreditsCtrl,
            currentGpa: result.gpa,
            currentCredits: result.totalCredits,
            scale: _scale,
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: PrismSpacing.cardGap),
          // 3) 沙盒课程清单头部与虚拟加课入口
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '沙盒课程清单',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '点击课程修改模拟成绩，开关控制是否计入（绝不影响官方数据）',
                      style: PrismTypography.caption2.copyWith(
                        color: p.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: _openAddVirtualCourseSheet,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('添加预期虚拟课程'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_courses.isEmpty)
            PrismCard(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      Icons.science_outlined,
                      size: 30,
                      color: p.textTertiary,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '暂无已同步成绩，可点击「添加预期虚拟课程」开始沙盒推演',
                      textAlign: TextAlign.center,
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            for (int i = 0; i < _courses.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 10),
              _SimulatedCourseTile(
                course: _courses[i],
                scale: _scale,
                onToggle: (bool v) => _toggleCourse(_courses[i].id, v),
                onTap: () => _openEditCourseSheet(_courses[i]),
              ),
            ],
        ],
      ),
    );
  }
}

class _SimulatorSummaryCard extends StatelessWidget {
  const _SimulatorSummaryCard({
    required this.result,
    required this.totalCourses,
    required this.baselineGpa,
    required this.delta,
    required this.scale,
    required this.onScaleChanged,
  });

  final GpaCalculationResult result;
  final int totalCourses;
  final double baselineGpa;
  final double delta;
  final GpaScale scale;
  final ValueChanged<GpaScale> onScaleChanged;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final PrismThemeSkin skin = PrismThemeSkin.of(context);
    final bool isPositive = delta >= 0.005;
    final bool isNegative = delta <= -0.005;
    final String deltaText = isPositive
        ? '+${delta.toStringAsFixed(2)}'
        : (isNegative ? delta.toStringAsFixed(2) : '持平 ±0.00');
    final Color deltaBg = isPositive
        ? p.successContainer
        : (isNegative ? p.dangerContainer : p.surfaceBlock);
    final Color deltaFg = isPositive
        ? p.onSuccessContainer
        : (isNegative ? p.onDangerContainer : p.textSecondary);

    return PrismCard(
      radius: PrismRadius.heroCard,
      cornerSticker: skin.buildCardSticker(
        context,
        PrismCardStickerSlot.academic,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '模拟总绩点（${scale.label}）',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(
                          result.totalCredits > 0
                              ? result.gpa.toStringAsFixed(2)
                              : '--',
                          style: PrismTypography.metric(36, color: p.accent),
                        ),
                        const SizedBox(width: 10),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: PrismStatusChip(
                            label: deltaText,
                            backgroundColor: deltaBg,
                            foregroundColor: deltaFg,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '当前基准绩点 ${baselineGpa.toStringAsFixed(2)} · 满分 ${scale.maxGpa.toStringAsFixed(1)}',
                      style: PrismTypography.caption2.copyWith(
                        color: p.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: PrismSpacing.md),
          PrismBlock(
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _SimMetricCell(
                    label: '加权均分',
                    value: result.totalCredits > 0
                        ? result.weightedAvg.toStringAsFixed(2)
                        : '--',
                  ),
                ),
                Expanded(
                  child: _SimMetricCell(
                    label: '计入学分',
                    value: _formatNumber(result.totalCredits),
                  ),
                ),
                Expanded(
                  child: _SimMetricCell(
                    label: '计入课程',
                    value: '${result.includedCount}/$totalCourses 门',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.sm),
          PrismMorphingSegmentedControl<GpaScale>(
            items: const <PrismSegmentItem<GpaScale>>[
              PrismSegmentItem<GpaScale>(
                value: GpaScale.ahpu4,
                label: '安工程 4.0 制',
              ),
              PrismSegmentItem<GpaScale>(
                value: GpaScale.standard4,
                label: '通用 4.0 制',
              ),
            ],
            selected: scale,
            onChanged: onScaleChanged,
          ),
        ],
      ),
    );
  }
}

class _SimMetricCell extends StatelessWidget {
  const _SimMetricCell({required this.label, required this.value});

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
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PrismTypography.metric(16, color: p.textPrimary),
        ),
      ],
    );
  }
}

class _TargetReverseCalcCard extends StatelessWidget {
  const _TargetReverseCalcCard({
    required this.expanded,
    required this.onToggleExpanded,
    required this.targetGpaController,
    required this.remainingCreditsController,
    required this.currentGpa,
    required this.currentCredits,
    required this.scale,
    required this.onChanged,
  });

  final bool expanded;
  final VoidCallback onToggleExpanded;
  final TextEditingController targetGpaController;
  final TextEditingController remainingCreditsController;
  final double currentGpa;
  final double currentCredits;
  final GpaScale scale;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final double? targetGpa = double.tryParse(targetGpaController.text.trim());
    final double? remainingCredits = double.tryParse(
      remainingCreditsController.text.trim(),
    );

    final ({
      double requiredGpa,
      double? requiredScore,
      bool achievable,
      bool alreadyMet,
    })?
    calc = (targetGpa != null && remainingCredits != null)
        ? GpaCalculator.requiredAvgForTargetGpa(
            currentGpa: currentGpa,
            currentCredits: currentCredits,
            targetGpa: targetGpa,
            remainingCredits: remainingCredits,
            scale: scale,
          )
        : null;

    return PrismCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onToggleExpanded,
            child: Row(
              children: <Widget>[
                PrismIconTile(
                  icon: Icons.track_changes_rounded,
                  tint: p.accent,
                  size: 34,
                  iconSize: 18,
                  radius: PrismRadius.sm,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '目标绩点反推',
                        style: PrismTypography.headline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        '按当前模拟绩点与剩余学分，反推所需平均成绩',
                        style: PrismTypography.caption2.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: p.textSecondary,
                ),
              ],
            ),
          ),
          if (expanded) ...<Widget>[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children:
                  const <(String label, String value)>[
                    ('保学位 2.0', '2.00'),
                    ('良好 3.0', '3.00'),
                    ('优秀 3.5', '3.50'),
                    ('冲刺 3.8', '3.80'),
                  ].map(((String label, String value) preset) {
                    final bool active =
                        targetGpaController.text.trim() == preset.$2;
                    return PrismStatusChip(
                      label: preset.$1,
                      backgroundColor: active ? p.accent : p.surfaceBlock,
                      foregroundColor: active ? p.onAccent : p.textSecondary,
                      onTap: () {
                        targetGpaController.text = preset.$2;
                        onChanged();
                      },
                    );
                  }).toList(growable: false),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('gpa_sim_target_input'),
                    controller: targetGpaController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => onChanged(),
                    style: PrismTypography.subheadline.copyWith(
                      color: p.textPrimary,
                    ),
                    decoration: _inputDecoration(
                      p,
                      label: '目标绩点 (0~4.0)',
                      hint: '例如 3.50',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('gpa_sim_remaining_input'),
                    controller: remainingCreditsController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => onChanged(),
                    style: PrismTypography.subheadline.copyWith(
                      color: p.textPrimary,
                    ),
                    decoration: _inputDecoration(
                      p,
                      label: '剩余待修学分',
                      hint: '例如 20',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            PrismBlock(
              child: _buildCalcOutcome(p, calc),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCalcOutcome(
    PrismPalette p,
    ({
      double requiredGpa,
      double? requiredScore,
      bool achievable,
      bool alreadyMet,
    })?
    calc,
  ) {
    if (calc == null) {
      return Text(
        '请输入有效的目标绩点与剩余学分，实时查看反推结果',
        style: PrismTypography.footnote.copyWith(color: p.textSecondary),
      );
    }

    if (calc.alreadyMet) {
      return Row(
        children: <Widget>[
          PrismStatusChip(
            label: '已达成',
            backgroundColor: p.successContainer,
            foregroundColor: p.onSuccessContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '当前绩点与已修学分已稳超目标，剩余课程保持通过即可',
              style: PrismTypography.footnote.copyWith(color: p.textPrimary),
            ),
          ),
        ],
      );
    }

    if (!calc.achievable) {
      return Row(
        children: <Widget>[
          PrismStatusChip(
            label: '超出上限',
            backgroundColor: p.dangerContainer,
            foregroundColor: p.onDangerContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              calc.requiredGpa.isFinite
                  ? '剩余学分需达 ${calc.requiredGpa.toStringAsFixed(2)} 绩点，已超过 ${scale.maxGpa.toStringAsFixed(1)} 满绩上限'
                  : '剩余学分为 0 且当前绩点未达目标，无法通过后续学分拉升',
              style: PrismTypography.footnote.copyWith(color: p.textPrimary),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            PrismStatusChip(
              label: '可达成',
              backgroundColor: p.accentContainer,
              foregroundColor: p.onAccentContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '剩余学分需保持以下平均水平',
                style: PrismTypography.caption1.copyWith(
                  color: p.textSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: _SimMetricCell(
                label: '所需平均绩点',
                value: calc.requiredGpa.toStringAsFixed(2),
              ),
            ),
            Expanded(
              child: _SimMetricCell(
                label: '对应百分制均分',
                value: calc.requiredScore != null
                    ? '${calc.requiredScore!.toStringAsFixed(1)} 分'
                    : '--',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SimulatedCourseTile extends StatelessWidget {
  const _SimulatedCourseTile({
    required this.course,
    required this.scale,
    required this.onToggle,
    required this.onTap,
  });

  final SimulatedCourse course;
  final GpaScale scale;
  final ValueChanged<bool> onToggle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final double gp =
        (scale == GpaScale.ahpu4 &&
            !course.isVirtual &&
            course.originalGradePoint != null)
        ? course.originalGradePoint!
        : GpaCalculator.gradePointForScore(course.score, scale: scale);

    final Color titleColor = course.included ? p.textPrimary : p.textTertiary;
    final Color metaColor = course.included ? p.textSecondary : p.textTertiary;

    return PrismCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      radius: PrismRadius.listGroup,
      onTap: onTap,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        course.courseName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PrismTypography.subheadline.copyWith(
                          color: titleColor,
                          fontWeight: FontWeight.w600,
                          decoration: course.included
                              ? TextDecoration.none
                              : TextDecoration.lineThrough,
                        ),
                      ),
                    ),
                    if (course.isVirtual) ...<Widget>[
                      const SizedBox(width: 6),
                      PrismStatusChip(
                        label: '虚拟',
                        backgroundColor: p.infoContainer,
                        foregroundColor: p.onInfoContainer,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${_formatNumber(course.credit)} 学分 · 成绩 ${_formatNumber(course.score)} · 绩点 ${gp.toStringAsFixed(2)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PrismTypography.caption2.copyWith(color: metaColor),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch(
            value: course.included,
            onChanged: onToggle,
          ),
        ],
      ),
    );
  }
}

class _AhpuTierReferenceCard extends StatelessWidget {
  const _AhpuTierReferenceCard({
    required this.expanded,
    required this.onToggleExpanded,
  });

  final bool expanded;
  final VoidCallback onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onToggleExpanded,
            child: Row(
              children: <Widget>[
                Icon(Icons.table_chart_outlined, size: 18, color: p.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '安工程 4.0 绩点对照表（11 档分段）',
                    style: PrismTypography.subheadline.copyWith(
                      color: p.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: p.textSecondary,
                ),
              ],
            ),
          ),
          if (expanded) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              '依据《安徽工程大学全日制本科学生学分制实施方案》：学位授予底线 ≥ 2.0，学业优秀参考 ≥ 3.0',
              style: PrismTypography.caption2.copyWith(
                color: p.textSecondary,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: GpaCalculator.ahpu4Tiers.map((tier) {
                final String range = tier.minScore == 0
                    ? '<60'
                    : '${tier.minScore}–${tier.maxScore}';
                final String level = tier.fiveLevel != null
                    ? ' (${tier.fiveLevel})'
                    : '';
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: p.surfaceBlock,
                    borderRadius: BorderRadius.circular(PrismRadius.sm),
                  ),
                  child: Text(
                    '$range$level → ${tier.gpa.toStringAsFixed(1)}',
                    style: PrismTypography.caption2.copyWith(
                      color: p.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                );
              }).toList(growable: false),
            ),
          ],
        ],
      ),
    );
  }
}

class _CourseEditorSheetBody extends StatefulWidget {
  const _CourseEditorSheetBody({
    required this.nameController,
    required this.scoreController,
    required this.creditController,
    required this.scale,
    required this.allowEditName,
    required this.allowDelete,
    required this.confirmLabel,
    required this.onSubmit,
    this.onDelete,
  });

  final TextEditingController nameController;
  final TextEditingController scoreController;
  final TextEditingController creditController;
  final GpaScale scale;
  final bool allowEditName;
  final bool allowDelete;
  final String confirmLabel;
  final void Function(String name, double score, double credit) onSubmit;
  final VoidCallback? onDelete;

  @override
  State<_CourseEditorSheetBody> createState() => _CourseEditorSheetBodyState();
}

class _CourseEditorSheetBodyState extends State<_CourseEditorSheetBody> {
  String? _validationError;

  void _trySubmit() {
    final double? score = double.tryParse(widget.scoreController.text.trim());
    final double? credit = double.tryParse(widget.creditController.text.trim());
    if (score == null || score < 0 || score > 100) {
      setState(() => _validationError = '请输入 0 ~ 100 之间的有效成绩');
      return;
    }
    if (credit == null || credit <= 0 || credit > 30) {
      setState(() => _validationError = '请输入大于 0 的有效学分');
      return;
    }
    widget.onSubmit(widget.nameController.text, score, credit);
  }

  String? _buildTierPreviewText() {
    final double? score = double.tryParse(widget.scoreController.text.trim());
    if (score == null || score < 0 || score > 100) return null;
    final hint = GpaCalculator.nextTierHint(score, scale: widget.scale);
    final String cur = '当前 ${_formatNumber(score)} 分 → 绩点 ${hint.currentGpa.toStringAsFixed(1)}';
    if (hint.nextMinScore == null || hint.nextGpa == null || hint.deltaScore == null) {
      return '$cur（已达 4.0 满绩档位）';
    }
    return '$cur · 再提 ${_formatNumber(hint.deltaScore!)} 分可达 ${hint.nextGpa!.toStringAsFixed(1)}（${hint.nextMinScore} 分）';
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final String? tierPreview = _buildTierPreviewText();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (widget.allowEditName) ...<Widget>[
            TextField(
              key: const ValueKey<String>('gpa_sim_sheet_name'),
              controller: widget.nameController,
              style: PrismTypography.body.copyWith(color: p.textPrimary),
              decoration: _inputDecoration(
                p,
                label: '课程名称',
                hint: '例如 毕业设计 / 深度学习',
              ),
            ),
            const SizedBox(height: 12),
          ] else ...<Widget>[
            Text(
              widget.nameController.text,
              style: PrismTypography.headline.copyWith(color: p.textPrimary),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('gpa_sim_sheet_score'),
                  controller: widget.scoreController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() => _validationError = null),
                  style: PrismTypography.body.copyWith(color: p.textPrimary),
                  decoration: _inputDecoration(
                    p,
                    label: '模拟成绩 (0~100)',
                    hint: '90',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const ValueKey<String>('gpa_sim_sheet_credit'),
                  controller: widget.creditController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: PrismTypography.body.copyWith(color: p.textPrimary),
                  decoration: _inputDecoration(p, label: '学分', hint: '3.0'),
                ),
              ),
            ],
          ),
          if (tierPreview != null) ...<Widget>[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: p.accentContainer.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(PrismRadius.sm),
              ),
              child: Text(
                tierPreview,
                style: PrismTypography.caption2.copyWith(
                  color: p.onAccentContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final int preset in const <int>[90, 85, 81, 78, 75, 69, 60])
                PrismStatusChip(
                  label: '$preset 分',
                  backgroundColor: p.surfaceBlock,
                  foregroundColor: p.textSecondary,
                  onTap: () {
                    widget.scoreController.text = '$preset';
                    setState(() => _validationError = null);
                  },
                ),
            ],
          ),
          if (_validationError != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _validationError!,
              style: PrismTypography.caption1.copyWith(color: p.danger),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              if (widget.allowDelete && widget.onDelete != null) ...<Widget>[
                OutlinedButton(
                  onPressed: widget.onDelete,
                  child: Text('删除', style: TextStyle(color: p.danger)),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: FilledButton(
                  key: const ValueKey<String>('gpa_sim_sheet_submit'),
                  onPressed: _trySubmit,
                  child: Text(widget.confirmLabel),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

InputDecoration _inputDecoration(
  PrismPalette p, {
  required String label,
  required String hint,
}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    labelStyle: PrismTypography.caption1.copyWith(color: p.textSecondary),
    hintStyle: PrismTypography.footnote.copyWith(color: p.textTertiary),
    isDense: true,
    filled: true,
    fillColor: p.surfaceBlock,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(PrismRadius.md),
      borderSide: BorderSide(color: p.hairline),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(PrismRadius.md),
      borderSide: BorderSide(color: p.hairline),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(PrismRadius.md),
      borderSide: BorderSide(color: p.accent, width: 1.3),
    ),
  );
}

String _formatNumber(double value) {
  if (value == value.roundToDouble()) {
    return value.toStringAsFixed(0);
  }
  return value.toStringAsFixed(1);
}
