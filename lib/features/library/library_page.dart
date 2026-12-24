import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/design/prism.dart';
import 'library_controller.dart';

/// 图书馆超星 OPAC 馆藏检索与个人借阅中心页面。
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.controller});

  final LibraryController controller;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final TextEditingController _queryCtrl = TextEditingController();
  LibrarySearchField _field = LibrarySearchField.keyword;

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    widget.controller.search(_queryCtrl.text, field: _field);
  }

  void _openPersonalCenter() {
    final WebViewController web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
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
      ..loadRequest(LibraryController.personalCenterUri).catchError((_) {});
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PrismPageScaffold(
          skinPage: PrismSkinPage.study,
          appBar: AppBar(title: const Text('我的借阅中心')),
          body: WebViewWidget(controller: web),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return PrismPageScaffold(
      skinPage: PrismSkinPage.study,
      appBar: AppBar(
        title: const Text('图书馆'),
        actions: <Widget>[
          TextButton.icon(
            onPressed: _openPersonalCenter,
            icon: const Icon(Icons.person_outline_rounded, size: 18),
            label: const Text('我的借阅'),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: PrismCard(
              padding: const EdgeInsets.all(12),
              radius: PrismRadius.listGroup,
              child: Column(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _queryCtrl,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            hintText: '搜索馆藏书名、作者或 ISBN',
                            prefixIcon: const Icon(Icons.search_rounded),
                            filled: true,
                            fillColor: p.surfaceBlock,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(PrismRadius.md),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _submit,
                        child: const Text('检索'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  PrismSegmentedControl<LibrarySearchField>(
                    height: 34,
                    selected: _field,
                    onChanged: (LibrarySearchField v) =>
                        setState(() => _field = v),
                    items: LibrarySearchField.values
                        .map(
                          (LibrarySearchField f) =>
                              PrismSegmentItem<LibrarySearchField>(
                                value: f,
                                label: f.label,
                              ),
                        )
                        .toList(growable: false),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (BuildContext context, _) {
                if (widget.controller.loading && widget.controller.books.isEmpty) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (widget.controller.error != null &&
                    widget.controller.books.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            widget.controller.error!,
                            style: PrismTypography.footnote.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: widget.controller.retry,
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                final List<LibraryBook> books = widget.controller.books;
                if (books.isEmpty) {
                  return Center(
                    child: Text(
                      '输入书名或关键词查询安工程图书馆纸质馆藏与可借状态',
                      style: PrismTypography.footnote.copyWith(
                        color: p.textSecondary,
                      ),
                    ),
                  );
                }
                final bool showLoadMore = widget.controller.hasMore;
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: books.length + (showLoadMore ? 1 : 0),
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (BuildContext context, int index) {
                    if (index == books.length) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: widget.controller.loading
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : OutlinedButton(
                                  onPressed: widget.controller.loadMore,
                                  child: const Text('加载更多'),
                                ),
                        ),
                      );
                    }
                    final LibraryBook b = books[index];
                    final bool avail = b.availableCount > 0;
                    return PrismCard(
                      padding: const EdgeInsets.all(16),
                      radius: PrismRadius.listGroup,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  b.title,
                                  style: PrismTypography.headline.copyWith(
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              PrismStatusChip(
                                label: avail
                                    ? '在架 ${b.availableCount}/${b.totalCount}'
                                    : '馆藏 ${b.totalCount}',
                                dotColor: avail ? p.success : p.textTertiary,
                                backgroundColor: avail
                                    ? p.successContainer
                                    : p.surfaceBlock,
                                foregroundColor: avail
                                    ? p.onSuccessContainer
                                    : p.textSecondary,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            <String>[
                              if (b.author.isNotEmpty) b.author,
                              if (b.publisher.isNotEmpty) b.publisher,
                              if (b.publishYear.isNotEmpty) b.publishYear,
                            ].join(' · '),
                            style: PrismTypography.footnote.copyWith(
                              color: p.textSecondary,
                            ),
                          ),
                          if (b.callNo.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 4),
                            Text(
                              '索书号：${b.callNo}',
                              style: PrismTypography.caption1.copyWith(
                                color: p.accent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
