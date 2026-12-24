# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Sunliner（コード上の名前は SunPosWeather）は撮影支援 iOS アプリ。撮影地点を登録し、日付・時刻を選ぶと、その時刻の太陽位置（方位角・仰角）と天気（雲量・降水確率）を提示する。俯瞰の光線シミュレーター図（SwiftUI Canvas）と、被写体への光の当たり方を見る 3D シミュレーター（RealityKit）も持つ。`SpotGenre`（鉄道 / 風景 / 飛行機 / その他）でジャンルを切り替えられる。

技術スタック: SwiftUI / SwiftData / MapKit / CoreLocation / WeatherKit / RealityKit / Swift Charts。iOS 26 ターゲット、Swift 5.0、Bundle ID: `shuya.SunPosWeather`

WeatherKit を使うため、動かすには WeatherKit capability を有効にした署名（サインイン済みの開発環境）が必要。

**約束の理由と各部の詳しい仕組みは `docs/design-notes.md` にある。** 下の約束を変えたくなったら、先にそこの該当節（「→」の先）を読むこと。算出方法は `docs/light-simulation.md`、進捗は `ROADMAP.md`。

## 応答言語

説明・要約・コミットメッセージ本文は日本語で書くこと。コード・識別子・CLI出力・ログは原文（英語）のままでよい。

## Build & Test

```bash
# Build
xcodebuild -project SunPosWeather.xcodeproj -scheme SunPosWeather -destination 'generic/platform=iOS Simulator' build

# Test（generic は test で使えない。iOS 26 のシミュレータを UDID で指定する）
xcrun simctl list devices available | grep -A6 "iOS 26"
xcodebuild test -project SunPosWeather.xcodeproj -scheme SunPosWeather -destination 'platform=iOS Simulator,id=<UDID>' -only-testing:SunPosWeatherTests -testLanguage ja -testRegion JP
```

- テストを追加したら `xcodebuild clean` を挟む。増分ビルドが拾わず、追加したテストが走らないまま `** TEST SUCCEEDED **` が出ることがある。テスト名が実行ログに出ているかを確認する
- `-testLanguage ja -testRegion JP` は外さない（テストは日本語の文言を検証している。CI も同じ）
- UI に見える変更は、`run-app` スキルでシミュレータのスクリーンショットを見てから完了とする
- デプロイターゲット（iOS 26）は下げる理由がない限り変えない

## 約束

### 製品の方針
- **スコアを再導入しない。** 事実（方位角・仰角・雲量・降水確率）を出し、判断はユーザーに委ねる。「良い/悪い」の含意も持ち込まない。`elevationPhaseLabel` / `cloudLabel` / `LightGeometry` の区分は分類の呼び名であってスコアではない →「設計方針: スコアを持たない」
- 順光だけを抜き出して並べない。雲量で絞り込む機能（「順光かつ 30% 以下」など）も作らない →「統合画面は『1本の時間軸』が要」
- 「日 × 時刻」のグリッドは作る前に検算する（1週間では光の向きはほぼ変わらない）。日をまたぐ比較は月・季節の単位で、`YearlyLightView` に雲量は載せない →「光の向きは日をまたいでも変わらない」
- 月・月齢は計算していない。月アイコンを使わず `sun.horizon` 系で統一する

### 値の「無い」を 0 で潰さない
- 予報が無い時刻の `cloudCover` / `precipitationProbability` は `nil`。`?? 0` で潰さない（「3ヶ月先＝雲量 0%＝快晴」になる）。nil は「予報なし」と表示し、日付選択は制限しない →「予報の『無い』を 0 と混同しない」
- 画面が使う予報は `SunConditionCalculator.nearestForecast`（tolerance 1時間、届かなければ nil）。**前後の予報を補間して中間の値を作らない**（気象業務法の「独自の予想」にあたるおそれ） →「予報は加工せずに出す」
- 気象庁モード（`ForecastSource.jma`）は**発表予報の転載**。天気の文章から雲量を推定しない、WeatherKit の値を混ぜない、区域名・発表官署・発表時刻・出典を外さない。数値予報モデル（MSM / GSM）の格子点値は使わない →「気象庁の発表予報は転載に徹する」
- `cameraAzimuth: Double?` の nil は「未設定」。光の向きは `LightGeometry.illumination(cameraAzimuth:)` を通し、呼び出し側に `?? 0` を書かない。例外は 3D の視点（`viewAzimuth`）だけ →「カメラ向きは『3D で見ている方向』」
- `HourlyForecast.visibilityMeters` の欠測を 0 で埋めない（視程 0 は濃霧）
- 予報の古さ（`lastFetchedAt`）は表示するが、警告はしない

