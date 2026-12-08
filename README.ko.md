<div align="center">
  <img src="assets/icon.png" alt="Cadence" width="84" height="84" />
  <h1>Cadence</h1>
  <p><strong>몸의 리듬, 하루의 일정, 영어 읽기를 하나의 고요한 흐름 안에 담았습니다.</strong></p>
  <p>
    <a href="README.md">简体中文</a> ·
    <a href="README.en.md">English</a> ·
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
  <img src="assets/banner.jpg" alt="Cadence 브랜드 배너" width="100%" />
</p>

## Cadence를 만든 이유

달리기 기록 앱, 수면과 심박을 보는 앱, 떠오른 할 일을 적는 미리 알림, 영어 문장을 읽을 때 켜는 사전까지—앱이 늘어날수록 하루는 오히려 산만해집니다.

**Cadence**는 매일 가장 자주 마주하는 세 가지—**몸의 상태 살피기, 일정 정리하기, 영어 문장 차분히 읽기**—를 한곳에 조용히 모으고 싶다는 마음에서 시작했습니다. 재촉하는 알림이나 어려운 전문 용어 대신, 내 페이스를 지키는 데 꼭 필요한 것만 담았습니다.

먼저 네이티브 **iOS 및 watchOS(`v1.0.0`)** 버전을 오픈소스로 공개합니다. 첫 기반을 단단히 다진 뒤 **macOS, Windows, Android, HarmonyOS, Web**까지 차근차근 넓혀 나갈 예정입니다.

## 화면 미리보기

<p align="center">
  <img src="assets/showcase-ios.jpg" alt="Cadence iOS 미리보기" width="100%" />
</p>

## 주요 기능

### 1. 건강 — 숫자 너머 몸의 리듬을 읽다

- **러닝**: 월간 원형 도트 링으로 한 달의 걸음을 한눈에 살피고, 페이스·심박·경로부터 케이던스, 보폭, 지면 접촉 시간, 수직 진폭, 러닝 파워까지 Apple 건강에서 자동으로 읽어옵니다.
- **수면 및 회복**: Apple Watch 수면 단계와 야간 생체 지표를 바탕으로 수면의 질, 최근 7일 수면 은행(수면 부채), 오늘의 회복 에너지, 평소 기상 습관에 맞춘 무리 없는 취침 시간대를 제안합니다.
- **스트레스와 Watch 측정**: 획일적인 기준 대신 지난 28일 같은 시간대의 ‘평소 나 자신’과만 비교합니다. 운동 중이거나 회복 직후에는 자동으로 측정을 멈추고, 긴장이 이어질 때는 3D 컴패니언과 `4-1-4` 느린 호흡을 하거나 Apple Watch에서 3분 안정 측정을 진행할 수 있습니다.

<p align="center">
  <img src="assets/companions.png" alt="Cadence 컴패니언 5가지 상태" width="100%" />
</p>
<p align="center"><sub>왼쪽부터: 편안함 · 일상 · 높음 · 느린 호흡 · 측정 대기</sub></p>

### 2. 일정과 미리 알림 — 생각나면 바로 말로 남기기

- **24시간 극좌표 일정 링**: 기본 캘린더와 동기화해 오늘 어느 시간대가 붐비고 어디에 여유가 있는지 한눈에 보여줍니다.
- **음성 미리 알림**: 화면 아래 유리 구슬을 탭하고 평소처럼 말하면 날짜·시간·반복 규칙을 자동으로 정리해 Apple 미리 알림에 저장합니다.

### 3. 영어 정독 — 구문 분해, 단어 추출, 기출 검색을 한 번에

