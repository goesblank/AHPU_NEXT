import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/design/prism.dart';
import '../../core/native/native_bridge.dart';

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

/// 手机端 30 秒 DIY 自制 / 编辑 / 模板克隆自定义皮肤包页面。
class SkinDiyPage extends StatefulWidget {
  const SkinDiyPage({
    super.key,
    required this.themeController,
    this.editing,
    this.cloneFrom,
    this.store,
  });

  final PrismThemeController themeController;
  final PrismSkinManifest? editing;

  /// 以现有内置或外部皮肤为模板创建新副本（不覆盖原皮肤）。
  final PrismSkinManifest? cloneFrom;
  final PrismSkinStore? store;

  /// 从图片字节中自动提取饱和和谐主色（纯 Dart `dart:ui` 解码采样，零三方原生依赖）。
  @visibleForTesting
  static Future<Color?> extractAccentFromImageBytes(Uint8List bytes) async {
    if (bytes.isEmpty) return null;
    ui.Codec? codec;
    ui.FrameInfo? frame;
    try {
      codec = await ui.instantiateImageCodec(bytes, targetWidth: 48);
      frame = await codec.getNextFrame();
      final ByteData? rgba = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (rgba == null) return null;
      final Uint8List pixels = rgba.buffer.asUint8List();

      // 12 档色相分桶，优先采集高饱和且明度适中的像素
      final List<double> bucketWeight = List<double>.filled(12, 0.0);
      final List<double> bucketR = List<double>.filled(12, 0.0);
      final List<double> bucketG = List<double>.filled(12, 0.0);
      final List<double> bucketB = List<double>.filled(12, 0.0);

      double sumR = 0;
      double sumG = 0;
      double sumB = 0;
      int validCount = 0;

      for (int i = 0; i + 3 < pixels.length; i += 4) {
        final int a = pixels[i + 3];
        if (a < 140) continue;
        final int r = pixels[i];
        final int g = pixels[i + 1];
        final int b = pixels[i + 2];
        final HSLColor hsl = HSLColor.fromColor(Color.fromARGB(255, r, g, b));
        sumR += r;
        sumG += g;
        sumB += b;
        validCount++;
        if (hsl.saturation < 0.18 ||
            hsl.lightness < 0.14 ||
            hsl.lightness > 0.90) {
          continue;
        }
        final int idx = ((hsl.hue % 360) ~/ 30).clamp(0, 11);
        final double w = hsl.saturation * (1.0 - (hsl.lightness - 0.55).abs());
        bucketWeight[idx] += w;
        bucketR[idx] += r * w;
        bucketG[idx] += g * w;
        bucketB[idx] += b * w;
      }

      int bestIdx = -1;
      double bestW = 0.0;
      for (int i = 0; i < 12; i++) {
        if (bucketWeight[i] > bestW) {
          bestW = bucketWeight[i];
          bestIdx = i;
        }
      }
      if (bestIdx >= 0 && bestW > 0.0) {
        final int r = (bucketR[bestIdx] / bestW).round().clamp(0, 255);
        final int g = (bucketG[bestIdx] / bestW).round().clamp(0, 255);
        final int b = (bucketB[bestIdx] / bestW).round().clamp(0, 255);
        final HSLColor calibrated = HSLColor.fromColor(
          Color.fromARGB(255, r, g, b),
        );
        return calibrated
            .withSaturation(calibrated.saturation.clamp(0.45, 0.85))
            .withLightness(calibrated.lightness.clamp(0.42, 0.64))
            .toColor();
      }
      if (validCount > 0) {
        return Color.fromARGB(
          255,
          (sumR / validCount).round().clamp(0, 255),
          (sumG / validCount).round().clamp(0, 255),
          (sumB / validCount).round().clamp(0, 255),
        );
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      frame?.image.dispose();
      codec?.dispose();
    }
  }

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
  bool _previewDark = false;
  bool _extractingColor = false;
  final Map<String, String> _slotFiles = <String, String>{};
  bool _saving = false;

  PrismSkinStore get _store => widget.store ?? PrismSkinStore.instance;

  @override
  void initState() {
    super.initState();
    final PrismSkinManifest? src = widget.editing ?? widget.cloneFrom;
    final bool isCloning = widget.editing == null && widget.cloneFrom != null;
    _nameCtrl = TextEditingController(
      text: src == null ? '' : (isCloning ? '${src.name} 副本' : src.name),
    );
    _authorCtrl = TextEditingController(
      text: isCloning ? '自定义创作' : (src?.author ?? '自定义创作'),
    );
    _greetingCtrl = TextEditingController(text: src?.headerGreeting ?? '');
    _emptyTextCtrl = TextEditingController(text: src?.emptyNoClassText ?? '');
    _seedColor = src?.effectiveSeedColor ?? const Color(0xFF5BA8F7);
    _earStyle = src?.dockEarStyle ?? PrismDockEarStyle.cat;
    _cardOpacity = src?.cardOpacity ?? 0.84;
    _bgScrim = src?.assets.backgroundScrimAlpha ?? 0.12;
    _preferredMode = src?.preferredMode ?? ThemeMode.light;
    _previewDark = _preferredMode == ThemeMode.dark;

    if (src != null && src.isExternal) {
      void loadIf(String key, String? rel) {
        final String? abs = src.resolveAssetFilePath(rel);
        if (abs != null && File(abs).existsSync()) {
          _slotFiles[key] = abs;
        }
      }

      loadIf('cover', src.assets.coverImage);
      loadIf('globalBackground', src.assets.globalBackground);
      loadIf('heroCardMascot', src.assets.heroCardMascot);
      loadIf('homeHeaderArt', src.assets.homeHeaderArt);
      loadIf('progressThumbArt', src.assets.progressThumbArt);
      loadIf('navHome', src.assets.navIcons['home']?.activeAsset);
      loadIf('navStudy', src.assets.navIcons['study']?.activeAsset);
      loadIf('navProfile', src.assets.navIcons['profile']?.activeAsset);
      loadIf(
        'emptyNoClass',
        src.assets.emptyStateArts[PrismEmptyScene.noClassToday.name],
      );
      loadIf(
        'stickerElectricity',
        src.assets.cardStickers[PrismCardStickerSlot.electricity.name],
      );
      loadIf(
        'stickerExam',
        src.assets.cardStickers[PrismCardStickerSlot.exam.name],
      );
      loadIf(
        'stickerSecondClass',
        src.assets.cardStickers[PrismCardStickerSlot.secondClass.name],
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

  static String _toHex6(Color c) {
    final int rgb = c.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  static Color? _parseHex6(String raw) {
    final String clean = raw.trim().replaceFirst('#', '').toUpperCase();
    if (!RegExp(r'^[0-9A-F]{6}$').hasMatch(clean)) return null;
    final int? rgb = int.tryParse(clean, radix: 16);
    return rgb == null ? null : Color(0xFF000000 | rgb);
  }

  Future<void> _pickImage(String slotKey) async {
    // 1) Android 优先走原生 SAF（零存储权限要求）
    final NativePickedFile nativeRes = await NativeBridge.instance
        .pickImageFile();
    if (!mounted) return;
    if (nativeRes.cancelled) return;
    if (nativeRes.ok && nativeRes.path.isNotEmpty) {
      setState(() => _slotFiles[slotKey] = nativeRes.path);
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

    // 2) 非 Android / 测试环境回退 FilePicker
    try {
      final PlatformFile? picked = await FilePicker.pickFile(
        type: FileType.image,
        withData: true,
      );
      if (picked == null || !mounted) return;
      String? path = picked.path;
      if ((path == null || path.isEmpty) && picked.bytes != null) {
        final Directory tmp = await getTemporaryDirectory();
        final File out = File(
          '${tmp.path}${Platform.pathSeparator}diy_${slotKey}_${DateTime.now().millisecondsSinceEpoch}.png',
        );
        await out.writeAsBytes(picked.bytes!, flush: true);
        path = out.path;
      }
      if (path == null || path.isEmpty || !mounted) return;
      setState(() => _slotFiles[slotKey] = path);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法打开系统相册，请重试')));
    }
  }

  Future<void> _extractSeedFromBackground() async {
    final String? bgPath =
        _slotFiles['globalBackground'] ?? _slotFiles['heroCardMascot'];
    if (bgPath == null || !File(bgPath).existsSync() || _extractingColor) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先选择「全屏背景壁纸」或「趴边挂件」')));
      return;
    }
    setState(() => _extractingColor = true);
    try {
      final Uint8List bytes = await File(bgPath).readAsBytes();
      final Color? extracted = await SkinDiyPage.extractAccentFromImageBytes(
        bytes,
      );
      if (!mounted) return;
      if (extracted != null) {
        setState(() => _seedColor = extracted);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已自动提取和谐主题色 ${_toHex6(extracted)}')),
        );
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('图片色彩偏淡，建议手动选择色点或输入色值')));
      }
    } finally {
      if (mounted) setState(() => _extractingColor = false);
    }
  }

  void _openCustomHexDialog() {
    final String init = _toHex6(_seedColor).substring(1);
    String? err;
    showPrismSheet<void>(
      context: context,
      title: '自定义十六进制主题色',
      builder: (BuildContext ctx) => PrismDisposableScope<TextEditingController>(
        create: () => TextEditingController(text: init),
        onDispose: (TextEditingController c) => c.dispose(),
        builder: (BuildContext ctx, TextEditingController ctrl) =>
            StatefulBuilder(
              builder: (BuildContext ctx, StateSetter setSheetState) {
                final Color preview = _parseHex6(ctrl.text) ?? _seedColor;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: preview,
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: ctrl,
                              maxLength: 7,
                              decoration: InputDecoration(
                                prefixText: '#',
                                labelText: '6 位十六进制色值（如 5BA8F7）',
                                counterText: '',
                                errorText: err,
                              ),
                              onChanged: (String v) {
                                setSheetState(() {
                                  err = _parseHex6(v) == null
                                      ? '请输入 6 位 0-9 / A-F 色值'
                                      : null;
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: PrismSpacing.md),
                      FilledButton(
                        onPressed: () {
                          final Color? parsed = _parseHex6(ctrl.text);
                          if (parsed == null) return;
                          setState(() => _seedColor = parsed);
                          Navigator.of(ctx).pop();
                        },
                        child: const Text('应用此主色'),
                      ),
                    ],
                  ),
                );
              },
            ),
      ),
    );
  }

  void _previewFullImage(String title, String path) {
    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(title, style: PrismTypography.headline),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(File(path), fit: BoxFit.contain),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('关闭'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLivePreviewCard(PrismPalette p) {
    final bool dark = _previewDark;
    final Color surfaceBase = dark
        ? const Color(0xFF141820)
        : const Color(0xFFF6F8FC);
    final Color cardColor =
        (dark ? const Color(0xFF1E2430) : const Color(0xFFFFFFFF)).withValues(
          alpha: _cardOpacity.clamp(0.55, 1.0),
        );
    final Color fgPrimary = dark
        ? const Color(0xFFF2F5FA)
        : const Color(0xFF141B2B);
    final Color fgSecondary = dark
        ? const Color(0xFF9AA5B8)
        : const Color(0xFF5D677A);
    final double effectiveScrim = dark
        ? (_bgScrim + 0.42).clamp(0.35, 0.82)
        : _bgScrim;
    final String? bgPath = _slotFiles['globalBackground'];
    final String? mascotPath = _slotFiles['heroCardMascot'];
    final String? headerPath = _slotFiles['homeHeaderArt'];
    final String? thumbPath = _slotFiles['progressThumbArt'];
    final String greeting = _greetingCtrl.text.trim().isEmpty
        ? '今天也要元气满满哦~'
        : _greetingCtrl.text.trim();

    return PrismCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                '实时效果预览',
                style: PrismTypography.headline.copyWith(color: p.textPrimary),
              ),
              const Spacer(),
              PrismStatusChip(
                label: dark ? '深色预览' : '浅色预览',
                backgroundColor: p.surfaceBlock,
                foregroundColor: p.textPrimary,
                onTap: () => setState(() => _previewDark = !_previewDark),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(PrismRadius.md),
            child: SizedBox(
              height: 218,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  ColoredBox(color: surfaceBase),
                  if (bgPath != null && File(bgPath).existsSync())
                    Image.file(
                      File(bgPath),
                      fit: BoxFit.cover,
                      cacheWidth: 720,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    )
                  else
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: <Color>[
                            _seedColor.withValues(alpha: dark ? 0.25 : 0.20),
                            surfaceBase,
                          ],
                        ),
                      ),
                    ),
                  ColoredBox(
                    color: surfaceBase.withValues(alpha: effectiveScrim),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    _nameCtrl.text.trim().isEmpty
                                        ? '我的专属主题'
                                        : _nameCtrl.text.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PrismTypography.subheadline.copyWith(
                                      color: fgPrimary,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _seedColor.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      greeting,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PrismTypography.caption2.copyWith(
                                        color: fgPrimary,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (headerPath != null &&
                                File(headerPath).existsSync())
                              Image.file(
                                File(headerPath),
                                height: 34,
                                fit: BoxFit.contain,
                                cacheHeight: 96,
                              ),
                          ],
                        ),
                        const Spacer(),
                        Stack(
                          clipBehavior: Clip.none,
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: cardColor,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _seedColor.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Container(
                                        width: 4,
                                        height: 14,
                                        decoration: BoxDecoration(
                                          color: _seedColor,
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        '今日课表 · 高等数学 A',
                                        style: PrismTypography.caption1
                                            .copyWith(
                                              color: fgPrimary,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '08:00-09:40 · 2教305 · 卡片透明度 ${(_cardOpacity * 100).round()}%',
                                    style: PrismTypography.caption2.copyWith(
                                      color: fgSecondary,
                                      fontSize: 10,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: <Widget>[
                                      Expanded(
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            99,
                                          ),
                                          child: LinearProgressIndicator(
                                            value: 0.62,
                                            minHeight: 5,
                                            backgroundColor: _seedColor
                                                .withValues(alpha: 0.18),
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                                  _seedColor,
                                                ),
                                          ),
                                        ),
                                      ),
                                      if (thumbPath != null &&
                                          File(thumbPath).existsSync()) ...<
                                        Widget
                                      >[
                                        const SizedBox(width: 6),
                                        ClipOval(
                                          child: Image.file(
                                            File(thumbPath),
                                            width: 18,
                                            height: 18,
                                            fit: BoxFit.cover,
                                            cacheWidth: 64,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (mascotPath != null &&
                                File(mascotPath).existsSync())
                              Positioned(
                                right: 10,
                                top: -24,
                                child: Image.file(
                                  File(mascotPath),
                                  height: 36,
                                  fit: BoxFit.contain,
                                  cacheHeight: 96,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 30,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: cardColor,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: _seedColor.withValues(alpha: 0.22),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: <Widget>[
                              _buildPreviewDockTab(
                                'navHome',
                                '首页',
                                true,
                                fgPrimary,
                              ),
                              _buildPreviewDockTab(
                                'navStudy',
                                '学习',
                                false,
                                fgSecondary,
                              ),
                              _buildPreviewDockTab(
                                'navProfile',
                                '我的',
                                false,
                                fgSecondary,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewDockTab(
    String slotKey,
    String label,
    bool active,
    Color textColor,
  ) {
    final String? path = _slotFiles[slotKey];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (path != null && File(path).existsSync())
          Image.file(File(path), width: 14, height: 14, cacheWidth: 48)
        else
          Icon(
            active ? Icons.home_rounded : Icons.circle_outlined,
            size: 13,
            color: active ? _seedColor : textColor,
          ),
        const SizedBox(width: 4),
        Text(
          active && _earStyle != PrismDockEarStyle.none
              ? '$label · ${_earStyle.label.split('（').first}'
              : label,
          style: PrismTypography.caption2.copyWith(
            fontSize: 10,
            color: active ? _seedColor : textColor,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ],
    );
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
    const List<
      ({
        String group,
        List<({String key, String title, String hint, String spec})> items,
      })
    >
    slotGroups =
        <
          ({
            String group,
            List<({String key, String title, String hint, String spec})> items,
          })
        >[
          (
            group: '核心视觉（全屏覆盖与主卡挂件）',
            items: <({String key, String title, String hint, String spec})>[
              (
                key: 'globalBackground',
                title: '全屏背景壁纸',
                hint: '首页、课表、二课与桌面小组件底层壁纸',
                spec: '9:19.5 竖图',
              ),
              (
                key: 'heroCardMascot',
                title: '主卡趴边挂件',
                hint: '趴在「今日课表」与二课核心卡顶边',
                spec: '透明 PNG',
              ),
              (
                key: 'homeHeaderArt',
                title: '顶栏角色立绘',
                hint: '首页大标题右侧与气泡搭配展示',
                spec: '透明 PNG',
              ),
            ],
          ),
          (
            group: '导航坞与进度 / 灵动岛头像',
            items: <({String key, String title, String hint, String spec})>[
              (
                key: 'progressThumbArt',
                title: '进度条 & 灵动岛头像',
                hint: '上课/二课进度条滑块与 Android 16 实况卡头像',
                spec: '1:1 头像',
              ),
              (
                key: 'navHome',
                title: '底栏「首页」角色图标',
                hint: '替换底部导航栏第 1 个图标',
                spec: '128px PNG',
              ),
              (
                key: 'navStudy',
                title: '底栏「学习」角色图标',
                hint: '替换底部导航栏第 2 个图标',
                spec: '128px PNG',
              ),
              (
                key: 'navProfile',
                title: '底栏「我的」角色图标',
                hint: '替换底部导航栏第 3 个图标',
                spec: '128px PNG',
              ),
            ],
          ),
          (
            group: '模块角标贴纸与空态插画',
            items: <({String key, String title, String hint, String spec})>[
              (
                key: 'stickerElectricity',
                title: '电费卡贴纸',
                hint: '首页电费卡片右下角装饰',
                spec: '透明 PNG',
              ),
              (
                key: 'stickerExam',
                title: '考试卡贴纸',
                hint: '首页考试卡片右下角装饰',
                spec: '透明 PNG',
              ),
              (
                key: 'stickerSecondClass',
                title: '二课卡贴纸',
                hint: '第二课堂学分总览卡装饰',
                spec: '透明 PNG',
              ),
              (
                key: 'emptyNoClass',
                title: '无课 / 空态插画',
                hint: '无课周、周末与空列表展示插画',
                spec: '透明 PNG',
              ),
              (
                key: 'cover',
                title: '皮肤库封面图',
                hint: '不选则自动使用趴卡或壁纸作为封面',
                spec: '16:9 / 1:1',
              ),
            ],
          ),
        ];

    return PrismPageScaffold(
      skinPage: PrismSkinPage.profile,
      appBar: AppBar(
        title: Text(
          widget.editing != null
              ? '编辑自定义皮肤'
              : (widget.cloneFrom != null ? '基于模板 DIY 皮肤' : 'DIY 自制主题皮肤'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          PrismSpacing.pageHorizontal,
          PrismSpacing.xs,
          PrismSpacing.pageHorizontal,
          PrismSpacing.xxl,
        ),
        children: <Widget>[
          _buildLivePreviewCard(p),
          const SizedBox(height: PrismSpacing.cardGap),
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
                  onChanged: (_) => setState(() {}),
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
                  onChanged: (_) => setState(() {}),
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
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '主题色、耳廓与毛玻璃层次',
                        style: PrismTypography.headline.copyWith(
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _extractingColor
                          ? null
                          : _extractSeedFromBackground,
                      icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                      label: Text(_extractingColor ? '取色中…' : '从背景取色'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: PrismSpacing.sm),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    ..._quickSeeds.map((Color c) {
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
                              color: active
                                  ? p.textPrimary
                                  : Colors.transparent,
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
                    }),
                    ActionChip(
                      avatar: Icon(
                        Icons.colorize_rounded,
                        size: 16,
                        color: p.accent,
                      ),
                      label: Text(_toHex6(_seedColor)),
                      onPressed: _openCustomHexDialog,
                    ),
                  ],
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
                  onChanged: (ThemeMode m) => setState(() {
                    _preferredMode = m;
                    if (m == ThemeMode.dark) _previewDark = true;
                    if (m == ThemeMode.light) _previewDark = false;
                  }),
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
          for (final grp in slotGroups) ...<Widget>[
            PrismCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    grp.group,
                    style: PrismTypography.headline.copyWith(
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: PrismSpacing.xs),
                  for (final spec in grp.items) ...<Widget>[
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: GestureDetector(
                        onTap: _slotFiles[spec.key] != null
                            ? () => _previewFullImage(
                                spec.title,
                                _slotFiles[spec.key]!,
                              )
                            : () => _pickImage(spec.key),
                        child: ClipRRect(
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
                                    child: const Icon(
                                      Icons.broken_image_outlined,
                                    ),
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
                      ),
                      title: Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              spec.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PrismTypography.subheadline.copyWith(
                                color: p.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: p.surfaceBlock,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              spec.spec,
                              style: PrismTypography.caption2.copyWith(
                                fontSize: 10,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        ],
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
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                            ),
                            child: Text(
                              _slotFiles[spec.key] != null ? '更换' : '选图',
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (spec != grp.items.last)
                      Divider(height: 8, color: p.hairline),
                  ],
                ],
              ),
            ),
            const SizedBox(height: PrismSpacing.cardGap),
          ],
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
