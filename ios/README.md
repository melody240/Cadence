# Cadence for iOS & watchOS

[← 返回项目主页](../README.md) · [English README](../README.en.md)

Cadence 的苹果端由纯 SwiftUI 与原生系统框架编写，支持 **iOS 17+** 与 **watchOS 10+**，不依赖第三方包管理器，克隆仓库后用 Xcode 即可直接打开构建。

## 环境要求

- macOS 与完整版 Xcode（当前工程使用 Xcode 27.2 / iOS 27.2 SDK，支持 iOS 17 及以上系统运行）
- 如需真机体验健康数据（跑步、睡眠分期、HRV、腕温等）与表端主动测压，建议准备一部配对 Apple Watch 的 iPhone

## 运行与构建

### 在 Xcode 中运行

1. 打开 `ios/Cadence.xcodeproj`。
2. 在 Target `Cadence` 与 `CadenceWatch` 的 **Signing & Capabilities** 中选择你自己的 Apple Developer Team（个人免费账号即可）。
3. 如个人账号遇到 Bundle ID 冲突，把 `cn.cadence.reader`（及表端 `cn.cadence.reader.watchkitapp`）改成你自己的反向域名即可。
4. 选择真机或 iPhone 模拟器，按 `Command + R` 运行。

### 命令行构建（无需签名）

在仓库根目录执行：

```sh
xcodebuild -project ios/Cadence.xcodeproj \
  -scheme Cadence \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ios/build \
  CODE_SIGNING_ALLOWED=NO build
```

## 真机续签脚本

如果你用免费个人 Apple ID 给自己的 iPhone 安装，描述文件有效期为 7 天。数据线连接并解锁 iPhone 后，直接运行 `ios/Cadence续签.command` 即可自动完成 Release 构建、签名校验、覆盖安装与启动（首次需在 Xcode 里选好自己的 Signing Team）。

## 在线服务与离线能力

- **离线即用**：跑步/睡眠/压力的全部生理计算与图表、系统日历与提醒事项同步、本地语音解析、内置六级/考研真题索引、基础词典与设备端 Vision 识图均完全离线运行。
- **按需联网**：句子精读、AI 真题解析与语境例句默认通过 `Config/Cadence.xcconfig` 中的 `CADENCE_API_ORIGIN` 连接服务；你也可以直接在 App 的「设置 → 在线模型」里填入自己的 API Key 与任意 OpenAI 兼容地址，完全直连，不经过任何中转。
- **墨墨背单词**：在「设置 → 墨墨与比对词本」填写你自己的墨墨开放 API 凭证即可同步词本与自定义例句。

## 目录一览

```text
ios/
├── Cadence.xcodeproj/          Xcode 工程与共享 Scheme
├── Config/                     Info.plist、Entitlements 与服务地址配置
├── Cadence/
│   ├── App/                    应用入口、导航壳层、动效物理与手势交互
│   ├── Domain/                 健康/睡眠/压力评分引擎、日程解析与语言模型
│   ├── Services/               HealthKit、EventKit、AlarmKit、通知与 Keychain
│   ├── Features/               健康三页、算法报告阅读器、日程提醒、英语精读与设置
│   ├── Assets.xcassets/        图标与 3D 压力伙伴视觉资源
│   └── Resources/              词典、真题索引、隐私清单与两份完整算法研究报告
├── CadenceWatch/               Apple Watch 配套应用（被动监测与 3 分钟静息测压）
├── Tests/                      睡眠、压力与日程解析的管线校验脚本
└── Cadence续签.command          USB 真机一键重签与覆盖安装脚本
```
