import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/config/app_meta.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../core/native/native_bridge.dart';
import '../../core/net/http_pool.dart';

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

/// 关于与零服务器 GitHub Releases 更新检查页。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  /// 语义化版本对比：返回 `> 0` 表示 `remoteTag` 更新，`0` 表示同版本，`< 0` 表示本地更新。
  static int compareSemver(String remoteTag, String currentVersion) {
    List<int> parse(String raw) {
      final String clean = raw
          .trim()
          .replaceFirst(RegExp(r'^[vV]'), '')
          .split(RegExp(r'[-+\s]'))
          .first;
      return clean
          .split('.')
          .map((String s) => int.tryParse(s) ?? 0)
          .toList(growable: false);
    }

    final List<int> r = parse(remoteTag);
    final List<int> c = parse(currentVersion);
    final int len = r.length > c.length ? r.length : c.length;
    for (int i = 0; i < len; i++) {
      final int rv = i < r.length ? r[i] : 0;
      final int cv = i < c.length ? c[i] : 0;
      if (rv != cv) return rv.compareTo(cv);
    }
    return 0;
  }

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _ReleaseInfo {
  const _ReleaseInfo({
    required this.tag,
    required this.name,
    required this.body,
    required this.htmlUrl,
    this.apkUrl = '',
    this.publishedAt = '',
    this.isPrerelease = false,
  });

  final String tag;
  final String name;
  final String body;
  final String htmlUrl;
  final String apkUrl;
  final String publishedAt;
  final bool isPrerelease;
}

class _AboutPageState extends State<AboutPage> {
  String _rawVersion = '1.0.0';
  String _version = '1.0.0';
  int _versionTapCount = 0;
  bool _checkingUpdate = false;
  String? _updateMessage;
  _ReleaseInfo? _latestRelease;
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

