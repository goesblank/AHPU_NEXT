# AHPU Next AI 编码助手协作规范（AGENTS.md）

本文件供所有 AI 编程助手（Antigravity / Claude Code / Codex / Cursor / Windsurf / Copilot 等）在打开本仓库时**自动读取并强制遵循**。改动任何代码前，请务必遵守以下架构红线与主题铁律。

---

## 1. 必读规范文档

- 整体分层与依赖边界：[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- 统一主题与皮肤开发宪法：[docs/THEME_DESIGN_SPEC.md](docs/THEME_DESIGN_SPEC.md)
- `.ahputheme` 皮肤包 JSON Schema：[docs/skin-manifest.schema.json](docs/skin-manifest.schema.json)
- 皮肤使用与制皮指南：[docs/SKIN_PACK_GUIDE.md](docs/SKIN_PACK_GUIDE.md)

---

## 2. 主题与 UI 防覆盖 5 条铁律（CI 自动拦截）

1. **新页面与二级页必须使用 `PrismPageScaffold`**
   - 严禁在 `lib/features/` 或 `lib/app/` 中写带硬编码纯色背景的裸 `Scaffold(backgroundColor: Colors.white / Colors.black / Color(0xFF...))`；
   - 统一使用 `PrismPageScaffold(skinPage: PrismSkinPage.<module>, appBar: ..., body: ...)`，确保启用皮肤壁纸时脚手架与 `AppBar` 自动透明化，未启用时自动回落至 `PrismPalette.of(context).surfacePage`。
2. **颜色与表面一律走 Prism 语义 Token**
   - 卡片统一用 `PrismCard` / `PrismBlock`（自动继承皮肤 `cardOpacity` 毛玻璃透明度与描边/浮雕样式）；
   - 文字、高亮、容器、分割线一律从 `PrismPalette.of(context)` 获取，禁止在业务页硬编码 `Colors.white` / `Colors.black` / `Color(0xFF...)`。
3. **新增皮肤枚举必须同步 JSON Schema**
   - 修改 `lib/core/design/prism_skin.dart` 中的 `PrismSkinPage`、`PrismDockEarStyle`、`PrismCardStickerSlot` 或 `PrismEmptyScene` 时，必须同步更新 `docs/skin-manifest.schema.json`；
   - 新增皮肤字段必须全部可空并提供平滑降级，保证历史 `.ahputheme` 皮肤包永不失效。
4. **弹层控制器必须托管在 `PrismDisposableScope`**
   - 禁止在 `showModalBottomSheet(...).whenComplete(() => ctrl.dispose())` 中手动销毁 `TextEditingController`，统一使用 `PrismDisposableScope` 避免退出动画期红屏。
5. **Android 桌面小组件与实况通知红线**
   - 桌面小组件加载皮肤图必须经 `WidgetStore` 限幅压缩（壁纸 ≤ 480px、贴纸 ≤ 120px），防超 Android Binder 1 MB 上限；
   - 课表实况通知（Android 16 Live Updates）仅允许联动强调色与 `setLargeIcon` 圆形头像，**严禁**破坏 `setSmallIcon` 单色矢量或使用自定义 `RemoteViews`。

---

## 3. 净室、安全与模块化 CI 红线

1. **禁止明文校内域名与内网 IP**：不得在 `lib/`、`test/`、`android/`、`README.md`、`PRIVACY.md` 写入明文校内域名或校内网段 IP，统一走 `lib/core/config/campus_config.dart`；
2. **禁止跨 feature 直接互引**：`lib/features/<A>/` 仅可依赖 `lib/core/` 与自身目录，跨模块组装收口在 `lib/app/`；
3. **禁止裸用 `print` / `debugPrint`**：`lib/` 下（`lib/core/logging/` 除外）统一使用 `AppLog`；
4. **禁止提交真实隐私与第三方版权 IP 素材**：测试占位学号统一使用 `202512340001`；第三方动漫/IP 皮肤包仅限用户本地制作导入，**绝不提交到开源仓库**。

---

## 4. 提交前必跑验证命令

```bash
python3 tools/check_theme_guards.py
flutter analyze
flutter test
```
