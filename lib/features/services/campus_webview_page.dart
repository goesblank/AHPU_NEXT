import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/ahpu_auth_engine.dart';
import '../../core/auth/wxsmart_hall.dart';
import '../../core/design/prism.dart';
import '../../core/logging/app_log.dart';
import '../../core/net/http_pool.dart';

/// 统一校园网页服务承载页（移动教务 / 图书馆座位预约 / 学习通作业）。
///
/// 内置重定向死循环保护与一键直接退出按钮，彻底解决座位预约多次返回无法退出的顽疾。
class CampusWebViewPage extends StatefulWidget {
  const CampusWebViewPage({
    super.key,
    required this.title,
    this.directUrl,
    this.wxsmartPreset,
  });

  final String title;
  final String? directUrl;
  final WxsmartPreset? wxsmartPreset;

  @override
  State<CampusWebViewPage> createState() => _CampusWebViewPageState();
}

class _CampusWebViewPageState extends State<CampusWebViewPage> {
  static final ScopedLogger _log = AppLog.logger('features.services.webview');

  WebViewController? _web;
  bool _resolving = true;
  double _progress = 0;
  String? _error;
  WxsmartCatalog? _catalog;
  int _rapidRedirects = 0;
  DateTime _lastNavAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _resolveAndLoad();
  }

  Future<void> _resolveAndLoad({Uri? overrideUri}) async {
    setState(() {
      _resolving = true;
      _error = null;
      _rapidRedirects = 0;
    });
    try {
      Uri? target = overrideUri;
      if (target == null && widget.wxsmartPreset != null) {
        final WxsmartCatalog catalog = await WxsmartHallClient.instance
            .loadCatalog();
        _catalog = catalog;
        final String? pref = await WxsmartHallClient.instance.readPreferredCode(
          widget.wxsmartPreset!.slotId,
        );
        final WxsmartAppItem? matched = widget.wxsmartPreset!.match(
          catalog.items,
          preferredCode: pref,
        );
        target = matched?.resolvedUri ?? WxsmartHallClient.hallIndexUri;
      } else if (target == null && widget.directUrl != null) {
        target = Uri.parse(widget.directUrl!);
      }

      if (target == null) {
        throw const FormatException('未找到可用的校园网页入口');
      }

      final Uri finalUri = await HttpPool.instance.resolveWebViewUri(target);
      await AhpuAuthEngine.instance.syncCookiesToWebView(
        extraUris: <Uri>[target, finalUri],
      );
      _log.info(
        'webview.resolve.ok',
        fields: <String, Object?>{
          'title': widget.title,
          'targetUrl': target.toString(),
          'finalUrl': finalUri.toString(),
        },
      );
      final WebViewController ctrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(
          NavigationDelegate(
            onProgress: (int progress) {
              if (mounted) setState(() => _progress = progress / 100.0);
            },
            onPageFinished: (String url) {
              _log.debug(
                'webview.page_finished',
                fields: <String, Object?>{'title': widget.title, 'url': url},
              );
            },
            onWebResourceError: (WebResourceError err) {
              _log.warning(
                'webview.resource_error',
                fields: <String, Object?>{
                  'title': widget.title,
                  'code': err.errorCode,
                  'type': err.errorType?.name,
                  'isForMainFrame': err.isForMainFrame,
                  'url': err.url,
                },
                error: err.description,
              );
            },
            onHttpError: (HttpResponseError err) {
              _log.warning(
                'webview.http_error',
                fields: <String, Object?>{
                  'title': widget.title,
                  'status': err.response?.statusCode,
                  'url': err.request?.uri.toString(),
                },
              );
            },
            onNavigationRequest: (NavigationRequest req) {
              final DateTime now = DateTime.now();
              if (now.difference(_lastNavAt).inMilliseconds < 650) {
                _rapidRedirects++;
              } else {
                _rapidRedirects = 0;
              }
              _lastNavAt = now;
              _log.debug(
                'webview.nav',
                fields: <String, Object?>{
                  'title': widget.title,
                  'url': req.url,
                  'isMainFrame': req.isMainFrame,
                  'rapidCount': _rapidRedirects,
                },
              );
              if (_rapidRedirects >= 8) {
                _log.warning(
                  'webview.loop_broken',
                  fields: <String, Object?>{
                    'title': widget.title,
                    'url': req.url,
                    'rapidCount': _rapidRedirects,
                  },
                );
                if (mounted) {
                  setState(() {
                    _error = '检测到服务重定向次数过多，已主动中断循环；可点击右上角刷新或切换微校园入口';
                  });
                }
                return NavigationDecision.prevent;
              }
              return NavigationDecision.navigate;
            },
          ),
        );
      await ctrl.loadRequest(finalUri);
      if (!mounted) return;
      setState(() {
        _web = ctrl;
        _resolving = false;
      });
    } catch (e, st) {
      _log.warning(
        'webview.resolve.failed',
        fields: <String, Object?>{'title': widget.title},
        error: e,
        stackTrace: st,
      );
      if (!mounted) return;
      setState(() {
        _resolving = false;
        _error = '打开「${widget.title}」失败，请确认已绑定统一门户且网络畅通';
      });
    }
  }

  void _openDirectoryPicker() {
    final WxsmartCatalog? cat = _catalog;
    if (cat == null) return;
    final Map<String, List<WxsmartAppItem>> grouped = cat.usableByCategory;
    showPrismSheet<void>(
      context: context,
      title: '切换微校园入口',
      builder: (BuildContext ctx) {
        return ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: grouped.entries.map((MapEntry<String, List<WxsmartAppItem>> e) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: PrismListGroup(
                header: e.key,
                children: e.value.map((WxsmartAppItem item) {
                  return PrismListTile(
                    title: item.functionName,
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      if (widget.wxsmartPreset != null) {
                        await WxsmartHallClient.instance.savePreferredCode(
                          widget.wxsmartPreset!.slotId,
                          item.functionCode,
                        );
                      }
                      await _resolveAndLoad(overrideUri: item.resolvedUri);
                    },
                  );
                }).toList(growable: false),
              ),
            );
          }).toList(growable: false),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final PrismPalette p = PrismPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '退出页面',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded),
        ),
        title: Text(widget.title),
        actions: <Widget>[
          if (_web != null)
            IconButton(
              tooltip: '网页后退',
              onPressed: () async {
                if (await _web!.canGoBack()) {
                  await _web!.goBack();
                } else if (context.mounted) {
                  Navigator.of(context).pop();
                }
              },
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            ),
          if (_catalog != null)
            IconButton(
              tooltip: '切换服务入口',
              onPressed: _openDirectoryPicker,
              icon: const Icon(Icons.apps_rounded),
            ),
          IconButton(
            tooltip: '重新加载',
            onPressed: () => _resolveAndLoad(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_progress > 0 && _progress < 1.0)
            LinearProgressIndicator(
              value: _progress,
              minHeight: 2,
              color: p.accent,
            ),
          Expanded(
            child: _resolving
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: PrismCard(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            _error!,
                            style: PrismTypography.body.copyWith(
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: PrismSpacing.md),
                          FilledButton(
                            onPressed: () => _resolveAndLoad(),
                            child: const Text('重试加载'),
                          ),
                        ],
                      ),
                    ),
                  )
                : WebViewWidget(controller: _web!),
          ),
        ],
      ),
    );
  }
}
