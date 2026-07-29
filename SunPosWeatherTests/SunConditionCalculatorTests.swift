import Foundation
import Testing

@testable import SunPosWeather

struct SunConditionCalculatorTests {
  private let tokyoLatitude = 35.6812
  private let tokyoLongitude = 139.7671

  private func makeSpot(cameraAzimuth: Double = 90) -> ShootingSpot {
    ShootingSpot(
      name: "Test Spot", latitude: tokyoLatitude, longitude: tokyoLongitude,
      subjectAzimuth: 0, cameraAzimuth: cameraAzimuth
    )
  }

  private func jstDay(year: Int, month: Int, day: Int, hour: Int = 0) -> (Calendar, Date) {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    let date = cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    return (cal, date)
  }

  @Test func conditionsForOtherDayAreExcluded() {
    let spot = makeSpot()
    let (cal, day1) = jstDay(year: 2026, month: 6, day: 21, hour: 8)
    let day2 = cal.date(byAdding: .day, value: 1, to: day1)!

    let f1 = HourlyForecast(time: day1, cloudCover: 20, precipitationProbability: 0)
    f1.spot = spot
    spot.forecasts.append(f1)
    let f2 = HourlyForecast(time: day2, cloudCover: 20, precipitationProbability: 0)
    f2.spot = spot
    spot.forecasts.append(f2)

    let conditions = SunConditionCalculator.conditions(for: spot, on: day1)
    #expect(conditions.count == 1)
    #expect(conditions.first?.time == day1)
  }

  @Test func nearestForecastWithinToleranceIsUsed() {
    let spot = makeSpot()
    let (cal, day) = jstDay(year: 2026, month: 6, day: 21, hour: 8)
    let forecastTime = cal.date(byAdding: .minute, value: 20, to: day)!
    let forecast = HourlyForecast(
      time: forecastTime, cloudCover: 42, precipitationProbability: 15)
    forecast.spot = spot
    spot.forecasts.append(forecast)

    let nearest = SunConditionCalculator.nearestForecast(in: spot.forecasts, at: day)
    #expect(nearest?.cloudCover == 42)
    #expect(nearest?.precipitationProbability == 15)
  }

  /// tolerance を超えて離れた予報しか無い場合は nil を返す。
  /// 0 を返すと呼び出し側が「雲量 0%（快晴）」と表示してしまうため
  @Test func nearestForecastBeyondToleranceReturnsNil() {
    let spot = makeSpot()
    let (cal, day) = jstDay(year: 2026, month: 6, day: 21, hour: 8)
    let farTime = cal.date(byAdding: .hour, value: 5, to: day)!
    let forecast = HourlyForecast(time: farTime, cloudCover: 90, precipitationProbability: 80)
    forecast.spot = spot
    spot.forecasts.append(forecast)

    #expect(SunConditionCalculator.nearestForecast(in: spot.forecasts, at: day) == nil)
  }

  /// 地図プレビュー（未登録座標）は SwiftData に保存しない `ForecastSample` を渡すため、
  /// 永続化済みの予報と同じ最近傍判定が効くことを確認する
  @Test func nearestForecastWorksWithUnsavedSamples() {
    let (cal, day) = jstDay(year: 2026, month: 6, day: 21, hour: 8)
    let samples = [
      ForecastSample(
        time: cal.date(byAdding: .hour, value: -3, to: day)!, cloudCover: 10,
        precipitationProbability: 0),
      ForecastSample(
        time: cal.date(byAdding: .minute, value: 20, to: day)!, cloudCover: 65,
        precipitationProbability: 40),
    ]

    let nearest = SunConditionCalculator.nearestForecast(in: samples, at: day)
    #expect(nearest?.cloudCover == 65)
    #expect(nearest?.precipitationProbability == 40)
    #expect(SunConditionCalculator.nearestForecast(in: [ForecastSample](), at: day) == nil)
  }

  @Test func conditionForNoForecastsHasNilCloudCover() {
    let spot = makeSpot()
    let condition = SunConditionCalculator.condition(for: spot, at: Date())
    #expect(condition.cloudCover == nil)
    #expect(condition.precipitationProbability == nil)
  }

  @Test func cloudLabelAndIconDistinguishMissingForecastFromClearSky() {
    #expect(SunConditionCalculator.cloudLabel(0) == "快晴")
    #expect(SunConditionCalculator.cloudLabel(nil) == "予報なし")
    #expect(SunConditionCalculator.cloudIcon(0) == "sun.max")
    #expect(SunConditionCalculator.cloudIcon(nil) == "questionmark.circle")
  }

  /// 薄明は太陽が地平線より「下」にある時間帯を指す。
  /// 0〜5° を「薄明」と呼んでいた旧実装の取り違えに対する回帰テスト
  @Test func elevationPhaseLabelFollowsAstronomicalTwilightDefinition() {
    #expect(phaseLabel(forElevation: -25) == "夜")
    #expect(phaseLabel(forElevation: -15) == "天文薄明")
    #expect(phaseLabel(forElevation: -9) == "航海薄明")
    #expect(phaseLabel(forElevation: -3) == "ブルーアワー")
    #expect(phaseLabel(forElevation: 2) == "日の出入り前後")
    #expect(phaseLabel(forElevation: 12) == "ゴールデンタイム")
    #expect(phaseLabel(forElevation: 30) == "日中")
    #expect(phaseLabel(forElevation: 60) == "高い太陽")
  }

  @Test func isBelowHorizonMatchesSignOfElevation() {
    #expect(makeCondition(elevation: -0.5).isBelowHorizon)
    #expect(!makeCondition(elevation: 0.5).isBelowHorizon)
  }

  private func phaseLabel(forElevation elevation: Double) -> String {
    makeCondition(elevation: elevation).elevationPhaseLabel
  }

  private func makeCondition(elevation: Double) -> SunCondition {
    SunCondition(
      time: Date(), sunAzimuth: 180, sunElevation: elevation,
      cloudCover: nil, precipitationProbability: nil)
  }
}
