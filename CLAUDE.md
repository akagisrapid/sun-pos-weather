# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

SunPosWeather は鉄道撮影支援 iOS アプリ。撮影地点を登録し、日付・時刻を選ぶと太陽位置と天気（雲量）から光線スコアを算出する。光線シミュレーター図（SwiftUI Canvas）も表示する。

技術スタック: SwiftUI / SwiftData / MapKit / CoreLocation / WeatherKit

iOS 26 ターゲット、Swift 5.0、Bundle ID: `shuya.SunPosWeather`

天気取得は **WeatherKit** を利用（`SunPosWeather/SunPosWeather.entitlements` で `com.apple.developer.weatherkit` を有効化）。実機・シミュレーターで動かすには Apple Developer アカウントで WeatherKit capability を有効にした署名が必要。APIキーは不要だがサインイン済みの開発環境が前提。

## Build & Test Commands

```bash
# Build
xcodebuild -project SunPosWeather.xcodeproj -scheme SunPosWeather -destination 'generic/platform=iOS Simulator' build

# Run unit tests
xcodebuild test -project SunPosWeather.xcodeproj -scheme SunPosWeather -destination 'generic/platform=iOS Simulator' -only-testing:SunPosWeatherTests
```

## Architecture

### Data Layer (SwiftData)
- `ShootingSpot` — 撮影地点（名前・座標・列車進行方向・カメラ向き）。`HourlyForecast` と cascade 関係
- `HourlyForecast` — WeatherKit から取得した1時間ごとの雲量・降水確率（今日から7日先まで）
- `TimeSlotScore` — 永続化しない計算結果 struct（雲量スコア・光線スコア・総合スコア）

### Services
| ファイル | 役割 |
|---------|------|
| `Services/SolarCalculator.swift` | NOAA 算法で太陽の方位角・仰角を計算。UTC 入力、`SolarPosition(azimuth:elevation:)` を返す |
| `Services/WeatherService.swift` | WeatherKit の async/await ラッパー（`enum WeatherService`）。`WeatherKit.WeatherService.shared.weather(for:including:.hourly(...))` を呼び、`cloudCover`(0-1) と `precipitationChance`(0-1) を 0-100 の Int に変換して返す |
| `Services/ScoreCalculator.swift` | 光線スコア算出。低い太陽（5-20°）= 最高スコア、高い太陽（>70°）= 低スコア |

### Scoring Logic (`ScoreCalculator`)
- **cloudScore** = `1.0 - cloudCover / 100`
- **azimuthScore**（太陽とカメラ方位の差 diff）: `<45°`=1.0、以降 `lerp` で段階的に低下（45→90=1.0→0.7、90→135=0.7→0.3、135→180=0.3→0.0）
- **elevationScore**: `<0°`=0.0、0-5°で立ち上がり、5-20°=1.0（ゴールデンアワー最高）、20°超は段階的に低下し `>70°`=0.1
- **lightScore** = azimuthScore × elevationScore
- **totalScore** = cloudScore×0.4 + lightScore×0.6
- `score(...)`（単一時刻）と `scores(for:forecasts:)`（時系列一括、時刻昇順ソート）の2エントリポイント。中間値は private `lerp` ヘルパーで線形補間

### View Hierarchy
```
ContentView (TabView)
├── SpotMapView              MapKit地図。タップで SpotRegistrationView シートを表示
│   └── SpotRegistrationView 地点名・列車方向・カメラ向きの登録フォーム
└── SpotListView (in ContentView.swift)
    └── SpotDetailView       日付選択・天気取得ボタン・時間別スコア一覧
        ├── ScoreRowView             時間別スコア1行の表示
        ├── LightSimulatorView       SwiftUI Canvas で俯瞰光線シミュレーターを描画
        │   └── SimulatorCanvas      Canvas 本体（LightSimulatorView.swift 内、他 View と共有）
        ├── InteractiveSimulatorView 地図＋シミュレーター＋月日・時刻スライダーの対話ビュー（NavigationLink 遷移）
        └── SpotDirectionEditPanel   列車/カメラ方向の編集パネル。InteractiveSimulatorView を内包
```

- `SimulatorCanvas`（`LightSimulatorView.swift`）は `LightSimulatorView` と `InteractiveSimulatorView` の両方から使う共有コンポーネント
- `CLLocationCoordinate2D.offset(bearing:meters:)`（`Extensions.swift`）で方位＋距離から座標を算出し、地図上の列車/カメラ方向ラインを描画

### Notes
- `PBXFileSystemSynchronizedRootGroup` を使用しているため、`SunPosWeather/` 以下にファイルを追加するだけでターゲットに自動取り込みされる（`project.pbxproj` の手動編集不要）
- SourceKit が「Cannot find type in scope」を出すことがあるが、これはサブディレクトリ間のクロス参照を SourceKit が単独解決できないだけであり、`xcodebuild` ではエラーにならない
- `SpotRegistrationView` の `AzimuthPicker` は他 View からも再利用可能
