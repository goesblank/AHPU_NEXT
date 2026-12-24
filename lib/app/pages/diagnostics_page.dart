import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/config/app_meta.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../core/net/campus_net.dart';
import '../../core/storage/hot_cache.dart';

enum _LogFilter { all, issues, network }

/// 本机完整脱敏诊断日志查看、一键导出 `.log` 文件与清空页。
class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  _LogFilter _filter = _LogFilter.all;
  bool _exporting = false;

  Future<Map<String, Object?>> _collectExportMeta() async {
    String version = '1.0.0';
    String buildNumber = '1';
    try {
      final PackageInfo info = await PackageInfo.fromPlatform();
      version = info.version;
      buildNumber = info.buildNumber;
    } catch (_) {}
    return <String, Object?>{
      'version': version,
      'buildNumber': buildNumber,
      'channel': kAppChannel,
      'netMode': CampusNetDetector.instance.mode.value.name,
      'netState': CampusNetDetector.instance.lastState.value?.name ?? 'unknown',
      'portalBound': AhpuAuthEngine.instance.isBound,
    };
  }

  Future<void> _exportLogFile() async {
    if (_exporting) return;
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    final Rect? origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    setState(() => _exporting = true);
    try {
      final Map<String, Object?> meta = await _collectExportMeta();
      final File file = await AppLog.instance.writeExportFile(meta: meta);
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path, mimeType: 'text/plain')],
          subject: 'AHPU Next 诊断日志',
          title: '导出 AHPU Next 完整诊断日志',
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      // 无分享面板或桌面测试环境自动退化为剪贴板复制
      await _copyExport();
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _copyExport() async {
    final Map<String, Object?> meta = await _collectExportMeta();
    final String text = await AppLog.instance.exportText(meta: meta);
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

  List<LogEntry> _applyFilter(List<LogEntry> all) {
    final Iterable<LogEntry> reversed = all.reversed;
    return switch (_filter) {
      _LogFilter.all => reversed.toList(growable: false),
      _LogFilter.issues => reversed
          .where((LogEntry e) => e.level.index >= LogLevel.warning.index)
          .toList(growable: false),
      _LogFilter.network => reversed
          .where(
            (LogEntry e) =>
                e.scope.startsWith('core.net') ||
                e.scope.startsWith('core.auth') ||
                e.scope.contains('webview'),
          )
          .toList(growable: false),
    };
  }

  void _showEntryDetail(LogEntry entry) {
    final PrismPalette p = PrismPalette.of(context);
    final String pretty = const JsonEncoder.withIndent('  ').convert(
      entry.toJson(),
    );
    showPrismSheet<void>(
      context: context,
      title: '${entry.level.tag} · ${entry.event}',
      builder: (BuildContext ctx) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '${entry.scope} · ${entry.timestamp.toIso8601String()}',
                style: PrismTypography.caption1.copyWith(
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: PrismSpacing.sm),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: ShapeDecoration(
                  color: p.surfaceBlock,
                  shape: PrismShape.rounded(PrismRadius.sm),
                ),
                child: SelectableText(
                  pretty,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    height: 1.45,
                    color: p.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: PrismSpacing.md),
              FilledButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: pretty));
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已复制该条诊断详情')),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('复制该条详情'),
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

    return PrismPageScaffold(
      skinPage: PrismSkinPage.profile,
      appBar: AppBar(
        title: const Text('诊断与本地日志'),
        actions: <Widget>[
          IconButton(
            tooltip: '一键导出 .log 文件',
            onPressed: _exporting ? null : _exportLogFile,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          IconButton(
            tooltip: '复制全部日志',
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
      body: ValueListenableBuilder<int>(
        valueListenable: AppLog.instance.revision,
        builder: (BuildContext context, int _, _) {
          final List<LogEntry> all = AppLog.instance.entries;
          final List<LogEntry> visible = _applyFilter(all);
          final int warnCount = all
              .where((LogEntry e) => e.level.index >= LogLevel.warning.index)
              .length;

          return ListView(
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
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '本机留存 ${all.length} 条脱敏事件',
                            style: PrismTypography.headline.copyWith(
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        if (warnCount > 0)
                          PrismStatusChip(
                            label: '$warnCount 条异常',
                            dotColor: p.warning,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '完整记录校内外网络请求、重定向链路、鉴权阶段、WebView 导航与脱敏响应正文。所有学号、密码、Cookie 值与令牌写入前自动遮蔽，绝不自动上传。',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.md),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _exporting ? null : _exportLogFile,
                            icon: _exporting
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.ios_share_rounded, size: 18),
                            label: Text(
                              _exporting ? '正在生成日志…' : '一键导出日志文件',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: _copyExport,
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text(
                            '复制',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    ValueListenableBuilder<bool>(
                      valueListenable: AppLog.instance.diagnosticsEnabled,
                      builder: (BuildContext context, bool enabled, _) {
                        return Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                '开启诊断日志采集（关于页连点版本号 5 次可切换）',
                                style: PrismTypography.footnote.copyWith(
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                            Switch.adaptive(
                              value: enabled,
                              onChanged: (bool v) {
                                AppLog.instance.setDiagnosticsEnabled(v);
                                unawaited(
                                  HotCache.instance.put(
                                    'settings',
                                    AppLog.enabledCacheKey,
                                    v,
                                  ),
                                );
                              },
                            ),
                          ],
                        );
                      },
                    ),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '完整记录请求/响应正文（排障推荐开启）',
                            style: PrismTypography.footnote.copyWith(
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        Switch.adaptive(
                          value: AppLog.instance.captureBodies,
                          onChanged: (bool v) {
                            setState(() => AppLog.instance.captureBodies = v);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: PrismSpacing.cardGap),
              PrismSegmentedControl<_LogFilter>(
                height: 40,
                selected: _filter,
                onChanged: (_LogFilter v) => setState(() => _filter = v),
                items: const <PrismSegmentItem<_LogFilter>>[
                  PrismSegmentItem<_LogFilter>(
                    value: _LogFilter.all,
                    label: '全部',
                  ),
                  PrismSegmentItem<_LogFilter>(
                    value: _LogFilter.issues,
                    label: '异常与警告',
                  ),
                  PrismSegmentItem<_LogFilter>(
                    value: _LogFilter.network,
                    label: '网络与鉴权',
                  ),
                ],
              ),
              const SizedBox(height: PrismSpacing.cardGap),
              if (visible.isEmpty)
                PrismCard(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        '当前筛选下暂无诊断事件',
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
                      for (int i = 0;
                          i < visible.length && i < 120;
                          i++) ...<Widget>[
                        _LogRow(
                          entry: visible[i],
                          onTap: () => _showEntryDetail(visible[i]),
                        ),
                        if (i < visible.length - 1 && i < 119)
                          Divider(height: 14, color: p.divider),
                      ],
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.entry, required this.onTap});

  final LogEntry entry;
  final VoidCallback onTap;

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

    final String summary = _buildSummary(entry);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(PrismRadius.xs),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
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
                    style: PrismTypography.caption1.copyWith(
                      color: p.textPrimary,
                    ),
                  ),
                ),
                Text(
                  ts,
                  style: PrismTypography.caption2.copyWith(
                    color: p.textTertiary,
                  ),
                ),
              ],
            ),
            if (summary.isNotEmpty) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: PrismTypography.caption2.copyWith(
                  color: p.textSecondary,
                ),
              ),
            ],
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
        ),
      ),
    );
  }

  static String _buildSummary(LogEntry entry) {
    final Map<String, Object?> f = entry.fields;
    if (f.isEmpty) return '';
    if (f.containsKey('status') && f.containsKey('url')) {
      final Object method = f['method'] ?? 'HTTP';
      final Object? status = f['status'];
      final Object? ms = f['elapsedMs'];
      final Object? url = f['originalUrl'] ?? f['url'];
      return '$method $status (${ms ?? 0}ms) $url';
    }
    final List<String> parts = <String>[];
    for (final MapEntry<String, Object?> kv in f.entries) {
      if (kv.key == 'body' ||
          kv.key == 'reqHeaders' ||
          kv.key == 'resHeaders' ||
          kv.key == 'chain') {
        continue;
      }
      parts.add('${kv.key}=${kv.value}');
      if (parts.length >= 4) break;
    }
    return parts.join(' · ');
  }
}
