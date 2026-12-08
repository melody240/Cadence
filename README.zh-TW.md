<div align="center">
  <img src="assets/icon.png" alt="Cadence" width="84" height="84" />
  <h1>Cadence</h1>
  <p><strong>掌握身體狀態，理順每日行程。</strong></p>
  <p>
    <a href="README.md">English</a> ·
    <a href="README.zh-CN.md">简体中文</a> ·
    <strong>繁體中文</strong> ·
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

## 概覽

Cadence 是一款專注於健康追蹤與行程提醒的開源 App。透過直接整合 Apple「健康」、「行事曆」與「提醒事項」，將跑步資料、睡眠恢復、日常壓力與每日行程整合在一處，讓身體狀態與一天節奏一目了然。

目前先發布 **iOS 與 watchOS（`v1.0.0`）** 原生版本。後續將陸續支援 **macOS、Windows、Android、HarmonyOS 與 Web**，把同樣的使用體驗帶到更多裝置。

## 介面預覽

<p align="center">
  <img src="assets/showcase-ios.jpg" alt="Cadence iOS 介面預覽" width="100%" />
</p>

## 主要功能

### 健康

- **跑步**
  以月度點陣圓環呈現當月跑量分布，輕點任一日期即可檢視路線、配速與心率趨勢，並彙整步頻、步幅、觸地時間、垂直振幅與跑步功率。體能訓練由 Apple「健康」自動同步，無須手動輸入。
- **睡眠與恢復**
  結合 Apple Watch 睡眠階段與夜間生命徵象（血氧濃度、手腕溫度與呼吸速率），計算睡眠品質、近 7 晚睡眠銀行、今日恢復電量與就寢時間建議，並支援依需要調整單晚的入睡與醒來時間。
- **日常壓力與 Apple Watch 量測**
  參照過去 28 天同時段的個人基準線評估身體負荷，不套用單一固定標準。運動或活動期間會自動暫停評分，避免誤判。內建 3D 狀態夥伴與 `4-1-4` 呼吸練習，在壓力偏高時陪伴放鬆；搭配 Apple Watch App，支援背景監測與 3 分鐘靜息主動量測。

<p align="center">
  <img src="assets/companions.png" alt="Cadence 3D 狀態夥伴" width="100%" />
</p>
<p align="center"><sub>由左至右：放鬆 · 日常 · 偏高 · 呼吸練習 · 等待讀數</sub></p>

### 行程與提醒

- **24 小時行程環**
  同步系統「行事曆」，在 24 小時圓環上呈現全天行程與空檔時段。輕點任一時段即可跳轉至對應時間軸，隨時檢視或編輯行程。
- **語音建立提醒**
  輕點底部語音球，直接說出待辦事項與時間，即可自動整理日期、時段與重複規則，並同步寫入系統「提醒事項」。支援卡片堆疊與列表兩種檢視方式，方便勾選完成、稍後提醒或重新安排。

## 公開演算法

健康評分的計算邏輯完全對外公開。睡眠恢復與即時生理壓力評估的計算模型、目前參數、模擬結果與參考文獻皆完整收錄於專案中，於 App 內即可直接閱讀，並支援匯出 PDF 或 Markdown 文件。

- [睡眠與恢復演算法研究報告（簡體中文）](ios/Cadence/Resources/CadenceSleepAlgorithmReport.md)
- [即時生理壓力評估演算法研究報告（簡體中文）](ios/Cadence/Resources/CadenceStressAlgorithmReport.md)

歡迎針對生理學依據、訊號處理方式與工程邊界提出 Issue 或 Pull Request。

## 隱私權保護

個人健康與行程資料預設僅保留於你的裝置端。

- **裝置端本機處理**：Apple「健康」唯讀資料（體能訓練、睡眠階段、心率、心率變異性、血氧濃度、手腕溫度與呼吸速率）、系統「行事曆」、「提醒事項」與 App 偏好設定均在裝置端完成運算與儲存。無須註冊帳號，也不會將資料上傳至任何伺服器。
- **依需求請求權限**：僅在啟用相關功能時請求系統權限，所有授權與本機資料皆可隨時於設定中管理或清除。

## 跨平台計畫

<p align="center">
  <img src="assets/ecosystem.jpg" alt="Cadence 跨平台計畫" width="100%" />
</p>

| 平台 | 目前進度 | 說明 |
| --- | --- | --- |
| **iOS & watchOS** | 已發布 `v1.0.0` | SwiftUI 原生版本，詳見 [`ios/`](ios/) |
| **macOS** | 規劃中 | 桌面端行程管理與健康趨勢回顧 |
| **Windows** | 規劃中 | 桌面端行程與提醒用戶端 |
| **Android** | 規劃中 | 原生行動端與穿戴裝置健康資料支援 |
| **HarmonyOS** | 規劃中 | 面向 HarmonyOS 生態的原生用戶端 |
| **Web** | 規劃中 | 瀏覽器跨平台存取入口 |

## 建置與執行

專案完全採用 Apple 原生系統框架開發，無須第三方套件管理工具，取得原始碼後直接以 Xcode 開啟即可建置。

```bash
git clone https://github.com/melody240/Cadence.git
cd Cadence
open ios/Cadence.xcodeproj
```

1. 在 Xcode 中分別選取 `Cadence` 與 `CadenceWatch`，於 **Signing & Capabilities** 指定你的 Apple Developer Team（使用免費個人 Apple 帳號即可）。
2. 若個人帳號發生 Bundle ID 衝突，請將 `cn.cadence.reader` 與 Watch 端 `cn.cadence.reader.watchkitapp` 改為你的反向網域名稱。
3. 選擇實機或 iPhone 模擬器，按下 `Command + R` 即可執行。

命令列建置範例（無須簽署）：

```bash
xcodebuild -project ios/Cadence.xcodeproj \
  -scheme Cadence \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ios/build \
  CODE_SIGNING_ALLOWED=NO build
```

更多建置說明請參閱 [`ios/README.md`](ios/README.md)。

## 專案結構

```text
Cadence/
├── assets/                 品牌視覺、狀態夥伴與介面預覽圖
├── ios/                    iOS 17+ / watchOS 10+ 完整原生專案
│   ├── Cadence.xcodeproj/  獨立 Xcode 專案
│   ├── Cadence/            主程式原始碼、視覺資源與兩份公開演算法報告
│   ├── CadenceWatch/       Apple Watch 配套 App
│   ├── Config/             Info.plist、Entitlements 與建置設定
│   ├── Tests/              睡眠、壓力與行程解析管線驗證
│   └── Cadence续签.command  USB 實機重新簽署與覆蓋安裝腳本
├── README.md               English（預設）
├── README.zh-CN.md         简体中文
├── README.zh-TW.md         繁體中文
├── README.ja.md            日本語
├── README.ko.md            한국어
└── LICENSE                 MIT 授權條款
```

## 授權條款

本專案採用 [MIT License](LICENSE) 授權條款，歡迎自由使用、修改與散佈。如有任何建議或問題，歡迎於 [Issues](https://github.com/melody240/Cadence/issues) 回報交流。
