import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/design/prism.dart';
import '../../core/native/native_bridge.dart';
import 'skin_diy_page.dart';

/// 外观、全覆盖主题皮肤中心、DIY 换肤工坊、纯黑 OLED、自定义种子色与 8 款应用图标原地切换设置页。
class AppearancePage extends StatefulWidget {
  const AppearancePage({
    super.key,
    required this.themeController,
    this.initialImportPath,
    this.skinStore,
  });

  final PrismThemeController themeController;

  /// 由外部（QQ 群/文件管理器）点击 `.ahputheme` 文件带入的待安装路径。
  final String? initialImportPath;
  final PrismSkinStore? skinStore;

  @override
  State<AppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends State<AppearancePage> {
  AppIconPreset _activeIcon = AppIconPreset.defaultIcon;
  bool _switchingIcon = false;
  bool _handledInitialImport = false;

  PrismSkinStore get _store => widget.skinStore ?? PrismSkinStore.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCurrentIcon());
    if (!_store.loaded) {
      unawaited(
        _store.loadInstalledSkins().then((_) {
          if (mounted) widget.themeController.notifySkinAssetsReloaded();
        }),
      );
    }
    if (widget.initialImportPath != null &&
        widget.initialImportPath!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _handledInitialImport) return;
        _handledInitialImport = true;
        unawaited(_openImportPreview(widget.initialImportPath!.trim()));
      });
    }
  }

  Future<void> _loadCurrentIcon() async {
    final AppIconPreset icon = await NativeBridge.instance.getAppIcon();
    if (!mounted) return;
    setState(() => _activeIcon = icon);
  }

  Future<void> _selectIcon(AppIconPreset preset) async {
    if (_switchingIcon || preset == _activeIcon) return;
    setState(() => _switchingIcon = true);
    final bool ok = await NativeBridge.instance.setAppIcon(preset);
    if (!mounted) return;
    setState(() {
      _switchingIcon = false;
      if (ok) _activeIcon = preset;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '已原地切换桌面图标为「${preset.label}」，部分桌面需数秒刷新'
              : '当前环境不支持原生图标切换（仅 Android 实机生效）',
        ),
      ),
    );
  }

  Future<void> _pickAndImportArchive() async {
    // 1) Android 优先使用原生 SAF `ACTION_OPEN_DOCUMENT`（零存储权限，杜绝 .ahputheme 被灰显屏蔽）
    final NativePickedFile nativeRes = await NativeBridge.instance
        .pickSkinFile();
    if (!mounted) return;
    if (nativeRes.cancelled) return;
    if (nativeRes.ok && nativeRes.path.isNotEmpty) {
      await _openImportPreview(nativeRes.path);
      return;
    }
    if (!nativeRes.unsupported &&
        nativeRes.error != null &&
        nativeRes.error!.isNotEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(nativeRes.error!)));
      return;
    }

    // 2) 非 Android 平台或测试环境：直接用 FileType.any（禁止对未注册后缀 .ahputheme 使用 FileType.custom）
    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        type: FileType.any,
        withData: true,
      );
      if (picked == null || !mounted) return;
      String? path = picked.path;
      if ((path == null || path.isEmpty) && picked.bytes != null) {
        final Directory tmp = await getTemporaryDirectory();
        final File out = File(
          '${tmp.path}${Platform.pathSeparator}picked_skin_${DateTime.now().millisecondsSinceEpoch}.ahputheme',
        );
        await out.writeAsBytes(picked.bytes!, flush: true);
        path = out.path;
      }
      if (path == null || path.isEmpty || !mounted) return;
      await _openImportPreview(path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('打开文件选择器失败：$e')));
    }
  }

  Future<void> _openImportPreview(String filePath) async {
    final PrismSkinManifest? installed = await showSkinImportPreviewSheet(
      context,
      filePath: filePath,
      themeController: widget.themeController,
      store: _store,
    );
    if (installed != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已安装并启用皮肤包「${installed.name}」')),
      );
    }
  }

  Future<void> _openDiyStudio({
    PrismSkinManifest? editing,
    PrismSkinManifest? cloneFrom,
  }) async {
    await Navigator.of(context).push<PrismSkinManifest>(
      MaterialPageRoute<PrismSkinManifest>(
        builder: (_) => SkinDiyPage(
          themeController: widget.themeController,
          editing: editing,
          cloneFrom: cloneFrom,
          store: _store,
        ),
      ),
    );
  }

  Future<void> _exportExternalSkin(PrismSkinManifest skin) async {
    try {
      final File file = await _store.exportSkinArchive(skin.id);
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path)],
          subject: 'AHPU Next 主题皮肤包：${skin.name}',
        ),
      );
    } on PrismSkinException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('导出皮肤包失败：$e')));
    }
  }

  Future<void> _confirmDeleteSkin(PrismSkinManifest skin) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text('卸载「${skin.name}」？'),
        content: const Text('卸载后将删除本地解压素材，若当前正在使用会自动切回默认主题。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认卸载'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _store.deleteSkin(skin.id);
    widget.themeController.clearActiveSkinIf(skin.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已卸载皮肤包「${skin.name}」')),
    );
  }

  static Color? _parseHexColor(String raw) {
    final String cleaned = raw.trim().replaceFirst('#', '').toUpperCase();
    if (!RegExp(r'^[0-9A-F]{6}$').hasMatch(cleaned)) return null;
    final int? rgb = int.tryParse(cleaned, radix: 16);
    if (rgb == null) return null;
    return Color(0xFF000000 | rgb);
  }

  static String _toHex6(Color c) {
    final int rgb = c.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  void _openCustomSeedSheet(PrismThemeConfig cfg) {
    final String initialHex = _toHex6(cfg.effectiveSeedColor).substring(1);
    Color? preview = cfg.effectiveSeedColor;
    String? error;
    const List<Color> quickSwatches = <Color>[
      Color(0xFF5BA8F7),
      Color(0xFFF48FB1),
      Color(0xFFF6C445),
      Color(0xFF2563EB),
      Color(0xFF059669),
      Color(0xFFE11D48),
      Color(0xFF7C3AED),
      Color(0xFF5B7C99),
    ];

    showPrismSheet<void>(
      context: context,
      title: '自定义主题种子色',
      builder: (BuildContext ctx) {
        return PrismDisposableScope<TextEditingController>(
          create: () => TextEditingController(text: initialHex),
          onDispose: (TextEditingController c) => c.dispose(),
          builder: (BuildContext ctx, TextEditingController ctrl) {
            return StatefulBuilder(
              builder: (BuildContext ctx, StateSetter setSheetState) {
                final PrismPalette p = PrismPalette.of(ctx);
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: quickSwatches.map((Color c) {
                          final bool active =
                              preview != null &&
                              preview!.toARGB32() == c.toARGB32();
                          return GestureDetector(
                            onTap: () {
                              final String hex = _toHex6(c).substring(1);
                              ctrl.text = hex;
                              setSheetState(() {
                                preview = c;
                                error = null;
                              });
                            },
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: c,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: active
                                      ? p.textPrimary
                                      : Colors.transparent,
                                  width: 2.2,
                                ),
                              ),
                              child: active
                                  ? Icon(
                                      Icons.check_rounded,
                                      size: 18,
                                      color:
                                          PrismPalette.contrastRatio(
                                                Colors.white,
                                                c,
                                              ) >=
                                              4.5
                                          ? Colors.white
                                          : const Color(0xFF0B0E14),
                                    )
                                  : null,
                            ),
                          );
                        }).toList(growable: false),
                      ),
                      const SizedBox(height: PrismSpacing.md),
                      Row(
                        children: <Widget>[
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: preview ?? p.accent,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: p.divider),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: ctrl,
                              maxLength: 7,
                              decoration: InputDecoration(
                                prefixText: '#',
                                labelText: '十六进制色值（如 5BA8F7）',
                                counterText: '',
                                errorText: error,
                              ),
                              onChanged: (String value) {
                                final Color? parsed = _parseHexColor(value);
                                setSheetState(() {
                                  preview = parsed;
                                  error = value.trim().isEmpty || parsed != null
                                      ? null
                                      : '请输入 6 位有效十六进制色值';
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '所有衍生文本、按钮与状态色将自动按 WCAG AA ≥ 4.5:1 进行对比度校准。',
                        style: PrismTypography.caption2.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: PrismSpacing.md),
                      FilledButton(
                        onPressed: () {
                          final Color? parsed = _parseHexColor(ctrl.text);
                          if (parsed == null) {
                            setSheetState(() => error = '请输入 6 位有效十六进制色值');
                            return;
                          }
                          Navigator.of(ctx).pop();
                          widget.themeController.setCustomSeedColor(parsed);
                        },
                        child: const Text('应用自定义主题色'),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildSkinPackTile(
    BuildContext context, {
    required PrismPalette p,
    required PrismSkinManifest pack,
    required bool active,
  }) {
    final Color seed = pack.effectiveSeedColor;
    final bool isDarkPack =
        pack.preferredMode == ThemeMode.dark || pack.pureBlackDark;
    final String? coverPath = pack.isExternal
        ? pack.resolveAssetFilePath(
            pack.assets.coverImage ??
                pack.assets.heroCardMascot ??
                pack.assets.homeHeaderArt ??
                pack.assets.globalBackground,
          )
        : null;
    final File? coverFile =
        coverPath != null && File(coverPath).existsSync() ? File(coverPath) : null;

    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: PrismPressSurface(
        radius: PrismRadius.md,
        onTap: () => widget.themeController.applySkinPack(pack),
        onLongPress: pack.isExternal ? () => _showSkinActionSheet(pack) : null,
        child: Container(
          width: 132,
          padding: const EdgeInsets.all(10),
          decoration: ShapeDecoration(
            color: p.surfaceCard,
            shape: PrismShape.rounded(
              PrismRadius.md,
              side: BorderSide(
                color: active ? p.accent : p.divider,
                width: active ? 2.0 : 1.0,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  if (coverFile != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(
                        coverFile,
                        width: 28,
                        height: 28,
                        fit: BoxFit.cover,
                        cacheWidth: 84,
                        errorBuilder: (_, _, _) => Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: seed,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    )
                  else ...<Widget>[
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: seed,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: pack.pureBlackDark
                            ? const Color(0xFF000000)
                            : (isDarkPack
                                  ? const Color(0xFF191B1F)
                                  : const Color(0xFFF2F3F7)),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: p.divider),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (pack.isExternal)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _showSkinActionSheet(pack),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Icon(
                          Icons.more_horiz_rounded,
                          size: 16,
                          color: p.textSecondary,
                        ),
                      ),
                    )
                  else if (active)
                    Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: p.accent,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                pack.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PrismTypography.footnote.copyWith(
                  color: p.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                pack.isExternal
                    ? '本地包 · ${pack.configuredSlotCount} 槽位'
                    : '${pack.colorStyle.label} · ${pack.surfaceStyle.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PrismTypography.caption2.copyWith(
                  color: active ? p.accent : p.textSecondary,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSkinActionSheet(PrismSkinManifest skin) {
    showPrismSheet<void>(
      context: context,
      title: skin.name,
      builder: (BuildContext ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: PrismListGroup(
          children: <Widget>[
            PrismListTile(
              title: '立即启用此皮肤',
              leadingIcon: Icons.check_circle_outline_rounded,
              minimalIcon: true,
              onTap: () {
                Navigator.of(ctx).pop();
                widget.themeController.applySkinPack(skin);
              },
            ),
            PrismListTile(
              title: 'DIY 编辑素材与文案',
              leadingIcon: Icons.palette_outlined,
              minimalIcon: true,
              onTap: () {
                Navigator.of(ctx).pop();
                unawaited(_openDiyStudio(editing: skin));
              },
            ),
            PrismListTile(
              title: '以此为模板创建新 DIY 皮肤',
              subtitle: '保留原皮肤，复制配色与素材二次创作',
              leadingIcon: Icons.copy_all_rounded,
              minimalIcon: true,
              onTap: () {
                Navigator.of(ctx).pop();
                unawaited(_openDiyStudio(cloneFrom: skin));
              },
            ),
            PrismListTile(
              title: '导出分享 (.ahputheme)',
              subtitle: '打包分享给 QQ 群友一键导入安装',
              leadingIcon: Icons.ios_share_rounded,
              minimalIcon: true,
              onTap: () {
                Navigator.of(ctx).pop();
                unawaited(_exportExternalSkin(skin));
              },
            ),
            PrismListTile(
              title: '卸载并删除本地文件',
              leadingIcon: Icons.delete_outline_rounded,
              minimalIcon: true,
              onTap: () {
                Navigator.of(ctx).pop();
                unawaited(_confirmDeleteSkin(skin));
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);

    return PrismPageScaffold(
      skinPage: PrismSkinPage.profile,
      appBar: AppBar(
        title: const Text('外观与皮肤中心'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              onPressed: _pickAndImportArchive,
              icon: const Icon(Icons.file_upload_outlined, size: 18),
              label: const Text('导入皮肤包'),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          widget.themeController,
          _store,
        ]),
        builder: (BuildContext context, _) {
          final PrismThemeConfig cfg = widget.themeController.config;
          final List<PrismSkinManifest> packs = PrismSkinRegistry.allManifests;
          final PrismSkinManifest? activeManifest = PrismSkinRegistry.byId(
            cfg.activeSkinId,
          );
          final bool isExternalActive = activeManifest?.isExternal == true;
          final bool isCustomSeed = cfg.customSeedArgb != null;
          final double curCardOpacity =
              cfg.cardOpacityOverride ?? activeManifest?.cardOpacity ?? 1.0;
          final double curScrim =
              cfg.backgroundScrimOverride ??
              activeManifest?.assets.backgroundScrimAlpha ??
              0.12;
          final PrismSkinSlotToggles toggles = cfg.skinSlotToggles;

          return ListView(
            padding: const EdgeInsets.fromLTRB(
              PrismSpacing.pageHorizontal,
              PrismSpacing.xs,
              PrismSpacing.pageHorizontal,
              PrismSpacing.xxl,
            ),
            children: <Widget>[
              // 1. 顶部实时迷你预览卡
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            isExternalActive
                                ? '当前装扮 · ${activeManifest!.name}'
                                : '实时预览',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTypography.caption1.copyWith(
                              color: p.textSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        PrismStatusChip(
                          label: isExternalActive
                              ? '已生效 ${activeManifest!.configuredSlotCount}/7 槽位'
                              : (activeManifest?.name ??
                                    (isCustomSeed
                                        ? '自定义色'
                                        : cfg.seedPreset.label)),
                          dotColor: p.accent,
                          backgroundColor: p.accentContainer,
                          foregroundColor: p.onAccentContainer,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    PrismBlock(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  '高等数学 A · 2教305',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PrismTypography.subheadline.copyWith(
                                    color: p.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                PrismWavyProgress(
                                  value: 0.68,
                                  height: 10,
                                  color: p.accent,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          FilledButton(
                            onPressed: () {},
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 34),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                            ),
                            child: const Text('按钮'),
                          ),
                        ],
                      ),
                    ),
                    if (isExternalActive) ...<Widget>[
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () =>
                                  _exportExternalSkin(activeManifest!),
                              icon: const Icon(
                                Icons.ios_share_rounded,
                                size: 16,
                              ),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 38),
                              ),
                              label: const Text(
                                '导出分享',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () =>
                                  _openDiyStudio(editing: activeManifest),
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 38),
                              ),
                              label: const Text(
                                'DIY 编辑',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text(
                            '卡片毛玻璃透明度',
                            style: PrismTypography.caption1.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                          Text(
                            '${(curCardOpacity * 100).round()}%',
                            style: PrismTypography.caption1.copyWith(
                              color: p.accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: curCardOpacity.clamp(0.55, 1.0),
                        min: 0.55,
                        max: 1.0,
                        onChanged:
                            widget.themeController.setCardOpacityOverride,
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text(
                            '背景柔化融合遮罩',
                            style: PrismTypography.caption1.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                          Text(
                            '${(curScrim * 100).round()}%',
                            style: PrismTypography.caption1.copyWith(
                              color: p.accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: curScrim.clamp(0.0, 0.75),
                        min: 0.0,
                        max: 0.75,
                        onChanged:
                            widget.themeController.setBackgroundScrimOverride,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: PrismSpacing.cardGap),

              // 2. 皮肤包快速导入与 DIY 自制双入口
              Row(
                children: <Widget>[
                  Expanded(
                    child: PrismCard(
                      padding: const EdgeInsets.all(14),
                      onTap: _pickAndImportArchive,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          PrismIconTile(
                            icon: Icons.folder_zip_outlined,
                            tint: p.accent,
                            size: 36,
                            iconSize: 18,
                            radius: 11,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '导入本地皮肤包',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTypography.subheadline.copyWith(
                              color: p.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '选择 .ahputheme 文件，也支持 QQ 群直接打开安装',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTypography.caption2.copyWith(
                              color: p.textSecondary,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PrismCard(
                      padding: const EdgeInsets.all(14),
                      onTap: () => _openDiyStudio(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          PrismIconTile(
                            icon: Icons.auto_awesome_outlined,
                            tint: p.warning,
                            size: 36,
                            iconSize: 18,
                            radius: 11,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'DIY 自制主题皮肤',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTypography.subheadline.copyWith(
                              color: p.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '相册选图 30 秒生成专属角色皮肤并可打包分享',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: PrismTypography.caption2.copyWith(
                              color: p.textSecondary,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: PrismSpacing.cardGap),

              // 3. 精选主题包与我的皮肤库横滑画廊
              Padding(
                padding: const EdgeInsets.only(left: 6, right: 6, bottom: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      '精选主题包',
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '共 ${packs.length} 套',
                      style: PrismTypography.caption2.copyWith(
                        color: p.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              PrismFadeEdgeScroll(
                child: Row(
                  children: <Widget>[
                    for (final PrismSkinManifest pack in packs)
                      _buildSkinPackTile(
                        context,
                        p: p,
                        pack: pack,
                        active: cfg.activeSkinId == pack.id,
                      ),
                    PrismPressSurface(
                      radius: PrismRadius.md,
                      onTap: _pickAndImportArchive,
                      child: Container(
                        width: 106,
                        height: 82,
                        padding: const EdgeInsets.all(10),
                        decoration: ShapeDecoration(
                          color: p.surfaceBlock,
                          shape: PrismShape.rounded(
                            PrismRadius.md,
                            side: BorderSide(color: p.divider),
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Icon(
                              Icons.add_circle_outline_rounded,
                              size: 22,
                              color: p.accent,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '导入新皮肤',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PrismTypography.caption2.copyWith(
                                color: p.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: PrismSpacing.cardGap),

              // 4. 全覆盖装扮生效项（仅在启用外部自定义皮肤包时展示独立槽位开关）
              if (isExternalActive) ...<Widget>[
                PrismListGroup(
                  header: '全覆盖装扮生效项（${toggles.enabledCount}/6 已开）',
                  children: <Widget>[
                    PrismListTile(
                      title: '全屏主题背景插画',
                      subtitle: '首页与周课表底层插画壁纸',
                      leadingIcon: Icons.wallpaper_rounded,
                      minimalIcon: true,
                      showChevron: false,
                      trailing: Switch.adaptive(
                        value: toggles.background,
                        onChanged: (bool v) => widget.themeController
                            .setSkinSlotToggles(toggles.copyWith(background: v)),
                      ),
                    ),
                    PrismListTile(
                      title: '课表主卡趴边角色与贴纸',
                      subtitle: '今日课表顶边挂件及电费/考试小贴纸',
                      leadingIcon: Icons.pets_rounded,
                      minimalIcon: true,
                      showChevron: false,
                      trailing: Switch.adaptive(
                        value: toggles.heroMascot,
                        onChanged: (bool v) => widget.themeController
                            .setSkinSlotToggles(toggles.copyWith(heroMascot: v)),
                      ),
                    ),
                    PrismListTile(
                      title: '顶栏角色挂件与问候气泡',
                      subtitle: '首页标题右侧角色立绘与元气台词',
                      leadingIcon: Icons.chat_bubble_outline_rounded,
                      minimalIcon: true,
                      showChevron: false,
                      trailing: Switch.adaptive(
                        value: toggles.headerArt,
                        onChanged: (bool v) => widget.themeController
                            .setSkinSlotToggles(toggles.copyWith(headerArt: v)),
                      ),
                    ),
                    PrismListTile(
                      title: '底栏角色图标与耳廓装饰',
                      subtitle: '悬浮导航坞三态图标及猫耳/圆耳/兔耳轮廓',
                      leadingIcon: Icons.dock_rounded,
                      minimalIcon: true,
                      showChevron: false,
                      trailing: Switch.adaptive(
                        value: toggles.navIcons,
                        onChanged: (bool v) => widget.themeController
                            .setSkinSlotToggles(toggles.copyWith(navIcons: v)),
                      ),
                    ),
                    PrismListTile(
                      title: '上课/二课进度条角色滑块',
                      subtitle: '波浪进度条末端动态角色小头像',
                      leadingIcon: Icons.linear_scale_rounded,
                      minimalIcon: true,
                      showChevron: false,
                      trailing: Switch.adaptive(
                        value: toggles.progressThumb,
                        onChanged: (bool v) =>
                            widget.themeController.setSkinSlotToggles(
                              toggles.copyWith(progressThumb: v),
                            ),
                      ),
                    ),
                    PrismListTile(
                      title: '无课/空状态角色插画',
                      subtitle: '周末或没课时展示治愈角色插画与语录',
                      leadingIcon: Icons.weekend_outlined,
                      minimalIcon: true,
                      showChevron: false,
                      trailing: Switch.adaptive(
                        value: toggles.emptyArt,
                        onChanged: (bool v) => widget.themeController
                            .setSkinSlotToggles(toggles.copyWith(emptyArt: v)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: PrismSpacing.cardGap),
              ],

              // 5. 明暗模式 / 表面风格 / 色彩风格 / 种子色
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '明暗模式',
                      style: PrismTypography.subheadline.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    PrismMorphingSegmentedControl<ThemeMode>(
                      selected: cfg.themeMode,
                      onChanged: widget.themeController.setThemeMode,
                      items: const <PrismSegmentItem<ThemeMode>>[
                        PrismSegmentItem<ThemeMode>(
                          value: ThemeMode.system,
                          label: '跟随系统',
                        ),
                        PrismSegmentItem<ThemeMode>(
                          value: ThemeMode.light,
                          label: '浅色',
                        ),
                        PrismSegmentItem<ThemeMode>(
                          value: ThemeMode.dark,
                          label: '深色',
                        ),
                      ],
                    ),
                    const SizedBox(height: PrismSpacing.lg),
                    Text(
                      '卡片表面风格',
                      style: PrismTypography.subheadline.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    PrismMorphingSegmentedControl<PrismSurfaceStyle>(
                      selected: cfg.surfaceStyle,
                      onChanged: widget.themeController.setSurfaceStyle,
                      items: PrismSurfaceStyle.values
                          .map(
                            (PrismSurfaceStyle s) =>
                                PrismSegmentItem<PrismSurfaceStyle>(
                                  value: s,
                                  label: s.label,
                                ),
                          )
                          .toList(growable: false),
                    ),
                    const SizedBox(height: PrismSpacing.lg),
                    Text(
                      '色彩渲染风格',
                      style: PrismTypography.subheadline.copyWith(
                        color: p.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    PrismMorphingSegmentedControl<PrismColorStyle>(
                      selected: cfg.colorStyle,
                      onChanged: widget.themeController.setColorStyle,
                      items: PrismColorStyle.values
                          .map(
                            (PrismColorStyle s) =>
                                PrismSegmentItem<PrismColorStyle>(
                                  value: s,
                                  label: s.label,
                                ),
                          )
                          .toList(growable: false),
                    ),
                    const SizedBox(height: PrismSpacing.lg),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Text(
                          '主题种子色',
                          style: PrismTypography.subheadline.copyWith(
                            color: p.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          isCustomSeed
                              ? _toHex6(cfg.effectiveSeedColor)
                              : cfg.seedPreset.label,
                          style: PrismTypography.caption1.copyWith(
                            color: p.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: PrismSpacing.sm),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        ...PrismSeedPreset.values.map((PrismSeedPreset preset) {
                          final bool selected =
                              !isCustomSeed && preset == cfg.seedPreset;
                          return Tooltip(
                            message: preset.label,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () =>
                                  widget.themeController.setSeedPreset(preset),
                              child: AnimatedContainer(
                                duration: PrismDurations.fast,
                                width: 40,
                                height: 40,
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: selected
                                        ? preset.seedColor
                                        : Colors.transparent,
                                    width: 2.2,
                                  ),
                                ),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: preset.seedColor,
                                    shape: BoxShape.circle,
                                  ),
                                  child: selected
                                      ? const Icon(
                                          Icons.check_rounded,
                                          size: 16,
                                          color: Colors.white,
                                        )
                                      : null,
                                ),
                              ),
                            ),
                          );
                        }),
                        Tooltip(
                          message: '自定义十六进制色值',
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _openCustomSeedSheet(cfg),
                            child: AnimatedContainer(
                              duration: PrismDurations.fast,
                              width: 40,
                              height: 40,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isCustomSeed ? p.accent : p.divider,
                                  width: isCustomSeed ? 2.2 : 1.0,
                                ),
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: isCustomSeed
                                      ? cfg.effectiveSeedColor
                                      : p.surfaceBlock,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.colorize_rounded,
                                  size: 16,
                                  color: isCustomSeed
                                      ? (PrismPalette.contrastRatio(
                                                  Colors.white,
                                                  cfg.effectiveSeedColor,
                                                ) >=
                                                4.5
                                            ? Colors.white
                                            : const Color(0xFF0B0E14))
                                      : p.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: PrismSpacing.cardGap),

              // 6. 显示与联动
              PrismListGroup(
                header: '显示与联动',
                children: <Widget>[
                  PrismListTile(
                    title: '纯黑深色（OLED）',
                    subtitle: cfg.pureBlackDark
                        ? '深色模式下使用 #000000 真黑背景，更省电护眼'
                        : '深色模式下使用柔和炭灰阶梯背景',
                    leadingIcon: Icons.contrast_rounded,
                    minimalIcon: true,
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: cfg.pureBlackDark,
                      onChanged: widget.themeController.setPureBlackDark,
                    ),
                  ),
                  PrismListTile(
                    title: '同步配色到桌面小组件',
                    subtitle: cfg.syncWidgetTheme
                        ? '小组件自动同步当前主题强调色与纯黑 OLED 模式'
                        : '小组件固定使用默认海韵蓝配色',
                    leadingIcon: Icons.widgets_outlined,
                    minimalIcon: true,
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: cfg.syncWidgetTheme,
                      onChanged: widget.themeController.setSyncWidgetTheme,
                    ),
                  ),
                  PrismListTile(
                    title: '悬浮胶囊导航坞',
                    subtitle: cfg.useFloatingDock
                        ? '已开启悬浮胶囊底栏，切换更轻盈通透'
                        : '当前使用经典贴底导航栏',
                    leadingIcon: Icons.dock_outlined,
                    minimalIcon: true,
                    showChevron: false,
                    trailing: Switch.adaptive(
                      value: cfg.useFloatingDock,
                      onChanged: widget.themeController.setUseFloatingDock,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: PrismSpacing.lg),

              // 7. 桌面应用图标原地切换
              PrismCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '桌面应用图标（原地切换）',
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '直接替换桌面主图标，不会额外创建重复快捷方式',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(height: PrismSpacing.md),
                    LayoutBuilder(
                      builder: (BuildContext context, BoxConstraints box) {
                        final int cols = box.maxWidth >= 520
                            ? 5
                            : (box.maxWidth < 250 ? 3 : 4);
                        final double itemW =
                            (box.maxWidth - (cols - 1) * 10) / cols;
                        return Wrap(
                          spacing: 10,
                          runSpacing: 14,
                          children: AppIconPreset.values.map((
                            AppIconPreset preset,
                          ) {
                            final bool active = preset == _activeIcon;
                            return SizedBox(
                              width: itemW,
                              child: PrismPressSurface(
                                radius: PrismRadius.md,
                                onTap: () => _selectIcon(preset),
                                child: Column(
                                  children: <Widget>[
                                    Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: ShapeDecoration(
                                        shape: PrismShape.rounded(
                                          18,
                                          side: BorderSide(
                                            color: active
                                                ? p.accent
                                                : p.hairline,
                                            width: active ? 2.2 : 1.0,
                                          ),
                                        ),
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(14),
                                        child: Image.asset(
                                          preset.assetPath,
                                          width: 54,
                                          height: 54,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Container(
                                            width: 54,
                                            height: 54,
                                            color: p.surfaceBlock,
                                            child: Icon(
                                              Icons.apps_rounded,
                                              color: p.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      preset.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: PrismTypography.caption2.copyWith(
                                        color: active
                                            ? p.accent
                                            : p.textSecondary,
                                        fontWeight: active
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(growable: false),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: PrismSpacing.md),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '支持 .ahputheme 全覆盖主题皮肤包（PrismSkinManifest v2）：在 QQ 群或文件管理器点击 .ahputheme 文件，选择「用 AHPU Next 打开」即可预览并一键安装。',
                  textAlign: TextAlign.center,
                  style: PrismTypography.caption2.copyWith(
                    color: p.textTertiary,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