### 光の表現は1か所で決める
- 雲量・稜線による光の強さと影の区分は `LightGeometry`（`directSunFraction` / `shadowSharpness` / `isOccludedByRidge` / `clarity`）に集約する。2D・3D・文言で別々の数値や判定を持たせない →「雲量は『光の絵』そのものを変える」「稜線遮蔽は日中にも効く」
- 光の言葉（「順光 ・ くっきりした影」など）は `LightGeometry` から取る。統合画面の文言・俯瞰図・3D で別の言い回しを作らない。太陽が地平線下のときは影の話をしない
- 俯瞰図の4つの手がかり（空の色・面の明暗・影・平行光線）は、どれか1つでも外すと読めなくなる →「光の向きは『4つの手がかり』を重ねて伝える」
- `SimulatorCanvas(cloudCover:)` と `TrainSceneBuilder.buildScene(genre:)` にデフォルト値を付けない（渡し忘れで快晴の絵や、風景に列車を描くのを防ぐ）
- 雲量の描画を変えたら、`SimulatorCanvas.swift` 末尾の `#Preview「雲量による見え方の違い」` で確認する

### 3D
- ワールド座標は **X+=東、Y+=上、Z+=南**（北は Z−）。北を Z+ にするとシーン全体が東西の鏡像になり、しかも気付けない。`TrainSceneBuilderTests.northIsNegativeZSoThatEastIsOnTheRight` で固定してある →「3D のワールド座標は『北が Z−』」
- 方位とワールド方向の変換は `SunLightTransform.worldDirection` / `azimuthElevation(from:)` を通す。各所で三角関数を書かない。回転は `simd_quatf(from:to:)` を使わず、ヨーとピッチの合成で作る
- 直射光（影つき）と天空光（真上から）の役割分担を崩さない
- 被写体の全高は全ジャンルで `subjectHeight` に揃える。実寸は `SpotGenre.subjectHeightMeters` が別に持つ →「3D の被写体はジャンルで変わる」
- 回転は `trackName` の入れ物ごとに掛ける。風景は入れ物を作らない。`Train3DScene` の update では被写体の有無とライトの更新を別の分岐にする
- `.realityViewCameraControls` は使わない（視点方位を読めなくなる）。ドラッグとピンチは開始時の値（`dragOrigin` / `zoomOrigin`）を退避する。角度の比較は `LightGeometry.angularDifference`
- 覗き回しただけでカメラ向きを保存しない（保存は「この向きをカメラ向きに」ボタンだけ）。焦点距離は地点に保存しない
- `RealityView` の `update` クロージャ内で、書き込み直後の `@State` を読まない（そのフレームでは古い値）
- RealityKit を触るテストには `@MainActor` を付ける（付け忘れると `server died` という分かりにくいクラッシュになる）

### 統合画面（`InteractiveSimulatorView`）
- 3D・俯瞰図・雲量チャート・地図に別々の時刻を持たせない。1本の時間軸で連動させる →「統合画面は『1本の時間軸』が要」
- 操作系は `safeAreaInset(edge: .bottom)` で下部に固定する。スライダーのドラッグとチャートのスクラブは再生を止める
- 日別の 96 点は `dayKey` が変わったときだけ再計算する
- `YearlyLightView` は統合画面の中に置かず、push する別画面にする
- 地点の詳細画面はこの画面に一本化してある。別の詳細画面を作らない。保存前のプレビュー地点（`spot.modelContext == nil`）で `WeatherService.refresh` を呼ばない

### データと通信
- SwiftData のプロパティを足すときは必ずデフォルト値を付け、軽量マイグレーションに収める
- `WeatherService` は**取得に成功してから**既存の forecasts を差し替える（圏外で予報を消さない）。保存は `store(_:into:context:)` に集約する
- `previewForecast` が返す `fetchedAt` はキャッシュした時刻にする（呼び出した時刻にしない）
- `SpotConditionCard` の `previewSpot` は既存のインスタンスを必ず再利用する（`previewSpot ?? ShootingSpot(...)`）。作り直すと探索した進行方向が消える
- 地形推定（`TerrainElevationService`）は失敗しても既存値を変えない。推定値は「稜線の微調整」で直せる目安で、別枠の確定値にしない

