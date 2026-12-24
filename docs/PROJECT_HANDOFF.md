# AHPU Next 跨会话开发与 AI 协作交接指南（PROJECT_HANDOFF.md）

本文档面向接手本仓库的开发者与 AI 编码助手（Antigravity / Claude Code / Codex / Cursor 等），系统汇总截至 **`v0.2.0`** 的架构全景、核心已交付能力、高价值踩坑经验、CI/发版红线以及下一阶段演进方向，帮助新会话在 5 分钟内无损承接上下文。

> **协作前必读**：[AGENTS.md](../AGENTS.md) · [ARCHITECTURE.md](ARCHITECTURE.md) · [THEME_DESIGN_SPEC.md](THEME_DESIGN_SPEC.md)

---

## 1. 仓库与技术栈快照

- **基础工具链**：Dart `^3.13.3` · Flutter `3.47.4` · Android `compileSdk 36` · JDK `21` · Gradle + Kotlin（AGP 9 / R8）。
- **核心依赖**：`go_router`、`dio` + `cookie_jar`、`flutter_secure_storage`、`pointycastle`、`fl_chart`、`share_plus: ^13.3.1`、`file_picker: ^13.4.1`、`path_provider`、`archive`、`package_info_plus`、`connectivity_plus`、`webview_flutter`。
- **单向分层与依赖红线**：
  - `lib/core/`：认证单飞锁（`AhpuAuthEngine`）、十六进制校园主机配置（`CampusHosts`）、网络池与 WebVPN 编解码、热缓存与安全存储、`Prism` 设计系统与皮肤引擎、脱敏日志 `AppLog`、原生桥接 `NativeBridge`、多源更新 `AppUpdateService`。
  - `lib/features/<module>/`：独立业务域（`timetable` / `academic` / `second_class` / `electricity` / `weather` / `bulletin` / `calendar` / `campus_map` / `library` / `pe_test` / `services`）。**铁律：严禁跨 feature 直接 `import`**。
  - `lib/app/`：应用壳层、路由组装、跨模块聚合页面（如 `SemesterReportPage`、首页/学习/我的 Tab、`widget_sync.dart` 跨模块快照构建、外观与 DIY 皮肤工坊）。
  - `android/app/src/main/kotlin/com/goesblank/ahpu_next/`：原生 `MethodChannel` 分发（`MainActivity`）、`WidgetStore`、Jetpack Glance 4 尺寸桌面小组件、课表/考试提醒闹钟、Android 16 课表实况通知（`LiveActivityController`）、后台更新下载服务（`UpdateDownloadService`）、外部皮肤直达导入跳板（`SkinImportActivity`）。

---

## 2. `v0.2.0` 已交付核心能力总览

| 阶段 / 领域 | 已落地能力与关键入口 |
| :--- | :--- |
| **Stage 1：全覆盖皮肤引擎与在线皮肤广场** | 全站业务页 100% 迁入 `PrismPageScaffold` 防覆盖脚手架；上线在线社区皮肤广场（`PrismSkinCatalogService`，多镜像源竞速 + SHA-256 强制校验）；桌面小组件工坊新增 4 尺寸实时皮肤预览；落地 `docs/THEME_DESIGN_SPEC.md`、`docs/AI_SKIN_PROMPT.md`、`docs/skin-manifest.schema.json` 与 `tools/check_theme_guards.py` CI 静态护栏。 |
| **Stage 2：课表实况通知深度重构（Live Capsule v2）** | 升级为 **7 天离线预生成日程队列**，断网/未冷启动也能持续精准推进；自适应刷新节拍、课间连堂无缝衔接；支持 3 种状态栏胶囊展示模式（`smart` / `countdown` / `roomTime`）、下节课预告提示、宿舍低电费**夜间静默免打扰**以及新版实况操控台与真机预览。 |
| **Stage 3：学业进阶 & 课表生态扩展** | 学业模块新增 **新成绩出分差异提示**（同步前后对比高亮新增/变动科目）与 **安工程官方 4.0 绩点沙盘**（依据校教字〔2018〕61号 11 档分段标准实时试算与目标反推）；课表模块新增 **课程作业 DDL 管理看板** 与 **考试倒计时墙** 深度联动。 |
| **Stage 4：好友空课 · 海报导出 · 学期报告** | 支持 **情侣/好友课表导入与双人共同空课同屏比对**、**高清周课表海报一键导出**；在 `lib/app/pages/semester_report_page.dart` 落地 **本学期学业与生活报告**（纯 Dart 聚合引擎 `SemesterReportData.compute`、校园人格徽章引擎、4 页滑动 Story UI、`RepaintBoundary` 3× 垂直长图海报导出），并于 `StudyTab` / `ProfileTab` 提供直达入口。 |
| **Stage 5：文档升级与自动化发版** | 全面升级 `README.md` 与本文档 `docs/PROJECT_HANDOFF.md`，配合 `tools/extract_changelog.py` 与永久签名 Release 流水线完成 `v0.2.0` 正式交付。 |

