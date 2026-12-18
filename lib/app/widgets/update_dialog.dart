import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../core/design/prism.dart';
import '../../core/native/native_bridge.dart';
import '../../core/update/app_update_service.dart';

/// 展示统一的新版本/发行说明底部弹窗，支持国内多节点直连下载、SHA-256 强制校验与系统直装。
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
  CancelToken? _cancelToken;
  bool _downloading = false;
  ApkDownloadProgress? _progress;
  String? _downloadedPath;
  String? _error;
  bool _needInstallPermission = false;

  @override
  void dispose() {
    _cancelToken?.cancel('sheet_disposed');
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
    if (_downloading) return;
    if (_downloadedPath != null) {
      await _triggerInstall(_downloadedPath!);
      return;
    }

    final CancelToken token = CancelToken();
    setState(() {
      _cancelToken = token;
      _downloading = true;
      _error = null;
      _needInstallPermission = false;
      _progress = null;
    });

    try {
      final String apkPath = await widget.service.downloadAndVerifyApk(
        widget.release,
        cancelToken: token,
        onProgress: (ApkDownloadProgress p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadedPath = apkPath;
      });
      await _triggerInstall(apkPath);
    } on DioException catch (e) {
      if (!mounted) return;
      if (CancelToken.isCancel(e)) {
        setState(() {
          _downloading = false;
          _progress = null;
        });
        return;
      }
      setState(() {
        _downloading = false;
        _error = '下载中断，请重试或改用浏览器下载';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = e is StateError ? e.message : '下载或校验失败，请重试或使用浏览器下载';
      });
    }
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
        _error = '未能唤起系统安装器，请点击下方通过浏览器下载安装';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final AppReleaseInfo rel = widget.release;
    final String sizeText = _formatBytes(rel.sizeBytes);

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
          if (_downloading && _progress != null) ...<Widget>[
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
                          _progress!.message.isNotEmpty
                              ? _progress!.message
                              : '${_progress!.sourceLabel}（${_progress!.attempt}/${_progress!.totalCandidates}）',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PrismTypography.caption1.copyWith(
                            color: p.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (_progress!.receivedBytes > 0)
                        Text(
                          _progress!.totalBytes > 0
                              ? '${_formatBytes(_progress!.receivedBytes)} / ${_formatBytes(_progress!.totalBytes)}'
                              : _formatBytes(_progress!.receivedBytes),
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
                      value: _progress!.phase == ApkDownloadPhase.verifying
                          ? null
                          : _progress!.fraction,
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
                    child: const Text('前往系统开启安装权限'),
                  ),
                ],
              ),
            ),
          ],
          if (_error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: PrismTypography.caption1.copyWith(color: p.danger),
            ),
          ],
          const SizedBox(height: 16),
          if (rel.apkUrl.isNotEmpty) ...<Widget>[
            SizedBox(
              height: 44,
              child: _downloading
                  ? OutlinedButton.icon(
                      onPressed: () => _cancelToken?.cancel('user_cancelled'),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: const Text('取消下载'),
                    )
                  : FilledButton.icon(
                      onPressed: _startDownloadAndInstall,
                      icon: Icon(
                        _downloadedPath != null
                            ? Icons.install_mobile_rounded
                            : Icons.download_rounded,
                        size: 18,
                      ),
                      label: Text(
                        _downloadedPath != null
                            ? '立即安装 ${rel.tag}'
                            : '国内加速下载并安装',
                      ),
                    ),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: <Widget>[
              Expanded(
                child: SizedBox(
                  height: 42,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      unawaited(_openExternal(rel.htmlUrl));
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('浏览器查看'),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 42,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(widget.isNewer ? '稍后再说' : '关闭'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
