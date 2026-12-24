import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ahpu_next/app/pages/appearance_page.dart';
import 'package:ahpu_next/core/design/prism.dart';
import 'package:ahpu_next/core/native/native_bridge.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 1x1 透明 PNG 最小合法字节，用于构造可安全预检的 `.ahputheme` 测试皮肤包。
final Uint8List _kTinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// 合法 64 位十六进制 SHA-256 占位值（不含孤立 12 位纯数字串）。
const String _kSampleSha256 =
    'a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2e3f4a5b6c7d8e9f0a1b2';

Uint8List _buildSampleArchiveBytes({
  String id = 'plaza_demo',
  String name = '徽州青瓷',
}) {
  final Archive archive = Archive();
  final Map<String, Object?> manifest = <String, Object?>{
    'schemaVersion': 2,
    'id': id,
    'name': name,
    'description': '在线皮肤广场测试皮肤包',
    'author': 'AHPU Community',
    'customSeedArgb': 0xFF3B6E8C,
    'colorStyle': 'tinted',
    'preferredMode': 'light',
    'surfaceStyle': 'outlined',
    'cardOpacity': 0.86,
    'dockEarStyle': 'cat',
    'assets': <String, Object?>{'coverImage': 'assets/cover.png'},
  };
  final List<int> manifestBytes = utf8.encode(jsonEncode(manifest));
  archive.addFile(
    ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
  );
  archive.addFile(
    ArchiveFile('assets/cover.png', _kTinyPng.length, _kTinyPng),
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

class _FakeDioAdapter implements HttpClientAdapter {
  _FakeDioAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return _handler(options);
  }
}

void main() {
  tearDown(() {
    PrismSkinRegistry.clearExternalSkins();
  });

  group('PrismSkinCatalogEntry & JSON parsing', () {
    test('parses catalog object JSON and round-trips entry cleanly', () {
      final String rawJson = jsonEncode(<String, Object?>{
        'schemaVersion': 1,
        'updatedAt': '2026-12-24',
        'mirrors': <String>[
          'https://gh-proxy.org/',
          'https://ghproxy.net/',
          'http://insecure.mirror.example/',
        ],
        'skins': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'huizhou_ink',
            'name': '徽州水墨',
            'author': 'AHPU Next',
            'description': '青黛徽派水墨与轻盈留白',
            'seedArgb': 0xFF3B6E8C,
            'previewUrl':
                'https://raw.githubusercontent.com/goesblank/AHPU_NEXT/skin-catalog/previews/huizhou.png',
            'downloadUrl':
                'https://github.com/goesblank/AHPU_NEXT/releases/download/skins-v1/huizhou_ink.ahputheme',
            'sha256': _kSampleSha256.toUpperCase(),
            'sizeBytes': 524288,
            'tags': <String>['原创', '水墨'],
            'dockEarStyle': 'cat',
            'schemaVersion': 2,
          },
          <String, Object?>{
            'id': 'matcha_cat',
            'name': '抹茶小猫',
            'author': '社区画师',
            'description': '治愈抹茶奶油色',
            'seedArgb': '#4F9D69',
            'downloadUrl':
                'https://github.com/goesblank/AHPU_NEXT/releases/download/skins-v1/matcha_cat.ahputheme',
            'sha256': _kSampleSha256,
            'sizeBytes': 1572864,
            'tags': <String>['治愈', '圆耳'],
            'dockEarStyle': 'round',
            'schemaVersion': 2,
          },
          // 缺少名称的异常项应被自动跳过
          <String, Object?>{'id': 'broken_entry', 'name': ''},
        ],
      });

      final ({List<PrismSkinCatalogEntry> entries, List<String> mirrors})
      parsed = PrismSkinCatalogService.parseCatalogPayload(rawJson);

      expect(parsed.mirrors, <String>[
        'https://gh-proxy.org/',
        'https://ghproxy.net/',
      ]);
      expect(parsed.entries, hasLength(2));

      final PrismSkinCatalogEntry first = parsed.entries.first;
      expect(first.id, 'huizhou_ink');
      expect(first.name, '徽州水墨');
      expect(first.author, 'AHPU Next');
      expect(first.seedArgb, 0xFF3B6E8C);
      expect(first.hasValidSha256, isTrue);
      expect(first.normalizedSha256, _kSampleSha256);
      expect(first.formattedSize, '512 KB');
      expect(first.tags, <String>['原创', '水墨']);
      expect(first.dockEarStyle, PrismDockEarStyle.cat);
      expect(first.schemaVersion, 2);

      // toJson -> fromJson 往返一致
      final PrismSkinCatalogEntry roundTripped = PrismSkinCatalogEntry.fromJson(
        first.toJson(),
      );
      expect(roundTripped, first);

      final PrismSkinCatalogEntry second = parsed.entries[1];
      expect(second.seedArgb, 0xFF4F9D69);
      expect(second.formattedSize, '1.5 MB');
      expect(second.dockEarStyle, PrismDockEarStyle.round);
    });

    test('accepts root JSON array and rejects malformed catalog JSON', () {
      final String arrayJson = jsonEncode(<Map<String, Object?>>[
        <String, Object?>{
          'id': 'minimal_skin',
          'name': '极简测试',
          'downloadUrl': 'https://example.com/minimal.ahputheme',
          'sha256': _kSampleSha256,
        },
      ]);
      final List<PrismSkinCatalogEntry> entries =
          PrismSkinCatalogService.parseCatalogJson(arrayJson);
      expect(entries, hasLength(1));
      expect(entries.single.id, 'minimal_skin');

      expect(
        () => PrismSkinCatalogService.parseCatalogJson('not json'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => PrismSkinCatalogService.parseCatalogJson('{"no_list": true}'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Mirror URL building & custom catalog URL persistence', () {
    test('builds GHProxy -> GHProxyNet -> direct GitHub Raw fallback chain', () {
      final List<String> urls = PrismSkinCatalogService.buildMirrorUrls(
        PrismSkinCatalogService.defaultCatalogUrl,
      );
      expect(urls, <String>[
        'https://gh-proxy.org/https://raw.githubusercontent.com/goesblank/AHPU_NEXT/skin-catalog/catalog.json',
        'https://ghproxy.net/https://raw.githubusercontent.com/goesblank/AHPU_NEXT/skin-catalog/catalog.json',
        'https://raw.githubusercontent.com/goesblank/AHPU_NEXT/skin-catalog/catalog.json',
      ]);

      final List<String> releaseUrls = PrismSkinCatalogService.buildMirrorUrls(
        'https://github.com/goesblank/AHPU_NEXT/releases/download/skins-v1/demo.ahputheme',
      );
      expect(releaseUrls, <String>[
        'https://gh-proxy.org/https://github.com/goesblank/AHPU_NEXT/releases/download/skins-v1/demo.ahputheme',
        'https://ghproxy.net/https://github.com/goesblank/AHPU_NEXT/releases/download/skins-v1/demo.ahputheme',
        'https://github.com/goesblank/AHPU_NEXT/releases/download/skins-v1/demo.ahputheme',
      ]);
    });

    test('keeps non-GitHub custom HTTPS URLs direct and rejects malformed URLs', () {
      expect(
        PrismSkinCatalogService.buildMirrorUrls(
          'https://skins.example.org/catalog.json',
        ),
        <String>['https://skins.example.org/catalog.json'],
      );
      expect(
        PrismSkinCatalogService.buildMirrorUrls(
          'http://insecure.example.org/catalog.json',
        ),
        isEmpty,
      );
      expect(PrismSkinCatalogService.buildMirrorUrls('not a url'), isEmpty);
      expect(
        PrismSkinCatalogService.buildMirrorUrls('file:///etc/passwd'),
        isEmpty,
      );
      expect(
        PrismSkinCatalogService.buildMirrorUrls('https://localhost'),
        isEmpty,
      );
    });

    test('persists custom catalog URL in HotCache and rejects malformed URLs', () async {
      final HotCache cache = HotCache.inMemory();
      final PrismSkinCatalogService service = PrismSkinCatalogService(
        cache: cache,
      );

      expect(
        await service.resolveActiveCatalogUrl(),
        PrismSkinCatalogService.defaultCatalogUrl,
      );

      const String customUrl = 'https://mirror.example.org/ahpu/catalog.json';
      await service.setCustomCatalogUrl(customUrl);
      expect(
        await cache.get<String>('settings', 'skin_catalog_custom_url'),
        customUrl,
      );
      expect(await service.resolveActiveCatalogUrl(), customUrl);

      await expectLater(
        service.setCustomCatalogUrl('http://insecure.example.org/catalog.json'),
        throwsA(isA<PrismSkinCatalogException>()),
      );
      await expectLater(
        service.setCustomCatalogUrl('javascript:alert(1)'),
        throwsA(isA<PrismSkinCatalogException>()),
      );

      // 传空重置回默认官方源
      await service.setCustomCatalogUrl('');
      expect(await service.getCustomCatalogUrl(), isNull);
      expect(
        await service.resolveActiveCatalogUrl(),
        PrismSkinCatalogService.defaultCatalogUrl,
      );
    });
  });

  group('Catalog fetching & SHA-256 verified downloads', () {
    test('prefers nativeHttpGet and falls back to Dio across mirrors', () async {
      final String catalogBody = jsonEncode(<String, Object?>{
        'skins': <Map<String, Object?>>[
          <String, Object?>{
            'id': 'native_hit',
            'name': '原生通道命中',
            'downloadUrl': 'https://github.com/goesblank/AHPU_NEXT/releases/download/v1/a.ahputheme',
            'sha256': _kSampleSha256,
          },
        ],
      });

      final List<String> nativeUrls = <String>[];
      final PrismSkinCatalogService nativeSvc = PrismSkinCatalogService(
        cache: HotCache.inMemory(),
        nativeHttpGet: (
          String url, {
          Map<String, String> headers = const <String, String>{},
          Duration timeout = const Duration(seconds: 6),
        }) async {
          nativeUrls.add(url);
          return NativeHttpResponse(statusCode: 200, body: catalogBody);
        },
      );

      final PrismSkinCatalogResult nativeRes = await nativeSvc.fetchCatalog();
      expect(nativeRes.entries, hasLength(1));
      expect(nativeRes.entries.single.id, 'native_hit');
      expect(nativeUrls.single, startsWith('https://gh-proxy.org/'));

      // 当 nativeHttpGet 返回 null 且第一镜像失败时，自动降级 Dio 并切到第二镜像
      final List<String> dioUrls = <String>[];
      final Dio fakeDio = Dio()
        ..httpClientAdapter = _FakeDioAdapter((RequestOptions opt) async {
          dioUrls.add(opt.uri.toString());
          if (opt.uri.host == 'gh-proxy.org') {
            return ResponseBody.fromString('error', 502);
          }
          return ResponseBody.fromString(catalogBody, 200);
        });

      final PrismSkinCatalogService dioFallbackSvc = PrismSkinCatalogService(
        dio: fakeDio,
        cache: HotCache.inMemory(),
        nativeHttpGet: (
          String url, {
          Map<String, String> headers = const <String, String>{},
          Duration timeout = const Duration(seconds: 6),
        }) async => null,
      );

      final PrismSkinCatalogResult dioRes = await dioFallbackSvc.fetchCatalog();
      expect(dioRes.entries, hasLength(1));
      expect(dioUrls, hasLength(2));
      expect(dioUrls.first, startsWith('https://gh-proxy.org/'));
      expect(dioUrls[1], startsWith('https://ghproxy.net/'));
    });

    test('accepts matching SHA-256 download with mirror failover and progress', () async {
      final Directory tmpDir = await Directory.systemTemp.createTemp(
        'ahpu_plaza_ok_',
      );
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final Uint8List archiveBytes = _buildSampleArchiveBytes(
        id: 'plaza_ok',
        name: '青瓷测试',
      );
      final File refFile = File(
        '${tmpDir.path}${Platform.pathSeparator}ref.ahputheme',
      )..writeAsBytesSync(archiveBytes, flush: true);
      final String expectedSha = await PrismSkinCatalogService.computeFileSha256(
        refFile,
      );

      final List<String> triedUrls = <String>[];
      final List<double?> progressEvents = <double?>[];
      final PrismSkinCatalogService service = PrismSkinCatalogService(
        cache: HotCache.inMemory(),
        tempDirProvider: () async => tmpDir,
        downloadFile: (
          String url,
          String savePath,
          void Function(int received, int total)? onProgress,
        ) async {
          triedUrls.add(url);
          if (url.startsWith('https://gh-proxy.org/')) {
            throw const SocketException('mirror unavailable');
          }
          onProgress?.call(archiveBytes.length ~/ 2, archiveBytes.length);
          await File(savePath).writeAsBytes(archiveBytes, flush: true);
          onProgress?.call(archiveBytes.length, archiveBytes.length);
        },
      );

      final PrismSkinCatalogEntry entry = PrismSkinCatalogEntry(
        id: 'plaza_ok',
        name: '青瓷测试',
        downloadUrl:
            'https://github.com/goesblank/AHPU_NEXT/releases/download/skins-v1/plaza_ok.ahputheme',
        sha256: expectedSha,
        sizeBytes: archiveBytes.length,
      );

      final String savedPath = await service.downloadSkinPack(
        entry,
        onProgress: progressEvents.add,
      );

      expect(File(savedPath).existsSync(), isTrue);
      expect(savedPath, endsWith('.ahputheme'));
      expect(
        await PrismSkinCatalogService.computeFileSha256(File(savedPath)),
        expectedSha,
      );
      expect(triedUrls, hasLength(2));
      expect(triedUrls.first, startsWith('https://gh-proxy.org/'));
      expect(triedUrls[1], startsWith('https://ghproxy.net/'));
      expect(progressEvents.last, 1.0);

      // 下载产物可直接通过 PrismSkinStore 预检
      final PrismSkinStore store = PrismSkinStore(
        rootDirOverride: Directory(
          '${tmpDir.path}${Platform.pathSeparator}installed',
        ),
      );
      final PrismSkinArchivePreview preview = await store.inspectArchive(
        savedPath,
      );
      expect(preview.manifest.id, 'plaza_ok');
    });

    test('rejects SHA-256 mismatch and cleans up all temp files', () async {
      final Directory tmpDir = await Directory.systemTemp.createTemp(
        'ahpu_plaza_badsha_',
      );
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final Uint8List tamperedBytes = _buildSampleArchiveBytes(
        id: 'tampered',
        name: '被篡改的皮肤',
      );
      final PrismSkinCatalogService service = PrismSkinCatalogService(
        cache: HotCache.inMemory(),
        tempDirProvider: () async => tmpDir,
        downloadFile: (
          String url,
          String savePath,
          void Function(int received, int total)? onProgress,
        ) async {
          await File(savePath).writeAsBytes(tamperedBytes, flush: true);
        },
      );

      const PrismSkinCatalogEntry entry = PrismSkinCatalogEntry(
        id: 'tampered',
        name: '被篡改的皮肤',
        downloadUrl: 'https://skins.example.org/tampered.ahputheme',
        sha256: _kSampleSha256,
        sizeBytes: 1024,
      );

      await expectLater(
        service.downloadSkinPack(entry),
        throwsA(
          isA<PrismSkinCatalogException>().having(
            (PrismSkinCatalogException e) => e.message,
            'message',
            contains('SHA-256'),
          ),
        ),
      );

      // 确认所有临时 .part 与目标 .ahputheme 文件均已清理
      final Directory dlDir = Directory(
        '${tmpDir.path}${Platform.pathSeparator}skin_plaza',
      );
      final List<FileSystemEntity> remaining = dlDir.existsSync()
          ? dlDir.listSync()
          : const <FileSystemEntity>[];
      expect(remaining, isEmpty);
    });

    test('rejects missing/invalid SHA-256 and malformed URLs before network I/O', () async {
      bool networkCalled = false;
      final PrismSkinCatalogService service = PrismSkinCatalogService(
        cache: HotCache.inMemory(),
        downloadFile: (
          String url,
          String savePath,
          void Function(int received, int total)? onProgress,
        ) async {
          networkCalled = true;
        },
      );

      const PrismSkinCatalogEntry noSha = PrismSkinCatalogEntry(
        id: 'no_sha',
        name: '无哈希皮肤',
        downloadUrl: 'https://skins.example.org/no_sha.ahputheme',
        sha256: '',
      );
      const PrismSkinCatalogEntry shortSha = PrismSkinCatalogEntry(
        id: 'short_sha',
        name: '短哈希皮肤',
        downloadUrl: 'https://skins.example.org/short_sha.ahputheme',
        sha256: 'deadbeef',
      );
      const PrismSkinCatalogEntry badUrl = PrismSkinCatalogEntry(
        id: 'bad_url',
        name: '非法地址皮肤',
        downloadUrl: 'http://insecure.example.org/bad.ahputheme',
        sha256: _kSampleSha256,
      );

      await expectLater(
        service.downloadSkinPack(noSha),
        throwsA(isA<PrismSkinCatalogException>()),
      );
      await expectLater(
        service.downloadSkinPack(shortSha),
        throwsA(isA<PrismSkinCatalogException>()),
      );
      await expectLater(
        service.downloadSkinPack(badUrl),
        throwsA(isA<PrismSkinCatalogException>()),
      );
      await expectLater(
        service.fetchCatalog(overrideUrl: 'http://bad.example.org/c.json'),
        throwsA(isA<PrismSkinCatalogException>()),
      );
      expect(networkCalled, isFalse);
    });
  });

  group('AppearancePage Online Skin Plaza rendering', () {
    testWidgets(
      'renders plaza cards with installed/download states and custom source sheet',
      (WidgetTester tester) async {
        final Directory tmpDir = Directory.systemTemp.createTempSync(
          'ahpu_plaza_ui_',
        );
        addTearDown(() {
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });

        final PrismSkinStore store = PrismSkinStore(
          rootDirOverride: Directory(
            '${tmpDir.path}${Platform.pathSeparator}skins',
          ),
        );
        // 预注册一个已安装的皮肤以验证「已安装 · 立即使用」状态
        final File installedZip = File(
          '${tmpDir.path}${Platform.pathSeparator}installed.ahputheme',
        )..writeAsBytesSync(
          _buildSampleArchiveBytes(id: 'installed_skin', name: '已安装皮肤'),
          flush: true,
        );
        await tester.runAsync(() => store.importArchive(installedZip.path));

        final String catalogJson = jsonEncode(<String, Object?>{
          'skins': <Map<String, Object?>>[
            <String, Object?>{
              'id': 'installed_skin',
              'name': '已安装皮肤',
              'author': 'AHPU Next',
              'description': '本地已有皮肤',
              'seedArgb': 0xFF3B6E8C,
              'downloadUrl': 'https://skins.example.org/installed.ahputheme',
              'sha256': _kSampleSha256,
              'sizeBytes': 327680,
              'tags': <String>['原创', '清透'],
              'dockEarStyle': 'cat',
            },
            <String, Object?>{
              'id': 'cloud_matcha',
              'name': '云端抹茶猫',
              'author': '社区创作者',
              'description': '待下载测试皮肤',
              'seedArgb': 0xFF4F9D69,
              'downloadUrl': 'https://skins.example.org/matcha.ahputheme',
              'sha256': _kSampleSha256,
              'sizeBytes': 1258291,
              'tags': <String>['治愈', '抹茶'],
              'dockEarStyle': 'round',
            },
          ],
        });

        final HotCache cache = HotCache.inMemory();
        final PrismSkinCatalogService catalogService = PrismSkinCatalogService(
          cache: cache,
          tempDirProvider: () async => tmpDir,
          httpGet: (_) async => catalogJson,
        );

        final PrismThemeController ctrl = PrismThemeController();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: PrismTheme.build(brightness: Brightness.light),
            home: AppearancePage(
              themeController: ctrl,
              skinStore: store,
              catalogService: catalogService,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Finder mainScroll = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text('已安装 · 立即使用'),
          200,
          scrollable: mainScroll,
        );
        await tester.pumpAndSettle();

        expect(find.text('在线皮肤广场'), findsOneWidget);
        expect(find.text('自定义源'), findsOneWidget);
        expect(find.text('已安装皮肤'), findsAtLeastNWidgets(1));
        expect(find.text('云端抹茶猫'), findsOneWidget);
        expect(find.text('已安装 · 立即使用'), findsOneWidget);
        expect(find.text('下载并预览'), findsOneWidget);
        expect(find.text('治愈'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 点击「已安装 · 立即使用」直接应用该皮肤
        await tester.tap(find.text('已安装 · 立即使用'));
        await tester.pumpAndSettle();
        expect(ctrl.config.activeSkinId, 'installed_skin');

        // 打开「自定义源」弹层，验证 PrismDisposableScope 关闭无红屏
        await tester.ensureVisible(find.text('自定义源'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('自定义源'));
        await tester.pumpAndSettle();
        expect(find.text('自定义皮肤广场源'), findsOneWidget);
        expect(find.text('恢复默认源'), findsOneWidget);
        expect(find.text('保存并刷新'), findsOneWidget);

        await tester.enterText(
          find.byType(TextField),
          'https://custom.example.org/catalog.json',
        );
        await tester.tap(find.text('保存并刷新'));
        await tester.pumpAndSettle();
        expect(
          await cache.get<String>('settings', 'skin_catalog_custom_url'),
          'https://custom.example.org/catalog.json',
        );
        expect(find.text('自定义'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'shows graceful offline state without blocking local skins or DIY when catalog fails',
      (WidgetTester tester) async {
        final Directory tmpDir = Directory.systemTemp.createTempSync(
          'ahpu_plaza_offline_',
        );
        addTearDown(() {
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });
        final PrismSkinStore store = PrismSkinStore(
          rootDirOverride: Directory(
            '${tmpDir.path}${Platform.pathSeparator}skins',
          ),
        );
        await tester.runAsync(() => store.loadInstalledSkins());
        final PrismSkinCatalogService failingCatalog = PrismSkinCatalogService(
          cache: HotCache.inMemory(),
          httpGet: (_) async => throw const SocketException('offline'),
        );
        final PrismThemeController ctrl = PrismThemeController();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: PrismTheme.build(brightness: Brightness.dark),
            home: AppearancePage(
              themeController: ctrl,
              skinStore: store,
              catalogService: failingCatalog,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('导入本地皮肤包'), findsOneWidget);
        expect(find.text('DIY 自制主题皮肤'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('在线皮肤广场暂不可用'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('在线皮肤广场'), findsOneWidget);
        expect(find.text('在线皮肤广场暂不可用'), findsOneWidget);
        expect(find.text('重试'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'default singleton AppearancePage settles cleanly without infinite spinners or pending timers',
      (WidgetTester tester) async {
        final PrismThemeController ctrl = PrismThemeController();
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: PrismTheme.build(brightness: Brightness.light),
            home: AppearancePage(themeController: ctrl),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('外观与皮肤中心'), findsOneWidget);
        expect(find.text('导入本地皮肤包'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 卸载页面确认 CancelToken 正确取消挂起请求且无残留定时器
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