### 日付・時刻・ローカライズ
- 日付・時刻は地点の現地タイムゾーン（`spot.timeZone` / `spot.calendar`）で数える。`Calendar.current` や `formatted(date:time:)` を直接使わない。例外は `RidgeCaptureView`（現在地で使う画面）だけ
- `SolarCalculator.sunTimes` / `goldenHourWindows` / `dayTrack` の `timeZone` にデフォルト値を付けない
- 文言は日本語が原文で、英訳は `Localizable.xcstrings`（権限文言は `InfoPlist.xcstrings`）。`String` を返すラベルは `String(localized:)` で包む。語をつながず、文全体を1キーにする
- 時刻は `Date.shortTime(in:)`、長さは `Double.lengthText()`、距離は `distanceText()` を通す。`"%02d:%02d"` や `" m"` を文字列に埋め込まない

### UI 全般
- 1カラムの中身には `Layout.contentMaxWidth` を掛ける（iPad で俯瞰図がはみ出すため）。下部の操作バーは中身だけ絞り、背景は画面の端まで伸ばす
- データが無いときに使えないコントロールは、隠さず非活性で表示する
- 選択・コピーが要る文字列に `.link` 属性があると `.textSelection` が効かない。その場合は `UITextView` を包む
- `SimulatorCanvas` の中心は被写体（カメラではない）。新しい要素の大きさは半径比で決める

## 構成の地図

詳しい役割表と画面構成は `docs/design-notes.md` の「Architecture」「View Hierarchy」。

- `Models/` — `ShootingSpot`（地点）、`HourlyForecast`（1時間ごとの予報）、`SpotGenre`（ジャンルごとの UI 分岐。`subjectAxisLabel == nil` はその UI を出さない契約）
- `Services/` — `SolarCalculator`（太陽位置・日の出入り）、`WeatherService`（WeatherKit）、`JMAForecastService`（気象庁の発表予報）、`SunConditionCalculator`（太陽位置と予報の突き合わせ）、`LightGeometry`（光の区分と強さ）、`SunLightTransform`（方位と 3D 座標の橋渡し）、`TrainSceneBuilder`（ジャンル別の 3D シーン）、`TerrainElevationService`（稜線の自動推定）ほか
- `Views/` — タブは `SpotMapView`（地図）/ `SpotListView`（一覧。タップで地図の地点へ）/ `RidgeCaptureView`（稜線、AR・実機のみ）。地点の詳細は `InteractiveSimulatorView`

## Notes

- `PBXFileSystemSynchronizedRootGroup` なので、`SunPosWeather/` 以下にファイルを置くだけでターゲットに入る。pbxproj は手で編集しない
- SourceKit の「Cannot find type in scope」は誤検知のことが多い。`xcodebuild` が通れば問題ない
- AR（`RidgeCaptureView`）はシミュレータで動かないので、実機で確認する
- `.claude/agents/` に写真ジャンル別のペルソナ評価エージェントがある（`railfan-scout` / `landscape-light` / `aviation-spotter` / `astro-nightscape` / `portrait-golden-hour`）。UI や仕様を変えたあと、そのジャンルの人が判断を下せるかを検証させる。引数に「修正」を含めなければ評価レポートだけを返す

## Git ワークフロー

タスク完了時の既定フロー: テストを実行 → 今回のテーマに関係するファイルだけをステージ → conventional commit を書く → push → `gh pr create` して PR URL を返す。作業ツリーに無関係な変更が混ざっている場合は、コミットする前にテーマ別・スタック PR への分割を提案する。

## サンドボックス環境の制約

- `xcodebuild` やネットワークアクセスを伴う操作はサンドボックスで失敗することがある（DerivedData の書き込み・TLS 通信）。失敗したら無効化して実行し直す
- `.git/config` への書き込み（`git remote set-url` など）はブロックされる。リトライせず、実行すべきコマンドをユーザーに提示するだけにする
