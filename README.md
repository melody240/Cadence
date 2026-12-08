<div align="center">
  <img src="assets/icon.png" alt="Cadence" width="84" height="84" />
  <h1>Cadence</h1>
  <p><strong>关注身体状态，理顺每日安排。</strong></p>
  <p>
    <strong>简体中文</strong> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <a href="README.en.md">English</a> ·
    <a href="README.ja.md">日本語</a> ·
    <a href="README.ko.md">한국어</a>
  </p>
  <p>
    <a href="https://github.com/melody240/Cadence/releases/latest"><img src="https://img.shields.io/badge/Release-v1.0.0-4A42F5?style=flat-square" alt="Release v1.0.0" /></a>
    <img src="https://img.shields.io/badge/Platform-iOS%2017%2B%20%7C%20watchOS%2010%2B-181C24?style=flat-square" alt="iOS 17+ | watchOS 10+" />
    <img src="https://img.shields.io/badge/Built%20with-SwiftUI-10B981?style=flat-square" alt="SwiftUI" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-64748B?style=flat-square" alt="MIT License" /></a>
  </p>
</div>

<p align="center">
  <img src="assets/banner.jpg" alt="Cadence" width="100%" />
</p>

## 概览

Cadence 是一款专注健康追踪与日程提醒的开源应用。它直接连接 Apple「健康」、「日历」与「提醒事项」，将跑步数据、睡眠恢复、日常压力与每日安排汇集在一处，让身体状态和一天节奏一目了然。

目前先发布 **iOS 与 watchOS（`v1.0.0`）** 原生版本。后续将陆续支持 **macOS、Windows、Android、鸿蒙与 Web**，把同样的使用体验带到更多设备。

## 界面预览

<p align="center">
  <img src="assets/showcase-ios.jpg" alt="Cadence iOS 界面预览" width="100%" />
</p>

## 核心功能

### 健康

- **跑步**
  以月度点阵圆环呈现当月跑量分布，轻点任意日期即可查看路线、配速与心率走势，并汇总步频、步幅、触地时间、垂直振幅与跑步功率。体能训练由 Apple「健康」自动同步，无需手动记录。
- **睡眠与恢复**
  结合 Apple Watch 睡眠阶段与夜间生命体征（血氧、手腕温度与呼吸频率），计算睡眠质量、近 7 晚睡眠银行、今日电量与就寝时间建议，并支持按需调整单晚的入睡与醒来时间。
- **日常压力与 Apple Watch 测压**
  参照过去 28 天同时段的个人基线来评估身体负荷，不套用统一标准。运动或活动期间会自动暂停评分，避免误判。内置 3D 状态伙伴与 `4-1-4` 呼吸练习，在压力偏高时陪伴放松；搭配 Apple Watch 应用，支持后台监测与 3 分钟静息主动测压。

<p align="center">
  <img src="assets/companions.png" alt="Cadence 3D 状态伙伴" width="100%" />
</p>
<p align="center"><sub>从左至右：放松 · 日常 · 偏高 · 呼吸练习 · 等待读数</sub></p>

### 日程与提醒

- **24 小时日程环**
  同步系统「日历」，在 24 小时圆环上呈现全天安排与空闲时段。轻点任意时段即可跳到对应时间轴，随时查看或编辑日程。
- **语音记提醒**
  轻点底部语音球，直接说出要做的事和时间，即可自动整理日期、时段与重复规则，并同步写入系统「提醒事项」。支持卡片叠放与列表两种视图，方便勾选完成、稍后提醒或重新安排。

## 公开算法

健康评分的计算逻辑完全公开。睡眠恢复与实时生理压力评估的计算模型、当前参数、仿真结果与参考文献均完整收录于仓库，在应用内即可直接阅读，并导出为 PDF 或 Markdown 文档。

- [睡眠与恢复算法研究报告](ios/Cadence/Resources/CadenceSleepAlgorithmReport.md)
- [实时生理压力评估算法研究报告](ios/Cadence/Resources/CadenceStressAlgorithmReport.md)

