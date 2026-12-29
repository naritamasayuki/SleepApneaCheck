# App Store 提出ガイド & メタデータ

## 1. 提出前チェックリスト（実装・設定済み項目）
- [x] **アプリアイコン**: `1024x1024` 不透明PNG（`AppIcon.png`）を `Assets.xcassets/AppIcon.appiconset` に配置済み
- [x] **Privacy Manifest**: `SleepApneaCheck/Resources/PrivacyInfo.xcprivacy` を組み込み済み（アプリ本体は `UserDefaults`: `CA92.1` を宣言し、広告関連は GoogleMobileAds / UserMessagingPlatform 同梱の公式 PrivacyInfo.xcprivacy に委譲）
- [x] **輸出コンプライアンス**: `Info.plist` に `ITSAppUsesNonExemptEncryption = false` を設定済み
- [x] **バックグラウンド録音**: `Info.plist` に `UIBackgroundModes: audio` および 4言語の `NSMicrophoneUsageDescription` を設定済み
- [x] **医療免責事項**: 簡易判定結果内・詳細問診・録音画面・設定画面に医療機器ではない旨の免責表示を実装済み
- [x] **マネタイズ設計（基本機能無料＋任意の上位プラン）**: 簡易判定・詳細問診・睡眠録音解析・履歴・基本の医師向けPDFを無料で提供。Google AdMob バナー広告（UMP/ATT対応）、Amazon アソシエイト（PR表記あり・米国タグ未設定時は非表示）、および任意の上位プラン「睡眠ケア Plus」（StoreKit 2：年額／月額／買い切り・広告非表示・対策効果の全件比較）を実装

---

## 2. 提出前に開発者側で行う作業（App Store Connect / Xcode）
1. **Bundle Identifier & Team 設定**:
   - Xcode > Signing & Capabilities で Apple Developer Team（`4KR684T6KV`）を選択し、`com.naritamasayuki.sleepapneacheck` をプロビジョニングする。
2. **プライバシーポリシー公開 URL の設定**:
   - App Store Connect の「アプリのプライバシー」に公開URL（`https://naritamasayuki.github.io/SleepApneaCheck/privacy-policy.html`）を設定する。
3. **Archive & Upload**:
   - `xcodebuild archive` および `xcodebuild -exportArchive`（または Xcode `Product > Archive`）で App Store Connect へアップロードする。

---

## 3. App Store Connect 入力用メタデータ案

### アプリ名
- **日本語**: 睡眠時無呼吸チェック - いびき録音とSAS問診
- **英語**: SleepApnea Check: Snore & Risk

### サブタイトル（30文字以内）
- **日本語**: いびき・眠気をセルフチェック／医師用PDF
- **英語**: Quick Risk Check & Sleep Audio

### キーワード
- **日本語**: `SAS,いびき録音,いびきアプリ,睡眠記録,眠気,日中の眠気,寝不足,セルフチェック,睡眠リスク,血中酸素,SpO2,ヘルスケア,睡眠外来,受診,口呼吸,寝息`
- **英語**: `sleep apnea,snoring,sleep risk,sleepiness,breathing,self check,sleep tracker,daytime`

### 概要（Description / 日本語）
```text
① 朝、昨夜のいびきハイライトをすぐ聴き返せる
② 前回比や対策タグごとの傾向変化がひと目で分かる
③ 医師にそのまま渡せる PDF レポートを作成できる（録音は端末の中だけで処理・外部送信なし）

「いびきがうるさいと言われた」「日中に強い眠気がある」「寝ている間に息が止まっているかも」——
そんな不安を、セルフチェックと睡眠録音で手軽に振り返れるアプリです。

■ 主な機能
1. 睡眠録音＆朝のハイライト解析
枕元に置いて録音するだけで、いびき区間や10秒以上の無音（無呼吸候補）区間を端末内で自動解析。実時刻付きタイムライン、昨夜のハイライト TOP3 のワンタップ再生、前回スコアとの比較、起床時の熟睡感・メモ記録に対応しています。寝る前の「置き場所テスト（10秒）」や自動停止タイマー、録音中のナイトモードも備えています。

2. 対策タグの効果比較＆履歴・推移グラフ
横向き枕・鼻腔テープ・飲酒などのタグと組み合わせて、いびきスコアの推移や対策ごとの平均変化を確認できます（比較は各3晩以上のデータで自動表示）。Apple ヘルスケア（HealthKit）の睡眠時間・血中酸素（SpO2）も端末内にまとめて表示できます。

3. 30秒 簡易判定 & 詳細セルフチェック（各8項目）
日常の眠気度合いや睡眠リスクの目安を手軽に確認。BMI自動計算や、受診時に役立つ PDF レポート・画像カードの共有に対応しています。

■ 無料機能と任意の上位プラン（睡眠ケア Plus）
・簡易判定、詳細セルフチェック、睡眠録音解析、履歴、基本の医師向けPDF出力は無料でご利用いただけます。
・任意の「睡眠ケア Plus」（月額／年額／買い切り）で、バナー・全画面広告の非表示および対策比較の全件表示が解放されます。

■ 医療免責事項
本アプリはセルフチェック用の補助ツールであり、医療機器ではありません。医学的診断を行うものではないため、気になる結果や自覚症状が続く場合は、睡眠外来・呼吸器内科・耳鼻咽喉科などの専門医を受診してください。

■ 利用規約（EULA）・プライバシーポリシー
・利用規約（Apple 標準 EULA）: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
・プライバシーポリシー: https://naritamasayuki.github.io/SleepApneaCheck/privacy-policy.html
```

> **注意（自動更新サブスクリプション審査要件）**: App Store Connect 上の **すべてのローカライズ言語** の「概要（Description）」末尾に、上記 Apple 標準利用規約（EULA）URL を必ず記載すること。

### App Review 審査メモ（App Review Notes / 英語推奨）
```text
Thank you for reviewing SleepApnea Check.

1. Medical Disclaimer:
This app is strictly a self-check screening & sleep sound logging tool, NOT a medical device. Clear medical disclaimers are displayed on the screening screen, inside the quick-check result card, on the sleep monitor screen, and in Settings.

2. Testing Audio Analysis without Overnight Recording:
In the "Monitor" tab, reviewers can tap "Run Sample Audio Simulation" to immediately verify the snoring and breathing-pause detection algorithm and timeline chart using a synthesized 60-second sleep waveform.

3. Microphone Permission:
Requested only when the user taps "Start Sleep Recording" in the Monitor tab, solely for local on-device sleep sound analysis. No audio is uploaded to external servers.

4. Monetization (Free Core + Optional "Sleep Care Plus"):
Core screening, sleep audio logging, history, and the basic doctor PDF report are free. Optional "Sleep Care Plus" (auto-renewable subscriptions / lifetime via StoreKit 2) removes banner ads and unlocks full multi-tag remedy comparison. AdMob banner ads (with UMP & ATT) and Amazon Associate links clearly labeled as "PR" (JP locale only) are used for free users.
```
