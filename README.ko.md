<div align="center">
  <img src="assets/icon.png" alt="Cadence" width="84" height="84" />
  <h1>Cadence</h1>
  <p><strong>몸의 상태를 살피고, 하루의 일정을 정돈합니다.</strong></p>
  <p>
    <a href="README.md">English</a> ·
    <a href="README.zh-CN.md">简体中文</a> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <a href="README.ja.md">日本語</a> ·
    <strong>한국어</strong>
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

## 개요

Cadence는 건강 기록과 일정 관리에 집중한 오픈소스 앱입니다. Apple 건강, 캘린더, 미리 알림과 직접 연동해 러닝, 수면 및 회복, 일일 스트레스, 오늘의 일정을 하나의 간결하고 정돈된 화면으로 보여줍니다.

먼저 네이티브 **iOS 및 watchOS(`v1.0.0`)** 버전을 공개합니다. 이후 **macOS, Windows, Android, HarmonyOS, Web** 클라이언트를 순차적으로 선보여 여러 기기에서 일관된 경험을 이어갈 예정입니다.

## 화면 미리보기

<p align="center">
  <img src="assets/showcase-ios.jpg" alt="Cadence iOS 화면 미리보기" width="100%" />
</p>

## 주요 기능

### 건강

- **러닝**
  월간 도트 링으로 한 달의 러닝 거리를 한눈에 보여줍니다. 날짜를 탭하면 경로, 페이스, 심박수 추이와 함께 케이던스, 보폭, 지면 접촉 시간, 수직 진폭, 러닝 파워를 확인할 수 있습니다. 운동 기록은 Apple 건강에서 자동으로 동기화됩니다.
- **수면 및 회복**
  Apple Watch의 수면 단계와 야간 활력 징후(혈중 산소, 손목 온도, 호흡수)를 바탕으로 수면의 질, 최근 7일 수면 밸런스, 오늘의 회복 지수, 무리 없는 취침 시간대를 계산합니다. 필요에 따라 취침과 기상 시각을 직접 조정할 수 있습니다.
- **일일 스트레스 및 Apple Watch 측정**
  일괄적인 기준 대신 지난 28일 같은 시간대의 개인 기준선과 비교해 생리적 부하를 산출합니다. 운동 중이거나 활동량이 높은 구간에서는 측정을 자동으로 일시 정지합니다. 3D 컴패니언과 함께하는 `4-1-4` 호흡 가이드를 제공하며, Apple Watch 앱에서는 백그라운드 모니터링과 3분 안정 시 측정을 지원합니다.

<p align="center">
  <img src="assets/companions.png" alt="Cadence 3D 컴패니언" width="100%" />
</p>
<p align="center"><sub>왼쪽부터: 편안함 · 일상 · 높음 · 호흡 연습 · 측정 대기</sub></p>

### 일정 및 미리 알림

- **24시간 일정 링**
  Apple 캘린더와 연동해 하루의 일정과 여유 시간대를 24시간 링 위에 한눈에 표시합니다. 원하는 시간을 탭하면 해당 타임라인으로 바로 이동해 일정을 확인하거나 편집할 수 있습니다.
- **음성 미리 알림**
  화면 아래 음성 오브를 탭해 자연스럽게 말하면 날짜, 시간, 반복 규칙을 자동으로 정리해 Apple 미리 알림에 저장합니다. 카드 스택 보기와 목록 펼치기를 오가며 완료, 다시 알림, 일정 변경을 간편하게 처리할 수 있습니다.

## 알고리즘 공개

건강 점수의 모든 계산 방식을 투명하게 공개합니다. 수면 회복과 실시간 생리 스트레스 평가의 수학적 모델, 주요 파라미터, 시뮬레이션 결과, 참고 문헌이 저장소에 모두 포함되어 있으며 앱 안에서도 직접 읽거나 PDF·Markdown 파일로 내보낼 수 있습니다.

- [수면 및 회복 알고리즘 연구 보고서(중국어 간체)](ios/Cadence/Resources/CadenceSleepAlgorithmReport.md)
- [실시간 생리 스트레스 평가 알고리즘 연구 보고서(중국어 간체)](ios/Cadence/Resources/CadenceStressAlgorithmReport.md)

