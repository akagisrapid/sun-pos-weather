# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

SunPosWeather は撮影支援 iOS アプリ。撮影地点を登録し、日付・時刻を選ぶと、その時刻の太陽位置（方位角・仰角）と天気（雲量・降水確率）を提示する。俯瞰の光線シミュレーター図（SwiftUI Canvas）と、被写体への光の当たり方を見る 3D シミュレーター（RealityKit）も持つ。

鉄道撮影を起点にしているが、`SpotGenre`（鉄道 / 風景 / 飛行機 / その他）でジャンルを切り替えられる。

技術スタック: SwiftUI / SwiftData / MapKit / CoreLocation / WeatherKit / RealityKit / Swift Charts

iOS 26 ターゲット、Swift 5.0、Bundle ID: `shuya.SunPosWeather`

天気取得は **WeatherKit** を利用（`SunPosWeather/SunPosWeather.entitlements` で `com.apple.developer.weatherkit` を有効化）。実機・シミュレーターで動かすには Apple Developer アカウントで WeatherKit capability を有効にした署名が必要。APIキーは不要だがサインイン済みの開発環境が前提。

## Build & Test Commands

```bash
# Build
xcodebuild -project SunPosWeather.xcodeproj -scheme SunPosWeather -destination 'generic/platform=iOS Simulator' build

# Run unit tests
xcodebuild test -project SunPosWeather.xcodeproj -scheme SunPosWeather -destination 'generic/platform=iOS Simulator' -only-testing:SunPosWeatherTests
```

## 設計方針: スコアを持たない

かつて `ScoreCalculator` が雲量スコア・光線スコア・総合スコアを算出していたが、**意図的に廃止済み**。現在は事実（太陽方位角・仰角・雲量・降水確率）を提示し、判断はユーザーに委ねる。

理由: 「良い光」の定義がジャンルごとに正反対だから。撮り鉄は順光を求め、ポートレートは逆光を求める。飛行機は高い太陽を厭わないが、風景は低い太陽を狙う。天体は雲量 0% だけが正解だが、他ジャンルは薄雲に価値を見出す。単一スコアは必ず誰かを誤誘導する。

`SunCondition.elevationPhaseLabel` と `SunConditionCalculator.cloudLabel` は分類ラベルであってスコアではない（コード内にもその旨のコメントがある）。**スコアを再導入しないこと。** 表示を改善する場合も、「良い/悪い」の含意を持ち込まず事実の提示に徹する。

## Architecture

### Data Layer (SwiftData)
- `ShootingSpot` — 撮影地点（名前・座標・被写体方位・カメラ向き・ジャンル・目安時刻 `targetHour`・最終取得日時 `lastFetchedAt`）。`HourlyForecast` と cascade 関係
  - `subjectAzimuth` は旧 `trainAzimuth` を `@Attribute(originalName:)` でリネームしたもの
  - プロパティ追加は必ずデフォルト値付きにして軽量マイグレーションに収める（`genreRaw` のコメント参照）
- `HourlyForecast` — WeatherKit から取得した1時間ごとの雲量・降水確率（今日から7日先まで）
- `SpotGenre` — 永続化は `genreRaw: String`。ジャンルごとの UI 分岐を一手に引き受ける enum
  - `subjectAxisLabel: String?` — nil は「被写体の軸という概念が無い」＝**その UI 自体を出さない**契約（`landscape` が該当）
  - `showsDirectionArrow: Bool` — 軸が進行方向を持つか（鉄道は true、滑走路は両方向なので false）

### Services
| ファイル | 役割 |
|---------|------|
| `Services/SolarCalculator.swift` | NOAA 算法で太陽の方位角・仰角を計算。UTC 入力、`SolarPosition(azimuth:elevation:)` を返す。加えて `sunTimes(...)`（日の出・日の入り、二分法 `refineCrossing` で精緻化、白夜・極夜は nil）と `goldenHourWindows(...minElevation:maxElevation:)`（仰角の窓を 10 分刻みで走査。上下限が引数なので**負の仰角を渡せば薄明の窓も算出できる**） |
| `Services/WeatherService.swift` | WeatherKit の async/await ラッパー（`enum WeatherService`）。`cloudCover`(0-1) と `precipitationChance`(0-1) を 0-100 の Int に変換。`refresh`（単一地点）と `syncAll`（複数地点を最大3並列、`cacheInterval` 判定つき、失敗地点を `[UUID: Error]` で返す）。**取得成功後にのみ既存 forecasts を差し替える**ため、圏外で失敗しても手元の予報が消えない — この順序を崩さないこと。`previewForecast`（未登録座標用）は SwiftData に書かず `[ForecastSample]` を返すのみで、約1kmメッシュに丸めたキーでメモリキャッシュする |
| `Services/SunConditionCalculator.swift` | 太陽位置と予報を突き合わせて `SunCondition` を組み立てる。雲量の分類ラベル・アイコンもここ |
| `Services/SunLightTransform.swift` | 真北0°・時計回りの角度系を RealityKit のワールド座標（Z+=北、X+=東、Y+=上）へブリッジ。太陽光の向き・強度、被写体の回転を担う |
| `Services/TrainSceneBuilder.swift` | アセットを使わずプリミティブのみで列車シーン（地面・レール・車体・進行方向コーン）を組む。`rootName` / `trainName` は `TrainLight3DSimulatorView` の update クロージャから名前で引かれるので、変えるなら参照側も揃える |

