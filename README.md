<div align="center">

# AHPU Next

**安徽工程大学独立原生校园客户端（Flutter + Android Jetpack Glance）**

零第三方中转服务器 · 凭据仅存本机 · 校内外无感自动切换

[![Release](https://img.shields.io/github/v/release/goesblank/AHPU_NEXT?label=Release&color=0082EF)](https://github.com/goesblank/AHPU_NEXT/releases/latest)
[![CI](https://github.com/goesblank/AHPU_NEXT/actions/workflows/ci.yml/badge.svg)](https://github.com/goesblank/AHPU_NEXT/actions/workflows/ci.yml)
[![Platform](https://img.shields.io/badge/Platform-Android%20(arm64)-10B981)](https://github.com/goesblank/AHPU_NEXT/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.47.4-02569B)](https://flutter.dev)

</div>

---

## 简介

**AHPU Next** 是面向安徽工程大学师生打造的本地优先原生 Android 校园客户端。应用采用自研轻量 **Prism** 设计体系与物理弹簧动效，直接连接学校官方系统与校园 WebVPN 网关，不经过任何第三方服务器，也不集成广告与遥测 SDK，聚焦低延迟、高稳定与克制顺手的日常校园体验。

---

## 下载与安装

- **正式版下载**：前往 [GitHub Releases](https://github.com/goesblank/AHPU_NEXT/releases/latest) 获取最新 `app-release.apk`（Android 7.0+，`arm64-v8a`）。
- **应用内国内加速更新**：已安装用户可在「我的 → 关于 → 检查更新」直接通过国内多节点并发竞速检查新版本，下载后**强制进行 64 位 SHA-256 完整性校验**再唤起系统安装器；若节点校验不通过将自动丢弃并切换下一节点。

---

## 核心功能

| 模块 | 能力亮点 |
| :--- | :--- |
| **首页仪表盘** | 实时三态今日课表（上课中倒计时 / 下一节倒计时 / 已结束默认置灰折叠）、结课徽章、当日考试置顶混排、放学后自动切明日与「明日早八 08:00」提示、周末无课顺延下一有课日、点击单节直出详情卡。 |
| **周课表与考试** | 12 节次流畅网格周视图、左右滑切周、多学期切换、考试卡片叠显、手动加课/改课/单周删课、整天调课映射、官方课表一键无损恢复、JSON 导入导出及原生上课/次日提醒。 |
| **Android 桌面小组件** | 原生 Jetpack Glance 4 尺寸小组件（`2×2` / `4×2` / `4×4` / `4×6`），支持按当天剩余课程上下课时间点与跨天零点主动刷新，实时跳过已结束课程、标注上课中、跨天防错显并自动切明日课表。 |
| **学业概览与成绩** | 培养方案学分进度波浪条、总绩点与分学期绩点/加权均分/算术均分切换、多级成绩接口兜底解析（兼容大一单学期表型），限流时保护已有缓存不归零并提供一键重试。 |
| **第二课堂（全原生）** | 五育（德智体美劳）学时总览与毕业/各学年预警核算、自定义预警标准、活动广场（可报名筛选/检索/报名/评价）、全名单签到检索、我的组织与官方网页版直达。 |
| **宿舍电费与校园天气** | 宿舍电费实时余额（元）与 7/30 天自然日趋势折线图；双校区零定位校园天气与下一节课前后 ±30 分钟精准出行提醒（晴好自动隐藏，回到前台自动刷新）。 |
| **校园实用工具** | 官方校历（含节气/法定节假日/寒假）、双校区离线手绘与矢量双模地图、教务与校园公告（支持关键词订阅）、图书馆 OPAC 检索、座位预约、学习通作业移动端适配、体测成绩双通道访问。 |
| **个性外观定制** | 浅色 / 深色 / 跟随系统、6 款主题种子色 × 3 种色彩风格、单帧 GPU 快照换肤、悬浮导航坞切换、**8 款桌面图标原地无损切换**。 |

---

## 架构与隐私安全

- **本地优先 · 零中转**：统一身份认证凭据加密保存在本机安全存储，业务请求由客户端直连校园系统，详见 [PRIVACY.md](PRIVACY.md)。
- **校内外无感切换**：自动探测校园网直连或校外 Enlink WebVPN 加密代理，一次统一认证全站 Cookie 同步（含内置 WebView）。
- **单飞并发鉴权与教务节流**：全局 CAS 表单提交单飞锁杜绝多模块冷启动互冲 Cookie；教务系统内置串行最小间隔门控，显著降低树维 EAMS 防抖限流概率。
- **可审计诊断日志**：所有导出日志均经过学号、Cookie、Token、票据自动脱敏，仅存本机，由用户主动决定是否导出或清空。

---

## 更新日志

完整版本变更记录请查阅 [CHANGELOG.md](CHANGELOG.md) 或 [GitHub Releases](https://github.com/goesblank/AHPU_NEXT/releases)。

---

## 开发与构建说明

- **环境要求**：Dart SDK `^3.13.3` / Flutter `3.47.4` / Android JDK `21`
- **包名隔离**：本地调试构建默认附加 `.debug` 后缀（`com.goesblank.ahpu_next.debug`），可与正式版同机并存。
- **质量守卫**：推送至 `main` 会自动执行 CI 静态干净室守卫（禁止明文校内域名/IP、禁止 `print`/`debugPrint`、禁止跨 feature 非法依赖）、`flutter analyze`、单元与 320dp 窄屏防溢出回归测试及 arm64 Debug APK 构建；推送 `v*.*.*` 标签会自动构建发布正式版并更新国内加速清单 `release-meta/latest.json`。

---

## 隐私与版权

- 隐私说明：[PRIVACY.md](PRIVACY.md)
- Copyright © 2026 GoesBlank. All Rights Reserved.
