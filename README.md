<div align="center">

# AHPU Next

**安徽工程大学第三方开源原生校园客户端（Flutter + Android Jetpack Glance）**

零第三方中转服务器 · 凭据仅存本机 · 零定位零相机权限 · 校内外无感自动切换 · 100% 全站皮肤引擎

[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/goesblank/AHPU_NEXT?label=Release&color=0082EF)](https://github.com/goesblank/AHPU_NEXT/releases/latest)
[![CI](https://img.shields.io/github/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/goesblank/AHPU_NEXT/actions/workflows/ci.yml)
[![Discussions](https://img.shields.io/github/discussions/goesblank/AHPU_NEXT?label=Discussions&color=7C3AED)](https://github.com/goesblank/AHPU_NEXT/discussions)
[![QQ Group](https://img.shields.io/badge/QQ%20群-190749704-12B7F5)](https://github.com/goesblank/AHPU_NEXT#qq-%E4%BA%A4%E6%B5%81%E7%BE%A4)
[![Platform](https://img.shields.io/badge/Platform-Android%20(arm64)-10B981)](https://github.com/goesblank/AHPU_NEXT/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.47.4-02569B)](https://flutter.dev)

</div>

> **非官方声明**：本项目为学生/个人独立开发并依据 **GNU GPL v3.0** 协议开源的第三方校园客户端，**非安徽工程大学官方出品**，仅用于便捷查询本人校园信息。所有业务请求均由设备直连学校官方服务或校园 WebVPN 网关，不经过任何第三方中转服务器。

---

## v0.2.0 里程碑亮点

- **100% 全覆盖 `.ahputheme` 皮肤引擎 + 在线皮肤广场 + DIY / AI 制皮**：全站页面统一迁入 `PrismPageScaffold` 防覆盖容器，支持在线社区皮肤广场（多源加速镜像 + SHA-256 强制校验）、手机端 DIY 皮肤工坊（自动取色 / 一键克隆 / 实时预览）、AI 协作制皮手册（[AI_SKIN_PROMPT.md](docs/AI_SKIN_PROMPT.md)）、零存储权限 SAF 导入与 QQ/微信直达导入，壁纸与贴纸同步延伸至 4 尺寸桌面小组件与 Android 16 实况通知。
- **深度重构的课表实况通知（Live Capsule v2）**：支持 **7 天离线课表与考试队列**、自适应刷新节拍、课间无缝连堂衔接、三种状态栏胶囊模式（智能 / 倒计时 / 教室时间）、低电费**夜间静默免打扰**与全新实况操控台；Android 16+ 自动晋升状态栏原生胶囊，Android 7–15 无缝降级置顶倒计时卡。
- **情侣/好友空课同屏 + 高清海报导出 + 本学期学业与生活报告**：支持导入好友课表一键比对双人共同空课时段、周课表导出高清分享长图，以及全新 4 页滑动式 **「本学期学业与生活报告」**（早八次数、常驻教学楼 Top 3、最长连堂、绩点与五育画像、校园人格徽章与 3× 高清长图一键导出）。
- **新成绩出分差异提示 + 安工程官方 4.0 绩点沙盘**：刷新成绩自动识别新出分科目与变动高亮，内置严格遵循安工程校教字〔2018〕61号 11 档 4.0 换算标准的 GPA 沙盘、对照速查与目标反推。
- **课程作业 DDL 看板 + 考试倒计时墙**：在课表生态内一站式管理课程作业/实验截止日期（DDL）与考试倒计时墙，全面联动首页、4 尺寸桌面小组件、原生闹钟与 `.ics` 日历。
- **中央气象台（NMC）实况融合天气**：免定位接入中国气象局中央气象台芜湖实况站与逐小时趋势双源融合引擎，课前/考前 ±30 分钟智能推送降雨降温提醒。

---

## 界面实拍

<table>
  <tr>
    <td align="center" width="25%">
      <img src="docs/screenshots/home.jpg" alt="首页仪表盘" /><br />
      <sub><b>首页仪表盘</b><br />电费 · 公告 · 实时课表与天气</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/timetable.jpg" alt="周课表与考试叠显" /><br />
      <sub><b>12 节次周课表</b><br />左右滑切周 · 红色考试卡叠显</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/widgets.jpg" alt="桌面小组件工坊" /><br />
      <sub><b>桌面小组件工坊</b><br />4 尺寸 Bento 实时预览与皮肤联动</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/academic.jpg" alt="学业概览" /><br />
      <sub><b>学业概览</b><br />学分波浪进度 · 历年绩点趋势</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="25%">
      <img src="docs/screenshots/scores.jpg" alt="成绩查询" /><br />
      <sub><b>成绩查询</b><br />新出分差异提示 · 4.0 绩点沙盘</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/study.jpg" alt="学习中心" /><br />
      <sub><b>学习中心</b><br />学期报告 · 学业 · 二课五育 · 体测</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/electricity.jpg" alt="宿舍电费" /><br />
      <sub><b>宿舍电费</b><br />实时余额与 7/30 天消耗趋势</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/appearance.jpg" alt="外观与皮肤中心" /><br />
      <sub><b>外观与皮肤中心</b><br />全站皮肤 · 在线广场 · DIY 工坊</sub>
    </td>
  </tr>
</table>

---

## 下载与安装

- **正式版下载**：前往 [GitHub Releases](https://github.com/goesblank/AHPU_NEXT/releases/latest) 获取最新 `app-release.apk`（Android 7.0+，`arm64-v8a`）。
- **应用内国内多源加速更新**：支持「我的 → 关于 → 检查更新」与通知栏后台下载；开启 VPN 时自动双路由并发探测并自动屏蔽滞后 CDN 缓存，支持跨多版本一次直达最新正式版；下载后**强制执行 APK 魔数与 64 位 SHA-256 完整性校验**再唤起系统安装器。
- **永久统一签名**：正式版始终使用同一独立 RSA-2048 Release 签名密钥构建，跨版本升级直接覆盖安装，完整保留本机登录状态、缓存与已安装皮肤。

---

## 核心功能全景

| 模块 | 能力亮点 |
| :--- | :--- |
| **全站皮肤引擎与在线皮肤广场** | 100% 页面覆盖 `PrismPageScaffold` 透明穿透；支持在线社区皮肤广场（多源加速 + SHA-256 校验）、手机端 DIY 皮肤工坊（相册选图、壁纸自动取色、克隆二创、导出 `.ahputheme`）、零存储权限 SAF 导入、QQ/微信直接打开导入、纯黑 OLED、悬浮导航坞耳廓及 **8 款桌面图标原地无损切换**。 |
| **课表实况通知（Live Capsule v2）** | 严格遵循 Android 标准通知规范的统一 5 态引擎（考试中 / 上课中 / 考前 / 课前连堂 / 低电费预警）：支持 **7 天离线预生成日程**、自适应刷新节拍、智能胶囊文案（智能 / 倒计时 / 教室时间）、夜间静默防打扰与操控台真机预览；Android 16+ 自动晋升原生状态栏胶囊，Android 7–15 无缝降级置顶倒计时卡。 |
| **12 节次周课表 · 好友空课 · 海报导出** | 流畅 12 节周视图、4 列切周网格、多学期切换、手动增改/单周删课、整天调课、官方课表无损恢复与 JSON/ICS 导入导出；支持 **情侣/好友课表导入与共同空课同屏比对**、**高清周课表海报一键导出**。 |
| **课程作业 DDL 与考试倒计时墙** | 按课程维护作业/实验截止日期（DDL）与完成归档；考试倒计时墙一键打通 **首页今日/明日课表**、**考前 ±30 分钟天气提醒**、**4 尺寸 Android 桌面小组件**、**原生考前/次日闹钟**、**`.ics` 日历导出** 与 **校历考标**。 |
| **本学期学业与生活报告** | 纯本地聚合课表、学业、第二课堂与宿舍电费数据，4 页流畅滑动卡片展示早八次数、最忙星期、常驻教学楼 Top 3、最长连续节次、最高分课程与五育优势维度；内置数据驱动 **校园人格徽章引擎**（早八战神、满绩领跑者、五育六边形战士等），支持 **3× 高清垂直长图海报一键分享**。 |
| **学业概览 · 新成绩 diff · 4.0 绩点沙盘** | 培养方案学分波浪进度、全/分学期丝滑跟手切换、历年绩点趋势图与检索排序；自动检测 **新出分课程差异提示**，内置 **安工程官方 4.0 绩点沙盘（11 档分段）** 模拟测算目标成绩与跨档提分提示；教务限流时自动保护已有成绩缓存不归零。 |
| **Android Bento 桌面小组件** | 原生 Jetpack Glance 4 尺寸（`2×2` / `4×2` / `4×4` / `4×6`），多套 Bento 布局、独立明暗与不透明度、课表/考试/天气联动，并支持将当前皮肤壁纸（限幅压缩防超 Binder 上限）与角标贴纸实时同步至桌面。 |
| **第二课堂（全原生）** | 德智体美劳五育学时总览与毕业/各学年双预警核算、双路并行全字段活动搜索、活动报名/退报/收藏/评价、全名单签到检索与课表轻量钉选。 |
| **NMC 融合天气与宿舍电费** | 中国气象局中央气象台芜湖实况站 + Open-Meteo 逐小时趋势双源融合（双校区固定坐标**全程零定位权限**），课前/考前 ±30 分钟智能提示；宿舍电费实时余额（元）与 7/30 天消耗趋势。 |
| **校历、作息与校园工具箱** | 完整官方校历与分钟级实时作息跟进（上课中/预备铃/课间/午休进度条）、双校区高清离线手绘地图、公告关键词订阅、图书馆 OPAC、座位预约、学习通作业移动端适配与体测成绩双通道直达。 |

---

## 隐私、安全与净室合规

- **本地优先 · 零第三方中转**：统一身份认证凭据仅通过 Android Keystore 加密保存于本机，业务请求直连校园官方服务或校园 WebVPN，详见 [PRIVACY.md](PRIVACY.md)。
- **最小权限原则（零定位 · 零相机 · 零存储权限）**：不申请定位、相机或外部存储读写权限；天气使用固定双校区坐标，文件/皮肤导入全面采用 Android 原生 SAF（`ACTION_OPEN_DOCUMENT`）。
- **严格净室 CI 护栏**：仓库静态扫描强制校验零明文校园域名与内网 IP（统一经十六进制配置读取）、零跨 feature 直接互引、零裸 `print`/`debugPrint` 以及统一 `PrismPageScaffold` 主题防覆盖规则。
- **可控脱敏日志**：诊断日志默认关闭（在「关于」页连点版本号 5 次解锁），导出内容自动脱敏学号、Cookie、Token 与票据；安全问题披露请参阅 [SECURITY.md](SECURITY.md)。

---

## 文档导航与社区共建

欢迎提交 Issue、参与 [Discussions](https://github.com/goesblank/AHPU_NEXT/discussions) 或发起 Pull Request。无论编写代码、制作开源 `.ahputheme` 皮肤、协助真机测试还是完善文档，都非常欢迎参与共建！

| 文档 | 说明 |
| :--- | :--- |
| [开发者 5 分钟架构导览](docs/ARCHITECTURE.md) | 整体三层依赖边界、目录速查与离线单测说明 |
| [跨会话项目交接与踩坑指南](docs/PROJECT_HANDOFF.md) | `v0.2.0` 全景架构快照、Dart/Android 关键避坑清单、CI/发版链路与下阶段规划 |
| [统一主题与皮肤开发规范](docs/THEME_DESIGN_SPEC.md) | UI 防覆盖 5 条铁律、槽位规格与 Android 原生联动红线 |
| [`.ahputheme` 皮肤制作指南](docs/SKIN_PACK_GUIDE.md) | 皮肤包目录规范、JSON Schema 与 `tools/pack_skin.py` 打包校验 |
| [AI 制皮提示词手册](docs/AI_SKIN_PROMPT.md) | 开箱即用的 AI 辅助制作/审查皮肤包 Prompt 模板 |
| [常见问题手册（FAQ）](docs/FAQ.md) | 国产 ROM 实况通知/小组件适配边界、登录与网络排查 |
| [更新日志（CHANGELOG）](CHANGELOG.md) | 全部正式版本完整中文迭代记录 |
| [贡献指南](CONTRIBUTING.md) · [行为准则](CODE_OF_CONDUCT.md) | 分支规范、PR 提交流程与社区公约 |

### 本地开发与验证

- **环境要求**：Dart SDK `^3.13.3` · Flutter `3.47.4` · Android JDK `21`
- **提交前必跑检查**：
  ```bash
  python3 tools/check_theme_guards.py
  flutter pub get
  flutter analyze
  flutter test
  flutter build apk --debug --target-platform android-arm64
  ```
- **包名隔离**：本地 Debug 包默认附加 `.debug` 后缀（`com.goesblank.ahpu_next.debug`），可与正式版同机并存互不干扰。

### 贡献者与致谢

感谢所有提交代码、反馈问题、制作皮肤与协助真机验证的同学与开发者：

<a href="https://github.com/goesblank/AHPU_NEXT/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=goesblank/AHPU_NEXT" alt="AHPU Next Contributors" />
</a>

---

## QQ 交流群

欢迎加入 **AHPU Next 交流反馈群**（群号：`190749704`），获取内测版本、分享自制 `.ahputheme` 皮肤包、反馈适配问题或交流功能建议：

<p align="center">
  <img src="docs/screenshots/qq_group.jpg" alt="AHPU Next QQ 交流反馈群 190749704" width="240" />
</p>

> **隐私提醒**：在群内交流或提交反馈时，请勿发送统一认证密码、通行密钥、未脱敏诊断日志或完整宿舍门牌号。

---

## 开源协议与素材版权说明

- **源代码协议**：本项目原创源代码依据 **[GNU General Public License v3.0](LICENSE)** 开源。
- **视觉素材声明**：仓库 `assets/` 目录下包含的校徽变体图标、吉祥物插画与双校区手绘地图等非原创视觉素材，其版权仍归原权利人 / 安徽工程大学所有，不包含在 GPL-3.0 再授权范围内，详见 [ASSETS_NOTICE.md](ASSETS_NOTICE.md)。第三方动漫/IP 皮肤包仅限用户本地自制与导入，绝不纳入开源仓库。
- **隐私政策**：[PRIVACY.md](PRIVACY.md) · **安全政策**：[SECURITY.md](SECURITY.md)
