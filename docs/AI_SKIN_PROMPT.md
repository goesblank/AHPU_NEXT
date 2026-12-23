# AHPU Next · AI 一键制皮与开发提示词手册

本文件专为**直接复制发给 AI**（ChatGPT / Gemini / Claude / DeepSeek / 豆包 / Kimi / Cursor 等）或**直接复制发 QQ 群公告**设计。所有指令均内置兜底规范，即使 AI 无法联网访问 GitHub 也能一次生成 100% 兼容 AHPU Next 的皮肤包配置与代码。

- 仓库主页：<https://github.com/goesblank/AHPU_NEXT>
- 主题与皮肤开发规范：[THEME_DESIGN_SPEC.md](THEME_DESIGN_SPEC.md)
- 皮肤清单 JSON Schema：[skin-manifest.schema.json](skin-manifest.schema.json)
- 完整安装与打包指南：[SKIN_PACK_GUIDE.md](SKIN_PACK_GUIDE.md)

---

## 一、一键喂 AI 制皮指令（群友 / 创作者直接复制发给任意 AI）

> 复制下方整段文字，把 `【在这里填你喜欢的角色 / 风格 / 色系】` 改成你想要的主题，直接发给豆包 / DeepSeek / ChatGPT / Gemini / Claude 即可：

```text
请帮我为开源校园 App「AHPU Next」制作一套自定义全覆盖主题皮肤包（.ahputheme，本质为 ZIP 压缩包）。

如果你支持联网，请先读取以下纯文本规范文件：
- 开发与皮肤规范：https://raw.githubusercontent.com/goesblank/AHPU_NEXT/main/docs/THEME_DESIGN_SPEC.md
- 清单 JSON Schema：https://raw.githubusercontent.com/goesblank/AHPU_NEXT/main/docs/skin-manifest.schema.json

如果无法访问 GitHub，请严格遵守以下内置规范：
1. manifest.json（Schema v2）必填与常用字段：
   - id（2-48位小写字母/数字/下划线）、name、description、author
   - customSeedArgb（32位 ARGB 十进制整数，如天蓝 #5BA8F7 为 4284197111）
   - colorStyle（vibrant/tinted/soft）、preferredMode（light/dark/system）、surfaceStyle（outlined/elevated）
   - cardOpacity（0.78~0.90）、dockEarStyle（none/cat/round/bunny）、headerGreeting、emptyNoClassText
   - assets（全部放在 assets/ 下，仅允许 png/jpg/webp，整包 ≤ 25 MB，文件 ≤ 40 个）：
     coverImage、globalBackground、timetableBackground、backgroundScrimAlpha(0.08~0.16)、
     homeHeaderArt、studyHeaderArt、profileHeaderArt、heroCardMascot、
     progressThumbArt(256x256 居中圆形头像，兼作 Android 16 实况通知头像)、
     navIcons.{home,study,profile}.{idleAsset,activeAsset}、
     cardStickers.{weather,electricity,exam,bulletin,secondClass,academic}、
     emptyStateArts.{noClassToday,weekendFree,noExam,noSearchResult,noNotice}

我想要制作的主题风格是：【在这里填你喜欢的角色 / 风格 / 色系】

请直接输出：
1. 一份可直接保存运行的完整 manifest.json；
2. 配套的 2 组绘图 AI 提示词：
   ① 9:16 竖屏浅色留白插画壁纸（中间低对比度不遮挡卡片文字，无文字无UI）；
   ② 纯白底(#FFFFFF) 3×2 六格角色贴纸表（粗深色闭口描边方便抠透明 PNG：趴卡挂件、顶栏挥手、居中头像、学习读书、无课休息、主题小道具）；
3. 告诉我手机端 DIY 导入或电脑端用 tools/pack_skin.py 打包的下一步操作。
```

---

## 二、一键喂 AI 开源开发指令（贡献者防覆盖破坏主题）

