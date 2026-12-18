/// 安徽工程大学校内服务地址与协议常量配置。
///
/// 采用 hex 编码存放主机名与固定参数，避免仓库源码中出现明文校内域名。
/// Android 构建期的 `network_security_config.xml` 由 Gradle 解析本文件动态生成。
library;

String _decodeHex(String hex) {
  if (hex.isEmpty) return '';
  return String.fromCharCodes(<int>[
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
}

// 校园根域（hex 编码）
const String _rootHex = '616870752e6564752e636e';

// Enlink WebVPN AES-128-CBC 密钥与初始向量（hex 编码）
const String _webVpnKeyHex = '4341534232303231456e4c696e6b2121';
const String _webVpnIvHex = '4341534232303231456e4c696e6b2121';

// 仅支持明文 HTTP 的校内主机列表（逗号分隔后整体 hex 编码；Gradle 构建期同步写入 NSC）
const String _cleartextHostsHex =
    '6964732e616870752e6564752e636e2c786a7778742e616870752e6564752e636e2c692e616870752e6564752e636e2c326e64632e616870752e6564752e636e2c747973662e616870752e6564752e636e2c79642e786a7778742e616870752e6564752e636e2c7778736d6172742e616870752e6564752e636e2c736561742e616870752e6564752e636e2c7778792e616870752e6564752e636e2c69636172642e616870752e6564752e636e2c637770742e616870752e6564752e636e2c6c69622e616870752e6564752e636e2c3137322e31362e352e313234';

// 校内体质测试成绩系统内网主机（hex 编码）
const String _peTestHostHex = '3137322e31362e352e313234';

// 通行密钥导出内置 AES-128 密钥（hex 编码）
const String _passkeyVaultKeyHex = '41485055323032364b65795661756c74';

/// 校园根域，所有校内子域由此派生。
final String kCampusRootDomain = _decodeHex(_rootHex);

/// Enlink WebVPN 代理服务端口。
const int kWebVpnProxyPort = 10443;

/// Enlink WebVPN 加密密钥（16 字节 ASCII）。
final String kWebVpnKey = _decodeHex(_webVpnKeyHex);

/// Enlink WebVPN 初始向量（16 字节 ASCII）。
final String kWebVpnIv = _decodeHex(_webVpnIvHex);

/// 通行密钥导入/导出密钥（16 字节 ASCII）。
final String kPasskeyVaultKey = _decodeHex(_passkeyVaultKeyHex);

/// 允许明文 HTTP 的校内主机清单。
final List<String> kCampusCleartextHosts = _decodeHex(_cleartextHostsHex)
    .split(',')
    .map((String e) => e.trim())
    .where((String e) => e.isNotEmpty)
    .toList(growable: false);

/// 安徽工程大学校内服务主机名集合。
abstract final class CampusHosts {
  /// 统一身份认证平台（金智 CAS）。
  static final String authserver = 'ids.$kCampusRootDomain';

  /// Enlink WebVPN 网关。
  static final String webvpn = 'webvpn.$kCampusRootDomain';

  /// 融合门户 / 网上办事大厅。
  static final String ehall = 'i.$kCampusRootDomain';

  /// 树维教务管理系统（EAMS）。
  static final String jwxt = 'xjwxt.$kCampusRootDomain';

  /// 树维移动教务系统。
  static final String mobileJwxt = 'yd.xjwxt.$kCampusRootDomain';

  /// 微校园服务大厅。
  static final String wxsmart = 'wxsmart.$kCampusRootDomain';

  /// 微校园校外跳转网关别名。
  static final String wxy = 'wxy.$kCampusRootDomain';

  /// 教务处官网。
  static final String jwc = 'jwc.$kCampusRootDomain';

  /// 学校官网主站。
  static final String www = 'www.$kCampusRootDomain';

  /// 财务综合服务平台。
  static final String cwpt = 'cwpt.$kCampusRootDomain';

  /// 校园一卡通网上服务大厅（8053）与控电查询接口（8063）。
  static final String tysf = 'tysf.$kCampusRootDomain';

  /// 校园一卡通备用主机。
  static final String icard = 'icard.$kCampusRootDomain';

  /// 图书馆主页。
  static final String library = 'lib.$kCampusRootDomain';

  /// 图书馆超星 OPAC 书目检索服务。
  static final String opac = 'opac.$kCampusRootDomain';

  /// 第二课堂系统主机。
  static final String secondClass = '2ndc.$kCampusRootDomain';

  /// 校内体质测试成绩系统主机（仅限校园网直连，校外尝试经 WebVPN 转发）。
  static final String peTest = _decodeHex(_peTestHostHex);

  /// 校内体质测试成绩系统端口。
  static const int peTestPort = 8003;

  /// 体质测试成绩系统登录入口 URI。
  static Uri get peTestLoginUri => Uri(
    scheme: 'http',
    host: peTest,
    port: peTestPort,
    path: '/Account/Login',
  );
}
