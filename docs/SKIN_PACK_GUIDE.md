# AHPU Next 全覆盖主题皮肤包（`.ahputheme`）使用与制作指南

AHPU Next 内置 **PrismSkinEngine v2** 全覆盖皮肤引擎，支持导入本地 `.ahputheme` 主题包，或在手机端零代码 DIY 制作并分享给群友。

---

## 一、如何安装别人分享的 `.ahputheme` 皮肤包

### 方式 1：QQ 群 / 微信 / 文件管理器一键直装（最推荐）
1. 在 QQ 群或聊天记录中点击收到的 `xxx.ahputheme` 文件并下载；
2. 点击 **「用其他应用打开」** → 选择 **AHPU Next**；
3. 软件会自动弹出 **「安装主题皮肤包」** 预览窗（展示封面、作者、体积与生效槽位清单）；
4. 点击 **「安装并立即启用」** 即可完成全局换装。

### 方式 2：在软件内手动导入
1. 打开 AHPU Next → 进入 **「我的」→「外观、主题色与图标」**（外观与皮肤中心）；
2. 点击右上角 **「导入皮肤包」** 或页面中的 **「导入本地皮肤包」** 卡片；
3. 选中本地的 `.ahputheme`（或 `.zip`）文件，预览确认后点击 **「安装并立即启用」**。

### 方式 3：手机端 30 秒 DIY 自制皮肤包
1. 进入 **「外观与皮肤中心」→「DIY 自制主题皮肤」**；
2. 填写皮肤名称、顶栏问候气泡与无课趣味文案，选择主题主色、卡片透明度和底栏耳廓风格（无 / 猫耳 / 圆耳 / 兔耳）；
3. 从相册按需挑选任意槽位图片（全屏背景、课表主卡趴边挂件、顶栏角色、底栏图标、进度条头像、无课插画等——**全部可选，选几项生效几项**）；
4. 点击 **「保存并立即启用」**，或点击 **「保存并导出」** 直接打包成 `.ahputheme` 分享给同学。

---

## 二、软件内精细调节与卸载

- **透明度与融合遮罩**：启用自定义皮肤后，在「外观与皮肤中心」顶部预览卡可直接拖动 **「卡片毛玻璃透明度」** 与 **「背景柔化融合遮罩」** 滑块，兼顾颜值与文字清晰度。
- **6 大槽位独立开关**：在 **「全覆盖装扮生效项」** 中可按需单独关闭某一项（例如只保留底栏图标与趴卡挂件、关闭全屏壁纸）。
- **导出 / 卸载 / 还原**：点击「精选主题包」中自定义皮肤右上角的 `···`（或长按卡片）可再次编辑、导出 `.ahputheme` 或卸载删除；点选任意内置主题（如「经典海韵」）可瞬间恢复原生极简风格。

---

## 三、电脑端制作标准 `.ahputheme` 皮肤包

`.ahputheme` 本质是一个标准 ZIP 压缩包，目录结构如下：

```text
my_skin/
├── manifest.json
└── assets/
    ├── cover.png                 # 皮肤库封面预览图（建议 1:1 或 16:9）
    ├── bg_global.jpg             # 全屏浅色/柔和背景壁纸（建议 1080×2340）
    ├── header_art.png            # 首页顶栏右侧角色立绘（透明 PNG 佳）
    ├── hero_mascot.png           # 趴在「今日课表」主卡顶边的角色贴纸（透明 PNG）
    ├── progress_thumb.png        # 上课/二课波浪进度条角色头像（透明 PNG）
    ├── nav_home_active.png       # 底栏「首页」图标（透明 PNG）
    ├── nav_study_active.png      # 底栏「学习」图标（透明 PNG）
    ├── nav_profile_active.png    # 底栏「我的」图标（透明 PNG）
    ├── sticker_electricity.png   # 首页电费卡角标贴纸（透明 PNG，可选）
    ├── sticker_exam.png          # 首页考试卡角标贴纸（透明 PNG，可选）
    └── empty_no_class.png        # 无课/周末空状态插画（透明 PNG，可选）
```

