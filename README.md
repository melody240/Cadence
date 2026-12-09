<div align="center">
  <img src="assets/icon.png" alt="Cadence" width="84" height="84" />
  <h1>Cadence</h1>
  <p><strong>Stay attuned to your body and your day.</strong></p>
  <p>
    <strong>English</strong> ·
    <a href="README.zh-CN.md">简体中文</a> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <a href="README.ja.md">日本語</a> ·
    <a href="README.ko.md">한국어</a>
  </p>
  <p>
    <a href="https://github.com/melody240/Cadence/releases/latest"><img src="https://img.shields.io/badge/Release-v1.0.1-4A42F5?style=flat-square" alt="Release v1.0.1" /></a>
    <img src="https://img.shields.io/badge/Platform-iOS%2017%2B%20%7C%20watchOS%2010%2B-181C24?style=flat-square" alt="iOS 17+ | watchOS 10+" />
    <img src="https://img.shields.io/badge/Built%20with-SwiftUI-10B981?style=flat-square" alt="SwiftUI" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-64748B?style=flat-square" alt="MIT License" /></a>
  </p>
</div>

<p align="center">
  <img src="assets/banner.jpg" alt="Cadence" width="100%" />
</p>

## Overview

Cadence is an open-source app for health tracking and daily scheduling. By integrating directly with Apple Health, Calendar, and Reminders, it brings running metrics, sleep recovery, physiological stress, and your schedule into one clear, focused interface.

The native **iOS and watchOS (`v1.0.1`)** release is open-source today. Dedicated **macOS, Windows, Android, HarmonyOS, and Web** clients are planned to bring the same experience across every device you use.

## Preview

<p align="center">
  <img src="assets/showcase-ios.jpg" alt="Cadence iOS Preview" width="100%" />
</p>

## Features

### Health

- **Running**
  A monthly dot-matrix ring shows your running volume at a glance. Tap any day to inspect routes, pace and heart-rate curves, cadence, stride length, ground contact time, vertical oscillation, and running power. Workouts sync automatically from Apple Health.
- **Sleep & Recovery**
  Combining Apple Watch sleep stages with overnight vitals (blood oxygen, wrist temperature, and respiratory rate), Cadence calculates sleep quality, a rolling 7-day sleep bank, daily readiness, and a gentle bedtime window. Individual nights can also be trimmed or excluded from your personal baseline.
- **Daily Stress & Apple Watch Measurements**
  Physiological load is evaluated strictly against your own 28-day baseline for the same time of day rather than a one-size-fits-all threshold. Scoring pauses automatically during workouts and active movement. Guided `4-1-4` breathing with a 3D companion helps you unwind, while the companion Apple Watch app supports background monitoring and 3-minute resting measurements.

<p align="center">
  <img src="assets/companions.png" alt="Cadence 3D Companion States" width="100%" />
</p>
<p align="center"><sub>Left to right: Calm · Balanced · Elevated · Breathing · Waiting</sub></p>

### Schedule & Reminders

- **24-Hour Schedule Ring**
  Syncs directly with Apple Calendar to show busy hours and open time around a 24-hour ring. Tap any hour to jump straight to that slot on the timeline to review or edit events.
- **Voice Reminders**
  Tap the floating voice orb and speak naturally. Cadence extracts dates, times, and recurrence rules and saves them straight to Apple Reminders. Switch seamlessly between stacked cards and an expanded list to complete, snooze, or reschedule tasks.

## Open Algorithms

Every scoring calculation is fully documented and open to review. The models, parameters, simulations, and citations behind both Sleep Recovery and Real-Time Physiological Stress are included in this repository, and can also be read or exported as PDF and Markdown directly inside the app.

- [Sleep & Recovery Algorithm Report (Simplified Chinese)](ios/Cadence/Resources/CadenceSleepAlgorithmReport.md)
- [Real-Time Physiological Stress Assessment Report (Simplified Chinese)](ios/Cadence/Resources/CadenceStressAlgorithmReport.md)

Issues and pull requests on physiology, signal processing, or edge-case behavior are always welcome.

## Privacy

Your health and schedule data stays on your device by default.

- **On-device processing**: Read-only Apple Health data (workouts, sleep stages, heart rate, HRV, blood oxygen, wrist temperature, and respiratory rate), Calendar events, Reminders, and preferences are computed and stored locally. There are no user accounts and no background uploads.
- **Permissions only when needed**: System permissions are requested only when you enable the corresponding feature, and all permissions or local records can be managed or cleared at any time in Settings.

## Platform Roadmap

<p align="center">
  <img src="assets/ecosystem.jpg" alt="Cadence Platform Roadmap" width="100%" />
</p>

| Platform | Status | Notes |
| --- | --- | --- |
| **iOS & watchOS** | Released (`v1.0.1`) | Native SwiftUI client, available in [`ios/`](ios/) |
| **macOS** | Planned | Desktop scheduling and health trends overview |
| **Windows** | Planned | Desktop calendar and reminders client |
| **Android** | Planned | Native mobile client with wearable health integration |
| **HarmonyOS** | Planned | Native client for the HarmonyOS ecosystem |
| **Web** | Planned | Cross-platform browser client |

## Build & Run

Cadence is built exclusively with native Apple frameworks and requires no third-party package managers. Clone the repository and open it directly in Xcode.

```bash
git clone https://github.com/melody240/Cadence.git
cd Cadence
open ios/Cadence.xcodeproj
```

1. Select both the `Cadence` and `CadenceWatch` targets and assign your Apple Developer Team under **Signing & Capabilities** (a free personal Apple Account is supported).
2. If your personal team reports a Bundle ID conflict, update `cn.cadence.reader` and `cn.cadence.reader.watchkitapp` to your own reverse-domain identifier.
3. Choose an iPhone or Simulator and press `Command + R`.

Command-line Simulator build (no signing required):

```bash
xcodebuild -project ios/Cadence.xcodeproj \
  -scheme Cadence \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ios/build \
  CODE_SIGNING_ALLOWED=NO build
```

For additional iOS build details and the 7-day USB re-signing helper, see [`ios/README.md`](ios/README.md).

## Project Structure

```text
Cadence/
├── assets/                 Brand visuals, 3D companion lineup, and previews
├── ios/                    Complete iOS 17+ / watchOS 10+ native workspace
│   ├── Cadence.xcodeproj/  Self-contained Xcode project
│   ├── Cadence/            App source, visual assets, and open algorithm reports
│   ├── CadenceWatch/       Companion Apple Watch app
│   ├── Config/             Info.plist, entitlements, and build configuration
│   ├── Tests/              Sleep, stress, and schedule pipeline checks
│   └── Cadence续签.command  USB re-signing and device install helper
├── README.md               English (Default)
├── README.zh-CN.md         简体中文
├── README.zh-TW.md         繁體中文
├── README.ja.md            日本語
├── README.ko.md            한국어
└── LICENSE                 MIT License
```

## License

Released under the [MIT License](LICENSE). Contributions, bug reports, and feature discussions are welcome in [Issues](https://github.com/melody240/Cadence/issues).