---

## 3. 关键经验与高危避坑清单（必看）

### 3.1 `file_picker` v13 与 Android SAF 零存储权限选包
- **踩坑现象**：现代 Android（尤其国产 ROM 与 Android 13+）对自定义后缀 `.ahputheme` 使用 `file_picker` 的 `FileType.custom` 时，系统文件选择器常将文件置灰不可点击；此外 `file_picker: ^13.x` API 变动及传统存储权限在 Android 13+ 已失效。
- **已验证解法**：
  - Android 端软件内导入 `.ahputheme` 与 DIY 选图统一通过 `NativeBridge` 调用原生 SAF `ACTION_OPEN_DOCUMENT`（**零存储权限**），按 `content://` 流拷贝至应用私有缓存并校验 ZIP 魔数（`PK\x03\x04`）与 25 MB/40 文件/Zip Slip 安全限额；
  - 外部 QQ/微信「用其他应用打开 / 转发」通过独立导出跳板 `SkinImportActivity` 承接（同时声明 `ACTION_VIEW` 含 `host="*"` + `pathSuffix=".ahputheme"` + 多点 `pathPattern` + `application/octet-stream` / `zip`，以及 `ACTION_SEND`），保持主 `MainActivity` `exported="false"` 安全边界。

### 3.2 Dart 3.13 / Flutter 3.47 Lints 与 UI 生命周期陷阱
- **必须遵守的静态规则**（`analysis_options.yaml` 引入 `flutter_lints: ^6.0.0` + `prefer_single_quotes` + `avoid_print`）：
  - 全仓统一使用单引号；严禁裸用 `print` / `debugPrint`（统一 `AppLog.logger(...)`）；
  - 透明度统一使用 `color.withValues(alpha: ...)`，禁用已废弃的 `withOpacity(...)`；
  - `share_plus: ^13.3.1` 统一使用 `SharePlus.instance.share(ShareParams(files: <XFile>[...], subject: ..., text: ...))`，不要使用已废弃的静态 `Share.shareXFiles(...)`；
  - `async` 操作后访问 `context` / `ScaffoldMessenger` / `Navigator` 前必须检查 `if (!mounted) return;`（或 `if (context.mounted)`）；
  - `const` 构造函数、未使用的 `import`/局部变量会被 `flutter analyze` 报 warning 并导致 CI 失败。
- **换肤与弹层红屏根治**：
  - 弹层/弹窗内的 `TextEditingController` **必须**托管在 `PrismDisposableScope` 中，严禁在 `showModalBottomSheet(...).whenComplete(() => ctrl.dispose())` 里手动销毁（关闭动画期间子 `TextField` 仍在帧内读取控制器，必出红屏）；
  - `PrismThemeCrossFade` 与 `PrismSkinBackgroundLayer` 必须保持固定 `Stack` 拓扑，禁止条件包裹导致子树重挂引发 `Duplicate GlobalKey`。

