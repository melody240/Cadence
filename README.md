<div align="center">
  <img src="assets/icon.png" alt="Cadence" width="84" height="84" />
  <h1>Cadence</h1>
  <p><strong>把身体、时间和阅读，放进同一个不吵闹的节奏里。</strong></p>
  <p>
    <strong>简体中文</strong> ·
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
  <img src="assets/banner.jpg" alt="Cadence 品牌视觉" width="100%" />
</p>

## 为什么做 Cadence

手机里的工具越装越多，人却越来越容易分心。跑步要开一个 App，看昨晚睡得怎么样得换另一个，脑子里闪过一件小事要翻进提醒事项慢慢点，读一段难啃的英文长句又得在词典和真题之间来回切。

**Cadence** 想做的事情很朴素：把每天最常打交道的三件事——**听懂身体、理顺日程、慢慢读完一段英文**——安静地收在同一个地方。不弹窗催你打卡，不拿一堆看不懂的术语吓唬人，也尽量不打扰你原本的生活节奏。

目前率先开源的是 **iOS 与 watchOS（`v1.0.0`）** 原生版本。把第一块基石打磨扎实之后，我们会继续把 **macOS、Windows、Android、鸿蒙和 Web** 一步步补齐，让这份节奏在手边的每一台设备上都能接得上。

## 界面一览

<p align="center">
  <img src="assets/showcase-ios.jpg" alt="Cadence iOS 界面概览" width="100%" />
</p>

## 它能陪你做什么

### 1. 健康 · 听懂身体的状态，而不是只看一串冷冰冰的数字

- **跑步记录与趋势**：顶部圆环收拢当月每一次迈步，点开就能查看单次配速、心率曲线与路线，以及步频、步幅、触地时长、上下起伏和跑步功率。数据直接从 Apple 健康读取，不用手动补卡。
- **睡眠与恢复**：结合 Apple Watch 睡眠分期和夜间体征，算清楚昨晚睡得踏不踏实、近 7 天欠了多少觉、今天身体大概还剩几格电，再按你平时的起床习惯，给出温和不激进的今晚入睡窗口。
- **日常压力与手表测压**：只拿现在的你，和过去 28 天同时段「平时的自己」对比，不拿统一标准线评判任何人。运动和日常活动时自动暂停评分；觉得神经绷得太紧时，跟着毛绒小家伙做几分钟 `4-1-4` 慢呼吸，或抬起 Apple Watch 做一次 3 分钟静息测压。

<p align="center">
  <img src="assets/companions.png" alt="Cadence 压力伙伴的五种状态" width="100%" />
</p>
<p align="center"><sub>从左到右：放松 · 日常 · 偏高 · 慢呼吸 · 等待读数 — 随你的生理节律轻声切换</sub></p>

### 2. 日程与提醒 · 想到什么，开口说一句就行

- **24 小时极坐标日程环**：直接读写系统日历，一眼看清今天哪几个小时排得满、哪段是留给自己的空档，轻点即可跳到对应时段。
- **语音记提醒**：点一下底部的液态玻璃语音球，像平常说话那样交代一句（比如「明晚八点提醒我取快递」或「下周三下午三点组会」），说完自动整理好时间与重复规则并同步到系统提醒事项。支持卡片叠加与列表展开，日常勾选、推迟都很顺手。

### 3. 英语精读 · 长难句、提生词、查真题，一气呵成

- **句法精读**：把英文长难句拆成意群、谓语和非谓语结构，读起来不再一头雾水；点任意单词即可在原句语境里查释义，也支持拍照或选图离线取字。
- **文章提词与墨墨联动**：贴入一整篇英文文章，对照词本筛出真正需要背的生词；连接墨墨账号后，可以直接把单词连同原文例句同步进学习计划。
- **六级与考研真题**：内置六级、考研英语一与英语二真题索引，按年份、题型或模糊回忆都能搜到原文，展开答案时自动滚动并高亮原文依据段。

## 把算法摊开来写

做健康类应用，最容易让人心里打鼓的，往往是不知道屏幕上那个分数究竟是怎么算出来的。

我们没有把评分藏在黑盒里。睡眠质量、睡眠银行、今日电量与实时生理压力的完整公式、参数边界、仿真曲线和参考文献，全都原原本本写进了仓库，App 里也能直接翻阅或导出 PDF / Markdown：

- [睡眠质量、睡眠银行与恢复评估研究报告](ios/Cadence/Resources/CadenceSleepAlgorithmReport.md)
- [实时生理压力评估算法实现与研究报告](ios/Cadence/Resources/CadenceStressAlgorithmReport.md)

