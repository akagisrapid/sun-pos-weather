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
    #expect(nearest.cloudCover == 42)
    #expect(nearest.precipitationProbability == 15)
  }

  @Test func nearestForecastBeyondToleranceFallsBackToZero() {
    let spot = makeSpot()
    let (cal, day) = jstDay(year: 2026, month: 6, day: 21, hour: 8)
    let farTime = cal.date(byAdding: .hour, value: 5, to: day)!
    let forecast = HourlyForecast(time: farTime, cloudCover: 90, precipitationProbability: 80)
    forecast.spot = spot
    spot.forecasts.append(forecast)

    let nearest = SunConditionCalculator.nearestForecast(in: spot.forecasts, at: day)
    #expect(nearest.cloudCover == 0)
    #expect(nearest.precipitationProbability == 0)
  }

  @Test func conditionForNoForecastsHasZeroCloudCover() {
    let spot = makeSpot()
    let condition = SunConditionCalculator.condition(for: spot, at: Date())
    #expect(condition.cloudCover == 0)
  }
}
