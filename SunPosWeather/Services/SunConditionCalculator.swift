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
    case ..<(-18): return String(localized: "夜")
    case ..<(-12): return String(localized: "天文薄明")
    case ..<(-6): return String(localized: "航海薄明")
    case ..<0: return String(localized: "ブルーアワー")
    case ..<5: return String(localized: "日の出入り前後")
    case ..<20: return String(localized: "ゴールデンタイム")
    case ..<45: return String(localized: "日中")
    default: return String(localized: "高い太陽")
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

/// 同じ入射区分（順光・サイド光・逆光）が続く時間帯
struct IncidenceWindow: Identifiable {
  let interval: DateInterval
  let group: LightGeometry.IncidenceGroup
  var id: Date { interval.start }
}

/// ある月（代表日は 15 日）の 1 日ぶんの入射区分の時間帯
struct MonthlyIncidence: Identifiable {
  let month: Int
  let windows: [IncidenceWindow]
  var id: Int { month }
}

enum SunConditionCalculator {
  /// 1 年ぶんの光の巡りを、月ごと（各月 15 日）の入射区分の時間帯へ畳む。
  ///
  /// **日をまたぐ比較に意味が出るのは月・季節の単位。** 1 週間では太陽の方位は 0.7〜4.4° しか
  /// 動かず（東京で実測）、45° 刻みの入射区分はまず変わらない。だから 7 日 × 時刻のグリッドは
  /// 撤回してある。月単位なら太陽の通り道そのものが動くので、「順光になる時間帯がいつからいつへ
  /// ずれていくか」＝どの季節に行くべきかが読める。
  ///
  /// **雲量は載せない。** 予報は取得時点から 7 日先までしか無く、年間の枠には入らない。
  /// 光の向きは天気と無関係に決まるので、この画面は光の向きだけを扱う。
  ///
  /// - Parameter cameraAzimuth: **nil（未設定）では空を返す**（`incidenceWindows` と同じ理由）
  static func monthlyIncidenceWindows(
    latitude: Double, longitude: Double, cameraAzimuth: Double?, year: Int,
    calendar: Calendar = .current, stepMinutes: Int = 15
  ) -> [MonthlyIncidence] {
    guard cameraAzimuth != nil else { return [] }
    return (1...12).compactMap { month in
      let components = DateComponents(year: year, month: month, day: 15, hour: 0, minute: 0)
      guard let dayStart = calendar.date(from: components) else { return nil }
      // 終端（翌 0 時）まで含めるのは、最後の時間帯を 24 時で閉じるため
      let conditions = stride(from: 0, through: 24 * 60, by: stepMinutes).map { minute in
        condition(
          latitude: latitude, longitude: longitude,
          date: dayStart.addingTimeInterval(Double(minute) * 60), cloudCover: nil)
      }
      return MonthlyIncidence(
        month: month,
        windows: incidenceWindows(in: conditions, cameraAzimuth: cameraAzimuth))
    }
  }

  /// 1 日分の条件列を、光の入射区分が続く時間帯へ畳む。
  ///
  /// **「いつ順光か」を時刻を送って探させないためのもの。** スライダーを手で動かして
  /// 光の向きが変わる瞬間を見つけるのは、1 日 96 コマを 1 コマずつ確かめるのと同じことで、
  /// 雲量の推移と重ねて読む（＝このアプリの目的）以前の手間になっていた。
  ///
  /// 太陽位置を計算し直さず、画面がすでに持っている条件列をそのまま畳む。日付を変えたときに
  /// 96 点の太陽位置を計算するのは `InteractiveSimulatorView` 側で済んでいるので、
  /// ここを走らせ直しても掛かるのは方位の引き算だけ（3D を回すたびに区分が変わるため、
  /// 保持ではなく都度の計算にしてある）。
  ///
  /// - Parameters:
  ///   - cameraAzimuth: **nil（未設定）では空を返す。** 既定の 0° で代用すると、
  ///     決めてもいない向きを根拠に「順光の時間帯」を並べることになる
  ///   - sunriseRidge, sunsetRidge: 稜線（山・ビルなどの遮蔽物）の仰角。既定 0 は「遮蔽なし」
  /// - Returns: 時間帯は隣どうしが接する。区分が切り替わる瞬間はサンプル間隔ぶん
  ///   （呼び出し側が 15 分刻みなら ±15 分）曖昧なので、境目に隙間を作らず次の区分へ渡す。
  ///   太陽が地平線下・稜線に隠れている間は区分そのものが無いので、時間帯も作らない
  static func incidenceWindows(
    in conditions: [SunCondition], cameraAzimuth: Double?,
    sunriseRidge: Double = 0, sunsetRidge: Double = 0
  ) -> [IncidenceWindow] {
    guard let cameraAzimuth else { return [] }
    let sorted = conditions.sorted { $0.time < $1.time }
    var windows: [IncidenceWindow] = []
    var runStart: Date?
    var runGroup: LightGeometry.IncidenceGroup?

    func close(at end: Date) {
      guard let start = runStart, let group = runGroup, end > start else { return }
      windows.append(IncidenceWindow(interval: DateInterval(start: start, end: end), group: group))
    }

    for condition in sorted {
      let occluded = LightGeometry.isOccludedByRidge(
        sunAzimuth: condition.sunAzimuth, sunElevation: condition.sunElevation,
        sunriseRidge: sunriseRidge, sunsetRidge: sunsetRidge)
      let group = LightGeometry.illumination(
        cameraAzimuth: cameraAzimuth, sunAzimuth: condition.sunAzimuth,
        sunElevation: condition.sunElevation, isOccludedByRidge: occluded
      ).incidence?.group
      guard group != runGroup else { continue }
      close(at: condition.time)
      runStart = group == nil ? nil : condition.time
      runGroup = group
    }
    if let last = sorted.last { close(at: last.time) }
    return windows
  }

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

  /// 指定した日（同じカレンダー日）の forecasts のみに絞った時系列の太陽・天気状況
  static func conditions(for spot: ShootingSpot, on day: Date) -> [SunCondition] {
    let cal = spot.calendar
    let dayForecasts = spot.forecasts.filter { cal.isDate($0.time, inSameDayAs: day) }
    return conditions(for: spot, forecasts: dayForecasts)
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

  static func conditions(for spot: ShootingSpot, forecasts: [HourlyForecast]) -> [SunCondition] {
    forecasts.map { forecast in
      condition(
        latitude: spot.latitude, longitude: spot.longitude, date: forecast.time,
        forecast: ForecastValue(forecast)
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
    guard let cover else { return String(localized: "予報なし") }
    switch cover {
    case ..<20: return String(localized: "快晴")
    case ..<50: return String(localized: "晴れ")
    case ..<80: return String(localized: "曇りがち")
    default: return String(localized: "曇り")
    }
  }
}
