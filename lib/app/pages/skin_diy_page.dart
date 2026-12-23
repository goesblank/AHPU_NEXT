import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/design/prism.dart';

/// 弹出 `.ahputheme` 皮肤包安装预览弹窗（展示封面、作者、槽位清单与安全校验结果）。
Future<PrismSkinManifest?> showSkinImportPreviewSheet(
  BuildContext context, {
  required String filePath,
  required PrismThemeController themeController,
  PrismSkinStore? store,
}) {
  final PrismSkinStore skinStore = store ?? PrismSkinStore.instance;
  return showPrismSheet<PrismSkinManifest>(
    context: context,
    title: '安装主题皮肤包',
    builder: (BuildContext ctx) => _SkinImportPreviewBody(
      filePath: filePath,
      themeController: themeController,
      store: skinStore,
    ),
  );
}

class _SkinImportPreviewBody extends StatefulWidget {
  const _SkinImportPreviewBody({
    required this.filePath,
    required this.themeController,
    required this.store,
  });

  final String filePath;
  final PrismThemeController themeController;
  final PrismSkinStore store;

  @override
  State<_SkinImportPreviewBody> createState() => _SkinImportPreviewBodyState();
}

class _SkinImportPreviewBodyState extends State<_SkinImportPreviewBody> {
  PrismSkinArchivePreview? _preview;
  String? _error;
  bool _loading = true;
  bool _installing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_inspect());
  }

  Future<void> _inspect() async {
    try {
      final PrismSkinArchivePreview preview = await widget.store.inspectArchive(
        widget.filePath,
      );
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _loading = false;
      });
    } on PrismSkinException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '读取皮肤包失败：$e';
        _loading = false;
      });
    }
  }

  Future<void> _confirmInstall() async {
    if (_installing || _preview == null) return;
    setState(() => _installing = true);
    try {
      final PrismSkinManifest installed = await widget.store.importArchive(
        widget.filePath,
      );
      widget.themeController.applySkinPack(installed);
      if (!mounted) return;
      Navigator.of(context).pop(installed);
    } on PrismSkinException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _installing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '安装皮肤包失败：$e';
        _installing = false;
      });
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            CircularProgressIndicator(strokeWidth: 2.6),
            SizedBox(height: 12),
            Text('正在校验皮肤包安全与素材清单…'),
          ],
        ),
      );
    }

    if (_error != null || _preview == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            PrismBlock(
              color: p.dangerContainer,
              child: Row(
                children: <Widget>[
                  Icon(Icons.error_outline_rounded, color: p.onDangerContainer),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _error ?? '皮肤包解析失败',
                      style: PrismTypography.footnote.copyWith(
                        color: p.onDangerContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: PrismSpacing.md),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    }

    final PrismSkinArchivePreview pv = _preview!;
    final PrismSkinManifest m = pv.manifest;
    final List<String> slotLabels = <String>[
      if (m.assets.globalBackground != null ||
          m.assets.timetableBackground != null)
        '全屏背景',
      if (m.assets.heroCardMascot != null) '趴卡挂件',
      if (m.assets.homeHeaderArt != null || m.headerGreeting != null) '顶栏角色',
      if (m.assets.navIcons.isNotEmpty ||
          m.dockEarStyle != PrismDockEarStyle.none)
        '底栏图标',
      if (m.assets.progressThumbArt != null) '进度滑块',
      if (m.assets.emptyStateArts.isNotEmpty) '空态插画',
      if (m.assets.cardStickers.isNotEmpty ||
          m.assets.cardCornerSticker != null)
        '卡片贴纸',
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (pv.coverBytes != null) ...<Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(PrismRadius.md),
              child: Image.memory(
                pv.coverBytes!,
                height: 146,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: PrismSpacing.md),
          ],
          Row(
            children: <Widget>[
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: m.effectiveSeedColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.divider),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      m.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTypography.headline.copyWith(
                        color: p.textPrimary,
                      ),
                    ),
                    Text(
                      '作者：${m.author} · ${_formatSize(pv.archiveBytes)} · ${pv.fileCount} 个文件',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              PrismStatusChip(
                label: '${pv.activeSlotCount}/7 槽位',
                backgroundColor: p.accentContainer,
                foregroundColor: p.onAccentContainer,
              ),
            ],
          ),
          if (m.description.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              m.description,
              style: PrismTypography.footnote.copyWith(
                color: p.textSecondary,
                height: 1.45,
              ),
            ),
          ],
          if (slotLabels.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: slotLabels
                  .map(
                    (String s) => PrismStatusChip(
                      label: s,
                      backgroundColor: p.surfaceBlock,
                      foregroundColor: p.textPrimary,
                    ),
                  )
                  .toList(growable: false),
            ),
          ],
          if (pv.alreadyInstalled) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              '提示：已存在同 ID 皮肤包，继续安装将覆盖更新本地素材。',
              style: PrismTypography.caption2.copyWith(color: p.warning),
            ),
          ],
          const SizedBox(height: PrismSpacing.md),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: _installing
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text('取消'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: _installing ? null : _confirmInstall,
                  child: Text(_installing ? '安装中…' : '安装并立即启用'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 手机端 30 秒 DIY 自制 / 编辑自定义皮肤包页面。
class SkinDiyPage extends StatefulWidget {
  const SkinDiyPage({
    super.key,
    required this.themeController,
    this.editing,
    this.store,
  });

  final PrismThemeController themeController;
  final PrismSkinManifest? editing;
  final PrismSkinStore? store;

  @override
  State<SkinDiyPage> createState() => _SkinDiyPageState();
}

class _SkinDiyPageState extends State<SkinDiyPage> {
  static const List<Color> _quickSeeds = <Color>[
    Color(0xFF5BA8F7), // 小八天蓝
    Color(0xFFF48FB1), // 吉伊樱粉
    Color(0xFFF6C445), // 乌萨奇鹅黄
    Color(0xFF2563EB),
    Color(0xFF059669),
    Color(0xFF7C3AED),
    Color(0xFFEC4899),
    Color(0xFF5B7C99),
  ];

  late final TextEditingController _nameCtrl;
  late final TextEditingController _authorCtrl;
  late final TextEditingController _greetingCtrl;
  late final TextEditingController _emptyTextCtrl;
  late Color _seedColor;
  late PrismDockEarStyle _earStyle;
  late double _cardOpacity;
  late double _bgScrim;
  ThemeMode? _preferredMode;
  final Map<String, String> _slotFiles = <String, String>{};
  bool _saving = false;

  PrismSkinStore get _store => widget.store ?? PrismSkinStore.instance;

  @override
  void initState() {
    super.initState();
    final PrismSkinManifest? e = widget.editing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _authorCtrl = TextEditingController(text: e?.author ?? '自定义创作');
    _greetingCtrl = TextEditingController(text: e?.headerGreeting ?? '');
    _emptyTextCtrl = TextEditingController(text: e?.emptyNoClassText ?? '');
    _seedColor = e?.effectiveSeedColor ?? const Color(0xFF5BA8F7);
    _earStyle = e?.dockEarStyle ?? PrismDockEarStyle.cat;
    _cardOpacity = e?.cardOpacity ?? 0.84;
    _bgScrim = e?.assets.backgroundScrimAlpha ?? 0.12;
    _preferredMode = e?.preferredMode ?? ThemeMode.light;

    if (e != null && e.isExternal) {
      void loadIf(String key, String? rel) {
        final String? abs = e.resolveAssetFilePath(rel);
        if (abs != null && File(abs).existsSync()) {
          _slotFiles[key] = abs;
        }
      }

      loadIf('cover', e.assets.coverImage);
      loadIf('globalBackground', e.assets.globalBackground);
      loadIf('heroCardMascot', e.assets.heroCardMascot);
      loadIf('homeHeaderArt', e.assets.homeHeaderArt);
      loadIf('progressThumbArt', e.assets.progressThumbArt);
      loadIf('navHome', e.assets.navIcons['home']?.activeAsset);
      loadIf('navStudy', e.assets.navIcons['study']?.activeAsset);
      loadIf('navProfile', e.assets.navIcons['profile']?.activeAsset);
      loadIf(
        'emptyNoClass',
        e.assets.emptyStateArts[PrismEmptyScene.noClassToday.name],
      );
      loadIf(
        'stickerElectricity',
        e.assets.cardStickers[PrismCardStickerSlot.electricity.name],
      );
      loadIf(
        'stickerExam',
        e.assets.cardStickers[PrismCardStickerSlot.exam.name],
      );
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _authorCtrl.dispose();
    _greetingCtrl.dispose();
    _emptyTextCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage(String slotKey) async {
    try {
      final FilePickerResult? res = await FilePicker.platform.pickFiles(
        type: FileType.image,
      );
      final String? path = res?.files.single.path;
      if (path == null || path.isEmpty || !mounted) return;
      setState(() => _slotFiles[slotKey] = path);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法打开系统相册，请检查存储权限')));
    }
  }

  Future<void> _save({bool exportAfter = false}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final PrismSkinManifest saved = await _store.createOrUpdateCustomSkin(
        existingId: widget.editing?.isExternal == true
            ? widget.editing!.id
            : null,
        name: _nameCtrl.text.trim().isEmpty ? '我的自定义皮肤' : _nameCtrl.text.trim(),
        author: _authorCtrl.text.trim(),
        seedArgb: _seedColor.toARGB32(),
        preferredMode: _preferredMode,
        surfaceStyle: PrismSurfaceStyle.outlined,
        cardOpacity: _cardOpacity,
        backgroundScrimAlpha: _bgScrim,
        dockEarStyle: _earStyle,
        headerGreeting: _greetingCtrl.text.trim(),
        emptyNoClassText: _emptyTextCtrl.text.trim(),
        slotSourceFiles: _slotFiles,
      );
      widget.themeController.applySkinPack(saved);
      if (!mounted) return;
      if (exportAfter) {
        final File out = await _store.exportSkinArchive(saved.id);
        await SharePlus.instance.share(
          ShareParams(
            files: <XFile>[XFile(out.path)],
            subject: 'AHPU Next 皮肤包：${saved.name}',
          ),
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已保存并启用皮肤包「${saved.name}」')),
      );
      Navigator.of(context).pop(saved);
    } on PrismSkinException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('保存皮肤包失败：$e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    const List<({String key, String title, String hint})> slotSpecs =
        <({String key, String title, String hint})>[
          (key: 'globalBackground', title: '全屏背景壁纸', hint: '首页与课表底层插画壁纸'),
          (
            key: 'heroCardMascot',
            title: '课表主卡趴边挂件',
            hint: '建议透明 PNG，趴在「今日课表」卡片顶边',
          ),
          (key: 'homeHeaderArt', title: '顶栏角色立绘', hint: '显示在首页标题右侧（透明 PNG 佳）'),
          (key: 'progressThumbArt', title: '进度条角色头像', hint: '上课与二课波浪进度条滑块'),
          (key: 'navHome', title: '底栏「首页」角色图标', hint: '替换底部导航栏第 1 个图标'),
          (key: 'navStudy', title: '底栏「学习」角色图标', hint: '替换底部导航栏第 2 个图标'),
          (key: 'navProfile', title: '底栏「我的」角色图标', hint: '替换底部导航栏第 3 个图标'),
          (key: 'stickerElectricity', title: '电费卡小贴纸', hint: '首页电费卡片右下角装饰'),
          (key: 'stickerExam', title: '考试卡小贴纸', hint: '首页考试卡片右下角装饰'),
          (key: 'emptyNoClass', title: '无课/周末空态插画', hint: '没课时展示的角色插画'),
          (key: 'cover', title: '皮肤库封面图', hint: '不选则自动使用趴卡/背景图作为封面'),
        ];

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.editing == null ? 'DIY 自制主题皮肤' : '编辑自定义皮肤'),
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
                  '基础信息与文案',
                  style: PrismTypography.headline.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: PrismSpacing.sm),
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: '皮肤名称（如：小八蓝白奶霜）',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _authorCtrl,
                  decoration: const InputDecoration(labelText: '作者署名'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _greetingCtrl,
                  decoration: const InputDecoration(
                    labelText: '首页顶栏气泡问候语（可选，如：今天也要加油上课哦~）',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _emptyTextCtrl,
                  decoration: const InputDecoration(
                    labelText: '无课趣味提示（可选，如：今天没课啦，一起去躺平吧~）',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.cardGap),
          PrismCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '主题色、耳廓与毛玻璃层次',
                  style: PrismTypography.headline.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: PrismSpacing.sm),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: _quickSeeds.map((Color c) {
                    final bool active = c.toARGB32() == _seedColor.toARGB32();
                    return GestureDetector(
                      onTap: () => setState(() => _seedColor = c),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: active ? p.textPrimary : Colors.transparent,
                            width: 2.2,
                          ),
                        ),
                        child: active
                            ? Icon(
                                Icons.check_rounded,
                                size: 16,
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
                Text(
                  '偏好明暗模式',
                  style: PrismTypography.caption1.copyWith(
                    color: p.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                PrismMorphingSegmentedControl<ThemeMode>(
                  selected: _preferredMode ?? ThemeMode.light,
                  onChanged: (ThemeMode m) =>
                      setState(() => _preferredMode = m),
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
                const SizedBox(height: PrismSpacing.md),
                Text(
                  '底栏选中胶囊耳廓轮廓',
                  style: PrismTypography.caption1.copyWith(
                    color: p.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: PrismDockEarStyle.values.map((PrismDockEarStyle s) {
                    final bool sel = s == _earStyle;
                    return PrismStatusChip(
                      label: s.label,
                      backgroundColor: sel ? p.accent : p.surfaceBlock,
                      foregroundColor: sel ? p.onAccent : p.textPrimary,
                      onTap: () => setState(() => _earStyle = s),
                    );
                  }).toList(growable: false),
                ),
                const SizedBox(height: PrismSpacing.md),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      '卡片透明度',
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    Text(
                      '${(_cardOpacity * 100).round()}%',
                      style: PrismTypography.caption1.copyWith(
                        color: p.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _cardOpacity,
                  min: 0.65,
                  max: 1.0,
                  onChanged: (double v) => setState(() => _cardOpacity = v),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      '背景柔化遮罩',
                      style: PrismTypography.caption1.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    Text(
                      '${(_bgScrim * 100).round()}%',
                      style: PrismTypography.caption1.copyWith(
                        color: p.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _bgScrim,
                  min: 0.0,
                  max: 0.5,
                  onChanged: (double v) => setState(() => _bgScrim = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.cardGap),
          PrismCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '角色素材插槽（全部可选，选几项生效几项）',
                  style: PrismTypography.headline.copyWith(color: p.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  '建议趴卡挂件、顶栏角色、底栏图标使用透明底 PNG，背景使用竖屏浅色插画图。',
                  style: PrismTypography.caption2.copyWith(
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: PrismSpacing.sm),
                for (final spec in slotSpecs) ...<Widget>[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: _slotFiles[spec.key] != null
                          ? Image.file(
                              File(_slotFiles[spec.key]!),
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                              cacheWidth: 120,
                              errorBuilder: (_, _, _) => Container(
                                width: 44,
                                height: 44,
                                color: p.surfaceBlock,
                                child: const Icon(Icons.broken_image_outlined),
                              ),
                            )
                          : Container(
                              width: 44,
                              height: 44,
                              color: p.surfaceBlock,
                              child: Icon(
                                Icons.add_photo_alternate_outlined,
                                size: 20,
                                color: p.textSecondary,
                              ),
                            ),
                    ),
                    title: Text(
                      spec.title,
                      style: PrismTypography.subheadline.copyWith(
                        color: p.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      spec.hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PrismTypography.caption2.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (_slotFiles[spec.key] != null)
                          IconButton(
                            tooltip: '清除',
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: p.textTertiary,
                            ),
                            onPressed: () =>
                                setState(() => _slotFiles.remove(spec.key)),
                          ),
                        OutlinedButton(
                          onPressed: () => _pickImage(spec.key),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: Text(
                            _slotFiles[spec.key] != null ? '更换' : '选图',
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 8, color: p.hairline),
                ],
              ],
            ),
          ),
          const SizedBox(height: PrismSpacing.md),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _saving ? null : () => _save(exportAfter: true),
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: const Text(
                    '保存并导出',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _saving ? null : () => _save(),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(_saving ? '保存中…' : '保存并立即启用'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
