import Foundation

struct TimeSlotScore: Identifiable {
  var id: Date { time }
  let time: Date
  let sunAzimuth: Double
  let sunElevation: Double
  let cloudCover: Int
  let cloudScore: Double
  let lightScore: Double
  let totalScore: Double
}

enum ScoreCalculator {
  static func score(
    latitude: Double, longitude: Double, date: Date,
    cameraAzimuth: Double, cloudCover: Int
  ) -> TimeSlotScore {
    let solar = SolarCalculator.position(latitude: latitude, longitude: longitude, date: date)
    let cloud = cloudScore(cloudCover: cloudCover)
    let light = lightScore(
      sunAzimuth: solar.azimuth, sunElevation: solar.elevation, cameraAzimuth: cameraAzimuth)
    return TimeSlotScore(
      time: date,
      sunAzimuth: solar.azimuth,
      sunElevation: solar.elevation,
      cloudCover: cloudCover,
      cloudScore: cloud,
      lightScore: light,
      totalScore: cloud * 0.4 + light * 0.6
    )
  }

  /// 指定した日（同じカレンダー日）の forecasts のみに絞った時系列スコア
  static func scores(for spot: ShootingSpot, on day: Date) -> [TimeSlotScore] {
    let cal = Calendar.current
    let dayForecasts = spot.forecasts.filter { cal.isDate($0.time, inSameDayAs: day) }
    return scores(for: spot, forecasts: dayForecasts)
  }

  /// 指定した日のベストスコア（forecasts が無ければ nil）
  static func bestScore(for spot: ShootingSpot, on day: Date) -> TimeSlotScore? {
    scores(for: spot, on: day).max { $0.totalScore < $1.totalScore }
  }

  /// 指定した日時ちょうどのスコア。雲量は forecasts から最も近い時刻（1時間以内）を採用し、無ければ 0
  static func score(for spot: ShootingSpot, at date: Date) -> TimeSlotScore {
    score(
      latitude: spot.latitude, longitude: spot.longitude, date: date,
      cameraAzimuth: spot.cameraAzimuth,
      cloudCover: nearestCloudCover(in: spot.forecasts, at: date)
    )
  }

  /// forecasts の中から date に最も近い時刻の雲量を返す。tolerance を超える場合は 0
  static func nearestCloudCover(
    in forecasts: [HourlyForecast], at date: Date, tolerance: TimeInterval = 3600
  ) -> Int {
    guard !forecasts.isEmpty else { return 0 }
    let nearest = forecasts.min {
      abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date))
    }
    guard let nearest, abs(nearest.time.timeIntervalSince(date)) < tolerance else { return 0 }
    return nearest.cloudCover
  }

  static func scores(for spot: ShootingSpot, forecasts: [HourlyForecast]) -> [TimeSlotScore] {
    forecasts.map { forecast in
      let solar = SolarCalculator.position(
        latitude: spot.latitude,
        longitude: spot.longitude,
        date: forecast.time
      )
      let cloud = cloudScore(cloudCover: forecast.cloudCover)
      let light = lightScore(
        sunAzimuth: solar.azimuth, sunElevation: solar.elevation, cameraAzimuth: spot.cameraAzimuth)
      return TimeSlotScore(
        time: forecast.time,
        sunAzimuth: solar.azimuth,
        sunElevation: solar.elevation,
        cloudCover: forecast.cloudCover,
        cloudScore: cloud,
        lightScore: light,
        totalScore: cloud * 0.4 + light * 0.6
      )
    }.sorted { $0.time < $1.time }
  }

  private static func cloudScore(cloudCover: Int) -> Double {
    1.0 - Double(cloudCover) / 100.0
  }

  private static func lightScore(sunAzimuth: Double, sunElevation: Double, cameraAzimuth: Double)
    -> Double
  {
    let az = azimuthScore(sunAzimuth: sunAzimuth, cameraAzimuth: cameraAzimuth)
    let el = elevationScore(elevation: sunElevation)
    return az * el
  }

  private static func azimuthScore(sunAzimuth: Double, cameraAzimuth: Double) -> Double {
    var diff = abs(sunAzimuth - cameraAzimuth).truncatingRemainder(dividingBy: 360)
    if diff > 180 { diff = 360 - diff }
    switch diff {
    case ..<45: return 1.0
    case ..<90: return lerp(diff, 45, 90, 1.0, 0.7)
    case ..<135: return lerp(diff, 90, 135, 0.7, 0.3)
    default: return lerp(diff, 135, 180, 0.3, 0.0)
    }
  }

  private static func elevationScore(elevation: Double) -> Double {
    switch elevation {
    case ..<0: return 0.0
    case ..<5: return lerp(elevation, 0, 5, 0.0, 0.7)
    case ..<20: return 1.0
    case ..<35: return lerp(elevation, 20, 35, 1.0, 0.7)
    case ..<55: return lerp(elevation, 35, 55, 0.7, 0.4)
    case ..<70: return lerp(elevation, 55, 70, 0.4, 0.2)
    default: return 0.1
    }
  }

  private static func lerp(
    _ value: Double, _ fromMin: Double, _ fromMax: Double, _ toMin: Double, _ toMax: Double
  ) -> Double {
    let t = (value - fromMin) / (fromMax - fromMin)
    return toMin + t * (toMax - toMin)
  }
}