### 3.3 Android 16 课表实况通知（Live Updates）平台红线
- 依赖 `compileSdk 36` + `androidx.core:core-ktx:1.17.0`（`POST_PROMOTED_NOTIFICATIONS`、`ProgressStyle`、`setRequestPromotedOngoing(true)`、`setShortCriticalText(...)`）。
- **4 条绝对不可触碰的红线**：
  1. 状态栏胶囊短文案 `setShortCriticalText` 严控 **4–5 字符以内**；
  2. 皮肤联动**仅允许**同步强调色（`setColor`）与展开卡右侧圆形头像（`setLargeIcon`，96×96）；**严禁**破坏 `setSmallIcon` 单色矢量图标，**严禁**使用自定义 `RemoteViews`（否则立刻失去 Android 16 胶囊晋升资格）；
  3. 课中/考中态必须挂载原生 `Chronometer` 倒计时兜底，避免国产 ROM 后台冻结刷新导致时间停滞；
  4. **绝不接入**厂商私有推送/保活 SDK，坚持标准 Android 通知规范。

### 3.4 Android 桌面小组件（Jetpack Glance）Binder 1 MB 限幅
- Glance `RemoteViews` 通过 Android Binder 传输，总载荷上限 1 MB，超限直接静默渲染失败或崩溃。
- `WidgetStore` 与 Flutter 侧 `widget_sync.dart` 同步皮肤图时，必须先将壁纸等比限幅压缩至 **`≤ 480px`**（JPEG）、右下角贴纸压缩至 **`≤ 120px`**（PNG），绝不原图透传。

### 3.5 VPN 感知 `nativeHttpGet` 与 CDN 反滞后竞速更新
- **VPN 代理挂起根因**：Android 开启 Clash/v2ray 等 VPN 时，Dart `HttpClient` 经常因未识别系统代理或 TLS 握手被拦截而抛出 `HandshakeException` 或长时间超时。
  - 解法：Android 原生 `getSystemProxy` 识别活跃 VPN、过滤 PAC 并将 `localhost` 规范为 `127.0.0.1`；`nativeHttpGet` 内置 `auto → Proxy.NO_PROXY` 双路由回退；APK 下载同样提供原生流式通道 `nativeDownloadFile` 兜底，且必须执行 APK 魔数 + 64 位 SHA-256 强制校验。
- **CDN 旧缓存抢跑根因**：`jsDelivr` / `Fastly` 在发版后可能滞留旧版 `latest.json` 数小时，若允许最快响应的 CDN 直接截断竞速，用户将收不到更新或被迫逐版本升级。
  - 解法：`AppUpdateService` 禁止 CDN 源触发提前截断，等待实时/权威源（`raw.githubusercontent.com` / GitHub Releases）返回并按**最高语义化版本择优**，请求附加防缓存查询参数，发版流水线同步触发 CDN Purge。

### 3.6 AGP 9 R8 严格混淆、永久签名与中文发版自动化
- **R8 冷启动闪退**：AGP 9 默认开启 `android.r8.strictFullModeForKeepRules`，会裁剪掉反射实例化的 `WorkDatabase_Impl.<init>()`、`Glance`、`flutter_secure_storage`、`MainActivity` 等类构造器。必须在 `gradle.properties` 关闭严格全量模式并维护 `android/app/proguard-rules.pro`；`.github/workflows/release.yml` 已内置 `aapt2` + `dexdump` 自动化 DEX 存活冒烟校验，发版前自动拦截回归。
- **永久 Release 签名**：CI 从 Secrets（`SIGNING_KEY_BASE64` / `KEYSTORE_PASSWORD` / `KEY_ALIAS` / `KEY_PASSWORD`）还原永久 RSA-2048 Keystore，并用 `apksigner` 校验严禁退回 `CN=Android Debug`，保障全版本无损覆盖安装。
- **中文 Release Notes 自动化**：发版前务必在 `CHANGELOG.md` 写好 `## vX.Y.Z（YYYY-MM-DD）` 章节，`.github/workflows/release.yml` 通过 `tools/extract_changelog.py` 自动抽取中文日志同步写入 GitHub Release 与 `release-meta` 分支的 `latest.json`。

