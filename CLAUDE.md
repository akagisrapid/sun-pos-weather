# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

SunPosWeather は鉄道撮影支援 iOS アプリ。撮影地点を登録し、日付・時刻を選ぶと太陽位置と天気（雲量）から光線スコアを算出する。光線シミュレーター図（SwiftUI Canvas）も表示する。

技術スタック: SwiftUI / SwiftData / MapKit / CoreLocation / Open-Meteo API（APIキー不要）

iOS 26 ターゲット、Swift 5.0、Bundle ID: `shuya.SunPosWeather`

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
- `HourlyForecast` — Open-Meteo から取得した1時間ごとの雲量・降水確率
- `TimeSlotScore` — 永続化しない計算結果 struct（雲量スコア・光線スコア・総合スコア）

### Services
| ファイル | 役割 |
|---------|------|
| `Services/SolarCalculator.swift` | NOAA 算法で太陽の方位角・仰角を計算。UTC 入力、`SolarPosition(azimuth:elevation:)` を返す |
| `Services/WeatherService.swift` | Open-Meteo API の async/await クライアント。`/v1/forecast?hourly=cloud_cover,precipitation_probability` |
| `Services/ScoreCalculator.swift` | 光線スコア算出。低い太陽（5-20°）= 最高スコア、高い太陽（>70°）= 低スコア |

### Scoring Logic (`ScoreCalculator`)
- **cloudScore** = `1.0 - cloudCover / 100`
- **azimuthScore**: 順光(0-45°)=1.0 → 逆光(135-180°)=0.0
- **elevationScore**: 5-20°=1.0（ゴールデンアワー最高）、>70°=0.1
- **totalScore** = cloudScore×0.4 + lightScore×0.6

### View Hierarchy
```
ContentView (TabView)
├── SpotMapView          MapKit地図。タップで SpotRegistrationView シートを表示
│   └── SpotRegistrationView  地点名・列車方向・カメラ向きの登録フォーム
└── SpotListView (in ContentView.swift)
    └── SpotDetailView   日付選択・天気取得ボタン・時間別スコア一覧
        └── LightSimulatorView  SwiftUI Canvas で俯瞰光線シミュレーターを描画
```

### Notes
- `PBXFileSystemSynchronizedRootGroup` を使用しているため、`SunPosWeather/` 以下にファイルを追加するだけでターゲットに自動取り込みされる（`project.pbxproj` の手動編集不要）
- SourceKit が「Cannot find type in scope」を出すことがあるが、これはサブディレクトリ間のクロス参照を SourceKit が単独解決できないだけであり、`xcodebuild` ではエラーにならない
- `SpotRegistrationView` の `AzimuthPicker` は他 View からも再利用可能
