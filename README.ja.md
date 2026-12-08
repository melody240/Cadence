<div align="center">
  <img src="assets/icon.png" alt="Cadence" width="84" height="84" />
  <h1>Cadence</h1>
  <p><strong>からだ・時間・英語の読書を、ひとつの静かなリズムに。</strong></p>
  <p>
    <a href="README.md">简体中文</a> ·
    <a href="README.en.md">English</a> ·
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
  <img src="assets/banner.jpg" alt="Cadence ブランドビジュアル" width="100%" />
</p>

## Cadence について

ランニングの記録、昨夜の睡眠、ふと思い出した用事、そして読みかけの英語の長文。アプリが増えるほど、画面を行き来するだけで少し疲れてしまいます。

**Cadence** は、毎日向き合う「**健康・予定・英語精読**」の 3 つを、無理なく続けられる静かな空間にまとめたパーソナルアプリです。通知で急かしたり、難しい専門用語を並べ立てたりせず、自分のペースを取り戻すための道具を目指しています。

まずはネイティブ実装の **iOS / watchOS（`v1.0.0`）** をオープンソースとして公開します。これから **macOS・Windows・Android・HarmonyOS・Web** へと、少しずつ広げていく予定です。

## 画面プレビュー

<p align="center">
  <img src="assets/showcase-ios.jpg" alt="Cadence iOS プレビュー" width="100%" />
</p>

## 主な機能

### 1. 健康 — 数字の奥にある、からだの声に耳をすます

- **ランニング**：月間の極座標ドットリングで走った日を一目で把握。ペース・心拍曲線・ルートに加え、ピッチ・ストライド・接地時間・上下動・ランニングパワーまで Apple ヘルスケアから自動で取り込みます。
- **睡眠と回復**：Apple Watch の睡眠ステージと夜間バイタルをもとに、睡眠の質・直近 7 日間の睡眠負債（スリープバンク）・今日の回復度、そして無理のない今夜の就寝目安を算出します。
- **ストレスと Watch 計測**：一律の基準ではなく、過去 28 日間の同じ時間帯における「いつもの自分」と比較します。運動中や回復直後は自動で計測を一時停止。負荷が続くときは、3D コンパニオンと一緒に `4-1-4` のゆっくりした呼吸を整えたり、Apple Watch で 3 分間の安静計測ができます。

<p align="center">
  <img src="assets/companions.png" alt="Cadence コンパニオンの 5 つの表情" width="100%" />
</p>
<p align="center"><sub>左から：リラックス · ふだん通り · やや高め · 呼吸ガイド · 待機中</sub></p>

### 2. 予定とリマインダー — 思いついた瞬間に、声で残す

- **24 時間ポーラーリング**：標準カレンダーと同期し、1 日の予定の詰まり具合と余白をひと目で確認できます。
- **音声リマインダー**：画面下のガラス球をタップして普段通り話すだけで、日時や繰り返しを自動整理し、標準リマインダーへ保存します。

### 3. 英語精読 — 構文分解・語彙抽出・過去問検索をひとつに

- **長文の構文解析**：英語の複雑な文を意味のかたまりと述語構造に分け、文脈の中で単語を引けます。オフラインの Vision OCR による画像文字認識にも対応。
- **語彙抽出と単語帳連携**：英文全体から重要な未知語を抜き出し、MaiMemo アカウントと連携すれば例文ごと学習計画へ追加できます。
- **試験問題アーカイブ**：CET-6・大学院入試英語（英語一・英語二）の検索インデックスを内蔵し、根拠段落へのジャンプとハイライトに対応しています。

## アルゴリズムをすべて公開しています

健康スコアの仕組みをブラックボックスにしたくないため、睡眠回復モデルと生理ストレス評価モデルの数式・パラメータ・シミュレーション・参考文献をそのままリポジトリに収録しました。アプリ内からも閲覧および PDF / Markdown 出力が可能です。

- [睡眠品質・スリープバンク・回復評価レポート（中国語）](ios/Cadence/Resources/CadenceSleepAlgorithmReport.md)
- [リアルタイム生理ストレス評価アルゴリズム研究レポート（中国語）](ios/Cadence/Resources/CadenceStressAlgorithmReport.md)

## プライバシーへの姿勢

- **端末内に完結**：Apple ヘルスケアの読み取りデータ、カレンダー、リマインダー、下書きや設定はすべてお使いの端末内のみで処理・保存されます。アカウント登録も外部送信もありません。
- **オンライン機能は任意**：文章解析や単語帳連携は設定で有効にした場合のみ通信します。ご自身の API Key と OpenAI 互換エンドポイントへ直接接続することも可能です。

## マルチプラットフォーム計画

<p align="center">
  <img src="assets/ecosystem.jpg" alt="Cadence マルチプラットフォーム構想" width="100%" />
</p>

| プラットフォーム | 状況 | メモ |
| --- | --- | --- |
| **iOS & watchOS** | 公開済み (`v1.0.0`) | SwiftUI ネイティブ実装（[`ios/`](ios/)） |
| **macOS** | 計画中 | デスクトップでの読書・予定・健康レビュー |
| **Windows** | 計画中 | 予定管理と英語精読ワークスペース |
| **Android** | 計画中 | ネイティブ実装とウェアラブル連携 |
| **HarmonyOS** | 計画中 | HarmonyOS 向けネイティブ対応 |
| **Web** | 計画中 | ブラウザからすぐ開ける軽量クライアント |

## ビルド方法

外部パッケージマネージャは不要です。Xcode だけでそのままビルドできます。

```bash
git clone https://github.com/melody240/Cadence.git
cd Cadence
open ios/Cadence.xcodeproj
```

1. `Cadence` と `CadenceWatch` の **Signing & Capabilities** でご自身の Apple Developer Team を設定します（無料の個人 Apple ID でも構いません）。
2. Bundle ID が重複する場合は、`cn.cadence.reader` と `cn.cadence.reader.watchkitapp` を任意の識別子へ変更してください。
3. 実機またはシミュレータを選んで `Command + R` で起動します。

詳しいビルド手順は [`ios/README.md`](ios/README.md) をご覧ください。

## ライセンス

[MIT License](LICENSE) のもとで公開しています。内蔵オフライン辞書は [ECDICT](ios/Cadence/Resources/ECDICT-LICENSE.txt)（MIT License）をベースにしています。
