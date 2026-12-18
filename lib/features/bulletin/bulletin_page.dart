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
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    if (widget.controller.items.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.controller.refresh();
      });
    }
  }

  void _openSubscriptionSheet() {
    final TextEditingController ctrl = TextEditingController();
    showPrismSheet<void>(
      context: context,
      title: '公告关键词订阅',
      builder: (BuildContext ctx) {
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (BuildContext ctx, _) {
            final PrismPalette p = PrismPalette.of(ctx);
            return Padding(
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
                              borderRadius: BorderRadius.circular(PrismRadius.md),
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
    return Scaffold(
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
          final List<BulletinItem> visible = switch (_filter) {
            'jwc' => widget.controller.items
                .where((BulletinItem e) => e.source == BulletinSource.jwc)
                .toList(growable: false),
            'www' => widget.controller.items
                .where((BulletinItem e) => e.source == BulletinSource.www)
                .toList(growable: false),
            _ => widget.controller.items,
          };

          return Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: PrismSegmentedControl<String>(
                  selected: _filter,
                  onChanged: (String v) => setState(() => _filter = v),
                  items: const <PrismSegmentItem<String>>[
                    PrismSegmentItem<String>(value: 'all', label: '全部'),
                    PrismSegmentItem<String>(value: 'jwc', label: '教务处'),
                    PrismSegmentItem<String>(value: 'www', label: '学校主站'),
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  color: p.accent,
                  onRefresh: widget.controller.refresh,
                  child: visible.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          children: <Widget>[
                            PrismCard(
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 28,
                                  ),
                                  child: widget.controller.loading
                                      ? const CircularProgressIndicator()
                                      : Text(
                                          widget.controller.error ?? '下拉拉取最新校园公告',
                                          style: PrismTypography.footnote
                                              .copyWith(color: p.textSecondary),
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
                              onTap: () => _openArticle(item),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    item.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: PrismTypography.headline.copyWith(
                                      color: p.textPrimary,
                                    ),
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
                                              .copyWith(color: p.textTertiary),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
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
        ),
      )
      ..loadRequest(Uri.parse(widget.item.url));
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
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
