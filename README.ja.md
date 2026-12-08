<div align="center">
  <img src="assets/icon.png" alt="Cadence" width="84" height="84" />
  <h1>Cadence</h1>
  <p><strong>からだの状態を知り、一日の予定を整える。</strong></p>
  <p>
    <a href="README.md">English</a> ·
    <a href="README.zh-CN.md">简体中文</a> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <strong>日本語</strong> ·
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

## 概要

Cadence は、ヘルスケアの記録と日々のスケジュール管理に特化したオープンソースアプリです。Apple の「ヘルスケア」「カレンダー」「リマインダー」と直接連携し、ランニング、睡眠と回復、日々のストレス、予定をひとつの見やすく落ち着いた画面にまとめます。

まずはネイティブ実装の **iOS / watchOS（`v1.0.0`）** を公開しました。今後、**macOS、Windows、Android、HarmonyOS、Web** へと順次展開していく予定です。

## 画面プレビュー

<p align="center">
  <img src="assets/showcase-ios.jpg" alt="Cadence iOS 画面プレビュー" width="100%" />
</p>

## 主な機能

### ヘルスケア

- **ランニング**
  1 か月の走行距離を月間のドットリングで一覧表示します。日付をタップするとルート、ペース、心拍数の推移に加え、ピッチ、ストライドの長さ、接地時間、上下動、ランニングパワーを確認できます。ワークアウトは「ヘルスケア」から自動で同期されます。
- **睡眠と回復**
  Apple Watch の睡眠ステージと夜間のバイタル（血中酸素ウェルネス、手首皮膚温、呼吸数）をもとに、睡眠の質、直近 7 日間の睡眠バンク、その日の回復度、無理のない就寝時刻の目安を算出します。必要に応じて就寝・起床時刻の微調整も行えます。
- **ストレスと Apple Watch 計測**
  一律の基準ではなく、過去 28 日間の同じ時間帯におけるご自身のベースラインと比較して生理的な負荷を評価します。ワークアウトや活発な活動中は自動で評価を一時停止します。3D コンパニオンと行う `4-1-4` の呼吸ガイドに加え、Apple Watch 側ではバックグラウンド計測と 3 分間の安静時計測に対応しています。

<p align="center">
  <img src="assets/companions.png" alt="Cadence 3D コンパニオン" width="100%" />
</p>
<p align="center"><sub>左から：リラックス · 通常 · やや高め · 呼吸ガイド · 計測待ち</sub></p>

### スケジュールとリマインダー

- **24 時間スケジュールリング**
  Apple の「カレンダー」と同期し、1 日の予定と空き時間を 24 時間のリング上に表示します。時間帯をタップすると該当するタイムラインへ直接移動し、予定の確認や編集が行えます。
- **音声リマインダー**
  画面下の音声オーブをタップして普段通りに話すだけで、日時や繰り返し条件を自動で整理し、Apple の「リマインダー」に保存します。カード表示とリスト表示を切り替え、完了やスヌーズ、予定の変更もスムーズに行えます。

## アルゴリズムの公開

スコアの算出ロジックはすべて公開しています。睡眠回復モデルおよびリアルタイム生理ストレス評価モデルの数式、パラメータ、シミュレーション結果、参考文献をリポジトリ内に収録しており、アプリ内からの閲覧や PDF・Markdown での書き出しにも対応しています。

- [睡眠と回復アルゴリズム研究レポート（簡体字中国語）](ios/Cadence/Resources/CadenceSleepAlgorithmReport.md)
- [リアルタイム生理ストレス評価アルゴリズム研究レポート（簡体字中国語）](ios/Cadence/Resources/CadenceStressAlgorithmReport.md)

生理学的根拠や信号処理、エッジケースに関する Issue や Pull Request を歓迎します。

## プライバシー

健康データと予定は、標準でお使いのデバイス上にとどまります。

- **オンデバイス処理**：「ヘルスケア」の読み取り専用データ（ワークアウト、睡眠ステージ、心拍数、心拍変動、血中酸素、手首皮膚温、呼吸数）、カレンダー、リマインダー、アプリ設定はすべてデバイス上で処理・保存されます。アカウント登録は不要で、外部サーバーへの送信も行いません。
- **必要な時だけのアクセス許可**：各機能を利用するタイミングでシステム権限を確認します。アクセス権とローカルデータは、設定画面からいつでも管理・消去できます。

## マルチプラットフォーム計画

<p align="center">
  <img src="assets/ecosystem.jpg" alt="Cadence マルチプラットフォーム計画" width="100%" />
</p>

| プラットフォーム | 状況 | 備考 |
| --- | --- | --- |
| **iOS & watchOS** | 公開済み (`v1.0.0`) | SwiftUI ネイティブ実装（[`ios/`](ios/)） |
| **macOS** | 計画中 | デスクトップでのスケジュール管理と健康トレンドの確認 |
| **Windows** | 計画中 | デスクトップ向け予定・リマインダークライアント |
| **Android** | 計画中 | ネイティブクライアントとウェアラブル健康データ連携 |
| **HarmonyOS** | 計画中 | HarmonyOS 向けネイティブクライアント |
| **Web** | 計画中 | ブラウザ向けクロスプラットフォームクライアント |

## ビルドと実行

Apple の標準フレームワークのみで構成されており、外部パッケージマネージャは不要です。リポジトリをクローンし、Xcode でそのまま開けます。

```bash
git clone https://github.com/melody240/Cadence.git
cd Cadence
open ios/Cadence.xcodeproj
```

1. Xcode で `Cadence` と `CadenceWatch` の各ターゲットを選択し、**Signing & Capabilities** でご自身の Apple Developer Team を設定します（無料の個人 Apple Account でも利用できます）。
2. Bundle ID が重複する場合は、`cn.cadence.reader` および `cn.cadence.reader.watchkitapp` を任意の識別子に変更してください。
3. 実機または iPhone シミュレータを選び、`Command + R` で実行します。

コマンドラインでのシミュレータビルド（署名不要）：

```bash
xcodebuild -project ios/Cadence.xcodeproj \
  -scheme Cadence \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ios/build \
  CODE_SIGNING_ALLOWED=NO build
```

ビルドの詳細については [`ios/README.md`](ios/README.md) を参照してください。

## ディレクトリ構成

```text
Cadence/
├── assets/                 ブランドビジュアル・コンパニオン・画面プレビュー
├── ios/                    iOS 17+ / watchOS 10+ ネイティブプロジェクト一式
│   ├── Cadence.xcodeproj/  自己完結型 Xcode プロジェクト
│   ├── Cadence/            アプリソースコード・アセット・公開アルゴリズムレポート
│   ├── CadenceWatch/       Apple Watch コンパニオンアプリ
│   ├── Config/             Info.plist・Entitlements・ビルド設定
│   ├── Tests/              睡眠・ストレス・スケジュール処理の検証テスト
│   └── Cadence续签.command  USB 実機向け再署名・インストールスクリプト
├── README.md               English（デフォルト）
├── README.zh-CN.md         简体中文
├── README.zh-TW.md         繁體中文
├── README.ja.md            日本語
├── README.ko.md            한국어
└── LICENSE                 MIT ライセンス
```

## ライセンス

本プロジェクトは [MIT License](LICENSE) のもとで公開されています。不具合の報告や改善のご提案は [Issues](https://github.com/melody240/Cadence/issues) までお寄せください。