  _ReleaseInfo? _parseReleaseMap(Object? raw) {
    if (raw is! Map) return null;
    final String tag = '${raw['tag_name'] ?? ''}'.trim();
    if (tag.isEmpty) return null;
    String apkUrl = '';
    final Object? assets = raw['assets'];
    if (assets is List) {
      for (final Object? item in assets) {
        if (item is Map) {
          final String name = '${item['name'] ?? ''}'.toLowerCase();
          final String url = '${item['browser_download_url'] ?? ''}'.trim();
          if (name.endsWith('.apk') && url.isNotEmpty) {
            apkUrl = url;
            if (name.contains('arm64')) break;
          }
        }
      }
    }
    final String pub = '${raw['published_at'] ?? ''}'.trim();
    return _ReleaseInfo(
      tag: tag,
      name: '${raw['name'] ?? tag}'.trim(),
      body: '${raw['body'] ?? ''}'.trim(),
      htmlUrl: '${raw['html_url'] ?? '$kRepoUrl/releases'}'.trim(),
      apkUrl: apkUrl,
      publishedAt: pub.length >= 10 ? pub.substring(0, 10) : pub,
      isPrerelease: raw['prerelease'] == true,
    );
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

  void _showReleaseDialog(_ReleaseInfo rel, {required bool isNewer}) {
    final PrismPalette p = PrismPalette.of(context);
    showPrismSheet<void>(
      context: context,
      title: isNewer ? '发现新版本 ${rel.tag}' : '版本详情 ${rel.tag}',
      builder: (BuildContext ctx) {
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
                    label: isNewer ? '可更新' : '已是最新',
                    backgroundColor: isNewer
                        ? p.accentContainer
                        : p.successContainer,
                    foregroundColor: isNewer
                        ? p.onAccentContainer
                        : p.onSuccessContainer,
                  ),
                  if (rel.isPrerelease)
                    PrismStatusChip(
                      label: '预发布版',
                      backgroundColor: p.warningContainer,
                      foregroundColor: p.onWarningContainer,
                    ),
                  if (rel.publishedAt.isNotEmpty)
                    PrismStatusChip(
                      label: '发布于 ${rel.publishedAt}',
                      backgroundColor: p.surfaceBlock,
                      foregroundColor: p.textSecondary,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              PrismBlock(
                child: rel.body.isEmpty
                    ? Text(
                        '${rel.name}\n暂无详细更新说明，可前往 GitHub Releases 查看完整构建说明。',
                        style: PrismTypography.footnote.copyWith(
                          color: p.textSecondary,
                        ),
                      )
                    : MarkdownBody(
                        data: rel.body,
                        styleSheet: MarkdownStyleSheet.fromTheme(
                          Theme.of(ctx),
                        ).copyWith(
                          p: PrismTypography.footnote.copyWith(
                            color: p.textPrimary,
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              if (rel.apkUrl.isNotEmpty) ...<Widget>[
                SizedBox(
                  height: 44,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      unawaited(_openUrl(rel.apkUrl));
                    },
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('直接下载 APK 安装包'),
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
                          Navigator.of(ctx).pop();
                          unawaited(_openUrl(rel.htmlUrl));
                        },
                        icon: const Icon(Icons.open_in_new_rounded, size: 16),
                        label: const Text('前往 Releases'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 42,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final String link = rel.apkUrl.isNotEmpty
                              ? rel.apkUrl
                              : rel.htmlUrl;
                          await Clipboard.setData(ClipboardData(text: link));
                          if (!ctx.mounted) return;
                          Navigator.of(ctx).pop();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已复制下载链接')),
                            );
                          }
                        },
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('复制链接'),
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

  Future<void> _checkUpdates() async {
    if (_checkingUpdate) return;
    setState(() {
      _checkingUpdate = true;
      _updateMessage = '正在连接 GitHub Releases…';
    });
    final Options ghOpts = Options(
      headers: const <String, Object?>{
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
      },
      validateStatus: (int? s) => s != null && s < 500,
    );
    try {
      _ReleaseInfo? release;
      final Response<dynamic> latestRes = await HttpPool.instance.publicDio
          .get<dynamic>(
            'https://api.github.com/repos/$kRepoOwner/$kRepoName/releases/latest',
            options: ghOpts,
          );
      if (latestRes.statusCode == 200) {
        release = _parseReleaseMap(latestRes.data);
      } else if (latestRes.statusCode == 404) {
        // 尚无正式版时回退查询含预发布在内的最近一次 Release
        final Response<dynamic> listRes = await HttpPool.instance.publicDio
            .get<dynamic>(
              'https://api.github.com/repos/$kRepoOwner/$kRepoName/releases?per_page=1',
              options: ghOpts,
            );
        if (listRes.statusCode == 200 &&
            listRes.data is List &&
            (listRes.data as List).isNotEmpty) {
          release = _parseReleaseMap((listRes.data as List).first);
        }
      } else if (latestRes.statusCode == 403) {
        if (!mounted) return;
        setState(() => _updateMessage = 'GitHub API 访问受限，请稍后再试或点击下方仓库查看');
        return;
      }

      if (!mounted) return;
      if (release == null) {
        setState(() {
          _latestRelease = null;
          _hasUpdate = false;
          _updateMessage = '当前 v$_rawVersion · 仓库尚无正式发行版（已是最新构建）';
        });
        return;
      }

      final int cmp = AboutPage.compareSemver(release.tag, _rawVersion);
      final bool isNewer = cmp > 0;
      setState(() {
        _latestRelease = release;
        _hasUpdate = isNewer;
        _updateMessage = isNewer
            ? '发现新版本 ${release!.tag}（当前 v$_rawVersion）· 点击查看下载'
            : '当前已是最新版本（v$_rawVersion · 远程 ${release!.tag}）';
      });
      if (isNewer) {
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
                const SizedBox(height: PrismSpacing.md),
                PrismBlock(
                  child: Row(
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
                ),
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.cardGap),
          PrismListGroup(
            children: <Widget>[
              PrismListTile(
                title: _hasUpdate ? '发现新版本 ${_latestRelease?.tag ?? ''}' : '检查更新',
                subtitle: _updateMessage ?? '直连 GitHub Releases 检查最新版本与更新日志',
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
