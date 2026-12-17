import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import '../config/campus_config.dart';

/// 安徽工程大学 Enlink WebVPN URL 编解码器（AES-128-CBC + PKCS7）。
///
/// 典型映射：
/// `http://xjwxt.<root>/ahpu/login.action` →
/// `https://webvpn.<root>:10443/http/webvpn<hex(aes_cbc_pkcs7(host))>/ahpu/login.action`
class WebVpnCodec {
  WebVpnCodec({
    String? webVpnHost,
    int? webVpnProxyPort,
    String? key,
    String? iv,
    String? campusRootDomain,
    Set<String>? directHosts,
  }) : webVpnHost = (webVpnHost ?? CampusHosts.webvpn).toLowerCase(),
       webVpnProxyPort = webVpnProxyPort ?? kWebVpnProxyPort,
       _key = Uint8List.fromList(utf8.encode(key ?? kWebVpnKey)),
       _iv = Uint8List.fromList(utf8.encode(iv ?? kWebVpnIv)),
       _campusRoot = (campusRootDomain ?? kCampusRootDomain).toLowerCase(),
       _directHosts = _resolveDirectHosts(
         (campusRootDomain ?? kCampusRootDomain).toLowerCase(),
         directHosts,
       ) {
    if (_key.length != 16) {
      throw ArgumentError.value(_key.length, 'key', 'AES-128 密钥长度必须为 16 字节');
    }
    if (_iv.length != 16) {
      throw ArgumentError.value(_iv.length, 'iv', 'AES-128-CBC IV 长度必须为 16 字节');
    }
  }

  /// 全局默认实例。
  static final WebVpnCodec instance = WebVpnCodec();

  static const String _hostPrefix = 'webvpn';
  static const int _hostCacheLimit = 64;

  /// Enlink WebVPN 网关全局 Cookie 名称（小写），禁止被改写到子路径下以免引发 302 死循环。
  static const Set<String> gatewayCookieNames = <String>{
    'guestsessionid',
    'access_token',
    'rurl',
    'gate',
    'wengine_vpn_ticket',
    'show_vpn',
    'refresh',
    'entoken',
  };

  static bool isGatewayCookieName(String name) =>
      gatewayCookieNames.contains(name.trim().toLowerCase());

  static final RegExp _proxiedPathRe = RegExp(
    r'^/(https?)/(webvpn[0-9a-fA-F]{32,})(/.*)?$',
  );
  static final RegExp _privateIpv4Re = RegExp(
    r'^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)',
  );

  final String webVpnHost;
  final int webVpnProxyPort;
  final Uint8List _key;
  final Uint8List _iv;
  final String _campusRoot;
  final Set<String> _directHosts;
  final Map<String, String> _encryptCache = <String, String>{};
  final Map<String, String?> _decryptCache = <String, String?>{};

  static Set<String> _resolveDirectHosts(
    String campusRoot,
    Set<String>? directHosts,
  ) {
    if (directHosts != null) {
      return <String>{for (final String h in directHosts) h.toLowerCase()};
    }
    if (campusRoot.isEmpty) return const <String>{};
    // 这些校园服务公网直接可达，校外无需经由 :10443 WebVPN 转发，减少一次中转延迟
    return <String>{
      'ids.$campusRoot',
      'www.$campusRoot',
      'jwc.$campusRoot',
      'opac.$campusRoot',
      'lib.$campusRoot',
      '2ndc.$campusRoot',
      'tysf.$campusRoot',
    };
  }

  /// 代理网关 Origin（如 `https://webvpn.<root>:10443`）。
  String get proxyOrigin => webVpnProxyPort == 443
      ? 'https://$webVpnHost'
      : 'https://$webVpnHost:$webVpnProxyPort';

  /// 是否已是 WebVPN 网关主机。
  bool isWebVpnUri(Uri uri) => uri.host.toLowerCase() == webVpnHost;

  /// 是否应走 WebVPN 代理（校内受限子域或 RFC1918 私有网段）。
  bool shouldProxyHost(String host) {
    final String lower = host.toLowerCase();
    if (lower.isEmpty ||
        lower == webVpnHost ||
        lower == 'localhost' ||
        lower == '127.0.0.1') {
      return false;
    }
    if (_directHosts.contains(lower)) return false;
    if (_campusRoot.isNotEmpty &&
        (lower == _campusRoot || lower.endsWith('.$_campusRoot'))) {
      return true;
    }
    return _privateIpv4Re.hasMatch(lower);
  }

