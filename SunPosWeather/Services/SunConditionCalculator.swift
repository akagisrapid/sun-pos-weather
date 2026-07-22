import Foundation

struct SunCondition: Identifiable {
  var id: Date { time }
  let time: Date
  let sunAzimuth: Double
  let sunElevation: Double
  let cloudCover: Int
  let precipitationProbability: Int

  /// 太陽仰角に基づく事実ベースの分類（スコアではない）
  var elevationPhaseLabel: String {
    switch sunElevation {
    case ..<0: return "夜"
    case ..<5: return "薄明"
    case ..<20: return "ゴールデンタイム"
    case ..<45: return "日中"
    default: return "高い太陽"
    }
  }
}

enum SunConditionCalculator {
  static func condition(
    latitude: Double, longitude: Double, date: Date,
    cloudCover: Int, precipitationProbability: Int = 0
  ) -> SunCondition {
    let solar = SolarCalculator.position(latitude: latitude, longitude: longitude, date: date)
    return SunCondition(
      time: date,
      sunAzimuth: solar.azimuth,
      sunElevation: solar.elevation,
      cloudCover: cloudCover,
      precipitationProbability: precipitationProbability
    )
  }

  /// 指定した日（同じカレンダー日）の forecasts のみに絞った時系列の太陽・天気状況
  static func conditions(for spot: ShootingSpot, on day: Date) -> [SunCondition] {
    let cal = Calendar.current
    let dayForecasts = spot.forecasts.filter { cal.isDate($0.time, inSameDayAs: day) }
    return conditions(for: spot, forecasts: dayForecasts)
  }

  /// 指定した日時ちょうどの太陽・天気状況。雲量/降水確率は forecasts から最も近い時刻（1時間以内）を採用し、無ければ 0
  static func condition(for spot: ShootingSpot, at date: Date) -> SunCondition {
    let nearest = nearestForecast(in: spot.forecasts, at: date)
    return condition(
      latitude: spot.latitude, longitude: spot.longitude, date: date,
      cloudCover: nearest.cloudCover, precipitationProbability: nearest.precipitationProbability
    )
  }

  /// forecasts の中から date に最も近い時刻の雲量・降水確率を返す。tolerance を超える場合は 0
  static func nearestForecast(
    in forecasts: [HourlyForecast], at date: Date, tolerance: TimeInterval = 3600
  ) -> (cloudCover: Int, precipitationProbability: Int) {
    guard !forecasts.isEmpty else { return (0, 0) }
    let nearest = forecasts.min {
      abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date))
    }
    guard let nearest, abs(nearest.time.timeIntervalSince(date)) < tolerance else { return (0, 0) }
    return (nearest.cloudCover, nearest.precipitationProbability)
  }

  static func conditions(for spot: ShootingSpot, forecasts: [HourlyForecast]) -> [SunCondition] {
    forecasts.map { forecast in
      condition(
        latitude: spot.latitude, longitude: spot.longitude, date: forecast.time,
        cloudCover: forecast.cloudCover, precipitationProbability: forecast.precipitationProbability
      )
    }.sorted { $0.time < $1.time }
  }

  static func cloudIcon(_ cover: Int) -> String {
    switch cover {
    case ..<20: return "sun.max"
    case ..<50: return "cloud.sun"
    case ..<80: return "cloud"
    default: return "cloud.fill"
    }
  }

  /// 雲量の事実ベースの分類（スコアではない）
  static func cloudLabel(_ cover: Int) -> String {
    switch cover {
    case ..<20: return "快晴"
    case ..<50: return "晴れ"
    case ..<80: return "曇りがち"
    default: return "曇り"
    }
  }
}
