/// 应用基础元信息与构建渠道定义。
library;

/// 应用显示名称。
const String kAppName = 'AHPU Next';

/// 应用开发者署名。
const String kAppAuthor = 'GoesBlank';

/// 应用仓库主页地址（用于更新检查与开源声明）。
const String kRepoOwner = 'goesblank';
const String kRepoName = 'AHPU_NEXT';
const String kRepoUrl = 'https://github.com/$kRepoOwner/$kRepoName';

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
