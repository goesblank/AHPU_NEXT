import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../core/design/prism.dart';
import '../../core/native/native_bridge.dart';
import '../../core/update/app_update_service.dart';

/// 展示统一的新版本/发行说明底部弹窗，支持国内多节点直连后台下载、SHA-256 强制校验与系统直装。
Future<void> showAppUpdateSheet(
  BuildContext context, {
  required AppReleaseInfo release,
  required String currentVersion,
  required bool isNewer,
  AppUpdateService? service,
}) {
  return showPrismSheet<void>(
    context: context,
    title: isNewer ? '发现新版本 ${release.tag}' : '版本详情 ${release.tag}',
    builder: (BuildContext ctx) => _AppUpdateSheetBody(
      release: release,
      currentVersion: currentVersion,
      isNewer: isNewer,
      service: service ?? AppUpdateService.instance,
    ),
  );
}

class _AppUpdateSheetBody extends StatefulWidget {
  const _AppUpdateSheetBody({
    required this.release,
    required this.currentVersion,
    required this.isNewer,
    required this.service,
  });

  final AppReleaseInfo release;
  final String currentVersion;
  final bool isNewer;
  final AppUpdateService service;

  @override
  State<_AppUpdateSheetBody> createState() => _AppUpdateSheetBodyState();
}

class _AppUpdateSheetBodyState extends State<_AppUpdateSheetBody> {
  String? _installError;
  bool _needInstallPermission = false;

