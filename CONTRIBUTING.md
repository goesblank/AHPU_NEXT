# Contributing to AHPU Next

感谢你关注并愿意参与 **AHPU Next** 的开源共建！本项目采用 **GNU GPL v3.0** 协议开源（视觉素材版权除外，详见 [LICENSE](LICENSE) 与 [ASSETS_NOTICE.md](ASSETS_NOTICE.md)）。

在开始之前，推荐先花 5 分钟浏览：
- [开发者架构导览](docs/ARCHITECTURE.md) — 快速定位模块目录与原生桥接协议
- [统一主题与皮肤开发规范](docs/THEME_DESIGN_SPEC.md) — UI 令牌红线、`PrismPageScaffold` 与 AI 辅助开发/制皮规范（配套 [skin-manifest.schema.json](docs/skin-manifest.schema.json)）
- [常见问题手册（FAQ）](docs/FAQ.md) — 了解安装、签名与国产 ROM 兼容边界
- [社区行为准则](CODE_OF_CONDUCT.md) — 友善协作与隐私红线

> 想提交人生第一个 PR？可以在 [Issues（`good first issue`）](https://github.com/goesblank/AHPU_NEXT/issues?q=is%3Aissue+is%3Aopen+label%3A%22good+first+issue%22) 中挑选一个任务，在评论区回复“认领”即可开始。

## 开发环境要求

- **Flutter**: `3.47.4`（建议与 CI 保持一致）
- **Dart SDK**: `^3.13.3`
- **Android JDK**: `21`（Gradle 8.x + Kotlin + Jetpack Glance）

## 本地运行与测试

```bash
# 获取依赖
flutter pub get

# 静态代码检查
flutter analyze

# 运行全部单元与 Widget 测试
flutter test

# 构建调试包（自带 .debug 包名后缀，可与正式版同机并存）
flutter build apk --debug --target-platform android-arm64
```

如需本地构建签名版 Release APK，请自备签名密钥并参考 `android/app/build.gradle.kts` 配置 `android/key.properties`（**切勿提交任何 `.jks` / `.keystore` / `key.properties` 到 Git**）。

## 净室与安全守卫（CI 强制红线）

推送 PR 前，请务必确认你的改动遵守以下 4 条 CI 强约束：

1. **禁止明文校内域名与内网 IP**：`lib/`、`android/app/src/`、`test/` 中不得出现明文 `*.edu.cn` 或 `202.19x.*` 硬编码，所有校园地址必须统一收口在 `lib/core/config/campus_config.dart` 中通过运行时编码方式配置。
2. **禁止裸用 `print` / `debugPrint`**：`lib/` 业务代码（`lib/core/logging/` 除外）请统一使用 `AppLog.instance.info/warn/error(...)`，确保所有输出经过脱敏拦截。
3. **禁止跨 feature 直接互引**：`lib/features/<module>/` 之间不得互相 `import`，跨模块联动请通过 `lib/app/` 组装层或轻量只读模型注入。
4. **严禁提交真实个人数据**：测试夹具与截图严禁包含真实学号、姓名、密码、Cookie、Token 或具体宿舍门牌号（单元测试请统一使用占位学号 `202512340001`）。

## 视觉素材与版权说明

`assets/` 下的校徽变体图标、吉祥物插画及双校区手绘地图等非原创视觉素材不适用 GPL-3.0 再授权。提交新图标或页面配图时，请确保你拥有对应素材的合法使用权或采用合规开源/原创图形。

## 提交 Pull Request 建议

- 每个 PR 聚焦单一主题（一个 Bug 修复或一项功能优化），标题简洁清晰；
- 涉及 UI 改动时，请在 **320dp 窄屏** 与 **浅色/深色主题** 下确认无文字截断与布局溢出；
- 为核心逻辑补充对应的单元测试或 Widget 测试，并确保 `flutter analyze` 与 `flutter test` 全部通过。
