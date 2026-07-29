import Foundation

struct SunCondition: Identifiable {
  var id: Date { time }
  let time: Date
  let sunAzimuth: Double
  let sunElevation: Double
  /// 予報が存在しない時刻では nil。「雲量 0%（快晴）」と「データなし」を区別するため Optional。
  /// 予報は取得時点から7日先までしか無いため、それ以降の日時を選ぶと nil になる
  let cloudCover: Int?
  let precipitationProbability: Int?

  /// 太陽仰角に基づく事実ベースの分類（スコアではない）。
  /// 負の仰角は天文学の薄明区分に従う（薄明は太陽が地平線より「下」にある時間帯を指す）
  var elevationPhaseLabel: String {
    switch sunElevation {
    case ..<(-18): return "夜"
    case ..<(-12): return "天文薄明"
    case ..<(-6): return "航海薄明"
    case ..<0: return "ブルーアワー"
    case ..<5: return "日の出入り前後"
    case ..<20: return "ゴールデンタイム"
    case ..<45: return "日中"
    default: return "高い太陽"
    }
  }

  /// 太陽が地平線より下にあるか。アイコン・配色の切り替えに使う
  var isBelowHorizon: Bool { sunElevation < 0 }
}

enum SunConditionCalculator {
  static func condition(
    latitude: Double, longitude: Double, date: Date,
    cloudCover: Int?, precipitationProbability: Int? = nil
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

  /// 指定した日時ちょうどの太陽・天気状況。雲量/降水確率は forecasts から最も近い時刻（1時間以内）を
  /// 採用し、該当が無ければ nil（＝予報範囲外）
  static func condition(for spot: ShootingSpot, at date: Date) -> SunCondition {
    let nearest = nearestForecast(in: spot.forecasts, at: date)
    return condition(
      latitude: spot.latitude, longitude: spot.longitude, date: date,
      cloudCover: nearest?.cloudCover, precipitationProbability: nearest?.precipitationProbability
    )
  }

  /// forecasts の中から date に最も近い時刻の雲量・降水確率を返す。
  /// forecasts が空、または最近傍でも tolerance を超えて離れている場合は nil。
  /// 0 を返さないのは、呼び出し側が「快晴」と誤って表示しないようにするため
  static func nearestForecast<F: ForecastPoint>(
    in forecasts: [F], at date: Date, tolerance: TimeInterval = 3600
  ) -> (cloudCover: Int, precipitationProbability: Int)? {
    guard !forecasts.isEmpty else { return nil }
    let nearest = forecasts.min {
      abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date))
    }
    guard let nearest, abs(nearest.time.timeIntervalSince(date)) < tolerance else { return nil }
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

  /// 雲量に対応するアイコン。nil（予報範囲外）は疑問符を返す
  static func cloudIcon(_ cover: Int?) -> String {
    guard let cover else { return "questionmark.circle" }
    switch cover {
    case ..<20: return "sun.max"
    case ..<50: return "cloud.sun"
    case ..<80: return "cloud"
    default: return "cloud.fill"
    }
  }

  /// 雲量の事実ベースの分類（スコアではない）。nil（予報範囲外）は「予報なし」
  static func cloudLabel(_ cover: Int?) -> String {
    guard let cover else { return "予報なし" }
    switch cover {
    case ..<20: return "快晴"
    case ..<50: return "晴れ"
    case ..<80: return "曇りがち"
    default: return "曇り"
    }
  }
}
