/// 应用基础元信息与构建渠道定义。
library;

/// 应用显示名称。
const String kAppName = 'AHPU Next';

/// 应用内置版本号（与 pubspec.yaml 保持同步，作为离线/测试兜底版本）。
const String kAppVersion = '0.1.10';

/// 应用开发者署名。
const String kAppAuthor = 'GoesBlank';

/// 应用开源协议名称。
const String kAppLicenseName = 'GNU GPL v3.0';

/// 非官方开源声明。
const String kAppDisclaimer = '非安徽工程大学官方出品 · 第三方本地优先开源校园客户端';

/// 源代码与视觉素材版权边界说明。
const String kAppAssetLicenseNotice =
    '原创源代码依据 GNU GPL v3.0 协议开放；校徽变体、吉祥物及双校区手绘地图等非原创视觉素材版权归原权利人所有，不包含在 GPL 再授权范围内。';

/// 应用仓库主页地址（用于更新检查与开源声明）。
const String kRepoOwner = 'goesblank';
const String kRepoName = 'AHPU_NEXT';
const String kRepoUrl = 'https://github.com/$kRepoOwner/$kRepoName';

/// 官方 QQ 交流反馈群信息（仅展示公开群号与二维码，无任何后端采集）。
const String kQqGroupNumber = '190749704';
const String kQqGroupName = 'AHPU Next 交流反馈群';
const String kQqGroupJoinUrl = '';
const String kQqGroupDeepLink =
    'mqqapi://card/show_pslcard?src_type=internal&version=1&card_type=group&uin=$kQqGroupNumber';

/// 构建渠道（本地与调试默认为 `dev`，CI 为 `ci`，正式发版为 `release`）。
const String kAppChannel = String.fromEnvironment(
  'APP_CHANNEL',
  defaultValue: 'dev',
);

/// 固定双校区坐标（用于免定位校园天气查询）。
abstract final class CampusCoordinates {
  /// 校本部（芜湖市鸠江区北京中路）。
  static const double mainLat = 31.3516;
  static const double mainLon = 118.4147;

  /// 国际工程师学院（芜湖市鸠江区梦溪路）。
  static const double iecLat = 31.3842;
  static const double iecLon = 118.4488;
}