> 如果使用 Cursor / Claude Code / Codex / Copilot / Antigravity 直接打开本仓库，AI 会自动读取根目录的 `AGENTS.md`；如在其他对话式 AI 中协作开发，可直接复制以下指令：

```text
请先阅读 AHPU Next 仓库规范：
- 架构边界：https://raw.githubusercontent.com/goesblank/AHPU_NEXT/main/docs/ARCHITECTURE.md
- 主题铁律：https://raw.githubusercontent.com/goesblank/AHPU_NEXT/main/docs/THEME_DESIGN_SPEC.md
- 协作守则：https://raw.githubusercontent.com/goesblank/AHPU_NEXT/main/AGENTS.md

请按以下硬性要求实现【在这里填写你要新增或修改的功能】：
1. 新页面与二级页必须使用 PrismPageScaffold(skinPage: PrismSkinPage.<module>)，严禁硬编码不透明纯色 Scaffold(backgroundColor: ...)；
2. 卡片使用 PrismCard / PrismBlock，颜色一律走 PrismPalette.of(context)，严禁硬编码 Colors.white / Colors.black / Color(0xFF...)；
3. 弹层中的 TextEditingController 必须使用 PrismDisposableScope 托管；
4. 若新增皮肤枚举必须同步 docs/skin-manifest.schema.json，且字段全部可空降级；
5. 不得跨 lib/features/<module>/ 互引、不得裸用 print/debugPrint、不得写入明文校内域名或真实学号；
6. 完成后确认可通过 `python3 tools/check_theme_guards.py`、`flutter analyze` 与 `flutter test`。
```

---

## 三、QQ 群公告直接复制模板

```text
🎨【AHPU Next v0.1.13 皮肤包导入 & AI 零基础制皮教程】

📦 开源仓库主页：
https://github.com/goesblank/AHPU_NEXT

一、如何安装群文件里的 .ahputheme 皮肤包（2 种方式任选）
1️⃣ QQ 内直接打开（最快）：
   下载群文件里的 xxx.ahputheme → 点击「用其他应用打开」（或「转发/分享给其他应用」）→ 选「AHPU Next」→ 确认预览一键启用！
2️⃣ 软件内导入（零存储权限）：
   打开 AHPU Next →「我的」→「外观与皮肤中心」→ 点右上角「导入皮肤包」直接选文件即可。

✨ 启用皮肤后，首页、周课表、第二课堂、学业概览、成绩查询、桌面小组件与 Android 16 课表实况通知都会同步换装！在皮肤中心还能随时调卡片透明度和单独开关 6 项装扮。

二、零基础用手机 / AI 自制专属皮肤分享给群友
1️⃣ 找图或用 AI（豆包 / 即梦 / Gemini 等）生图：
   • 壁纸提示词：生成 9:16 竖屏浅色柔和插画壁纸，主题是【你的喜好】，中央留白浅色方便放卡片，不要文字。
   • 贴纸提示词：生成纯白背景可爱角色贴纸，粗深色描边，无文字（再用手机自带抠图导出透明 PNG）。
2️⃣ 打开软件「外观与皮肤中心 → DIY 自制主题皮肤」：
   选入壁纸和贴纸 → 点「从背景取色」自动配主题色 → 顶部实时预览浅/深色效果 → 点「保存并导出」，把生成的 .ahputheme 发到群里就能分享给大家啦！

三、电脑高阶 AI 制皮 / 开源开发
• 一键喂 AI 提示词手册（直接复制发给豆包/DeepSeek/ChatGPT/Gemini）：
  https://github.com/goesblank/AHPU_NEXT/blob/main/docs/AI_SKIN_PROMPT.md
• 主题规范与 JSON Schema：
  https://github.com/goesblank/AHPU_NEXT/blob/main/docs/THEME_DESIGN_SPEC.md
  https://github.com/goesblank/AHPU_NEXT/blob/main/docs/skin-manifest.schema.json

⚠️ 说明：群友分享的同人/角色皮肤包仅限个人学习美化与非商用交流，请勿用于商业用途。
```