欢迎就生理学依据、信号处理方法与工程边界提交 Issue 或 Pull Request。

## 隐私保护

个人健康与日程数据默认仅保存在你的设备端。

- **设备端本地处理**：Apple「健康」只读数据（体能训练、睡眠阶段、心率、心率变异性、血氧、手腕温度与呼吸频率）、系统「日历」、「提醒事项」及应用偏好均在设备端完成计算与存储。无需注册账户，也不会上传个人健康与日程信息。
- **按需请求权限**：仅在启用对应功能时请求系统权限，所有授权与本机数据均可随时在设置中管理或清除。

## 多平台计划

<p align="center">
  <img src="assets/ecosystem.jpg" alt="Cadence 多平台计划" width="100%" />
</p>

| 平台 | 当前状态 | 说明 |
| --- | --- | --- |
| **iOS & watchOS** | 已发布 `v1.0.0` | SwiftUI 原生客户端，详见 [`ios/`](ios/) |
| **macOS** | 规划中 | 桌面端日程管理与健康趋势回顾 |
| **Windows** | 规划中 | 桌面端日程与提醒客户端 |
| **Android** | 规划中 | 原生移动端与穿戴设备健康数据适配 |
| **HarmonyOS** | 规划中 | 面向鸿蒙生态的原生客户端 |
| **Web** | 规划中 | 浏览器端跨平台访问入口 |

## 构建与运行

工程完全基于 Apple 原生系统框架开发，不依赖第三方包管理器，克隆仓库后使用 Xcode 即可打开运行。

```bash
git clone https://github.com/melody240/Cadence.git
cd Cadence
open ios/Cadence.xcodeproj
```

1. 在 Xcode 中分别选中 `Cadence` 与 `CadenceWatch`，于 **Signing & Capabilities** 选择你的 Apple Developer Team（使用免费个人 Apple 账户即可）。
2. 若个人账户遇到 Bundle ID 冲突，将 `cn.cadence.reader` 及 Watch 端 `cn.cadence.reader.watchkitapp` 替换为你的反向域名。
3. 选择真机或 iPhone 模拟器，按 `Command + R` 运行。

使用免费个人 Apple 账户安装至真机时，签名描述文件有效期为 7 天。连接数据线并解锁 iPhone 后，运行 [`ios/Cadence续签.command`](ios/Cadence%E7%BB%AD%E7%AD%BE.command) 可自动完成 Release 构建、签名校验与覆盖安装。更多细节请参阅 [`ios/README.md`](ios/README.md)。

命令行构建示例（无需签名）：

```bash
xcodebuild -project ios/Cadence.xcodeproj \
  -scheme Cadence \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ios/build \
  CODE_SIGNING_ALLOWED=NO build
```

## 目录结构

```text
Cadence/
├── assets/                 品牌视觉、状态伙伴与界面预览图
├── ios/                    iOS 17+ / watchOS 10+ 完整原生工程
│   ├── Cadence.xcodeproj/  自包含 Xcode 工程
│   ├── Cadence/            主应用源码、视觉资源与两份公开算法报告
│   ├── CadenceWatch/       Apple Watch 配套应用
│   ├── Config/             Info.plist、Entitlements 与构建配置
│   ├── Tests/              睡眠、压力与日程解析管线校验
│   └── Cadence续签.command  USB 真机重签与覆盖安装脚本
├── README.md               简体中文（默认）
├── README.zh-TW.md         繁體中文
├── README.en.md            English
├── README.ja.md            日本語
├── README.ko.md            한국어
└── LICENSE                 MIT 开源许可协议
```

## 开源许可

本项目采用 [MIT License](LICENSE) 开源许可协议，欢迎自由使用、修改与分发。如在使用或开发过程中遇到问题，欢迎前往 [Issues](https://github.com/melody240/Cadence/issues) 反馈交流。
