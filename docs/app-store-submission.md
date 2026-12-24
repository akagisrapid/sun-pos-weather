# App Store 提出メモ

審査提出時に App Store Connect の画面で答える内容の下書き。コードの状態から導いたもので、
実装を変えたらここも直す。作成日 2026-09-18。

## App Privacy（栄養ラベル）の回答

App Store Connect の「App Privacy」→「Data Types」で答える内容。

### 位置情報（Location → Precise Location）: **収集する**

「収集」は App Store Connect の定義では「端末外へ送信すること」を指す。座標を WeatherKit と
Open Topo Data（予報の提供元を気象庁にしたときは国土地理院にも）へ送っているので、送っていないとは答えられない。

| 質問 | 回答 | 根拠 |
|---|---|---|
| 用途（Purposes） | App Functionality のみ | 天気・タイムゾーン・地形標高の取得にしか使わない |
| ユーザーに紐付けるか（Linked to You） | **いいえ** | アカウントも識別子も持たない（`Services/WeatherService.swift`、`Services/TerrainElevationService.swift`） |
| トラッキングに使うか（Tracking） | **いいえ** | 広告・解析 SDK を組み込んでいない |

### 上記以外のすべてのデータ種別: **収集しない**

- 連絡先情報・識別子・使用状況データ・診断情報・購入履歴: いずれも該当なし
- **写真/カメラ**: 「稜線」タブでカメラ映像を表示するが、保存も送信もしないため「収集」に当たらない
- **ユーザーコンテンツ**: 地点名などはすべて端末内の SwiftData に留まる（`SunPosWeatherApp.swift` に
  CloudKit の設定は無く、ローカルストアのみ）

### App Tracking Transparency

**不要**。他社アプリ・サイトをまたぐデータを扱わないので、`NSUserTrackingUsageDescription` も
`ATTrackingManager` も入れていない。

## 提出前チェックリスト

- [x] WeatherKit の出典表示（規約上の必須要件）
- [x] `ITSAppUsesNonExemptEncryption = NO`（輸出コンプライアンス）
- [x] 権限文言の日英（`InfoPlist.xcstrings`）
- [x] プライバシーポリシーの公開 URL: https://akagisrapid.github.io/sunliner-support/privacy.html
      （公開用リポジトリ `akagisrapid/sunliner-support` の GitHub Pages。本体が Private なので
      別リポジトリにしてある。原本は `docs/privacy-policy.md` で、直したら `privacy.md` へ手でコピーする）
- [x] サポート URL: https://akagisrapid.github.io/sunliner-support/
- [ ] スクリーンショット（6.9 インチ iPhone と 13 インチ iPad の両方）
- [x] iPad 対応を続ける（`TARGETED_DEVICE_FAMILY = "1,2"` のまま）。1 カラムの中身に上限幅
      （`Layout.contentMaxWidth`）を付けて、iPad Pro 13 インチで確認済み
- [ ] 「稜線」タブの実機確認（AR はシミュレータで動かない）
- [ ] アプリ名・説明文・キーワード

## 審査で質問されうる点

- **WeatherKit の署名**: Apple Developer アカウント側で WeatherKit capability が有効な
  プロビジョニングでビルドすること。無効だと天気が取れず、出典のロゴも出ない
- **気象庁の発表予報**: 設定で選べる。転載であることと出典を画面に出している。アプリ名・説明文に
  「気象庁」「JMA」を公式と誤解される形で入れない
- **カメラの用途**: 「稜線」タブでしか使わない。権限文言もその説明になっている
- **Open Topo Data**: 第三者の無料公開 API。1 日 1000 回・1 秒 1 回の制限があり、失敗しても
  既存の値は変えない作りになっている（`Views/RidgeEstimateButton.swift` がエラー文言を出すだけ）
