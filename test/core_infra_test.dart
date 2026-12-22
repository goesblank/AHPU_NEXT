import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ahpu_next/core/auth/ahpu_auth_engine.dart';
import 'package:ahpu_next/core/auth/campus_services.dart';
import 'package:ahpu_next/core/auth/wisedu_crypto.dart';
import 'package:ahpu_next/core/auth/wxsmart_hall.dart';
import 'package:ahpu_next/core/config/campus_config.dart';
import 'package:ahpu_next/core/logging/app_log.dart';
import 'package:ahpu_next/core/net/campus_net.dart';
import 'package:ahpu_next/core/net/http_pool.dart';
import 'package:ahpu_next/core/net/webvpn_codec.dart';
import 'package:ahpu_next/core/storage/hot_cache.dart';
import 'package:ahpu_next/core/storage/secure_vault.dart';
import 'package:ahpu_next/core/update/app_update_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);
}

ResponseBody _textBody(
  String text, {
  int statusCode = 200,
  Map<String, List<String>> headers = const <String, List<String>>{},
}) {
  return ResponseBody.fromString(
    text,
    statusCode,
    headers: <String, List<String>>{
      'content-type': <String>['text/html; charset=utf-8'],
      ...headers,
    },
  );
}

void main() {
  group('DiagnosticRedactor', () {
    test('redacts tokens, cookies, passwords, and 12-digit student ids', () {
      const String raw =
          'GET /cb?ticket=ST-99887766&user=202512340001 Authorization: Bearer abc.def.ghi';
      final String masked = DiagnosticRedactor.redactText(raw);
      expect(masked, isNot(contains('ST-99887766')));
      expect(masked, isNot(contains('202512340001')));
      expect(masked, isNot(contains('abc.def.ghi')));
      expect(masked, contains('2025****0001'));
      expect(masked, contains('ticket=***'));

      final Map<String, Object?> redacted = DiagnosticRedactor.redactMap(
        <String, Object?>{
          'password': 'secret',
          'cookie': 'JSESSIONID=123',
          'status': 200,
        },
      );
      expect(redacted['password'], '***');
      expect(redacted['cookie'], '***');
      expect(redacted['status'], 200);
    });

    test('redacts Cookie/Set-Cookie values while keeping names and paths, and previews body', () async {
      final Map<String, Object?> headers = DiagnosticRedactor.redactHeaders(
        <String, dynamic>{
          'Cookie': 'GUESTSESSIONID=secret-guest; JSESSIONID=secret-jsid',
          'Set-Cookie': <String>[
            'JSESSIONID=topsecret; Path=/ahpu; HttpOnly',
          ],
          'Authorization': 'Bearer super-secret',
          'X-Request-Ts': '1797523024763',
        },
      );
      expect(headers['Cookie'], 'GUESTSESSIONID=***; JSESSIONID=***');
      expect(headers['Set-Cookie'], <String>[
        'JSESSIONID=***; Path=/ahpu; HttpOnly',
      ]);
      expect(headers['Authorization'], '***');
      // 13 位时间戳不被误脱敏
      expect(headers['X-Request-Ts'], '1797523024763');

      final RedactedBodyPreview preview = DiagnosticRedactor.previewBody(
        'user=202512340001 ${'a' * 200}',
        maxChars: 40,
      );
      expect(preview.truncated, isTrue);
      expect(preview.totalLength, greaterThan(200));
      expect(preview.text, contains('2025****0001'));
      expect(preview.text, isNot(contains('202512340001')));

      final String exported = await AppLog.instance.exportText(
        meta: const <String, Object?>{'version': '1.0.0'},
      );
      expect(exported, contains('report.header'));
      expect(exported, contains('AHPU Next'));
    });
  });

  group('HotCache & SecureVault', () {
    test('supports synchronous SWR reads and partition clear', () async {
      final HotCache cache = HotCache.inMemory();
      await cache.preload(<String>['timetable', 'settings']);
      expect(cache.getSync<String>('settings', 'theme'), isNull);

      await cache.put('settings', 'theme', 'dark');
      expect(cache.getSync<String>('settings', 'theme'), 'dark');

      await cache.clearPartition('settings');
      expect(cache.getSync<String>('settings', 'theme'), isNull);
    });

    test('SecureVault mirrors writes and deletes by prefix', () async {
      final SecureVault vault = SecureVault.inMemory();
      await vault.warmUp();
      await vault.write('cookie_jar.a', '1');
      await vault.write('cookie_jar.b', '2');
      await vault.write('auth.keep', 'yes');

      expect(vault.readSync('cookie_jar.a'), '1');
      await vault.deleteByPrefix('cookie_jar.');
      expect(vault.readSync('cookie_jar.a'), isNull);
      expect(vault.readSync('cookie_jar.b'), isNull);
      expect(vault.readSync('auth.keep'), 'yes');
    });
  });

  group('WebVpnCodec', () {
    test('round-trips standard and custom-port campus URIs', () {
      final WebVpnCodec codec = WebVpnCodec.instance;
      final Uri jwxt = Uri.parse(
        'http://${CampusHosts.jwxt}/ahpu/courseTableForStd.action?ids=1',
      );
      final Uri proxied = codec.rewriteUri(jwxt);
      expect(codec.isWebVpnUri(proxied), isTrue);
      expect(proxied.port, kWebVpnProxyPort);
      expect(codec.restoreUri(proxied), jwxt);

      final Uri customPort = Uri.parse(
        'http://${CampusHosts.ehall}:8080/portal/home',
      );
      expect(codec.restoreUri(codec.rewriteUri(customPort)), customPort);
    });

    test('separates direct public campus hosts from proxied internal hosts', () {
      final WebVpnCodec codec = WebVpnCodec.instance;
      expect(codec.shouldProxyHost(CampusHosts.jwxt), isTrue);
      expect(codec.shouldProxyHost(CampusHosts.wxsmart), isTrue);
      expect(codec.shouldProxyHost(CampusHosts.ehall), isTrue);
      expect(codec.shouldProxyHost('10.20.30.40'), isTrue);

      expect(codec.shouldProxyHost(CampusHosts.authserver), isFalse);
      expect(codec.shouldProxyHost(CampusHosts.secondClass), isFalse);
      expect(codec.shouldProxyHost(CampusHosts.jwc), isFalse);
      expect(codec.shouldProxyHost(CampusHosts.webvpn), isFalse);
      expect(WebVpnCodec.isGatewayCookieName('GUESTSESSIONID'), isTrue);
      expect(WebVpnCodec.isGatewayCookieName('JSESSIONID'), isFalse);
    });
  });

  group('WiseduCrypto & AhpuPasskeyVault', () {
    test('produces deterministic AES-128-CBC output and valid passkey roundtrip', () {
      final String enc1 = WiseduCrypto.encryptWithFixedRandom(
        password: 'MyPass!2026',
        salt: '1234567890abcdef',
        prefix64: List<String>.filled(64, 'A').join(),
        iv16: 'abcdef1234567890',
      );
      final String enc2 = WiseduCrypto.encryptWithFixedRandom(
        password: 'MyPass!2026',
        salt: '1234567890abcdef',
        prefix64: List<String>.filled(64, 'A').join(),
        iv16: 'abcdef1234567890',
      );
      expect(enc1, enc2);
      expect(base64Decode(enc1).length % 16, 0);

      final String token = AhpuPasskeyVault.encode(
        studentId: '202512340001',
        password: 'demo-password',
        displayName: '测试同学',
      );
      expect(token.startsWith(AhpuPasskeyVault.prefix), isTrue);

      final decoded = AhpuPasskeyVault.decode(token);
      expect(decoded, isNotNull);
      expect(decoded!.studentId, '202512340001');
      expect(decoded.password, 'demo-password');
      expect(decoded.displayName, '测试同学');
      expect(AhpuPasskeyVault.decode('invalid:abc'), isNull);
    });
  });

  group('CAS, Wxsmart, and SecondClass parsers', () {
    test('parses CAS login form and normalizes non-password cllt', () {
      const String html = '''
      <form id="pwdFromId">
        <input type="hidden" name="execution" value="e1s1" />
        <input type="hidden" id="pwdEncryptSalt" value="0123456789abcdef" />
        <input type="hidden" name="cllt" value="qrLogin" />
        <input type="hidden" name="dllt" value="generalLogin" />
      </form>
      ''';
      final CasFormParams? params = AhpuAuthEngine.parseCasLoginForm(html);
      expect(params, isNotNull);
      expect(params!.execution, 'e1s1');
      expect(params.salt, '0123456789abcdef');
      expect(params.cllt, 'userNameLogin');
    });

    test('normalizes wxy redirect host back to wxsmart with ticket', () {
      final Uri broken = Uri.parse(
        'https://${CampusHosts.wxy}/microcampus/api/usercas/wapLogin?ticket=ST-123',
      );
      final Uri fixed = WxsmartContract.normalizeLandingUri(broken);
      expect(fixed.scheme, 'http');
      expect(fixed.host, CampusHosts.wxsmart);
      expect(fixed.queryParameters['ticket'], 'ST-123');
    });

    test('matches Wxsmart mobileJwxt and librarySeat presets accurately', () {
      final WxsmartCatalog catalog = WxsmartHallClient.parseCatalogResponse(
        <String, Object?>{
          'code': '0000',
          'data': <String, Object?>{
            '教学服务': <Map<String, Object?>>[
              <String, Object?>{
                'functionCode': 'F_JW',
                'functionName': '移动教务',
                'webUrl': 'http://${CampusHosts.mobileJwxt}/app-web/',
              },
            ],
            '图书服务': <Map<String, Object?>>[
              <String, Object?>{
                'functionCode': 'F_SEAT',
                'functionName': '图书馆座位预约',
                'webUrl': 'https://seat.example.org/reserve',
              },
            ],
          },
        },
      );
      expect(
        WxsmartPreset.mobileJwxt.match(catalog.items)?.functionCode,
        'F_JW',
      );
      expect(
        WxsmartPreset.librarySeat.match(catalog.items)?.functionCode,
        'F_SEAT',
      );
    });
  });

  group('Single-Flight Network & Auth Concurrency', () {
    test('CampusNetDetector coalesces 5 concurrent probes into 1', () async {
      int probeCount = 0;
      final CampusNetDetector detector = CampusNetDetector(
        cache: HotCache.inMemory(),
        probe: () async {
          probeCount++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return true;
        },
      );

      final List<CampusNetState> results = await Future.wait<CampusNetState>(
        List<Future<CampusNetState>>.generate(5, (_) => detector.detect()),
      );
      expect(probeCount, 1);
      expect(results.every((CampusNetState s) => s == CampusNetState.onCampus), isTrue);
    });

    test('AhpuAuthEngine coalesces concurrent establish & retries once on expiry',
        () async {
      int casPostCount = 0;
      int businessCalls = 0;
      bool expiredOnce = false;

      final CampusNetDetector detector = CampusNetDetector(
        cache: HotCache.inMemory(),
        probe: () async => true,
      );
      final _StubAdapter adapter = _StubAdapter((RequestOptions opt) async {
        final Uri uri = opt.uri;
        if (uri.path.contains('/authserver/checkNeedCaptcha.htl')) {
          return _textBody('false');
        }
        if (uri.path.contains('/authserver/login')) {
          if (opt.method == 'POST') {
            casPostCount++;
            return _textBody(
              '',
              statusCode: 302,
              headers: <String, List<String>>{
                'location': <String>[
                  'http://${CampusHosts.jwxt}/ahpu/login.action?ticket=ST-OK',
                ],
                'set-cookie': <String>['CASTGC=TGT-VALID; Path=/authserver'],
              },
            );
          }
          final String cookie = '${opt.headers['cookie'] ?? ''}';
          if (cookie.contains('CASTGC=TGT-VALID')) {
            return _textBody(
              '',
              statusCode: 302,
              headers: <String, List<String>>{
                'location': <String>[
                  'http://${CampusHosts.jwxt}/ahpu/login.action?ticket=ST-SSO',
                ],
              },
            );
          }
          return _textBody(
            '<form id="pwdFromId">'
            '<input name="execution" value="e1s1"/>'
            '<input id="pwdEncryptSalt" value="1234567890abcdef"/>'
            '</form>',
          );
        }
        if (uri.path.endsWith('/ahpu/login.action')) {
          return _textBody('<html><body>EAMS Home</body></html>');
        }
        if (uri.path.endsWith('/ahpu/data.action')) {
          businessCalls++;
          if (!expiredOnce && businessCalls == 6) {
            expiredOnce = true;
            return _textBody('<html><form id="pwdFromId"></form></html>');
          }
          return _textBody('{"ok":true}');
        }
        return _textBody('not found', statusCode: 404);
      });

      final HttpPool pool = HttpPool.forTesting(
        detector: detector,
        campusAdapter: adapter,
      );
      final SecureVault vault = SecureVault.inMemory();
      final AhpuAuthEngine auth = AhpuAuthEngine(pool: pool, vault: vault);
      await auth.bindCredentials(
        studentId: '202512340001',
        password: 'secret',
        verifyOnline: false,
      );

      const JwxtContract contract = JwxtContract(moduleId: 'test');
      // 5 路并发业务请求：应合流为 1 次 CAS POST 登录
      final List<Response<dynamic>> batch = await Future.wait<Response<dynamic>>(
        List<Future<Response<dynamic>>>.generate(
          5,
          (_) => auth.execute(
            contract,
            () => RequestOptions(
              path: 'http://${CampusHosts.jwxt}/ahpu/data.action',
              method: 'GET',
            ),
          ),
        ),
      );
      expect(casPostCount, 1);
      expect(batch.every((Response<dynamic> r) => '${r.data}' == '{"ok":true}'), isTrue);

      // 第 6 次请求模拟会话过期 -> 自动经 CASTGC SSO 无感重登并重试成功
      final Response<dynamic> retried = await auth.execute(
        contract,
        () => RequestOptions(
          path: 'http://${CampusHosts.jwxt}/ahpu/data.action',
          method: 'GET',
        ),
      );
      expect('${retried.data}', '{"ok":true}');
      expect(casPostCount, 1); // 复用 CASTGC 票根，无需二次账密 POST
    });

    test('bindCredentials broadcasts credential only after CAS verification succeeds',
        () async {
      final List<String?> observedChanges = <String?>[];
      bool sawCredentialDuringCasPost = false;

      final CampusNetDetector detector = CampusNetDetector(
        cache: HotCache.inMemory(),
        probe: () async => true,
      );
      late AhpuAuthEngine auth;
      final _StubAdapter adapter = _StubAdapter((RequestOptions opt) async {
        final Uri uri = opt.uri;
        if (uri.path.contains('/authserver/checkNeedCaptcha.htl')) {
          return _textBody('false');
        }
        if (uri.path.contains('/authserver/login')) {
          if (opt.method == 'POST') {
            sawCredentialDuringCasPost = auth.credential.value != null;
            return _textBody(
              '',
              statusCode: 302,
              headers: <String, List<String>>{
                'location': <String>['https://${CampusHosts.ehall}/login?ticket=ST-1'],
                'set-cookie': <String>['CASTGC=TGT-BOUND; Path=/authserver'],
              },
            );
          }
          return _textBody(
            '<form id="pwdFromId">'
            '<input name="execution" value="e1s1"/>'
            '<input id="pwdEncryptSalt" value="1234567890abcdef"/>'
            '</form>',
          );
        }
        return _textBody('ok');
      });

      final HttpPool pool = HttpPool.forTesting(
        detector: detector,
        campusAdapter: adapter,
      );
      auth = AhpuAuthEngine(
        pool: pool,
        vault: SecureVault.inMemory(),
        jwxtMinInterval: Duration.zero,
      );
      auth.credential.addListener(() {
        observedChanges.add(auth.credential.value?.studentId);
      });

      await auth.bindCredentials(
        studentId: '202512340001',
        password: 'secret',
        verifyOnline: true,
      );

      expect(sawCredentialDuringCasPost, isFalse);
      expect(observedChanges, <String?>['202512340001']);
      expect(auth.status.value, AuthStatus.bound);
    });

    test('concurrent cold-start services serialize CAS form login and throttle JWXT',
        () async {
      int casFormGets = 0;
      int casPosts = 0;
      final List<DateTime> jwxtTimestamps = <DateTime>[];

      final CampusNetDetector detector = CampusNetDetector(
        cache: HotCache.inMemory(),
        probe: () async => true,
      );
      final _StubAdapter adapter = _StubAdapter((RequestOptions opt) async {
        final Uri uri = opt.uri;
        if (uri.path.contains('/authserver/checkNeedCaptcha.htl')) {
          return _textBody('false');
        }
        if (uri.path.contains('/authserver/login')) {
          final String service = uri.queryParameters['service'] ?? '';
          if (opt.method == 'POST') {
            casPosts++;
            await Future<void>.delayed(const Duration(milliseconds: 25));
            return _textBody(
              '',
              statusCode: 302,
              headers: <String, List<String>>{
                'location': <String>['$service?ticket=ST-FIRST'],
                'set-cookie': <String>['CASTGC=TGT-GLOBAL; Path=/authserver'],
              },
            );
          }
          final String cookie = '${opt.headers['cookie'] ?? ''}';
          if (cookie.contains('CASTGC=TGT-GLOBAL')) {
            return _textBody(
              '',
              statusCode: 302,
              headers: <String, List<String>>{
                'location': <String>['$service?ticket=ST-SSO'],
              },
            );
          }
          casFormGets++;
          return _textBody(
            '<form id="pwdFromId">'
            '<input name="execution" value="e1s1"/>'
            '<input id="pwdEncryptSalt" value="1234567890abcdef"/>'
            '</form>',
          );
        }
        if (uri.path.endsWith('/ahpu/login.action') ||
            uri.path.endsWith('/login')) {
          return _textBody('<html><body>OK</body></html>');
        }
        if (uri.path.contains('/ahpu/step')) {
          jwxtTimestamps.add(DateTime.now());
          return _textBody('ok:${uri.path}');
        }
        return _textBody('ok');
      });

      final HttpPool pool = HttpPool.forTesting(
        detector: detector,
        campusAdapter: adapter,
      );
      final AhpuAuthEngine auth = AhpuAuthEngine(
        pool: pool,
        vault: SecureVault.inMemory(),
        jwxtMinInterval: const Duration(milliseconds: 80),
      );
      await auth.bindCredentials(
        studentId: '202512340001',
        password: 'secret',
        verifyOnline: false,
      );

      // 两个不同子系统同时冷启动：全局 CAS 表单锁只允许 1 次表单 GET + 1 次 POST
      await Future.wait<Response<dynamic>>(<Future<Response<dynamic>>>[
        auth.execute(
          const EhallContract(),
          () => RequestOptions(
            path: 'https://${CampusHosts.ehall}/home',
            method: 'GET',
          ),
        ),
        auth.execute(
          const JwxtContract(moduleId: 'a'),
          () => RequestOptions(
            path: 'http://${CampusHosts.jwxt}/ahpu/step1.action',
            method: 'GET',
          ),
        ),
        auth.execute(
          const JwxtContract(moduleId: 'b'),
          () => RequestOptions(
            path: 'http://${CampusHosts.jwxt}/ahpu/step2.action',
            method: 'GET',
          ),
        ),
      ]);

      expect(casFormGets, 1);
      expect(casPosts, 1);
      expect(jwxtTimestamps, hasLength(2));
      expect(
        jwxtTimestamps[1].difference(jwxtTimestamps[0]).inMilliseconds,
        greaterThanOrEqualTo(65),
      );
    });
  });

  group('AppUpdateService security & semver guards', () {
    test('isAuthoritativeManifestSource rejects proxy URLs wrapping GitHub path', () {
      expect(
        AppUpdateService.isAuthoritativeManifestSource(
          'https://raw.githubusercontent.com/goesblank/AHPU_NEXT/release-meta/latest.json',
        ),
        isTrue,
      );
      expect(
        AppUpdateService.isAuthoritativeManifestSource(
          'https://api.github.com/repos/goesblank/AHPU_NEXT/releases/latest',
        ),
        isTrue,
      );
      expect(
        AppUpdateService.isAuthoritativeManifestSource(
          'https://gh-proxy.com/https://raw.githubusercontent.com/goesblank/AHPU_NEXT/release-meta/latest.json',
        ),
        isFalse,
      );
      expect(
        AppUpdateService.isAuthoritativeManifestSource(
          'https://ghproxy.net/https://raw.githubusercontent.com/goesblank/AHPU_NEXT/release-meta/latest.json',
        ),
        isFalse,
      );
      expect(
        AppUpdateService.isAuthoritativeManifestSource(
          'http://raw.githubusercontent.com/goesblank/AHPU_NEXT/release-meta/latest.json',
        ),
        isFalse,
      );
    });

    test('buildDownloadCandidates enforces HTTPS GitHub origin and mirrors', () {
      const String sha =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      final AppReleaseInfo? evil = AppReleaseInfo.fromManifestJson(
        <String, Object?>{
          'tag': 'v99.0.0',
          'apkUrl': 'https://evil.example.org/app-release.apk',
          'sha256': sha,
          'mirrors': <String>['http://insecure.mirror/'],
        },
      );
      expect(evil, isNotNull);
      expect(evil!.mirrors, isEmpty);
      expect(AppUpdateService.buildDownloadCandidates(evil), isEmpty);

      final AppReleaseInfo valid = AppReleaseInfo.fromManifestJson(
        <String, Object?>{
          'tag': 'v0.1.11',
          'apkUrl':
              'https://github.com/goesblank/AHPU_NEXT/releases/download/v0.1.11/app-release.apk',
          'sha256': sha,
          'mirrors': <String>['http://insecure.mirror/', 'https://safe.mirror/'],
        },
      )!;
      final List<ApkDownloadCandidate> cands =
          AppUpdateService.buildDownloadCandidates(valid);
      expect(cands, isNotEmpty);
      expect(
        cands.every((ApkDownloadCandidate c) => c.url.startsWith('https://')),
        isTrue,
      );
      expect(
        cands.any((ApkDownloadCandidate c) => c.url.contains('insecure.mirror')),
        isFalse,
      );
      expect(cands.last.isThirdPartyMirror, isFalse);
    });

    test('compareSemver respects prerelease precedence', () {
      expect(AppUpdateService.compareSemver('v0.1.11', '0.1.11-beta.1'), 1);
      expect(AppUpdateService.compareSemver('v0.1.11-beta.1', '0.1.11'), -1);
      expect(
        AppUpdateService.compareSemver('v0.1.11-beta.2', '0.1.11-beta.1'),
        1,
      );
      expect(AppUpdateService.compareSemver('v0.1.11-rc.1', '0.1.10'), 1);
      expect(AppUpdateService.compareSemver('v0.1.10', '0.1.10'), 0);
    });
  });

  group('Stage 2 P1: DiagnosticRedactor & HotCache Concurrency', () {
    test('redacts 10-digit AHPU student ID and URL-encoded tokens without harming unix timestamps', () {
      const String sample =
          'sid=3241234567&token%3DSECRET123&ts=1734864000&room=605';
      final String redacted = DiagnosticRedactor.redactText(sample);
      expect(redacted, isNot(contains('3241234567')));
      expect(redacted, contains('324****567'));
      expect(redacted, isNot(contains('SECRET123')));
      expect(redacted, contains('token%3D***'));
      expect(redacted, contains('1734864000'));
    });

    test('HotCache concurrent loadPartition does not resurrect cleared or overwrite newer puts', () async {
      final Directory tmp = await Directory.systemTemp.createTemp('ahpu_cache_');
      addTearDown(() async {
        if (await tmp.exists()) {
          await tmp.delete(recursive: true);
        }
      });
      final Directory hotDir = Directory(
        '${tmp.path}${Platform.pathSeparator}hot_cache',
      );
      await hotDir.create(recursive: true);
      final File pFile = File('${hotDir.path}${Platform.pathSeparator}demo.json');
      await pFile.writeAsString(jsonEncode(<String, Object?>{'k': 'old', 'onlyDisk': 'yes'}));

      final Completer<Directory?> gate = Completer<Directory?>();
      final HotCache cache = HotCache(resolveRootDir: () => gate.future);

      final Future<void> loadFut = cache.loadPartition('demo');
      final Future<void> clearFut = cache.clearPartition('demo');
      gate.complete(tmp);
      await Future.wait<void>(<Future<void>>[loadFut, clearFut]);

      expect(cache.getSync<String>('demo', 'k'), isNull);
      expect(cache.getSync<String>('demo', 'onlyDisk'), isNull);

      final Completer<Directory?> gate2 = Completer<Directory?>();
      await pFile.writeAsString(jsonEncode(<String, Object?>{'k': 'disk', 'extra': 'kept'}));
      final HotCache cache2 = HotCache(resolveRootDir: () => gate2.future);
      final Future<void> load2 = cache2.loadPartition('demo');
      final Future<void> put2 = cache2.put('demo', 'k', 'newMem');
      gate2.complete(tmp);
      await Future.wait<void>(<Future<void>>[load2, put2]);

      expect(cache2.getSync<String>('demo', 'k'), 'newMem');
      expect(cache2.getSync<String>('demo', 'extra'), 'kept');
    });
  });
}
