import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/config/app_meta.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../core/native/native_bridge.dart';
import '../../core/update/app_update_service.dart';
import '../widgets/update_dialog.dart';

/// 隐私说明页（直接渲染仓库根目录 PRIVACY.md）。
class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('隐私说明')),
      body: FutureBuilder<String>(
        future: rootBundle.loadString('PRIVACY.md'),
        builder: (BuildContext context, AsyncSnapshot<String> snap) {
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
  String _rawVersion = '0.1.0';
  String _version = '0.1.0';
  int _versionTapCount = 0;
  bool _checkingUpdate = false;
  String? _updateMessage;
  AppReleaseInfo? _latestRelease;
  bool _hasUpdate = false;

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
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
    _versionTapCount++;
    if (_versionTapCount >= 5) {
      _versionTapCount = 0;
      AppLog.instance.verboseConsole = !AppLog.instance.verboseConsole;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLog.instance.verboseConsole
                ? '已开启详细诊断控制台输出'
                : '已关闭详细诊断控制台输出',
          ),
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
    return Scaffold(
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
                  onTap: _onVersionTap,
                  child: Text(
                    '版本 $_version · $kAppChannel',
                    style: PrismTypography.footnote.copyWith(
                      color: p.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '面向安徽工程大学打造的独立原生校园客户端，零第三方服务器中转，所有凭据与课程数据仅保存在本机。',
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
                      Divider(height: 16, color: p.divider),
                      Text(
                        'v0.1.0 核心特性',
                        style: PrismTypography.caption1.copyWith(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '• 统一身份认证单飞锁与教务防抖节流，校内外自动直连 / WebVPN\n'
                        '• 实时三态首页课表、结课与早八提示、4 尺寸自动推进桌面小组件\n'
                        '• 培养计划与全学期成绩多级兜底解析、二课五育预警、电费与课前天气\n'
                        '• 国内多节点并发竞速检查更新，强制 64 位 SHA-256 校验直装',
                        style: PrismTypography.caption1.copyWith(
                          color: p.textSecondary,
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
          PrismListGroup(
            children: <Widget>[
              PrismListTile(
                title: _hasUpdate ? '发现新版本 ${_latestRelease?.tag ?? ''}' : '检查更新',
                subtitle: _updateMessage ?? '国内多源竞速检查 · SHA-256 强制校验直装',
                leadingIcon: Icons.system_update_outlined,
                leadingTint: _hasUpdate ? p.success : p.accent,
                minimalIcon: true,
                trailing: _checkingUpdate
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : _hasUpdate
                    ? PrismStatusChip(
                        label: '去更新',
                        backgroundColor: p.accentContainer,
                        foregroundColor: p.onAccentContainer,
                      )
                    : null,
                onTap: () {
                  if (_hasUpdate && _latestRelease != null) {
                    _showReleaseDialog(_latestRelease!, isNewer: true);
                  } else {
                    unawaited(_checkUpdates());
                  }
                },
              ),
              if (_latestRelease != null && !_hasUpdate)
                PrismListTile(
                  title: '查看当前版本发行说明',
                  subtitle: '${_latestRelease!.tag} · ${_latestRelease!.publishedAt}',
                  leadingIcon: Icons.article_outlined,
                  minimalIcon: true,
                  onTap: () =>
                      _showReleaseDialog(_latestRelease!, isNewer: false),
                ),
              PrismListTile(
                title: 'GitHub 开源仓库',
                subtitle: '$kRepoOwner/$kRepoName · 发行版与问题反馈',
                leadingIcon: Icons.code_rounded,
                minimalIcon: true,
                onTap: () => _openUrl('$kRepoUrl/releases'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
