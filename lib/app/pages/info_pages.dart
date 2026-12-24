import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/config/app_meta.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../core/native/native_bridge.dart';
import '../../core/storage/hot_cache.dart';
import '../../core/update/app_update_service.dart';
import '../widgets/update_dialog.dart';

/// 隐私说明页（直接渲染仓库根目录 PRIVACY.md）。
class PrivacyPage extends StatefulWidget {
  const PrivacyPage({super.key});

  @override
  State<PrivacyPage> createState() => _PrivacyPageState();
}

class _PrivacyPageState extends State<PrivacyPage> {
  late Future<String> _docFuture = rootBundle.loadString('PRIVACY.md');

  void _retry() {
    setState(() {
      _docFuture = rootBundle.loadString('PRIVACY.md');
    });
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismPageScaffold(
      skinPage: PrismSkinPage.profile,
      appBar: AppBar(title: const Text('隐私说明')),
      body: FutureBuilder<String>(
        future: _docFuture,
        builder: (BuildContext context, AsyncSnapshot<String> snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '隐私说明加载失败',
                      style: PrismTypography.body.copyWith(color: p.textPrimary),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _retry, child: const Text('重试')),
                  ],
                ),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.all(PrismSpacing.pageHorizontal),
            child: PrismCard(
              child: MarkdownBody(
                data: snap.data!,
                styleSheet: MarkdownStyleSheet.fromTheme(
                  Theme.of(context),
                ).copyWith(
                  p: PrismTypography.body.copyWith(color: p.textPrimary),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 弹出官方 QQ 交流反馈群弹窗（展示二维码、一键拉起 QQ、复制群号与隐私提醒）。
Future<void> showQqGroupSheet(BuildContext context) {
  return showPrismSheet<void>(
    context: context,
    title: '加入 QQ 交流群',
    builder: (BuildContext ctx) {
      final PrismPalette p = PrismPalette.of(ctx);
      Future<void> copyNumber() async {
        await Clipboard.setData(const ClipboardData(text: kQqGroupNumber));
        if (!ctx.mounted) return;
        ScaffoldMessenger.of(ctx)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('已复制群号 $kQqGroupNumber，可打开 QQ 搜索加群')),
          );
      }

      Future<void> openQq() async {
        final bool ok = await NativeBridge.instance.openExternalUrl(
          kQqGroupJoinUrl.isNotEmpty ? kQqGroupJoinUrl : kQqGroupDeepLink,
        );
        if (!ok && ctx.mounted) {
          await copyNumber();
        }
      }

      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Center(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.divider),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(
                    'assets/icons/qq_group_qr.jpg',
                    width: 212,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => SizedBox(
                      width: 212,
                      height: 160,
                      child: Center(
                        child: Text(
                          '群号：$kQqGroupNumber',
                          style: PrismTypography.headline.copyWith(
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: PrismSpacing.md),
            Text(
              kQqGroupName,
              textAlign: TextAlign.center,
              style: PrismTypography.title3.copyWith(color: p.textPrimary),
            ),
            const SizedBox(height: 4),
            Text(
              '群号：$kQqGroupNumber',
              textAlign: TextAlign.center,
              style: PrismTypography.subheadline.copyWith(
                color: p.textSecondary,
              ),
            ),
            const SizedBox(height: PrismSpacing.md),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: copyNumber,
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text(
                      '复制群号',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: openQq,
                    icon: const Icon(Icons.forum_outlined, size: 18),
                    label: const Text(
                      '打开 QQ 加群',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: PrismSpacing.sm),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: ShapeDecoration(
                color: p.warningContainer,
                shape: PrismShape.rounded(PrismRadius.sm),
              ),
              child: Text(
                '隐私提示：反馈问题请勿在群内发送统一认证密码、通行密钥、未脱敏诊断日志或完整宿舍门牌号。',
                style: PrismTypography.caption1.copyWith(
                  color: p.onWarningContainer,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// 关于与国内多源竞速更新检查页。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  /// 语义化版本对比：返回 `> 0` 表示 `remoteTag` 更新，`0` 表示同版本，`< 0` 表示本地更新。
  static int compareSemver(String remoteTag, String currentVersion) =>
      AppUpdateService.compareSemver(remoteTag, currentVersion);

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  static bool _appLicenseRegistered = false;

  String _rawVersion = kAppVersion;
  String _version = kAppVersion;
  int _versionTapCount = 0;
  Timer? _versionTapResetTimer;
  bool _checkingUpdate = false;
  String? _updateMessage;
  AppReleaseInfo? _latestRelease;
  bool _hasUpdate = false;

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
  }

  @override
  void dispose() {
    _versionTapResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadPackageInfo() async {
    try {
      final PackageInfo info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _rawVersion = info.version;
        _version = '${info.version} (${info.buildNumber})';
      });
    } catch (_) {
      // 测试环境保留默认版本号
    }
  }

  void _onVersionTap() {
    _versionTapResetTimer?.cancel();
    _versionTapResetTimer = Timer(const Duration(milliseconds: 2500), () {
      _versionTapCount = 0;
    });
    _versionTapCount++;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final bool currentlyEnabled = AppLog.instance.isEnabled;
    if (_versionTapCount >= 5) {
      _versionTapCount = 0;
      _versionTapResetTimer?.cancel();
      final bool next = !currentlyEnabled;
      AppLog.instance.setDiagnosticsEnabled(next);
      unawaited(
        HotCache.instance.put('settings', AppLog.enabledCacheKey, next),
      );
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              next
                  ? '已开启诊断日志功能，可在下方或「我的」中查看与导出'
                  : '已关闭诊断日志功能',
            ),
          ),
        );
      return;
    }
    if (!currentlyEnabled && _versionTapCount >= 3) {
      final int remain = 5 - _versionTapCount;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(milliseconds: 1200),
            content: Text('再点击 $remain 次开启诊断日志功能'),
          ),
        );
    }
  }

  Future<void> _openUrl(String url) async {
    final bool ok = await NativeBridge.instance.openExternalUrl(url);
    if (!ok && mounted) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已复制链接到剪贴板，请在浏览器中打开')),
      );
    }
  }

  void _showLicenses() {
    if (!_appLicenseRegistered) {
      _appLicenseRegistered = true;
      LicenseRegistry.addLicense(() async* {
        yield const LicenseEntryWithLineBreaks(
          <String>['$kAppName ($kAppLicenseName)'],
          '$kAppName — $kAppDisclaimer\n\n'
          'Copyright (C) 2026 $kAppAuthor\n'
          'Repository: $kRepoUrl\n\n'
          '本应用原创源代码采用 GNU General Public License v3.0 协议开源。\n'
          '$kAppAssetLicenseNotice',
        );
      });
    }
    showLicensePage(
      context: context,
      applicationName: kAppName,
      applicationVersion: 'v$_version · $kAppLicenseName',
      applicationLegalese: '© 2026 $kAppAuthor · $kAppDisclaimer',
      applicationIcon: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.asset(
            'assets/icons/app_icon.png',
            width: 48,
            height: 48,
            errorBuilder: (_, _, _) => const Icon(Icons.school_rounded, size: 42),
          ),
        ),
      ),
    );
  }

  void _showReleaseDialog(AppReleaseInfo rel, {required bool isNewer}) {
    unawaited(
      showAppUpdateSheet(
        context,
        release: rel,
        currentVersion: _rawVersion,
        isNewer: isNewer,
      ),
    );
  }

  Future<void> _checkUpdates() async {
    if (_checkingUpdate) return;
    setState(() {
      _checkingUpdate = true;
      _updateMessage = '正在并发探测国内加速更新源…';
    });
    try {
      final UpdateCheckResult res = await AppUpdateService.instance
          .checkLatest();
      if (!mounted) return;
      if (res.errorMessage != null) {
        setState(() {
          _latestRelease = null;
          _hasUpdate = false;
          _updateMessage = res.errorMessage;
        });
        return;
      }
      final AppReleaseInfo? release = res.release;
      if (release == null) {
        setState(() {
          _latestRelease = null;
          _hasUpdate = false;
          _updateMessage = '当前 v${res.currentVersion} · 仓库尚无正式发行版（已是最新构建）';
        });
        return;
      }

      setState(() {
        _rawVersion = res.currentVersion;
        _latestRelease = release;
        _hasUpdate = res.isNewer;
        _updateMessage = res.isNewer
            ? '发现新版本 ${release.tag}（${release.sourceLabel}）· 点击应用内直装'
            : '当前已是最新版本（v${res.currentVersion} · 远程 ${release.tag}）';
      });
      if (res.isNewer) {
        unawaited(AppUpdateService.instance.markVersionPrompted(release.tag));
        _showReleaseDialog(release, isNewer: true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _updateMessage = '检查更新失败，请检查网络连接后重试');
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismPageScaffold(
      skinPage: PrismSkinPage.profile,
      appBar: AppBar(title: const Text('关于')),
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
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.asset(
                    'assets/icons/app_icon.png',
                    width: 72,
                    height: 72,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.school_rounded,
                      size: 56,
                      color: p.accent,
                    ),
                  ),
                ),
                const SizedBox(height: PrismSpacing.sm),
                Text(
                  kAppName,
                  style: PrismTypography.title2.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: 4),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _onVersionTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: ValueListenableBuilder<bool>(
                      valueListenable: AppLog.instance.diagnosticsEnabled,
                      builder: (BuildContext context, bool diagOn, _) {
                        return Text(
                          diagOn
                              ? '版本 $_version · $kAppChannel · 诊断已开启'
                              : '版本 $_version · $kAppChannel',
                          style: PrismTypography.footnote.copyWith(
                            color: diagOn ? p.accent : p.textSecondary,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: <Widget>[
                    PrismStatusChip(
                      label: '$kAppLicenseName 开源',
                      backgroundColor: p.accentContainer,
                      foregroundColor: p.onAccentContainer,
                    ),
                    PrismStatusChip(
                      label: '非学校官方 · 零中转',
                      backgroundColor: p.surfaceBlock,
                      foregroundColor: p.textSecondary,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '$kAppDisclaimer。全程零定位权限，无任何第三方服务器中转，所有凭据与课程数据仅加密保存在本机。',
                  textAlign: TextAlign.center,
                  style: PrismTypography.caption1.copyWith(
                    color: p.textSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: PrismSpacing.md),
                PrismBlock(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text(
                            '核心开发者',
                            style: PrismTypography.footnote.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                          Text(
                            kAppAuthor,
                            style: PrismTypography.headline.copyWith(
                              color: p.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text(
                            '开源协议',
                            style: PrismTypography.footnote.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                          Text(
                            kAppLicenseName,
                            style: PrismTypography.footnote.copyWith(
                              color: p.accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      Divider(height: 16, color: p.divider),
                      Text(
                        '核心特性一览',
                        style: PrismTypography.caption1.copyWith(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '• 统一身份认证单飞锁与教务节流，校内外自动直连 / WebVPN\n'
                        '• 首页实时课表、4 尺寸 Bento 桌面小组件与全端考试联动\n'
                        '• 学业概览与成绩单检索、二课五育预警、电费与作息实时跟进\n'
                        '• 国内多源并发检查更新（兼容 VPN），强制 SHA-256 校验直装',
                        style: PrismTypography.caption1.copyWith(
                          color: p.textSecondary,
                          height: 1.45,
                        ),
                      ),
                      Divider(height: 16, color: p.divider),
                      Text(
                        '开源与素材版权声明',
                        style: PrismTypography.caption1.copyWith(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        kAppAssetLicenseNotice,
                        style: PrismTypography.caption2.copyWith(
                          color: p.textTertiary,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.cardGap),
          ValueListenableBuilder<AppUpdateDownloadState>(
            valueListenable: AppUpdateService.instance.downloadState,
            builder: (BuildContext context, AppUpdateDownloadState dl, _) {
              return ValueListenableBuilder<bool>(
                valueListenable: AppLog.instance.diagnosticsEnabled,
                builder: (BuildContext context, bool diagEnabled, _) {
                  final AppReleaseInfo? activeRel =
                      (dl.isActive || dl.isReady)
                      ? dl.release
                      : _latestRelease;
                  final bool isDownloading = dl.isActive && dl.release != null;
                  final bool isReady = dl.isReady && dl.release != null;
                  final String updateTitle = isReady
                      ? '安装包已就绪 ${dl.release!.tag}'
                      : isDownloading
                      ? '正在后台下载 ${dl.release!.tag}'
                      : (_hasUpdate
                            ? '发现新版本 ${_latestRelease?.tag ?? ''}'
                            : '检查更新');
                  final String updateSubtitle = isReady
                      ? '已通过 SHA-256 校验 · 点击立即安装'
                      : isDownloading
                      ? (dl.percent != null
                            ? '下载进度 ${dl.percent}% · 点击查看详情'
                            : '正在连接下载节点 · 点击查看详情')
                      : (_updateMessage ?? '国内多源竞速检查 · 后台下载与 SHA-256 直装');

                  return PrismListGroup(
                    children: <Widget>[
                      PrismListTile(
                        title: updateTitle,
                        subtitle: updateSubtitle,
                        leadingIcon: isReady
                            ? Icons.install_mobile_rounded
                            : (isDownloading
                                  ? Icons.downloading_rounded
                                  : Icons.system_update_outlined),
                        leadingTint: (isReady || _hasUpdate)
                            ? p.success
                            : p.accent,
                        minimalIcon: true,
                        trailing: _checkingUpdate
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : isReady
                            ? PrismStatusChip(
                                label: '去安装',
                                backgroundColor: p.successContainer,
                                foregroundColor: p.onSuccessContainer,
                              )
                            : isDownloading
                            ? PrismStatusChip(
                                label: dl.percent != null
                                    ? '${dl.percent}%'
                                    : '下载中',
                                backgroundColor: p.accentContainer,
                                foregroundColor: p.onAccentContainer,
                              )
                            : _hasUpdate
                            ? PrismStatusChip(
                                label: '去更新',
                                backgroundColor: p.accentContainer,
                                foregroundColor: p.onAccentContainer,
                              )
                            : null,
                        onTap: () {
                          if ((isDownloading || isReady) && activeRel != null) {
                            _showReleaseDialog(activeRel, isNewer: true);
                          } else if (_hasUpdate && _latestRelease != null) {
                            _showReleaseDialog(_latestRelease!, isNewer: true);
                          } else {
                            unawaited(_checkUpdates());
                          }
                        },
                      ),
                      if (_latestRelease != null &&
                          !_hasUpdate &&
                          !isDownloading &&
                          !isReady)
                        PrismListTile(
                          title: '查看当前版本发行说明',
                          subtitle:
                              '${_latestRelease!.tag} · ${_latestRelease!.publishedAt}',
                          leadingIcon: Icons.article_outlined,
                          minimalIcon: true,
                          onTap: () => _showReleaseDialog(
                            _latestRelease!,
                            isNewer: false,
                          ),
                        ),
                      if (diagEnabled)
                        PrismListTile(
                          title: '诊断与本地日志',
                          subtitle: '脱敏保存在本机，可主动导出或关闭',
                          leadingIcon: Icons.bug_report_outlined,
                          leadingTint: p.accent,
                          minimalIcon: true,
                          onTap: () => context.push('/settings/diagnostics'),
                        ),
                      PrismListTile(
                        title: '隐私说明',
                        subtitle: '本地优先、零中转、零定位权限与合理使用说明',
                        leadingIcon: Icons.privacy_tip_outlined,
                        minimalIcon: true,
                        onTap: () => context.push('/settings/privacy'),
                      ),
                      PrismListTile(
                        title: '开源许可与第三方依赖',
                        subtitle: '$kAppLicenseName 声明及开源组件许可清单',
                        leadingIcon: Icons.gavel_rounded,
                        minimalIcon: true,
                        onTap: _showLicenses,
                      ),
                      PrismListTile(
                        title: '加入 QQ 交流群',
                        subtitle: '$kQqGroupName · 群号 $kQqGroupNumber',
                        leadingIcon: Icons.forum_outlined,
                        minimalIcon: true,
                        onTap: () => unawaited(showQqGroupSheet(context)),
                      ),
                      PrismListTile(
                        title: 'GitHub 开源仓库与反馈',
                        subtitle: '$kRepoOwner/$kRepoName · 源码、发行版与 Discussions',
                        leadingIcon: Icons.code_rounded,
                        minimalIcon: true,
                        onTap: () => _openUrl(kRepoUrl),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}
