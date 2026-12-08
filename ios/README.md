# Cadence for iOS & watchOS

[← 返回项目主页 (English)](../README.md) · [简体中文](../README.zh-CN.md) · [繁體中文](../README.zh-TW.md) · [日本語](../README.ja.md) · [한국어](../README.ko.md)

Cadence 的 iOS 与 watchOS 客户端基于 SwiftUI 与 Apple 原生系统框架开发，支持 **iOS 17+** 与 **watchOS 10+**，不依赖第三方包管理器，克隆仓库后使用 Xcode 即可打开并构建。

## 环境要求

- macOS 与完整版 Xcode（当前工程使用 Xcode 27.2 / iOS 27.2 SDK，最低兼容 iOS 17 与 watchOS 10）
- 体验完整健康追踪（跑步数据、睡眠阶段、夜间生命体征与 Apple Watch 主动测压），建议搭配已配对 Apple Watch 的 iPhone

## 构建与运行

### 在 Xcode 中运行

1. 打开 `ios/Cadence.xcodeproj`。
2. 分别选中 `Cadence` 与 `CadenceWatch` Target，在 **Signing & Capabilities** 中选择你的 Apple Developer Team（使用免费个人 Apple 账户即可）。
3. 若个人账户提示 Bundle ID 冲突，将 `cn.cadence.reader` 及 Watch 端 `cn.cadence.reader.watchkitapp` 修改为你的反向域名。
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

使用免费个人 Apple 账户安装至真机时，描述文件有效期为 7 天。通过数据线连接并解锁 iPhone 后，直接运行 `ios/Cadence续签.command`，脚本将自动执行 Release 构建、校验签名、覆盖安装并启动应用（首次使用前需在 Xcode 中配置好你的 Signing Team）。

## 系统权限与数据处理

- **Apple「健康」（HealthKit）**：仅请求只读权限，用于获取体能训练、步数、睡眠阶段、正念时间、心率、心率变异性、血氧、手腕温度与呼吸频率。所有评分计算均在设备端完成，不向外部上传。
- **「日历」与「提醒事项」（EventKit）**：直接读写系统「日历」与「提醒事项」，数据仅保留于你的设备与个人系统同步账户。
- **语音与通知**：仅在启动语音记提醒、高压力提醒或日程通知时按需请求麦克风、语音识别与系统通知权限。

## 目录结构

```text
ios/
├── Cadence.xcodeproj/          自包含 Xcode 工程与共享 Scheme
├── Config/                     Info.plist、Entitlements 与构建配置
├── Cadence/
│   ├── App/                    应用入口、导航壳层与动效物理引擎
│   ├── Domain/                 睡眠恢复、生理压力与日程解析核心模型
│   ├── Services/               HealthKit、EventKit、AlarmKit、通知与持久化服务
│   ├── Features/               健康模块、公开算法阅读器、日程与提醒界面及设置
│   ├── Assets.xcassets/        应用图标与 3D 状态伙伴视觉资源
│   └── Resources/              两份完整算法研究报告与隐私清单
├── CadenceWatch/               Apple Watch 配套端（后台监测与 3 分钟静息测压）
├── Tests/                      睡眠、压力与日程解析管线校验脚本
└── Cadence续签.command          USB 真机重签与覆盖安装脚本
```
