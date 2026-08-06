import Foundation
import SwiftData

/// 時刻つきの予報1点。永続化済みの `HourlyForecast` と、未保存のまま扱う
/// `ForecastSample`（地図プレビュー用）を同じロジックで扱うための共通の窓口
protocol ForecastPoint {
  var time: Date { get }
  var cloudCover: Int { get }
  var precipitationProbability: Int { get }
  /// 水平視程（メートル）。霞・霧は雲量では表現できない「光の抜け」を決める変数。
  /// 旧バージョンで保存された予報や取得できなかった場合は nil（0 は「視程ゼロ＝濃霧」の意味なので代用しない）
  var visibilityMeters: Double? { get }
  /// WeatherKit の `WeatherCondition` の rawValue。表示用の文言は `ForecastCondition` が組み立てる
  var conditionCode: String? { get }
}

@Model
final class HourlyForecast: ForecastPoint {
  var time: Date
  var cloudCover: Int
  var precipitationProbability: Int
  /// プロパティ追加は必ずデフォルト値付きにして軽量マイグレーションに収める。
  /// ここを Optional にしてあるのは、既存ストアの予報にはこの値が入っていないため
  var visibilityMeters: Double? = nil
  var conditionCode: String? = nil
  var spot: ShootingSpot?

  init(
    time: Date, cloudCover: Int, precipitationProbability: Int,
    visibilityMeters: Double? = nil, conditionCode: String? = nil
  ) {
    self.time = time
    self.cloudCover = cloudCover
    self.precipitationProbability = precipitationProbability
    self.visibilityMeters = visibilityMeters
    self.conditionCode = conditionCode
  }
}
