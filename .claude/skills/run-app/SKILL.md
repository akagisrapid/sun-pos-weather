---
name: run-app
description: SunPosWeather を iOS シミュレータで起動し、画面を撮って確認する。3D シーン（ジャンル別の被写体・光の当たり方）を見るための一時プレビュー手順と、テスト実行の落とし穴も含む。アプリを動かす・起動する・スクリーンショットを撮る・3D の見た目を確かめるときに使う。
---

# SunPosWeather を動かす

iOS アプリなので、シミュレータに install して launch し、`simctl` でスクリーンショットを撮る。
**`simctl` にはタップ手段が無い**ため、UI 操作の奥にある画面（3D など）は下記の一時プレビュー手順で直接開く。

## 1. シミュレータを用意する

デプロイターゲットが iOS 26.0 なので、**シミュレータも iOS 26 系**を選ぶ（iPhone 15 世代は 17/18 ランタイムなので候補に出ない）。

```bash
xcrun simctl list devices available | grep -A6 "iOS 26"
```

UDID はマシンごとに違う。以降の `<UDID>` は引いた値に置き換える（2026-08 時点の例: iPhone 17 Pro = `A5172997-812E-4B75-B433-A8BC541415F6`）。

```bash
xcrun simctl boot <UDID>
open -a Simulator
```

## 2. ビルドして install・launch

```bash
xcodebuild -project SunPosWeather.xcodeproj -scheme SunPosWeather \
  -destination 'platform=iOS Simulator,id=<UDID>' build 2>&1 \
  | grep -E "error:|BUILD (SUCCEEDED|FAILED)"

APP=$(xcodebuild -project SunPosWeather.xcodeproj -scheme SunPosWeather \
  -destination 'platform=iOS Simulator,id=<UDID>' -showBuildSettings 2>/dev/null \
  | awk -F' = ' '/ BUILT_PRODUCTS_DIR/ {d=$2} / FULL_PRODUCT_NAME/ {n=$2} END {print d"/"n}')

xcrun simctl install booted "$APP"
xcrun simctl launch booted shuya.SunPosWeather
# 英語表示を見るとき（アプリだけ言語を切り替える。シミュレータ本体の設定は変えない）
xcrun simctl launch booted shuya.SunPosWeather -AppleLanguages "(en)" -AppleLocale en_US
```

Bundle ID は `shuya.SunPosWeather`。

## 3. 撮って**見る**

```bash
xcrun simctl io booted screenshot /path/to/shot.png
```

撮ったら Read で開いて実際に目視する。真っ白・真っ黒は起動失敗。

再インストール前には `xcrun simctl terminate booted shuya.SunPosWeather` を挟む。

## 4. 3D シーンを直接見る（一時プレビュー）

3D（`Train3DScene`）は「地図タップ → 地点保存 → ジャンル編集 → 統合画面」の奥にあり、`simctl` では到達できない。**起動引数で被写体だけを全画面表示する一時 View を足す**のが早い。確認したら必ず消す。

`SunPosWeather/Views/GenreGalleryView.swift` を新規作成:

```swift
import SwiftUI

/// **一時的な確認用画面。** 確認したら削除する。
struct GenreGalleryView: View {
  @State private var viewAzimuth: Double = 315
  @State private var viewPitch: Double = 18

  // 北西からの光。カメラは南東に立つので逆光になり、影が手前に伸びて見える
  private let sunAzimuth: Double = 300
  @State private var sunElevation: Double = 22
  private let cloudCover: Int? = 10

  /// `-genreGallery railway` のようにジャンルを 1 つ指定できる。無指定なら全ジャンル
  private var genres: [SpotGenre] {
    let args = ProcessInfo.processInfo.arguments
    if let genre = args.compactMap({ SpotGenre(rawValue: $0) }).first { return [genre] }
    return SpotGenre.allCases
  }

  var body: some View {
    VStack(spacing: 8) {
      ForEach(genres) { genre in
        VStack(alignment: .leading, spacing: 4) {
          Text("\(genre.label)  仰角 \(Int(sunElevation))°").font(.headline)
          Train3DScene(
            genre: genre, subjectAzimuth: 30,
            sunAzimuth: sunAzimuth, sunElevation: sunElevation, cloudCover: cloudCover,
            viewAzimuth: $viewAzimuth, viewPitch: $viewPitch
          )
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(SkyPalette.backgroundGradient(for: sunElevation, cloudCover: cloudCover))
          .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(.horizontal)
      }
      Slider(value: $sunElevation, in: 5...80).padding(.horizontal)
    }
    .padding(.vertical)
  }
}
```

`SunPosWeatherApp.swift` の `WindowGroup` を一時的に差し替える:

```swift
WindowGroup {
  if ProcessInfo.processInfo.arguments.contains("-genreGallery") {
    GenreGalleryView()
  } else {
    ContentView()
  }
}
```

ビルドし直してから、ジャンルごとに撮る:

```bash
for g in railway landscape aircraft other; do
  xcrun simctl terminate booted shuya.SunPosWeather 2>/dev/null
  xcrun simctl launch booted shuya.SunPosWeather -genreGallery $g
  sleep 5
  xcrun simctl io booted screenshot "shot-$g.png"
done
```

**終わったら `GenreGalleryView.swift` を削除し、`SunPosWeatherApp.swift` の分岐も戻す。** `git status` で残っていないことを確認する。

### 影が見えないときは構図を疑う

太陽がカメラの背後にある（順光）と、影が被写体の奥に隠れて「影が出ていない」ように見える。
`sunAzimuth: 300` / `viewAzimuth: 315` の**逆光**にすると影が手前に伸びて読める。
影そのものが出ていないと判断する前に、必ず構図を変えて確かめること。

`PBXFileSystemSynchronizedRootGroup` を使っているので、`SunPosWeather/` 以下にファイルを置くだけでターゲットに入る（`project.pbxproj` の編集は不要）。

## 5. テスト実行の落とし穴

CLAUDE.md に載っている `-destination 'generic/platform=iOS Simulator'` は**テストでは動かない**（`Tests must be run on a concrete device`）。具体デバイスを指定する:

```bash
xcodebuild test -project SunPosWeather.xcodeproj -scheme SunPosWeather \
  -destination 'platform=iOS Simulator,id=<UDID>' -only-testing:SunPosWeatherTests \
  -testLanguage ja -testRegion JP
```

- **`-testLanguage ja` を外さない。** 文言は日本語原文＋英訳の String Catalog なので、英語のシミュレータで走らせると日本語ラベルを検証するテストが落ちる
- **テストを新しく追加したら `xcodebuild clean` を挟む。** 増分ビルドが変更を拾わず、追加したテストが未実行のまま `** TEST SUCCEEDED **` が出る。テスト名が実行ログに出ているかを必ず確認する
- アサーションの失敗内容は xcodebuild のログに出ない。xcresult から取る:

```bash
xcrun xcresulttool get test-results test-details \
  --test-id "SuiteName/testName()" --path <...>.xcresult
```

`.xcresult` のパスはテストログ末尾の「Test session results」に出る。

- RealityKit の `Entity` は MainActor 分離。**テストにも `@MainActor` を付ける。** 付け忘れるとアサーション失敗ではなくテストホストごとクラッシュし、`server died` という原因の分かりにくい失敗になる

## 6. SourceKit のノイズ

編集中に `Cannot find type 'X' in scope` / `No such module 'UIKit'` が大量に出るが、これは SourceKit がサブディレクトリ間のクロス参照を単独解決できないだけ。**`xcodebuild` が通れば問題ない。** これを理由にコードを直さないこと。