  /// 将原始校内 [origin] 改写为 Enlink WebVPN 代理 URL。
  Uri rewriteUri(Uri origin) {
    final String scheme = origin.scheme.toLowerCase();
    if ((scheme != 'http' && scheme != 'https') ||
        origin.host.isEmpty ||
        isWebVpnUri(origin)) {
      return origin;
    }
    final bool isDefaultPort =
        !origin.hasPort ||
        (scheme == 'http' && origin.port == 80) ||
        (scheme == 'https' && origin.port == 443);
    final String hostTarget = isDefaultPort
        ? origin.host
        : '${origin.host}:${origin.port}';
    final String encodedHost = encryptHost(hostTarget);
    final String rawPath = origin.path.isEmpty
        ? '/'
        : (origin.path.startsWith('/') ? origin.path : '/${origin.path}');
    return Uri(
      scheme: 'https',
      host: webVpnHost,
      port: webVpnProxyPort == 443 ? null : webVpnProxyPort,
      path: '/$scheme/$encodedHost$rawPath',
      query: origin.hasQuery ? origin.query : null,
      fragment: origin.hasFragment ? origin.fragment : null,
    );
  }

  /// 将 Enlink WebVPN 代理 URL 还原为原始校内地址。
  Uri restoreUri(Uri proxied) {
    if (!isWebVpnUri(proxied)) return proxied;
    final RegExpMatch? match = _proxiedPathRe.firstMatch(proxied.path);
    if (match == null) return proxied;
    final String scheme = match.group(1)!.toLowerCase();
    final String encrypted = match.group(2)!;
    final String restPath = match.group(3) ?? '/';
    final String? hostTarget = decryptHost(encrypted);
    if (hostTarget == null || hostTarget.isEmpty) return proxied;

    String host = hostTarget;
    int? port;
    final int colonIdx = hostTarget.lastIndexOf(':');
    if (colonIdx > 0) {
      final int? parsedPort = int.tryParse(hostTarget.substring(colonIdx + 1));
      if (parsedPort != null) {
        host = hostTarget.substring(0, colonIdx);
        port = parsedPort;
      }
    }
    return Uri(
      scheme: scheme,
      host: host,
      port: port,
      path: restPath,
      query: proxied.hasQuery ? proxied.query : null,
      fragment: proxied.hasFragment ? proxied.fragment : null,
    );
  }

  /// 提取代理路径前缀（例如 `/http/webvpn<hex>/`），用于限定被代理后端的 Cookie 作用域。
  String? extractProxiedPrefix(Uri uri) {
    if (!isWebVpnUri(uri)) return null;
    final RegExpMatch? match = _proxiedPathRe.firstMatch(uri.path);
    if (match == null) return null;
    return '/${match.group(1)}/${match.group(2)}/';
  }

  /// AES-128-CBC + PKCS7 加密主机段，输出 `webvpn<hex>`。
  String encryptHost(String hostTarget) {
    final String? cached = _encryptCache[hostTarget];
    if (cached != null) return cached;
    final Uint8List plain = Uint8List.fromList(utf8.encode(hostTarget));
    final Uint8List cipherText = _createCipher(encrypt: true).process(plain);
    final String encoded = '$_hostPrefix${_toHex(cipherText)}';
    if (_encryptCache.length >= _hostCacheLimit) {
      _encryptCache.remove(_encryptCache.keys.first);
    }
    _encryptCache[hostTarget] = encoded;
    return encoded;
  }

  /// 解密 `webvpn<hex>`（或纯 `<hex>`）为原始主机段。
  String? decryptHost(String encoded) {
    if (_decryptCache.containsKey(encoded)) return _decryptCache[encoded];
    final String rawHex = encoded.startsWith(_hostPrefix)
        ? encoded.substring(_hostPrefix.length)
        : encoded;
    if (rawHex.length < 32 || rawHex.length % 32 != 0) return null;
    try {
      final Uint8List cipherBytes = _fromHex(rawHex);
      final Uint8List plain = _createCipher(encrypt: false).process(cipherBytes);
      final String decoded = utf8.decode(plain);
      if (_decryptCache.length >= _hostCacheLimit) {
        _decryptCache.remove(_decryptCache.keys.first);
      }
      _decryptCache[encoded] = decoded;
      return decoded;
    } catch (_) {
      return null;
    }
  }

  PaddedBlockCipherImpl _createCipher({required bool encrypt}) {
    return PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))
      ..init(
        encrypt,
        PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
          ParametersWithIV<KeyParameter>(KeyParameter(_key), _iv),
          null,
        ),
      );
  }

  static String _toHex(Uint8List bytes) {
    final StringBuffer buf = StringBuffer();
    for (final int b in bytes) {
      buf.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return buf.toString();
  }

  static Uint8List _fromHex(String hex) {
    return Uint8List.fromList(<int>[
      for (int i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ]);
  }
}
