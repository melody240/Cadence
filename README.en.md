<div align="center">
  <img src="assets/icon.png" alt="Cadence" width="84" height="84" />
  <h1>Cadence</h1>
  <p><strong>Your body, your day, and your reading — held together in one quiet rhythm.</strong></p>
  <p>
    <a href="README.md">简体中文</a> ·
    <strong>English</strong> ·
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
  <img src="assets/banner.jpg" alt="Cadence Brand Banner" width="100%" />
</p>

## Why Cadence

Most phones end up crowded with apps that all compete for your attention — one for running, another for sleep and heart rate, a third to jot down a quick errand, and a stack of dictionaries whenever you hit a dense English sentence.

**Cadence** grew out of a simpler wish: bring the three things you check every day — **how your body is doing, what your day looks like, and what you are reading** — into one calm, unhurried space. No nagging streaks, no jargon walls, and no unnecessary noise.

We are open-sourcing **iOS & watchOS (`v1.0.0`)** first. Once this foundation is rock solid, we plan to bring the same quiet craft to **macOS, Windows, Android, HarmonyOS, and the Web**.

## Preview

<p align="center">
  <img src="assets/showcase-ios.jpg" alt="Cadence iOS Preview" width="100%" />
</p>

## What Cadence Does

### 1. Health — Listen to Your Body Beyond Raw Numbers

- **Running**: A monthly polar dot-matrix ring captures every run at a glance. Tap into any session for route maps, heart-rate and pace curves, cadence, stride length, ground contact time, vertical oscillation, and running power — synced directly from Apple Health with zero manual check-ins.
- **Sleep & Recovery**: Built around Apple Watch sleep stages and overnight vitals, Cadence tracks sleep quality, your rolling 7-day sleep bank, daily readiness, and a gentle bedtime window tailored to when you actually wake up.
- **Daily Stress & Watch Measurements**: Every score is compared strictly against *your own* 28-day baseline for the same time of day — never a generic threshold. Movement and post-workout recovery pause scoring automatically. When load stays high, take a few minutes of guided `4-1-4` breathing alongside the tactile 3D companion, or run a 3-minute quiet measurement right on Apple Watch.

<p align="center">
  <img src="assets/companions.png" alt="Five States of the Cadence Companion" width="100%" />
</p>
<p align="center"><sub>Left to right: Calm · Balanced · Elevated · Breathing · Waiting — shifting quietly with your physiology</sub></p>

### 2. Schedule & Reminders — Speak It Before You Forget

- **24-Hour Polar Schedule Ring**: Syncs directly with Apple Calendar so you can feel the density of your day in one glance and jump straight to any hour on the timeline.
- **Voice-First Reminders**: Tap the floating liquid-glass voice orb and speak naturally. Cadence parses times, dates, and recurrence rules into native Apple Reminders, with both stacked deck and expanded list views for quick completion or snoozing.

### 3. English Reading — Break Down Tough Sentences Without Context Switching

- **Syntax Reading**: Splits complex sentences into readable clauses, predicates, and non-finite structures. Tap any word for in-context definitions, or grab printed text offline via on-device Vision OCR.
- **Article Vocabulary & MaiMemo Sync**: Paste full passages to extract high-value words against your wordbook, with optional sync to MaiMemo along with original context sentences.
- **Exam Passage Search**: Bundles searchable CET-6 and Kaoyan (English I & II) passage indices with paragraph-level evidence highlighting.

## Open Algorithms, Zero Black Boxes

Health scores only earn trust when you can inspect how they work. Both the sleep recovery engine and the real-time physiological stress engine are fully documented — formulas, parameters, simulations, engineering boundaries, and literature citations — inside the repository and readable/exportable (PDF & Markdown) inside the app:

- [Sleep Quality, Sleep Bank & Recovery Algorithm Report (ZH)](ios/Cadence/Resources/CadenceSleepAlgorithmReport.md)
- [Real-Time Physiological Stress Assessment Report (ZH)](ios/Cadence/Resources/CadenceStressAlgorithmReport.md)

Corrections, physiology discussions, and pull requests are always welcome.

## Privacy by Default

Your health telemetry and personal schedule belong on your device — nowhere else.

- **Stays on your phone**: Read-only Apple Health metrics (running, sleep, heart rate, HRV, SpO2, wrist temperature, respiration), system calendars, reminders, drafts, and preferences are processed and stored locally. No accounts, no tracking, no background uploads.
- **Online only when you say so**: Language analysis and MaiMemo sync only run when explicitly enabled. You can point Cadence directly to your own API key and any OpenAI-compatible endpoint in Settings, or revoke access and wipe local data in one tap.

## Multi-Platform Roadmap

<p align="center">
  <img src="assets/ecosystem.jpg" alt="Cadence Cross-Platform Roadmap" width="100%" />
</p>

| Platform | Status | Notes |
| --- | --- | --- |
| **iOS & watchOS** | Released (`v1.0.0`) | Native SwiftUI, fully open-source in [`ios/`](ios/) |
| **macOS** | Planned | Quiet desktop workspace for reading, schedule & health review |
| **Windows** | Planned | Desktop schedule reminders & English reading studio |
| **Android** | Planned | Native mobile client with wearable health integration |
| **HarmonyOS** | Planned | Native client for the HarmonyOS ecosystem |
| **Web** | Planned | Lightweight browser entry for reading & cross-device access |

## Getting Started

The iOS & watchOS workspace uses only native Apple frameworks — no CocoaPods, Carthage, or third-party dependencies.

```bash
git clone https://github.com/melody240/Cadence.git
cd Cadence
open ios/Cadence.xcodeproj
```

1. Select both the `Cadence` and `CadenceWatch` targets and set your own Apple Developer Team under **Signing & Capabilities** (a free personal Apple ID works fine).
2. If your personal team reports a Bundle ID conflict, update `cn.cadence.reader` and `cn.cadence.reader.watchkitapp` to your own reverse-domain identifier.
3. Pick an iPhone or Simulator and press `Command + R`.

Command-line simulator build (no signing required):

```bash
xcodebuild -project ios/Cadence.xcodeproj \
  -scheme Cadence \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ios/build \
  CODE_SIGNING_ALLOWED=NO build
```

For USB re-signing with a 7-day free personal Apple ID, see [`ios/README.md`](ios/README.md).

## License & Acknowledgments

- Released under the [MIT License](LICENSE).
- Built-in offline dictionary glosses are derived from [ECDICT](ios/Cadence/Resources/ECDICT-LICENSE.txt) (MIT License).

---

If Cadence brings a little more calm to your day, consider giving it a Star — and feel free to share ideas, bug reports, or platform requests in [Issues](https://github.com/melody240/Cadence/issues).
