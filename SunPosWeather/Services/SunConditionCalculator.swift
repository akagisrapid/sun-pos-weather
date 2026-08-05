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
    let forecast = interpolatedForecast(in: spot.forecasts, at: date)
    return condition(
      latitude: spot.latitude, longitude: spot.longitude, date: date,
      cloudCover: forecast?.cloudCover, precipitationProbability: forecast?.precipitationProbability
    )
  }

  /// 前後の予報を線形補間した、その時刻の雲量・降水確率。
  ///
  /// 予報は1時間刻みだが、俯瞰図のスライダーも自動再生も 15 分刻みで動く。最近傍だけを
  /// 使うと、時刻を送っている途中で雲量が 20% → 80% と階段状に飛び、それに連動する
  /// 影の濃さ・空の色・3D の光量まで一緒に段付きで変わってしまう。ゴールデンアワーは
  /// 30 分程度で終わるので、この粒度差は「その時間帯に何が起きるか」の読み取りに実害がある。
  ///
  /// 補間するのは**前後どちらの予報も tolerance 以内にある**ときだけ。予報範囲の端や
  /// 欠測をまたいで補間すると、根拠の無い中間値を作ってしまう。片側しか無ければ最近傍に、
  /// どちらも遠ければ nil（＝予報なし）に落ちる
  static func interpolatedForecast<F: ForecastPoint>(
    in forecasts: [F], at date: Date, tolerance: TimeInterval = 3600
  ) -> (cloudCover: Int, precipitationProbability: Int)? {
    guard !forecasts.isEmpty else { return nil }

    let before = forecasts.filter { $0.time <= date }.max { $0.time < $1.time }
    let after = forecasts.filter { $0.time > date }.min { $0.time < $1.time }

    guard let before, let after,
      date.timeIntervalSince(before.time) < tolerance,
      after.time.timeIntervalSince(date) < tolerance
    else {
      return nearestForecast(in: forecasts, at: date, tolerance: tolerance)
    }

    let span = after.time.timeIntervalSince(before.time)
    guard span > 0 else { return (before.cloudCover, before.precipitationProbability) }
    let ratio = date.timeIntervalSince(before.time) / span

    return (
      cloudCover: lerp(before.cloudCover, after.cloudCover, ratio),
      precipitationProbability: lerp(
        before.precipitationProbability, after.precipitationProbability, ratio)
    )
  }

  private static func lerp(_ from: Int, _ to: Int, _ ratio: Double) -> Int {
    Int((Double(from) + (Double(to) - Double(from)) * ratio).rounded())
  }

  /// forecasts の中から date に最も近い時刻の雲量・降水確率を返す。
  /// forecasts が空、または最近傍でも tolerance を超えて離れている場合は nil。
  /// 0 を返さないのは、呼び出し側が「快晴」と誤って表示しないようにするため。
  ///
  /// 画面が使うのは補間した値（`interpolatedForecast`）で、こちらは前後が揃わないとき
  /// （予報範囲の端・欠測）にそれが落ちてくる先。tolerance の判定は両者で共通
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
