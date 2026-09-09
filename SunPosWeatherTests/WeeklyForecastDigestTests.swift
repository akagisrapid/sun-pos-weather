import Foundation
import Testing

@testable import SunPosWeather

struct WeeklyForecastDigestTests {
  private let tokyoLatitude = 35.6812
  private let tokyoLongitude = 139.7671

  private func jstCalendar() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    return cal
  }

  /// 6月21日（夏至前後）の東京は日の出 4:25 / 日の入り 19:00 あたり
  private func summerDay(_ cal: Calendar) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 6, day: 21))!
  }

  private func sample(_ cal: Calendar, day: Date, hour: Int, cloud: Int, rain: Int = 0)
    -> ForecastSample
  {
    ForecastSample(
      time: cal.date(byAdding: .hour, value: hour, to: day)!,
      cloudCover: cloud, precipitationProbability: rain)
  }

  /// 夜間を含めて平均すると、撮影に関係のない時間帯で数字が薄まる。
  /// 深夜の快晴で日中の曇りが打ち消される状態を防ぐ
  @Test func averageCoversDaytimeOnly() throws {
    try withJSTDefault {
      let cal = jstCalendar()
      let day = summerDay(cal)
      let forecasts = [
        sample(cal, day: day, hour: 1, cloud: 0),  // 夜（除外される）
        sample(cal, day: day, hour: 2, cloud: 0),  // 夜（除外される）
        sample(cal, day: day, hour: 10, cloud: 80),
        sample(cal, day: day, hour: 14, cloud: 60),
        sample(cal, day: day, hour: 23, cloud: 0),  // 夜（除外される）
      ]

      let summaries = WeeklyForecastDigest.summaries(
        from: forecasts, latitude: tokyoLatitude, longitude: tokyoLongitude, calendar: cal)
      let today = try #require(summaries.first)

      #expect(today.sampleCount == 2)
      #expect(today.daytimeCloudCover == 70)
    }
  }

  /// 降水確率は平均ではなく最大。平均だと「夕方だけ強く降る」日が均されて消える
  @Test func precipitationIsTheWorstOfTheDay() throws {
    try withJSTDefault {
      let cal = jstCalendar()
      let day = summerDay(cal)
      let forecasts = [
        sample(cal, day: day, hour: 8, cloud: 30, rain: 0),
        sample(cal, day: day, hour: 12, cloud: 40, rain: 10),
        sample(cal, day: day, hour: 17, cloud: 90, rain: 80),
      ]

      let summary = try #require(
        WeeklyForecastDigest.summaries(
          from: forecasts, latitude: tokyoLatitude, longitude: tokyoLongitude, calendar: cal
        ).first)
      #expect(summary.maxPrecipitationChance == 80)
    }
  }

  @Test func summariesAreSortedAndLimitedToTheForecastRange() {
    withJSTDefault {
      let cal = jstCalendar()
      let day = summerDay(cal)
      // 10日分（予報範囲より長い）を逆順に渡す
      let forecasts = (0..<10).reversed().map { offset in
        sample(cal, day: cal.date(byAdding: .day, value: offset, to: day)!, hour: 12, cloud: 50)
      }

      let summaries = WeeklyForecastDigest.summaries(
        from: forecasts, latitude: tokyoLatitude, longitude: tokyoLongitude, calendar: cal)

      #expect(summaries.count == 7)
      let days = summaries.map(\.day)
      #expect(days == days.sorted())
    }
  }

  /// 日中の予報が1点も無い日は、その日の全予報にフォールバックする。
  /// 空の要約を返すと「予報が無い日」と見分けが付かなくなる
  @Test func dayWithOnlyNightForecastsStillReportsSomething() throws {
    try withJSTDefault {
      let cal = jstCalendar()
      let day = summerDay(cal)
      let forecasts = [sample(cal, day: day, hour: 22, cloud: 40)]

      let summary = try #require(
        WeeklyForecastDigest.summaries(
          from: forecasts, latitude: tokyoLatitude, longitude: tokyoLongitude, calendar: cal
        ).first)
      #expect(summary.sampleCount == 1)
      #expect(summary.daytimeCloudCover == 40)
    }
  }

  @Test func emptyForecastsProduceNoRows() {
    #expect(
      WeeklyForecastDigest.summaries(
        from: [ForecastSample](), latitude: tokyoLatitude, longitude: tokyoLongitude
      ).isEmpty)
  }

  /// WeeklyForecastDigest は SolarCalculator.sunTimes 経由で Calendar.current
  /// （システムのデフォルトタイムゾーン）に依存するため、テスト実行環境のタイムゾーンに
  /// 依存せず決定的に検証できるよう一時的に Asia/Tokyo に固定する
  private func withJSTDefault<T>(_ body: () throws -> T) rethrows -> T {
    let original = NSTimeZone.default
    NSTimeZone.default = TimeZone(identifier: "Asia/Tokyo")!
    defer { NSTimeZone.default = original }
    return try body()
  }
}
