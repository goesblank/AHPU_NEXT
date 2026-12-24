import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/design/prism.dart';
import 'bulletin_controller.dart';

/// 教务处与学校主站信息公告页（支持来源分段、关键词订阅与内置阅读器）。
class BulletinPage extends StatefulWidget {
  const BulletinPage({super.key, required this.controller});

  final BulletinController controller;

  @override
  State<BulletinPage> createState() => _BulletinPageState();
}

class _BulletinPageState extends State<BulletinPage> {
  static const List<String> _filters = <String>['all', 'jwc', 'www'];

  final TextEditingController _searchCtrl = TextEditingController();
  final PageController _pageCtrl = PageController();
  String _filter = 'all';
  String _query = '';

  @override
  void initState() {
    super.initState();
    if (widget.controller.items.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.controller.refresh();
      });
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _pageCtrl.dispose();
    super.dispose();
  }

  void _selectFilter(String next) {
    final int idx = _filters.indexOf(next);
    if (idx < 0) return;
    setState(() => _filter = next);
    if (_pageCtrl.hasClients && _pageCtrl.page?.round() != idx) {
      _pageCtrl.animateToPage(
        idx,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  List<BulletinItem> _itemsForFilter(String filterKey, String q) {
    final List<BulletinItem> bySource = switch (filterKey) {
      'jwc' => widget.controller.items
          .where((BulletinItem e) => e.source == BulletinSource.jwc)
          .toList(growable: false),
      'www' => widget.controller.items
          .where((BulletinItem e) => e.source == BulletinSource.www)
          .toList(growable: false),
      _ => widget.controller.items,
    };
    if (q.isEmpty) return bySource;
    return bySource
        .where(
          (BulletinItem e) =>
              e.title.toLowerCase().contains(q) ||
              e.source.label.toLowerCase().contains(q) ||
              e.date.toLowerCase().contains(q),
        )
        .toList(growable: false);
  }

  void _openSubscriptionSheet() {
    showPrismSheet<void>(
      context: context,
      title: '公告关键词订阅',
      builder: (BuildContext ctx) {
        return PrismDisposableScope<TextEditingController>(
          create: TextEditingController.new,
          onDispose: (TextEditingController c) => c.dispose(),
          builder: (BuildContext ctx, TextEditingController ctrl) {
            return ListenableBuilder(
              listenable: widget.controller,
              builder: (BuildContext ctx, _) {
                final PrismPalette p = PrismPalette.of(ctx);
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: TextField(
                              controller: ctrl,
                              decoration: InputDecoration(
                                hintText: '输入关键词（如 补考 / 奖学金 / 放假）',
                                filled: true,
                                fillColor: p.surfaceBlock,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(
                                    PrismRadius.md,
                                  ),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () {
                              final String kw = ctrl.text.trim();
                              if (kw.isEmpty) return;
                              ctrl.clear();
                              widget.controller.addKeyword(kw);
                            },
                            child: const Text('添加'),
                          ),
                        ],
                      ),
                      const SizedBox(height: PrismSpacing.md),
                      if (widget.controller.keywords.isEmpty)
                        Text(
                          '添加关键词后，匹配的教务与学校公告将优先显示在首页公告卡片中',
                          style: PrismTypography.footnote.copyWith(
                            color: p.textSecondary,
                          ),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: widget.controller.keywords
                              .map(
                                (String k) => InputChip(
                                  label: Text(k),
                                  onDeleted: () =>
                                      widget.controller.removeKeyword(k),
                                ),
                              )
                              .toList(growable: false),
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

  void _openArticle(BulletinItem item) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _BulletinReaderPage(item: item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    final PrismThemeSkin skin = PrismThemeSkin.of(context);
    final Widget? bulletinSticker = skin.buildCardSticker(
      context,
      PrismCardStickerSlot.bulletin,
    );
    return PrismPageScaffold(
      skinPage: PrismSkinPage.home,
      appBar: AppBar(
        title: const Text('信息公告'),
        actions: <Widget>[
          IconButton(
            tooltip: '订阅关键词',
            onPressed: _openSubscriptionSheet,
            icon: const Icon(Icons.bookmark_add_outlined),
          ),
          IconButton(
            tooltip: '刷新公告',
            onPressed: widget.controller.loading
                ? null
                : widget.controller.refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, _) {
          final String q = _query.trim().toLowerCase();
          final List<BulletinItem> activeVisible = _itemsForFilter(_filter, q);

          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  onChanged: (String v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: '搜索公告标题、来源或日期（如 考试 / 放假）',
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            tooltip: '清空搜索',
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          )
                        : null,
                    filled: true,
                    fillColor: p.surfaceCard,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: PrismMorphingSegmentedControl<String>(
                  height: 36,
                  unselectedColor: p.surfaceCard,
                  selected: _filter,
                  onChanged: _selectFilter,
                  items: const <PrismSegmentItem<String>>[
                    PrismSegmentItem<String>(value: 'all', label: '全部'),
                    PrismSegmentItem<String>(value: 'jwc', label: '教务处'),
                    PrismSegmentItem<String>(value: 'www', label: '学校主站'),
                  ],
                ),
              ),
              if (q.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Row(
                    children: <Widget>[
                      Text(
                        '共找到 ${activeVisible.length} 条相关公告',
                        style: PrismTypography.caption1.copyWith(
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              if (widget.controller.error != null &&
                  widget.controller.items.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: ShapeDecoration(
                      color: p.warningContainer,
                      shape: PrismShape.rounded(PrismRadius.sm),
                    ),
                    child: Text(
                      widget.controller.error!,
                      style: PrismTypography.caption1.copyWith(
                        color: p.onWarningContainer,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: PageView.builder(
                  controller: _pageCtrl,
                  itemCount: _filters.length,
                  onPageChanged: (int idx) {
                    if (_filter != _filters[idx]) {
                      setState(() => _filter = _filters[idx]);
                    }
                  },
                  itemBuilder: (BuildContext context, int pageIdx) {
                    final List<BulletinItem> visible = _itemsForFilter(
                      _filters[pageIdx],
                      q,
                    );
                    return RefreshIndicator(
                      color: p.accent,
                      onRefresh: widget.controller.refresh,
                      child: visible.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(16),
                              children: <Widget>[
                                PrismCard(
                                  cornerSticker: bulletinSticker,
                                  child: Center(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 28,
                                      ),
                                      child: widget.controller.loading
                                          ? const CircularProgressIndicator()
                                          : Text(
                                              q.isNotEmpty
                                                  ? '未找到包含「${_query.trim()}」的公告'
                                                  : (widget.controller.error ??
                                                        '下拉拉取最新校园公告'),
                                              style: PrismTypography.footnote
                                                  .copyWith(
                                                    color: p.textSecondary,
                                                  ),
                                            ),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                              itemCount: visible.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (BuildContext context, int index) {
                                final BulletinItem item = visible[index];
                                return PrismCard(
                                  padding: const EdgeInsets.all(16),
                                  radius: PrismRadius.listGroup,
                                  cornerSticker: index == 0
                                      ? bulletinSticker
                                      : null,
                                  onTap: () => _openArticle(item),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        item.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: PrismTypography.headline
                                            .copyWith(color: p.textPrimary),
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: <Widget>[
                                          PrismStatusChip(
                                            label: item.source.label,
                                            backgroundColor: p.surfaceBlock,
                                            foregroundColor: p.textSecondary,
                                          ),
                                          const Spacer(),
                                          if (item.date.isNotEmpty)
                                            Text(
                                              item.date,
                                              style: PrismTypography.caption1
                                                  .copyWith(
                                                    color: p.textTertiary,
                                                  ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BulletinReaderPage extends StatefulWidget {
  const _BulletinReaderPage({required this.item});

  final BulletinItem item;

  @override
  State<_BulletinReaderPage> createState() => _BulletinReaderPageState();
}

class _BulletinReaderPageState extends State<_BulletinReaderPage> {
  late final WebViewController _web;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int p) {
            if (mounted) setState(() => _progress = p / 100.0);
          },
          onNavigationRequest: (NavigationRequest req) {
            final Uri? uri = Uri.tryParse(req.url);
            if (uri == null ||
                (uri.scheme != 'http' && uri.scheme != 'https')) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.item.url)).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismPageScaffold(
      skinPage: PrismSkinPage.home,
      appBar: AppBar(title: Text(widget.item.source.label)),
      body: Column(
        children: <Widget>[
          if (_progress < 1.0)
            LinearProgressIndicator(
              value: _progress,
              minHeight: 2,
              color: p.accent,
            ),
          Expanded(child: WebViewWidget(controller: _web)),
        ],
      ),
    );
  }
}