### 予報の「無い」を 0 と混同しない

`SunCondition.cloudCover` / `precipitationProbability` は **`Int?`**。`SunConditionCalculator.nearestForecast(...)` は該当時刻の予報が無い（forecasts が空、または最近傍でも tolerance = 1時間 を超えて離れている）とき **nil を返す**。

予報は取得時点から7日先までしか無いのに日付選択に上限は無いため、この区別が無いと「3ヶ月先＝雲量 0%＝快晴」という誤情報が出る。太陽位置は任意の日付で正しく計算できる（風景・天体用途で必要）ので、日付選択を制限するのではなく **nil を「予報なし」と表示する**方針を採っている。

`cloudIcon(_:)` / `cloudLabel(_:)` も `Int?` を受け、nil では `questionmark.circle` / 「予報なし」を返す。新しい表示を足すときは、nil を `?? 0` で潰さないこと。

### View Hierarchy
```
ContentView (TabView)
├── SpotMapView                MapKit地図。タップで下部に SpotConditionCard を表示。太陽の方位を地図上に線で描画
│   ├── SpotConditionCard      日時選択＋SunConditionSummaryBar。タップ座標の即時保存（quickSave）もここ
│   └── SpotDirectionEditPanel 被写体軸/カメラ方向の編集パネル（sheet）。InteractiveSimulatorView へは NavigationLink で遷移
├── SpotListView               地点一覧。現在時刻の状況を各行に表示
│   └── SpotDetailView         日付選択・天気取得ボタン・時間別の状況一覧
│       ├── ConditionRowView   1時間ごとの状況1行
│       └── InteractiveSimulatorView  地図＋日別雲量チャート＋月日・時刻スライダーの対話ビュー
└── ComparisonView             全地点を同一日付で横並び比較。行ごとに時刻を指定（spot.targetHour に永続化）

共有コンポーネント:
├── SimulatorCanvas            俯瞰の光線シミュレーター図（SwiftUI Canvas）。.full / .compact の2スタイル
├── SunConditionSummaryBar     仰角・フェーズ・雲量・降水確率を並べるインフォバー
├── DailyCloudChart            1日の雲量推移（Swift Charts）。日の出・日の入り・ゴールデンタイム帯を重ね、ドラッグで時刻スクラブ
└── TrainLight3DSimulatorView  被写体への光の当たり方を見る3D画面（RealityKit）。sheet で表示
```

- `SimulatorCanvas`（`Views/SimulatorCanvas.swift`）は `SpotListView` / `ConditionRowView` / `ComparisonView` / `InteractiveSimulatorView` / `TrainLight3DSimulatorView` の5箇所から使う
- `TrainLight3DSimulatorView` は2段階構成（Step 1: 被写体方位の指定 → Step 2: 3D）。Step 1 で動かした向きは **地点に自動保存しない**（「上りだったら」を試す操作で登録値が壊れないよう、保存は Step 2 の明示ボタンに分離してある）
- `CLLocationCoordinate2D.offset(bearing:meters:)`（`Extensions.swift`）で方位＋距離から座標を算出し、地図上の被写体軸・太陽方位のラインを描画

### Notes
- `PBXFileSystemSynchronizedRootGroup` を使用しているため、`SunPosWeather/` 以下にファイルを追加するだけでターゲットに自動取り込みされる（`project.pbxproj` の手動編集不要）
- SourceKit が「Cannot find type in scope」を出すことがあるが、これはサブディレクトリ間のクロス参照を SourceKit が単独解決できないだけであり、`xcodebuild` ではエラーにならない
- 地点登録は「地図タップ → 保存」の即時作成のみ（`SpotMapView.quickSave`）。名前は「地点N」、方位は 0、ジャンルは `railway` 固定で作られ、後から `SpotDirectionEditPanel` で編集する
- 月・月齢は**一切計算していない**。太陽が地平線下にあるときも、地図やシミュレーター図が示しているのは「太陽の方位」であって月ではない。月アイコンを使うと誤読されるため `sun.horizon` 系で統一してある
- 地形の遮蔽（山影・稜線）は考慮していない。`SolarCalculator` の日の出・日の入りは幾何学的地平線（-0.833°）基準

### ペルソナ評価エージェント

`.claude/agents/` に写真ジャンル別のペルソナ評価エージェントを置いてある（`railfan-scout` / `landscape-light` / `aviation-spotter` / `astro-nightscape` / `portrait-golden-hour`）。UI や仕様を変えたあと、そのジャンルのユーザーが実際に判断を下せるかを検証させる用途。引数に「修正」を含めなければ評価レポートのみを返す。
