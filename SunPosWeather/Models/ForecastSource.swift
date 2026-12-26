import Foundation

/// 画面に出す予報の提供元。設定（`SettingsView`）で切り替える。
/// **2つを混ぜない** — 気象庁を選んでいる間は WeatherKit の値を取得も表示もしない
enum ForecastSource: String, CaseIterable, Identifiable {
  case weatherKit
  case jma

  static let storageKey = "forecastSource"

  var id: String { rawValue }

  /// 雲量を出している提供元か。気象庁の府県天気予報・週間天気予報には雲量が無い
  var publishesCloudCover: Bool { self == .weatherKit }

  var label: String {
    switch self {
    case .weatherKit: return String(localized: "Apple Weather（WeatherKit）")
    case .jma: return String(localized: "気象庁の発表予報")
    }
  }
}