생리학적 근거, 신호 처리, 예외 상황 처리에 관한 Issue와 Pull Request를 환영합니다.

## 개인정보 보호

건강 기록과 일정 데이터는 기본적으로 사용자의 기기 안에만 보관됩니다.

- **온디바이스 처리**: Apple 건강 읽기 전용 데이터(운동, 수면 단계, 심박수, 심박 변이도, 혈중 산소, 손목 온도, 호흡수), 캘린더, 미리 알림, 앱 설정은 모두 기기 내에서 계산하고 저장합니다. 별도의 계정이 없으며 외부 서버로 데이터를 전송하지 않습니다.
- **필요한 시점에만 권한 요청**: 해당 기능을 사용할 때만 시스템 권한을 요청하며, 모든 권한과 로컬 데이터는 설정에서 언제든 관리하거나 삭제할 수 있습니다.

## 멀티 플랫폼 로드맵

<p align="center">
  <img src="assets/ecosystem.jpg" alt="Cadence 멀티 플랫폼 로드맵" width="100%" />
</p>

| 플랫폼 | 상태 | 설명 |
| --- | --- | --- |
| **iOS & watchOS** | 출시됨 (`v1.0.0`) | SwiftUI 네이티브 클라이언트 ([`ios/`](ios/)) |
| **macOS** | 예정 | 데스크톱 일정 관리 및 건강 추세 확인 |
| **Windows** | 예정 | 데스크톱 일정 및 미리 알림 클라이언트 |
| **Android** | 예정 | 네이티브 모바일 클라이언트 및 웨어러블 건강 데이터 지원 |
| **HarmonyOS** | 예정 | HarmonyOS 생태계용 네이티브 클라이언트 |
| **Web** | 예정 | 브라우저 기반 크로스 플랫폼 클라이언트 |

## 빌드 및 실행

서드파티 패키지 매니저 없이 Apple 기본 프레임워크만으로 구성되어 있어, 저장소를 복제한 뒤 Xcode에서 바로 빌드할 수 있습니다.

```bash
git clone https://github.com/melody240/Cadence.git
cd Cadence
open ios/Cadence.xcodeproj
```

1. Xcode에서 `Cadence`와 `CadenceWatch` 타깃을 각각 선택하고 **Signing & Capabilities**에서 본인의 Apple Developer Team을 지정합니다(무료 개인 Apple 계정 사용 가능).
2. 개인 계정에서 Bundle ID 충돌이 발생하면 `cn.cadence.reader`와 워치용 `cn.cadence.reader.watchkitapp`을 본인의 역도메인 식별자로 변경합니다.
3. iPhone 또는 시뮬레이터를 선택하고 `Command + R`로 실행합니다.

명령줄 시뮬레이터 빌드(서명 불필요):

```bash
xcodebuild -project ios/Cadence.xcodeproj \
  -scheme Cadence \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ios/build \
  CODE_SIGNING_ALLOWED=NO build
```

자세한 빌드 안내는 [`ios/README.md`](ios/README.md)를 참고해 주세요.

## 프로젝트 구조

```text
Cadence/
├── assets/                 브랜드 비주얼, 컴패니언, 화면 미리보기
├── ios/                    iOS 17+ / watchOS 10+ 네이티브 프로젝트 전체
│   ├── Cadence.xcodeproj/  독립 실행 가능한 Xcode 프로젝트
│   ├── Cadence/            앱 소스 코드, 에셋, 공개 알고리즘 보고서
│   ├── CadenceWatch/       Apple Watch 동반 앱
│   ├── Config/             Info.plist, Entitlements, 빌드 설정
│   ├── Tests/              수면·스트레스·일정 파이프라인 검증 테스트
│   └── Cadence续签.command  USB 실기기 재서명 및 설치 스크립트
├── README.md               English (기본)
├── README.zh-CN.md         简体中文
├── README.zh-TW.md         繁體中文
├── README.ja.md            日本語
├── README.ko.md            한국어
└── LICENSE                 MIT 라이선스
```

## 라이선스

본 프로젝트는 [MIT License](LICENSE)로 배포됩니다. 버그 제보나 기능 제안은 [Issues](https://github.com/melody240/Cadence/issues)에 남겨 주세요.
