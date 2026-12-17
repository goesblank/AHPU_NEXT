import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/config/app_meta.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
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

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _version = '1.0.0';
  int _versionTapCount = 0;
  bool _checkingUpdate = false;
  String? _updateMessage;

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
  }

  Future<void> _loadPackageInfo() async {
    try {
      final PackageInfo info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => _version = '${info.version} (${info.buildNumber})');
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

  Future<void> _checkUpdates() async {
    if (_checkingUpdate) return;
    setState(() {
      _checkingUpdate = true;
      _updateMessage = null;
    });
    try {
      final Response<dynamic> res = await HttpPool.instance.publicDio.get<dynamic>(
        'https://api.github.com/repos/$kRepoOwner/$kRepoName/releases/latest',
      );
      if (!mounted) return;
      if (res.data is Map) {
        final Map<dynamic, dynamic> map = res.data as Map<dynamic, dynamic>;
        final String tag = '${map['tag_name'] ?? ''}'.trim();
        setState(() {
          _updateMessage = tag.isEmpty ? '当前已是最新版本' : '最新发布版本：$tag';
        });
      } else {
        setState(() => _updateMessage = '当前已是最新版本');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _updateMessage = '暂未检测到新版本或网络不可达');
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
                title: '检查更新',
                subtitle: _updateMessage ?? '直连 GitHub Releases 检查最新版本',
                leadingIcon: Icons.system_update_outlined,
                leadingTint: p.accent,
                trailing: _checkingUpdate
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
                onTap: _checkUpdates,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Phase 4/5 业务模块迁移期过渡占位页。
class FeaturePlaceholderPage extends StatelessWidget {
  const FeaturePlaceholderPage({
    super.key,
    required this.title,
    required this.phaseHint,
  });

  final String title;
  final String phaseHint;

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Padding(
        padding: const EdgeInsets.all(PrismSpacing.pageHorizontal),
        child: PrismCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: PrismTypography.title3.copyWith(color: p.textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                phaseHint,
                style: PrismTypography.body.copyWith(color: p.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
