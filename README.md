<div align="center">

# AHPU Next

**安徽工程大学第三方开源原生校园客户端（Flutter + Android Jetpack Glance）**

零第三方中转服务器 · 凭据仅存本机 · 全程零定位权限 · 校内外无感自动切换

[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/goesblank/AHPU_NEXT?label=Release&color=0082EF)](https://github.com/goesblank/AHPU_NEXT/releases/latest)
[![CI](https://github.com/goesblank/AHPU_NEXT/actions/workflows/ci.yml/badge.svg)](https://github.com/goesblank/AHPU_NEXT/actions/workflows/ci.yml)
[![Discussions](https://img.shields.io/github/discussions/goesblank/AHPU_NEXT?label=Discussions&color=7C3AED)](https://github.com/goesblank/AHPU_NEXT/discussions)
[![QQ Group](https://img.shields.io/badge/QQ%20群-190749704-12B7F5)](https://github.com/goesblank/AHPU_NEXT#qq-%E4%BA%A4%E6%B5%81%E7%BE%A4)
[![Platform](https://img.shields.io/badge/Platform-Android%20(arm64)-10B981)](https://github.com/goesblank/AHPU_NEXT/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.47.4-02569B)](https://flutter.dev)

</div>

> **非官方声明**：本项目为学生/个人独立开发并依据 **GNU GPL v3.0** 协议开源的第三方校园客户端，**非安徽工程大学官方出品**，仅用于便捷查询本人校园信息。所有请求均由设备直连学校官方服务或校园 WebVPN 网关，不经过任何第三方中转服务器。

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
      <sub><b>桌面小组件工坊</b><br />4 尺寸 Bento 实时预览与定制</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/academic.jpg" alt="学业概览" /><br />
      <sub><b>学业概览</b><br />学分波浪进度 · 历年绩点趋势</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="25%">
      <img src="docs/screenshots/scores.jpg" alt="成绩查询" /><br />
      <sub><b>成绩查询</b><br />学期丝滑跟手切换 · 检索排序</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/study.jpg" alt="学习中心" /><br />
      <sub><b>学习中心</b><br />学业 · 二课五育预警 · 体测</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/electricity.jpg" alt="宿舍电费" /><br />
      <sub><b>宿舍电费</b><br />实时余额与 7/30 天消耗趋势</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/appearance.jpg" alt="外观与图标" /><br />
      <sub><b>个性外观定制</b><br />6 主题色 · 8 款图标原地切换</sub>
    </td>
  </tr>
</table>

---

## 下载与安装

- **正式版下载**：前往 [GitHub Releases](https://github.com/goesblank/AHPU_NEXT/releases/latest) 获取最新 `app-release.apk`（Android 7.0+，`arm64-v8a`）。
- **应用内国内多源加速更新**：支持「我的 → 关于 → 检查更新」与后台下载，开启 VPN 时自动双路由并发探测；下载后**强制进行 64 位 SHA-256 完整性校验**再唤起系统安装器，校验不通过自动丢弃并切换备用节点。
- **永久统一签名**：正式版始终使用同一独立 Release 签名密钥构建，跨版本升级直接覆盖安装，完整继承本机登录状态与缓存数据。

---

## 核心功能

| 模块 | 能力亮点 |
| :--- | :--- |
| **首页仪表盘与动态速报** | 实时三态今日课表（上课中倒计时 / 下一节倒计时 / 已结束置灰折叠）、结课徽章、当日/明日考试置顶混排、放学后自动切明日与早八提醒；顶部铃铛汇聚版本更新、近期考试倒计时与校园公告速报。 |
| **考试全组件联动** | 考试安排一键打通 **首页今日/明日课表**、**考前 ±30 分钟天气提醒**、**4 尺寸 Android 桌面小组件**、**原生考前/次日闹钟提醒**、**`.ics` 系统日历导出**、**校历网格考标** 与 **周课表一键定位**，并支持手动增删。 |
| **12 节次周课表** | 流畅网格周视图、左右滑切周、带课节与考试周标识的 4 列切周网格、多学期切换、手动加课/改课/单周删课、整天调课映射、官方课表一键无损恢复及 JSON/ICS 导入导出。 |
| **Android Bento 桌面小组件** | 原生 Jetpack Glance 4 尺寸（`2×2` / `4×2` / `4×4` / `4×6`），提供焦点时间轴 / 今明双栏 / 极简清单 / 彩色周网格多套样式、独立明暗与背景透明度；按课程及考试起止时刻和零点自动预约刷新。 |
| **Android 课表实况通知** | 遵循 Android 标准通知规范的统一 5 态实况引擎（考试中 / 上课中 / 考前 / 课前连堂 / 宿舍低电费自定义阈值）：Android 16+ 自动升级状态栏胶囊与锁屏实况卡，Android 7–15 及未开放原生接口的系统无缝降级为置顶倒计时卡，内置 30 秒 5 场景真机预览与点击直达详情。 |
| **学业概览与成绩查询** | 培养计划学分波浪进度、全学期与分学期无缝左右滑切换（顶部学期栏实时跟手联动）、历年绩点趋势柱图、档位分布与成绩单检索排序；多级接口兜底并在教务限流时保护缓存不归零。 |
| **第二课堂（全原生）** | 五育（德智体美劳）学时总览与毕业/各学年预警核算、自定义预警标准、活动广场（筛选/检索/报名/评价）、全名单签到检索、我的组织与官方网页直达。 |
| **宿舍电费与校园天气** | 宿舍电费实时余额（元）与 7/30 天消耗趋势折线图；双校区固定坐标**零定位权限**天气，自动关注下一节课或下一场考试前后 ±30 分钟降雨/降温出行提示。 |
| **校历、作息与校园工具** | 官方校历（节气 / 法定节假日 / 寒假 / 考试日期红标）与**实时作息跟进**（当前节次、预备铃、课间与午休倒计时）；双校区高清离线手绘地图、校园公告关键词订阅、图书馆 OPAC、座位预约、学习通作业移动端适配与体测成绩直达。 |
| **个性外观与图标** | 浅色 / 深色 / 跟随系统、6 款主题种子色 × 3 种色彩风格、单帧 GPU 快照换肤、悬浮胶囊导航坞及 **8 款桌面图标原地无损切换**。 |

---

## 隐私与安全设计

- **本地优先 · 零第三方中转**：统一身份认证凭据仅通过 Android Keystore 加密保存于本机，业务请求直连校园官方服务或 WebVPN，详见 [PRIVACY.md](PRIVACY.md)。
- **全程零定位权限**：不申请 `ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION`，不集成任何统计、埋点或广告 SDK。
- **单飞并发鉴权与教务节流**：全局 CAS 单飞锁杜绝多模块冷启动互冲 Cookie；教务接口内置串行节流门控，友好配合校园服务。
- **可控脱敏日志**：诊断日志默认关闭（在「关于」页连点版本号 5 次开启），导出内容自动脱敏学号、Cookie、Token 与票据；发现安全或隐私问题请参考 [SECURITY.md](SECURITY.md)。

---

## 开发、文档与社区共建

欢迎提交 Issue、参与 [Discussions](https://github.com/goesblank/AHPU_NEXT/discussions) 或发起 Pull Request。不写代码同样可以通过真机适配测试、提供脱敏教务异常样本、完善文档与提出交互建议参与共建！

- **常用文档**：[常见问题手册（FAQ）](docs/FAQ.md) · [开发者 5 分钟架构导览](docs/ARCHITECTURE.md) · [贡献指南](CONTRIBUTING.md) · [社区行为准则](CODE_OF_CONDUCT.md)
- **环境要求**：Dart SDK `^3.13.3` · Flutter `3.47.4` · Android JDK `21`
- **本地验证**：
  ```bash
  flutter pub get
  flutter analyze
  flutter test
  flutter build apk --debug --target-platform android-arm64
  ```
- **包名隔离**：本地 Debug 包默认附加 `.debug` 后缀（`com.goesblank.ahpu_next.debug`），可与正式版同机并存互不干扰。
- **完整更新日志**：查阅 [CHANGELOG.md](CHANGELOG.md) 或 [GitHub Releases](https://github.com/goesblank/AHPU_NEXT/releases)。

### 贡献者与致谢

感谢所有提交代码、反馈问题与协助真机验证的同学与开发者：

<a href="https://github.com/goesblank/AHPU_NEXT/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=goesblank/AHPU_NEXT" alt="AHPU Next Contributors" />
</a>

---

## QQ 交流群

欢迎加入 **AHPU Next 交流反馈群**（群号：`190749704`），获取测试版体验通知、反馈适配问题或交流功能建议：

<p align="center">
  <img src="docs/screenshots/qq_group.jpg" alt="AHPU Next QQ 交流反馈群 190749704" width="240" />
</p>

> **隐私提醒**：在群内交流或提交反馈时，请勿发送统一认证密码、通行密钥、未脱敏诊断日志或完整宿舍门牌号。

---

## 开源协议与素材版权说明

- **源代码协议**：本项目原创源代码依据 **[GNU General Public License v3.0](LICENSE)** 开源。
- **视觉素材声明**：仓库 `assets/` 目录下包含的校徽变体图标、吉祥物插画与双校区手绘地图等非原创视觉素材，其版权仍归原权利人 / 安徽工程大学所有，不包含在 GPL-3.0 再授权范围内，详见 [ASSETS_NOTICE.md](ASSETS_NOTICE.md)。如需二次分发或派生，请自行替换或另行取得相应授权。
- **隐私政策**：[PRIVACY.md](PRIVACY.md) · **安全政策**：[SECURITY.md](SECURITY.md)