### `manifest.json` 示例（Schema v2）

```json
{
  "schemaVersion": 2,
  "id": "my_custom_skin",
  "name": "我的治愈系皮肤",
  "description": "个人非商用自定义全覆盖皮肤包",
  "author": "你的昵称",
  "customSeedArgb": 4284197111,
  "colorStyle": "tinted",
  "preferredMode": "light",
  "surfaceStyle": "outlined",
  "cardOpacity": 0.84,
  "dockEarStyle": "cat",
  "headerGreeting": "今天也要元气满满地去上课哦~",
  "emptyNoClassText": "今天没课啦，好好休息吧！",
  "assets": {
    "coverImage": "assets/cover.png",
    "globalBackground": "assets/bg_global.jpg",
    "backgroundScrimAlpha": 0.12,
    "homeHeaderArt": "assets/header_art.png",
    "heroCardMascot": "assets/hero_mascot.png",
    "progressThumbArt": "assets/progress_thumb.png",
    "navIcons": {
      "home": { "idleAsset": "assets/nav_home_active.png", "activeAsset": "assets/nav_home_active.png" },
      "study": { "idleAsset": "assets/nav_study_active.png", "activeAsset": "assets/nav_study_active.png" },
      "profile": { "idleAsset": "assets/nav_profile_active.png", "activeAsset": "assets/nav_profile_active.png" }
    },
    "cardStickers": {
      "electricity": "assets/sticker_electricity.png",
      "exam": "assets/sticker_exam.png"
    },
    "emptyStateArts": {
      "noClassToday": "assets/empty_no_class.png",
      "weekendFree": "assets/empty_no_class.png"
    }
  }
}
```

> `dockEarStyle` 可选值：`none`、`cat`（尖猫耳）、`round`（小圆耳）、`bunny`（长兔耳）。  
> 安全约束：单包 ≤ `25 MB`、单文件 ≤ `6 MB`、文件总数 ≤ `40`、仅允许 `.json` / `.png` / `.jpg` / `.jpeg` / `.webp`。

使用仓库自带脚本一键校验并打包：

```bash
python tools/pack_skin.py ./my_skin ./my_custom_skin.ahputheme
```

---

## 四、借助 AI 一键创作皮肤包（零基础教程）

不会写 JSON 也没关系，可直接打开开箱即用的 **[AI 一键制皮与开发提示词手册（AI_SKIN_PROMPT.md）](AI_SKIN_PROMPT.md)** 复制整段指令发给豆包 / DeepSeek / ChatGPT / Gemini / Claude（联网、断网均兼容），或把 [THEME_DESIGN_SPEC.md](THEME_DESIGN_SPEC.md) 和 [skin-manifest.schema.json](skin-manifest.schema.json) 丢给 AI：

```text
我附上了 AHPU Next 的皮肤包规范（THEME_DESIGN_SPEC.md）和 JSON Schema（skin-manifest.schema.json）。
请帮我设计一套【填写想要的主题风格】的自定义皮肤包：
1. 严格按 Schema 输出可直接使用的 manifest.json（含 customSeedArgb、cardOpacity、dockEarStyle、headerGreeting、emptyNoClassText 与全部 assets 路径）；
2. 为我列出 9:16 柔和浅色竖屏壁纸和纯白底粗描边角色贴纸的生图提示词；
3. 生成后我会用 `python tools/pack_skin.py` 打包为 `.ahputheme` 导入手机。
```

> 如果只有手机没有电脑：用任意生图 AI 画好壁纸与贴纸（抠成透明 PNG）后，直接在 App 内 **「外观与皮肤中心 → DIY 自制主题皮肤」** 选图、点 **「从背景取色」** 并 **「保存并导出」** 即可一键分享给群友。

---

## 五、版权与非商用说明

- AHPU Next 开源仓库仅提供通用皮肤包加载与创作引擎，**不内置任何第三方受版权保护的动漫/IP 图像素材**；
- 用户自行导入或制作的角色主题皮肤包仅限个人学习美化与同好非商用交流，素材版权归原作者所有，请勿用于任何商业用途。