- **문장 구문 정독**: 긴 영어 문장을 의미 단위와 동사 구조로 나눠 읽고, 단어를 탭해 문맥 속 뜻을 바로 확인합니다. 기기 내 Vision OCR로 인쇄된 문장을 오프라인 추출할 수도 있습니다.
- **지문 어휘 추출 & MaiMemo 연동**: 영어 지문에서 핵심 단어를 골라내고, MaiMemo 계정을 연결하면 원문 예문과 함께 학습 계획에 동기화할 수 있습니다.
- **기출 지문 검색**: CET-6 및 대학원 입시 영어(영어 I·II) 색인을 내장해 연도·유형·키워드로 빠르게 찾고 근거 문단으로 바로 이동합니다.

## 알고리즘을 숨기지 않았습니다

수면 회복과 실시간 생리 스트레스 점수가 어떤 수식과 경계 조건으로 계산되는지 투명하게 확인할 수 있도록, 두 편의 전체 연구 보고서와 참고 문헌을 저장소에 그대로 공개했습니다. 앱 내부에서도 바로 읽고 PDF / Markdown으로 내보낼 수 있습니다.

- [수면의 질·수면 은행·회복 평가 연구 보고서 (중국어)](ios/Cadence/Resources/CadenceSleepAlgorithmReport.md)
- [실시간 생리 스트레스 평가 알고리즘 구현 및 연구 보고서 (중국어)](ios/Cadence/Resources/CadenceStressAlgorithmReport.md)

## 개인정보는 기기 안에만

- **기기 내부 처리**: Apple 건강 읽기 전용 데이터, 캘린더, 미리 알림, 로컬 메모와 설정은 모두 기기 안에서만 계산·보관됩니다. 별도 계정도, 외부 업로드도 없습니다.
- **선택적 온라인 연결**: 온라인 문장 분석과 MaiMemo 연동은 설정에서 직접 켠 경우에만 동작합니다. 본인 API Key와 OpenAI 호환 엔드포인트를 직접 연결해 사용할 수 있으며, 언제든 권한을 철회하거나 로컬 데이터를 지울 수 있습니다.

## 크로스 플랫폼 로드맵

<p align="center">
  <img src="assets/ecosystem.jpg" alt="Cadence 크로스 플랫폼 로드맵" width="100%" />
</p>

| 플랫폼 | 상태 | 설명 |
| --- | --- | --- |
| **iOS & watchOS** | 출시됨 (`v1.0.0`) | 순수 SwiftUI 네이티브 구현 ([`ios/`](ios/)) |
| **macOS** | 예정 | 데스크톱 독서·일정·건강 회고 공간 |
| **Windows** | 예정 | 데스크톱 미리 알림 및 영어 정독 워크스페이스 |
| **Android** | 예정 | 네이티브 클라이언트 및 웨어러블 건강 데이터 연동 |
| **HarmonyOS** | 예정 | 하모니OS 생태계 네이티브 지원 |
| **Web** | 예정 | 브라우저에서 바로 여는 경량 정독 및 크로스 디바이스 진입점 |

## 로컬에서 실행하기

서드파티 패키지 매니저 없이 Apple 기본 프레임워크만으로 구성되어 Xcode에서 바로 빌드할 수 있습니다.

```bash
git clone https://github.com/melody240/Cadence.git
cd Cadence
open ios/Cadence.xcodeproj
```

1. `Cadence`와 `CadenceWatch` 타깃의 **Signing & Capabilities**에서 본인 Apple Developer Team을 선택합니다(무료 개인 Apple ID 사용 가능).
2. Bundle ID가 충돌하면 `cn.cadence.reader`와 `cn.cadence.reader.watchkitapp`을 본인 도메인 형식으로 변경합니다.
3. iPhone 또는 시뮬레이터를 선택하고 `Command + R`로 실행합니다.

자세한 빌드 안내는 [`ios/README.md`](ios/README.md)를 참고해 주세요.

## 라이선스

[MIT License](LICENSE)로 배포됩니다. 내장 오프라인 사전 데이터는 [ECDICT](ios/Cadence/Resources/ECDICT-LICENSE.txt)(MIT License)를 기반으로 합니다.
