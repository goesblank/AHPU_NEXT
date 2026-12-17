import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';

/// 本机脱敏诊断日志查看、导出与清空页。
class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  Future<void> _copyExport() async {
    final String text = await AppLog.instance.exportText();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          text.isEmpty ? '当前暂无可导出的诊断日志' : '已复制完整脱敏诊断日志到剪贴板',
        ),
      ),
    );
  }

  Future<void> _clearLogs() async {
    await AppLog.instance.clear();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已清空本机全部诊断日志')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final List<LogEntry> entries = AppLog.instance.entries.reversed.toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('诊断与本地日志'),
        actions: <Widget>[
          IconButton(
            tooltip: '复制导出',
            onPressed: _copyExport,
            icon: const Icon(Icons.copy_all_rounded),
          ),
          IconButton(
            tooltip: '清空日志',
            onPressed: _clearLogs,
            icon: const Icon(Icons.delete_outline_rounded),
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '本机留存 ${entries.length} 条脱敏事件',
                  style: PrismTypography.headline.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  '所有学号、Cookie、票据与密码在写入前均已完成定点遮蔽，日志永不自动上传。',
                  style: PrismTypography.footnote.copyWith(
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.cardGap),
          if (entries.isEmpty)
            PrismCard(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    '暂无诊断事件记录',
                    style: PrismTypography.footnote.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                ),
              ),
            )
          else
            PrismCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (int i = 0; i < entries.length && i < 60; i++) ...<Widget>[
                    _LogRow(entry: entries[i]),
                    if (i < entries.length - 1 && i < 59)
                      Divider(height: 14, color: p.divider),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry});

  final LogEntry entry;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final Color badgeColor = switch (entry.level) {
      LogLevel.error => p.danger,
      LogLevel.warning => p.warning,
      LogLevel.info => p.accent,
      LogLevel.debug => p.textTertiary,
    };
    final DateTime t = entry.timestamp;
    final String ts =
        '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}:'
        '${t.second.toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              entry.level.tag,
              style: PrismTypography.caption2.copyWith(
                color: badgeColor,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${entry.scope} · ${entry.event}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PrismTypography.caption1.copyWith(color: p.textPrimary),
              ),
            ),
            Text(
              ts,
              style: PrismTypography.caption2.copyWith(color: p.textTertiary),
            ),
          ],
        ),
        if (entry.error != null) ...<Widget>[
          const SizedBox(height: 3),
          Text(
            entry.error!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: PrismTypography.caption2.copyWith(color: p.danger),
          ),
        ],
      ],
    );
  }
}