  @override
  void dispose() {
    // 关闭弹窗不中断下载：若当前正在下载该版本，自动转入后台保活并保留通知栏进度
    final AppUpdateDownloadState st = widget.service.downloadState.value;
    if (st.isActive && st.matchesTag(widget.release.tag)) {
      Future<void>.microtask(() => widget.service.moveToBackground());
    }
    super.dispose();
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _openExternal(String url) async {
    final bool ok = await NativeBridge.instance.openExternalUrl(url);
    if (!ok && mounted) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已复制链接到剪贴板，请在浏览器中打开')),
      );
    }
  }

  Future<void> _startDownloadAndInstall() async {
    final AppUpdateDownloadState cur = widget.service.downloadState.value;
    if (cur.isActive && cur.matchesTag(widget.release.tag)) return;
    if (cur.isReady && cur.matchesTag(widget.release.tag)) {
      final String? readyPath = cur.downloadedPath;
      if (readyPath != null && readyPath.isNotEmpty) {
        await _triggerInstall(readyPath);
      }
      return;
    }

    setState(() {
      _installError = null;
      _needInstallPermission = false;
    });

    // 请求通知权限以便切后台时实时显示通知栏下载进度与完成提醒（不阻塞下载启动）
    unawaited(NativeBridge.instance.requestNotificationPermission());

    final String? apkPath = await widget.service.startDownload(widget.release);
    if (!mounted || apkPath == null) return;
    await _triggerInstall(apkPath);
  }

  void _minimizeToBackground() {
    widget.service.moveToBackground();
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    Navigator.of(context).pop();
    messenger?.showSnackBar(
      const SnackBar(content: Text('已转入后台下载，可在通知栏或首页查看进度')),
    );
  }

  Future<void> _triggerInstall(String apkPath) async {
    final bool canInstall = await NativeBridge.instance
        .canRequestPackageInstalls();
    if (!mounted) return;
    if (!canInstall) {
      setState(() => _needInstallPermission = true);
      return;
    }
    final bool launched = await NativeBridge.instance.installApk(apkPath);
    if (!mounted) return;
    if (!launched) {
      setState(() {
        _installError = '未能唤起系统安装器，请点击下方通过浏览器下载安装';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final AppReleaseInfo rel = widget.release;
    final String sizeText = _formatBytes(rel.sizeBytes);

    return ValueListenableBuilder<AppUpdateDownloadState>(
      valueListenable: widget.service.downloadState,
      builder: (BuildContext context, AppUpdateDownloadState dl, _) {
        final bool sameTag = dl.matchesTag(rel.tag);
        final bool downloading = sameTag && dl.isActive;
        final ApkDownloadProgress? progress = sameTag ? dl.progress : null;
        final String? downloadedPath =
            (sameTag && dl.isReady) ? dl.downloadedPath : null;
        final String? error =
            _installError ??
            (sameTag && dl.status == AppUpdateDownloadStatus.failed
                ? dl.errorMessage
                : null);

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: <Widget>[
                  PrismStatusChip(
                    label: widget.isNewer
                        ? 'v${widget.currentVersion} → ${rel.tag}'
                        : '已是最新',
                    backgroundColor: widget.isNewer
                        ? p.accentContainer
                        : p.successContainer,
                    foregroundColor: widget.isNewer
                        ? p.onAccentContainer
                        : p.onSuccessContainer,
                  ),
                  if (rel.hasValidSha256)
                    PrismStatusChip(
                      label: 'SHA-256 强校验',
                      backgroundColor: p.successContainer,
                      foregroundColor: p.onSuccessContainer,
                    ),
                  if (sizeText.isNotEmpty)
                    PrismStatusChip(
                      label: sizeText,
                      backgroundColor: p.surfaceBlock,
                      foregroundColor: p.textSecondary,
                    ),
                  if (rel.publishedAt.isNotEmpty)
                    PrismStatusChip(
                      label: rel.publishedAt,
                      backgroundColor: p.surfaceBlock,
                      foregroundColor: p.textSecondary,
                    ),
                  if (rel.sourceLabel.isNotEmpty)
                    PrismStatusChip(
                      label: rel.sourceLabel,
                      backgroundColor: p.surfaceBlock,
                      foregroundColor: p.textTertiary,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              PrismBlock(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: SingleChildScrollView(
                    child: rel.body.isEmpty
                        ? Text(
                            '${rel.name}\n暂无详细更新说明，可前往 Releases 页面查看完整更新记录。',
                            style: PrismTypography.footnote.copyWith(
                              color: p.textSecondary,
                            ),
                          )
                        : MarkdownBody(
                            data: rel.body,
                            styleSheet: MarkdownStyleSheet.fromTheme(
                              Theme.of(context),
                            ).copyWith(
                              p: PrismTypography.footnote.copyWith(
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
              if (downloading) ...<Widget>[
                const SizedBox(height: 12),
                PrismBlock(
                  color: p.accentContainer.withValues(alpha: 0.45),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              progress == null
                                  ? '正在连接国内加速节点…'
                                  : (progress.message.isNotEmpty
                                        ? progress.message
                                        : '${progress.sourceLabel}（${progress.attempt}/${progress.totalCandidates}）'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PrismTypography.caption1.copyWith(
                                color: p.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (progress != null && progress.receivedBytes > 0)
                            Text(
                              progress.totalBytes > 0
                                  ? '${_formatBytes(progress.receivedBytes)} / ${_formatBytes(progress.totalBytes)}'
                                  : _formatBytes(progress.receivedBytes),
                              style: PrismTypography.caption2.copyWith(
                                color: p.textSecondary,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: progress == null ||
                                  progress.phase == ApkDownloadPhase.verifying
                              ? null
                              : progress.fraction,
                          minHeight: 6,
                          color: p.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_needInstallPermission) ...<Widget>[
                const SizedBox(height: 12),
                PrismBlock(
                  color: p.warningContainer,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        '安装包已通过完整性校验，需先开启「允许安装来自此来源的应用」权限后继续安装。',
                        style: PrismTypography.caption1.copyWith(
                          color: p.onWarningContainer,
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonal(
                        onPressed: () async {
                          await NativeBridge.instance
                              .openInstallUnknownAppsSettings();
                        },
                        child: const Text(
                          '前往系统开启安装权限',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (error != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  error,
                  style: PrismTypography.caption1.copyWith(color: p.danger),
                ),
              ],
              const SizedBox(height: 16),
              if (rel.apkUrl.isNotEmpty) ...<Widget>[
                if (downloading)
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _minimizeToBackground,
                          icon: const Icon(
                            Icons.downloading_rounded,
                            size: 18,
                          ),
                          label: const Text(
                            '后台下载',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: widget.service.cancelDownload,
                          icon: const Icon(Icons.close_rounded, size: 18),
                          label: const Text(
                            '取消下载',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  FilledButton.icon(
                    onPressed: _startDownloadAndInstall,
                    icon: Icon(
                      downloadedPath != null
                          ? Icons.install_mobile_rounded
                          : Icons.download_rounded,
                      size: 18,
                    ),
                    label: Text(
                      downloadedPath != null
                          ? '立即安装 ${rel.tag}'
                          : '国内加速下载并安装',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                const SizedBox(height: 10),
              ],
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        unawaited(_openExternal(rel.htmlUrl));
                      },
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text(
                        '浏览器查看',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        downloading
                            ? '收起弹窗'
                            : (widget.isNewer ? '稍后再说' : '关闭'),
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
  }
}
