# AHPU Next 统一主题与皮肤开发规范（AI & 贡献者单一事实源）

本文档是 **AHPU Next** 主题配色、全覆盖皮肤包（`.ahputheme`）与防回归防覆盖机制的**唯一权威规范**。无论是社区开发者手写新页面，还是借助 **Claude / Gemini / GPT / Cursor** 等 AI 助手开发新功能或制作皮肤包，只要将本文档与 [skin-manifest.schema.json](skin-manifest.schema.json) 作为上下文，即可保证新代码与历史主题 100% 兼容、永不覆盖失效。

---

## 一、UI 开发者 / AI 编码助手 5 条硬性铁律（防覆盖、防回归）

每次新增页面、重构卡片或扩展业务模块时，**必须严格遵守以下 5 条约束**（CI 静态脚本 `tools/check_theme_guards.py` 会自动拦截违规代码）：

1. **二级/独立页面必须使用 `PrismPageScaffold`**
   - 严禁在功能页直接写 `Scaffold(backgroundColor: Colors.white)`、`Scaffold(backgroundColor: Color(0xFF...))` 或不透明 `Scaffold`；
   - 统一使用 `PrismPageScaffold(skinPage: PrismSkinPage.<module>, appBar: ..., body: ...)`。它会自动挂载 `PrismSkinBackgroundLayer`，并在启用皮肤壁纸时自动将脚手架与 `AppBar` 透明化，无皮肤时回落至 `PrismPalette.of(context).surfacePage`。
2. **全部颜色必须走 `PrismPalette.of(context)` 语义 Token**
   - 禁止在业务页硬编码 `Colors.white`、`Colors.black` 或魔数 `Color(0xFF...)`（除非是数据可视化图例或明文标注对比度校验的品牌预览）；
   - 卡片表面使用 `PrismCard` / `PrismBlock`（自动继承当前皮肤的 `cardOpacity` 毛玻璃透明度与浮雕/描边样式）。
3. **跨模块新页面接入皮肤步骤**
   - 若新增顶级业务模块，在 `lib/core/design/prism_skin.dart` 的 `PrismSkinPage` 枚举新增成员；
   - 同步更新 `docs/skin-manifest.schema.json` 的 `$defs.skinPages`（CI 护栏会校验二者完全一致）。
4. **弹窗 / 底部弹层控制器必须用 `PrismDisposableScope` 托管**
   - 严禁在 `showModalBottomSheet(...).whenComplete(() => ctrl.dispose())` 中手动销毁 `TextEditingController`，防止关闭动画期间触发红屏崩溃。
5. **只增不删、默认降级的 Schema 演进原则**
   - 在 `PrismSkinManifest` 或 `PrismSkinAssetSlots` 中新增槽位字段时，**必须全部可空（optional）并提供平滑回退**；
   - 禁止修改既有 JSON 字段名或收窄已有枚举值，保证旧版 `.ahputheme` 皮肤包在未来版本永远可用。

---

## 二、全覆盖槽位映射与原生联动边界

| 视觉槽位 / 能力 | Manifest 键名 | 覆盖范围 | 推荐规格 |
| :--- | :--- | :--- | :--- |
| 全屏壁纸 | `assets.globalBackground` | 首页、学习、我的、课表、二课及所有 `PrismPageScaffold` 页；可选同步至桌面小组件 | `1080×2340` 柔和竖图（JPG/PNG） |
| 课表专属壁纸 | `assets.timetableBackground` | 周课表/考试/课表设置页（未填自动复用 `globalBackground`） | `1080×2340` 竖图 |
| 课表主卡趴边挂件 | `assets.heroCardMascot` | 首页「今日课表」主卡顶边与二课学分总览核心卡 | `360×180` 透明底 PNG |
| 顶栏角色立绘 | `assets.homeHeaderArt` | 首页大标题右侧（支持 `headerGreeting` 对话气泡） | 高度 `160–240px` 透明底 PNG |
| 底部导航坞图标 | `assets.navIcons.{home,study,profile}` | 底部悬浮胶囊导航栏 3 个 Tab（配合 `dockEarStyle` 耳廓） | `128×128` 透明底 PNG |
| 进度条 & 灵动岛头像 | `assets.progressThumbArt` | 上课/二课波浪进度条滑块；同时作为 Android 16 实况通知展开卡右侧圆形头像（`setLargeIcon`） | `256×256` 居中角色头像 PNG |
| 模块角标贴纸 | `assets.cardStickers.{weather,electricity,exam,bulletin,secondClass,academic}` | 对应功能卡片右下角装饰；同步作为桌面小组件右下角可选角标 | `256×256` 透明底 PNG |
| 空状态插画 | `assets.emptyStateArts.{noClassToday,weekendFree,noExam,noSearchResult,noNotice}` | 无课、周末、二课空列表等场景（配合 `emptyNoClassText`） | `360×360` 透明底 PNG |

> **Android 平台红线（桌面小组件与实况通知）**：
> - **桌面小组件**：Flutter 同步时会自动把壁纸等比压缩至 `≤ 540px` JPEG（约 60–100 KB）、角标压缩至 `≤ 128px` PNG，确保远低于 Android `RemoteViews` Binder 1 MB 上限；
> - **课表实况通知（Android 16 Live Updates）**：仅联动强调色（`setColor`）与展开卡圆形头像（`setLargeIcon`）；**严禁**将彩图塞进状态栏单色小图标 `setSmallIcon`，**严禁**改用自定义 `RemoteViews` 强塞背景图，否则会失去 Android 16 原生胶囊晋升资格。

---

## 三、开箱即用 AI Prompt 模板

### 模板 A：让 AI 为 AHPU Next 编写一个 100% 兼容主题系统的新页面

```text
请严格遵循仓库中的 docs/THEME_DESIGN_SPEC.md 为 AHPU Next 开发新页面：
1. 页面根容器必须使用 PrismPageScaffold(skinPage: PrismSkinPage.<对应模块>, appBar: ..., body: ...)，严禁使用带硬编码背景色的裸 Scaffold；
2. 卡片统一使用 PrismCard / PrismBlock，全部文字、分割线、高亮色统一从 PrismPalette.of(context) 读取，严禁出现 Colors.white / Colors.black / Color(0xFF...)；
3. 弹窗中的 TextEditingController 必须用 PrismDisposableScope 托管；
4. 若页面包含进度条请使用 PrismWavyProgress，空状态支持展示 PrismThemeSkin.of(context).buildEmptyStateArt(...)；
5. 完成后请确认可通过 `python tools/check_theme_guards.py` 与 `flutter analyze`。
```

### 模板 B：让 AI 生成符合规范的 `.ahputheme` 皮肤包清单

```text
请依据 docs/skin-manifest.schema.json 为 AHPU Next 生成一套 Schema v2 皮肤包的 manifest.json：
- 风格主题：<填写你想要的色系、角色或插画风格>
- 必须包含合法的 id（小写字母/数字/下划线）、customSeedArgb（32位 ARGB 整数）、cardOpacity（0.78-0.90）、dockEarStyle（none/cat/round/bunny）、headerGreeting、emptyNoClassText；
- assets 路径全部放在 assets/ 目录下，仅使用 .png / .jpg / .webp，总包体积不超过 25 MB；
- 生成后我将用 `python tools/pack_skin.py <目录> <输出.ahputheme>` 完成校验与打包。
```
