import Foundation
import Testing

@testable import SunPosWeather

struct ScoreCalculatorTests {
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

  @Test func bestScorePicksLowCloudCoverAmongCandidates() {
    let spot = makeSpot()
    let (cal, day) = jstDay(year: 2026, month: 6, day: 21)

    let hours = [5, 8, 12, 17]
    let clouds = [10, 80, 90, 5]
    for (h, cloud) in zip(hours, clouds) {
      let t = cal.date(byAdding: .hour, value: h, to: day)!
      let forecast = HourlyForecast(time: t, cloudCover: cloud, precipitationProbability: 0)
      forecast.spot = spot
      spot.forecasts.append(forecast)
    }

    let best = ScoreCalculator.bestScore(for: spot, on: day)
    #expect(best != nil)
    if let best {
      #expect(best.cloudCover <= 10)
    }
  }

  @Test func scoresForOtherDayAreExcluded() {
    let spot = makeSpot()
    let (cal, day1) = jstDay(year: 2026, month: 6, day: 21, hour: 8)
    let day2 = cal.date(byAdding: .day, value: 1, to: day1)!

    let f1 = HourlyForecast(time: day1, cloudCover: 20, precipitationProbability: 0)
    f1.spot = spot
    spot.forecasts.append(f1)
    let f2 = HourlyForecast(time: day2, cloudCover: 20, precipitationProbability: 0)
    f2.spot = spot
    spot.forecasts.append(f2)

    let scores = ScoreCalculator.scores(for: spot, on: day1)
    #expect(scores.count == 1)
    #expect(scores.first?.time == day1)
  }

  @Test func bestScoreIsNilWhenNoForecasts() {
    let spot = makeSpot()
    let best = ScoreCalculator.bestScore(for: spot, on: Date())
    #expect(best == nil)
  }
}
