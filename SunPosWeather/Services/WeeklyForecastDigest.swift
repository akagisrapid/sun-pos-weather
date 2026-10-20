import Foundation

/// 1日分の予報を1行に畳んだ要約。地点を「探している」段階で、日ごとの当たりを付けるためのもの。
///
/// 値がすべて Optional なのは、予報の無い日を 0 と混同しないため（docs/design-notes.md
/// 「予報の『無い』を 0 と混同しない」）。7日先の翌日以降は行そのものが作られない
struct DailyForecastSummary: Identifiable {
  var id: Date { day }
  /// その日の 0 時（カレンダーの日境界）
  let day: Date
  /// **日中（日の出〜日の入り）の**雲量平均。夜間を含めると、撮影に関係のない時間帯で数字が薄まる
  let daytimeCloudCover: Int?
  /// 日中で最も高い降水確率。平均だと「夕方だけ強く降る」日が均されて消える
  let maxPrecipitationChance: Int?
  /// 日中で最も悪い視程。霞む時間帯が一度でもあるかを見る
  let minVisibilityMeters: Double?
  /// 集計に使えた日中の予報点の数。0 は「その日の日中の予報が無い」
  let sampleCount: Int
}

/// 週間予報を日単位に畳む。
///
/// 地図で地点を探している段階では、時刻ごとの光の向きより先に「そもそも今週どの日に
/// 行けるのか」を知りたい。時間別の予報をそのまま見せると 168 行になるので、
/// **日中だけを対象に**日ごとへ畳む。
enum WeeklyForecastDigest {
  /// - Parameters:
  ///   - latitude/longitude: 日の出・日の入りの算出に使う。緯度によって日中の長さが大きく変わるため、
  ///     固定の時間帯（6〜18時など）で切ると高緯度・冬季でずれる
  ///   - calendar: 日の区切り。**地点の現地タイムゾーンのもの**（`ShootingSpot.calendar`）を渡す
  ///   - dayLimit: 返す日数の上限。WeatherKit の取得範囲が7日なので既定も7
  static func summaries<F: ForecastPoint>(
    from forecasts: [F], latitude: Double, longitude: Double,
    calendar: Calendar = .current, dayLimit: Int = 7
  ) -> [DailyForecastSummary] {
    guard !forecasts.isEmpty else { return [] }

    let grouped = Dictionary(grouping: forecasts) { calendar.startOfDay(for: $0.time) }

    return grouped.keys.sorted().prefix(dayLimit).map { day in
      let daytime = daytimePoints(
        grouped[day] ?? [], on: day, latitude: latitude, longitude: longitude,
        timeZone: calendar.timeZone)

      guard !daytime.isEmpty else {
        return DailyForecastSummary(
          day: day, daytimeCloudCover: nil, maxPrecipitationChance: nil,
          minVisibilityMeters: nil, sampleCount: 0)
      }

      let visibilities = daytime.compactMap(\.visibilityMeters)
      return DailyForecastSummary(
        day: day,
        daytimeCloudCover: Int(
          (Double(daytime.reduce(0) { $0 + $1.cloudCover }) / Double(daytime.count)).rounded()),
        maxPrecipitationChance: daytime.map(\.precipitationProbability).max(),
        minVisibilityMeters: visibilities.min(),
        sampleCount: daytime.count
      )
    }
  }

  /// その日の日の出〜日の入りに収まる予報点。白夜・極夜で日の出入りが定まらない日や、
  /// 日中の予報が1点も無い日は、その日の全予報にフォールバックする
  /// （空の要約を返すと「予報が無い日」と区別できなくなる）
  private static func daytimePoints<F: ForecastPoint>(
    _ points: [F], on day: Date, latitude: Double, longitude: Double, timeZone: TimeZone
  ) -> [F] {
    // 日の出・日の入りの算出には正午を渡す。0 時だと前日側の日の出を拾う実装差に巻き込まれる
    let noon = day.addingTimeInterval(12 * 3600)
    let times = SolarCalculator.sunTimes(
      latitude: latitude, longitude: longitude, date: noon, timeZone: timeZone)
    guard let sunrise = times.sunrise, let sunset = times.sunset else { return points }

    let daytime = points.filter { $0.time >= sunrise && $0.time <= sunset }
    return daytime.isEmpty ? points : daytime
  }
}