如果你在生理学、信号处理或工程边界上发现了更稳妥的做法，非常欢迎提 Issue 或 PR 一起推敲。

## 隐私这件事，我们不绕弯子

健康记录和日程本来就只该属于你自己。

- **留在你手机里的**：Apple 健康只读数据（跑步、睡眠、心率、HRV、血氧、腕温、呼吸）、系统日历、提醒事项、本地草稿和偏好，全部只在设备端计算与保存。没有账号系统，也不往外传。
- **你点头才联网的**：只有在你主动开启在线模型或连接墨墨时，才会按需发送待分析的英文内容或选定图片；你随时可以在「设置 → 在线模型」里填入自己的 API Key 直连常用的 OpenAI 兼容服务，也可以随时关闭权限或一键清除本机数据。

## 跨平台计划

<p align="center">
  <img src="assets/ecosystem.jpg" alt="Cadence 多平台生态路线" width="100%" />
</p>

我们想先把一个平台打磨到自己每天都愿意打开的程度，再稳稳地把这套体验带到更多设备上：

| 平台 | 当前进度 | 说明 |
| --- | --- | --- |
| **iOS & watchOS** | 已发布 `v1.0.0` | 纯 SwiftUI 原生实现，已完整开源，见 [`ios/`](ios/) |
| **macOS** | 规划中 | 桌面端阅读、日程与健康回顾 |
| **Windows** | 规划中 | 桌面端日程提醒与英语精读工作台 |
| **Android** | 规划中 | 原生客户端与主流穿戴健康数据适配 |
| **HarmonyOS** | 规划中 | 面向鸿蒙生态的原生适配 |
| **Web** | 规划中 | 打开浏览器即可使用的轻盈精读与跨端入口 |

## 在本地跑起来

当前仓库包含完整的苹果端原生代码，不依赖 CocoaPods、Carthage 或任何第三方包管理器，直接用 Xcode 就能跑起来。

```bash
git clone https://github.com/melody240/Cadence.git
cd Cadence
open ios/Cadence.xcodeproj
```

1. 在 Xcode 中选中 `Cadence` 与 `CadenceWatch` 两个 Target，在 **Signing & Capabilities** 里选上你自己的 Apple Developer Team（免费个人 Apple ID 即可）。
2. 如遇到个人账号 Bundle ID 冲突，把 `cn.cadence.reader`（及表端 `cn.cadence.reader.watchkitapp`）改成你自己的反向域名即可。
3. 选择真机或 iPhone 模拟器，按 `Command + R` 运行。

> 用免费个人账号装到自己 iPhone 时，描述文件每 7 天需要重签一次。插上数据线、解锁手机后直接运行 [`ios/Cadence续签.command`](ios/Cadence%E7%BB%AD%E7%AD%BE.command)，会自动完成 Release 构建、校验签名并覆盖安装。更多构建细节见 [`ios/README.md`](ios/README.md)。

命令行构建（无需签名）：

```bash
xcodebuild -project ios/Cadence.xcodeproj \
  -scheme Cadence \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ios/build \
  CODE_SIGNING_ALLOWED=NO build
```

## 仓库结构

```text
Cadence/
├── assets/                 品牌视觉、3D 伙伴与界面展示图
├── ios/                    iOS 17+ / watchOS 10+ 完整原生工程
│   ├── Cadence.xcodeproj/  自包含 Xcode 工程
│   ├── Cadence/            主应用源码、视觉资源与两份完整算法研究报告
│   ├── CadenceWatch/       Apple Watch 配套应用
│   ├── Config/             Info.plist、Entitlements 与服务地址配置
│   ├── Tests/              睡眠、压力与日程解析管线校验
│   └── Cadence续签.command  USB 真机一键重签安装脚本
├── README.md               简体中文文档（首选）
├── README.en.md            English README
├── README.ja.md            日本語 README
├── README.ko.md            한국어 README
└── LICENSE                 MIT 开源协议
```

## 开源协议与致谢

- 本项目基于 [MIT License](LICENSE) 开源，你可以自由学习、修改、二次分发或用于个人与商业项目。
- 内置离线基础词典数据基于 [ECDICT](ios/Cadence/Resources/ECDICT-LICENSE.txt)（MIT License），感谢开源社区的长期维护。

---

如果 Cadence 恰好帮你在忙碌的日子里找回了一点从容，欢迎点一颗 Star，也欢迎在 [Issues](https://github.com/melody240/Cadence/issues) 或 [Releases](https://github.com/melody240/Cadence/releases) 里留下你的想法、问题或对后续多平台版本的期待。
