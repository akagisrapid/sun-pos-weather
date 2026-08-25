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
  /// 水平視程（メートル）。雲量と同じく、無い時刻は nil のまま扱う
  let visibilityMeters: Double?
  /// WeatherKit の天気コード（rawValue）。文言は `ForecastCondition.label(for:)` が組み立てる
  let conditionCode: String?

  init(
    time: Date, sunAzimuth: Double, sunElevation: Double,
    cloudCover: Int?, precipitationProbability: Int?,
    visibilityMeters: Double? = nil, conditionCode: String? = nil
  ) {
    self.time = time
    self.sunAzimuth = sunAzimuth
    self.sunElevation = sunElevation
    self.cloudCover = cloudCover
    self.precipitationProbability = precipitationProbability
    self.visibilityMeters = visibilityMeters
    self.conditionCode = conditionCode
  }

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

/// ある時刻について予報から読み出した値。雲量だけを返していたところに視程・天気コードが
/// 加わったため、タプルではなく名前のある型にしてある
struct ForecastValue {
  let cloudCover: Int
  let precipitationProbability: Int
  let visibilityMeters: Double?
  let conditionCode: String?

  init(
    cloudCover: Int, precipitationProbability: Int,
    visibilityMeters: Double? = nil, conditionCode: String? = nil
  ) {
    self.cloudCover = cloudCover
    self.precipitationProbability = precipitationProbability
    self.visibilityMeters = visibilityMeters
    self.conditionCode = conditionCode
  }

  init(_ point: some ForecastPoint) {
    self.init(
      cloudCover: point.cloudCover,
      precipitationProbability: point.precipitationProbability,
      visibilityMeters: point.visibilityMeters,
      conditionCode: point.conditionCode)
  }
}

enum SunConditionCalculator {
  static func condition(
    latitude: Double, longitude: Double, date: Date,
    cloudCover: Int?, precipitationProbability: Int? = nil,
    visibilityMeters: Double? = nil, conditionCode: String? = nil
  ) -> SunCondition {
    let solar = SolarCalculator.position(latitude: latitude, longitude: longitude, date: date)
    return SunCondition(
      time: date,
      sunAzimuth: solar.azimuth,
      sunElevation: solar.elevation,
      cloudCover: cloudCover,
      precipitationProbability: precipitationProbability,
      visibilityMeters: visibilityMeters,
      conditionCode: conditionCode
    )
  }

  /// 予報から読み出した値をそのまま `SunCondition` に載せる。
  /// 引数を1つずつ書き写す形だと、値が増えたときに渡し忘れた画面だけ情報が欠ける
  static func condition(
    latitude: Double, longitude: Double, date: Date, forecast: ForecastValue?
  ) -> SunCondition {
    condition(
      latitude: latitude, longitude: longitude, date: date,
      cloudCover: forecast?.cloudCover,
      precipitationProbability: forecast?.precipitationProbability,
      visibilityMeters: forecast?.visibilityMeters,
      conditionCode: forecast?.conditionCode)
  }

  /// 指定した日の 1 時間ごとの太陽・天気状況。
  ///
  /// 時間軸は forecasts ではなく**時刻から作る**。予報を並べる実装だと 8 日目以降
  /// （＝予報が無い日）は行がゼロになり、任意の日付で計算できるはずの太陽位置まで
  /// 消える。雲量は該当時刻の予報が無ければ nil（＝予報なし）で出る
  static func conditions(for spot: ShootingSpot, on day: Date) -> [SunCondition] {
    let cal = Calendar.current
    let start = cal.startOfDay(for: day)
    // 24 回固定ではなくその日の実際の長さで回す（夏時間の切り替え日は 23 / 25 時間）
    let end = start.addingTimeInterval(Double(cal.minutesInDay(containing: day)) * 60)
    var times: [Date] = []
    var t = start
    while t < end {
      times.append(t)
      guard let next = cal.date(byAdding: .hour, value: 1, to: t) else { break }
      t = next
    }
    return times.map { condition(for: spot, at: $0) }
  }

  /// 指定した日時ちょうどの太陽・天気状況。雲量/降水確率は forecasts から最も近い時刻（1時間以内）を
  /// 採用し、該当が無ければ nil（＝予報範囲外）
  static func condition(for spot: ShootingSpot, at date: Date) -> SunCondition {
    condition(
      latitude: spot.latitude, longitude: spot.longitude, date: date,
      forecast: interpolatedForecast(in: spot.forecasts, at: date))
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
  /// 天気コードのような**分類は補間しない**。「晴れ」と「霧」の中間は存在しないので、
  /// 近い側の予報のものをそのまま採る
  static func interpolatedForecast<F: ForecastPoint>(
    in forecasts: [F], at date: Date, tolerance: TimeInterval = 3600
  ) -> ForecastValue? {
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
    guard span > 0 else { return ForecastValue(before) }
    let ratio = date.timeIntervalSince(before.time) / span
    let nearer = ratio < 0.5 ? before : after

    return ForecastValue(
      cloudCover: lerp(before.cloudCover, after.cloudCover, ratio),
      precipitationProbability: lerp(
        before.precipitationProbability, after.precipitationProbability, ratio),
      visibilityMeters: lerp(before.visibilityMeters, after.visibilityMeters, ratio),
      conditionCode: nearer.conditionCode
    )
  }

  private static func lerp(_ from: Int, _ to: Int, _ ratio: Double) -> Int {
    Int((Double(from) + (Double(to) - Double(from)) * ratio).rounded())
  }

  /// 片側の視程が欠けているときは補間せず、値のある側をそのまま使う。
  /// 欠けた側を 0 と見なすと「濃霧」を作り出してしまう
  private static func lerp(_ from: Double?, _ to: Double?, _ ratio: Double) -> Double? {
    guard let from else { return to }
    guard let to else { return from }
    return from + (to - from) * ratio
  }

  /// forecasts の中から date に最も近い時刻の雲量・降水確率を返す。
  /// forecasts が空、または最近傍でも tolerance を超えて離れている場合は nil。
  /// 0 を返さないのは、呼び出し側が「快晴」と誤って表示しないようにするため。
  ///
  /// 画面が使うのは補間した値（`interpolatedForecast`）で、こちらは前後が揃わないとき
  /// （予報範囲の端・欠測）にそれが落ちてくる先。tolerance の判定は両者で共通
  static func nearestForecast<F: ForecastPoint>(
    in forecasts: [F], at date: Date, tolerance: TimeInterval = 3600
  ) -> ForecastValue? {
    guard !forecasts.isEmpty else { return nil }
    let nearest = forecasts.min {
      abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date))
    }
    guard let nearest, abs(nearest.time.timeIntervalSince(date)) < tolerance else { return nil }
    return ForecastValue(nearest)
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
