import Foundation
import SwiftData

/// 時刻つきの雲量・降水確率。永続化済みの `HourlyForecast` と、未保存のまま扱う
/// `ForecastSample`（地図プレビュー用）を同じロジックで扱うための共通の窓口
protocol ForecastPoint {
  var time: Date { get }
  var cloudCover: Int { get }
  var precipitationProbability: Int { get }
}

@Model
final class HourlyForecast: ForecastPoint {
  var time: Date
  var cloudCover: Int
  var precipitationProbability: Int
  var spot: ShootingSpot?

  init(time: Date, cloudCover: Int, precipitationProbability: Int) {
    self.time = time
    self.cloudCover = cloudCover
    self.precipitationProbability = precipitationProbability
  }
}
