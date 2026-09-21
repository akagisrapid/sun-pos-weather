import SwiftUI
import WeatherKit

/// WeatherKit の出典表示（ Weather のマークと法的情報へのリンク）。
///
/// WeatherKit の利用規約で、天気データを出す画面には必ず表示することになっている（無いと審査で落ちる）。
/// マークの画像と URL は `attribution` が返すものを使う — 自前でロゴを持つと Apple 側の変更に追従できない
struct WeatherAttributionView: View {
  @Environment(\.colorScheme) private var colorScheme
  @State private var attribution: WeatherAttribution?

  var body: some View {
    HStack(spacing: 6) {
      if let attribution {
        AsyncImage(
          url: colorScheme == .dark
            ? attribution.combinedMarkDarkURL : attribution.combinedMarkLightURL
        ) { image in
          image.resizable().scaledToFit()
        } placeholder: {
          Color.clear
        }
        .frame(height: 12)
        Link("その他のデータソース", destination: attribution.legalPageURL)
      }
    }
    .font(.caption2)
    .task {
      guard attribution == nil else { return }
      // アプリ側にも `WeatherService` があるので WeatherKit のものを明示する
      attribution = try? await WeatherKit.WeatherService.shared.attribution
    }
  }
}