### 3.7 零相机权限 & 零定位权限隐私策略
- **零定位权限**：`AndroidManifest.xml` 严禁声明 `ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION`，双校区天气固定使用 `CampusCoordinates` 坐标。
- **零相机权限策略**：`AndroidManifest.xml` 当前不声明 `android.permission.CAMERA`，好友课表分享/导入等能力优先走 JSON/文本码、系统分享与 SAF 文件选取，避免向用户索取敏感相机权限。后续若清理 `pubspec.yaml` 中未再使用的扫码/相机插件依赖（如 `camera` / `flutter_zxing`），可进一步缩减安装包体积并避免插件清单合并意外引入 `CAMERA` 权限。

---

## 4. CI 检查与本地提交流程

推送到 GitHub 后，[.github/workflows/ci.yml](../.github/workflows/ci.yml) 会按序执行以下强门禁：

1. **静态净室与安全扫描**：
   - 扫描 `lib/`、`test/`、`android/`、`README.md`、`PRIVACY.md`，拦截任何明文校园教育网后缀域名、校内网段 IP、疑似真实 12 位学号（单测统一使用占位学号 `202512340001`）与非本项目遗留标识符；
   - 拦截 `lib/`（`lib/core/logging/` 除外）中裸调用 `print(` / `debugPrint(`；
   - 校验 `lib/features/<name>/` 仅依赖 `lib/core/` 与自身目录，阻断跨 feature 互引。
2. **主题防覆盖与 Schema 同步护栏**：
   - `python3 tools/check_theme_guards.py`：验证 `docs/skin-manifest.schema.json` 与 `lib/core/design/prism_skin.dart` 四大枚举 100% 同步，且拦截 `lib/features/` 与 `lib/app/` 中裸 `Scaffold(`（仅 `app_shell.dart` 与 `campus_webview_page.dart` 在白名单内）及硬编码纯色底。
3. **Dart 静态分析与测试**：
   - `flutter pub get` → `dart format --output=none --set-exit-if-changed lib test` → `flutter analyze` → `flutter test`。
4. **Android Debug APK 构建**：
   - 仅在 `verify` 通过后构建 `arm64` Debug 包并上传 Artifact（含短 SHA 后缀）。

> **无本地 Flutter SDK 的协作提示**：若开发机未安装本地 Flutter SDK，务必在本地先运行 `python tools/check_theme_guards.py` 与静态正则自检（确认无明文校内域名/IP、无 `print(`、单引号与 `PrismPageScaffold` 合规），推送后以 GitHub Actions `CI` 绿灯为准。

---

## 5. 下一阶段演进建议（`v0.3.0+`）

1. **依赖瘦身与权限审计**：评估移除 `pubspec.yaml` 中未在业务路径启用的 `camera` / `flutter_zxing` 插件，进一步压低 `app-release.apk` 体积并彻底杜绝清单合并引入相机权限的风险。
2. **社区皮肤 PR 自动化校验工作流**：基于 `tools/pack_skin.py` 与 `docs/skin-manifest.schema.json` 为在线皮肤广场仓库补充 GitHub Actions 自动校验（尺寸、哈希、版权声明与合规元数据），降低社区投稿门槛。
3. **多学期学业与毕业审核洞察**：在现有官方 4.0 绩点沙盘与学期报告基础上，支持跨学期绩点走势对比、培养方案模块学分缺口预警与自定义修读计划。
4. **空闲教室查询与校园生活扩展**：在保持净室合规与教务防抖节流前提下，探索按教学楼/节次离线辅助筛选空闲自习教室，并持续打磨大字号/无障碍朗读（Semantics）适配。
5. **跨端探索（iOS / HarmonyOS）**：当前 Flutter 业务层与 `NativeBridge` 门面已天然解耦，若未来拓展 iOS（WidgetKit + Live Activities）或鸿蒙端，仅需对等实现 `NativeBridge` 通道协议即可复用 90%+ 业务代码。
