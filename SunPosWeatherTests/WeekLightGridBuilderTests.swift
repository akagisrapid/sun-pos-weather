import Foundation
import Testing

@testable import SunPosWeather

struct WeekLightGridBuilderTests {
  private let tokyoLatitude = 35.6812
  private let tokyoLongitude = 139.7671

  private func jstCalendar() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    return cal
  }

  private func summerDay(_ cal: Calendar) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 6, day: 21))!
  }

  @Test func gridCoversSevenDaysOfTheSameHours() throws {
    let cal = jstCalendar()
    let days = WeekLightGridBuilder.days(
      latitude: tokyoLatitude, longitude: tokyoLongitude, cameraAzimuth: 90,
      forecasts: [ForecastSample](), from: summerDay(cal), hours: 6...18, calendar: cal)

    #expect(days.count == 7)
    #expect(days.allSatisfy { $0.cells.count == 13 })
    // 行はすべて同じ時刻の並び（列がずれるとグリッドとして読めない）
    let hours = try #require(days.first?.cells.map(\.hour))
    #expect(days.allSatisfy { $0.cells.map(\.hour) == hours })
  }

  /// 予報が無い時刻のマスは nil のまま。0（快晴）で埋めると、7日より先が
  /// 「快晴が続く週」に見えてしまう
  @Test func cellsWithoutForecastKeepNilCloudCover() throws {
    let cal = jstCalendar()
    let day = summerDay(cal)
    // 初日の 12 時だけ予報を置く
    let forecasts = [
      ForecastSample(
        time: cal.date(byAdding: .hour, value: 12, to: day)!, cloudCover: 65,
        precipitationProbability: 0)
    ]

    let days = WeekLightGridBuilder.days(
      latitude: tokyoLatitude, longitude: tokyoLongitude, cameraAzimuth: 90,
      forecasts: forecasts, from: day, hours: 6...18, calendar: cal)

    let firstDay = try #require(days.first)
    let noon = try #require(firstDay.cells.first { $0.hour == 12 })
    #expect(noon.cloudCover == 65)

    let lastDay = try #require(days.last)
    #expect(lastDay.cells.allSatisfy { $0.cloudCover == nil })
  }

  /// 入射区分はカメラ向きが基準。東を向いたカメラは、朝の東からの光では逆光になり、
  /// 夕方の西からの光では順光になる
  @Test func incidenceFollowsTheRegisteredCameraHeading() throws {
    let cal = jstCalendar()
    let days = WeekLightGridBuilder.days(
      latitude: tokyoLatitude, longitude: tokyoLongitude, cameraAzimuth: 90,
      forecasts: [ForecastSample](), from: summerDay(cal), hours: 6...18, calendar: cal)

    let cells = try #require(days.first?.cells)
    let morning = try #require(cells.first { $0.hour == 7 })
    let evening = try #require(cells.first { $0.hour == 17 })

    #expect(morning.illumination.incidence?.family == .back)
    #expect(evening.illumination.incidence?.family == .front)
  }

  /// 24 時間すべてを並べると大半が夜のマスになり、固定枠にすると季節と緯度でずれる
  @Test func daylightHoursBracketTheWeeksSun() {
    let cal = jstCalendar()
    let summer = WeekLightGridBuilder.daylightHours(
      latitude: tokyoLatitude, longitude: tokyoLongitude, from: summerDay(cal), calendar: cal)
    let winter = WeekLightGridBuilder.daylightHours(
      latitude: tokyoLatitude, longitude: tokyoLongitude,
      from: cal.date(from: DateComponents(year: 2026, month: 12, day: 21))!, calendar: cal)

    // 夏至の東京は 4:25 頃に日の出、19:00 頃に日の入り（余白1時間を含む）
    #expect(summer.lowerBound <= 4)
    #expect(summer.upperBound >= 19)
    // 冬は日が短いぶん、並べる列も狭くなる
    #expect(winter.lowerBound > summer.lowerBound)
    #expect(winter.upperBound < summer.upperBound)
    #expect(summer.lowerBound >= 0 && summer.upperBound <= 23)
  }

  /// 8 区分を小さなマスに塗り分けても読めないので左右をまとめる。
  /// まとめても順光→逆光の順序は壊れない
  @Test func incidenceFamilyDropsOnlyTheLeftRightDistinction() {
    #expect(LightGeometry.Incidence.front.family == .front)
    #expect(LightGeometry.Incidence.frontLeft.family == LightGeometry.Incidence.frontRight.family)
    #expect(LightGeometry.Incidence.sideLeft.family == LightGeometry.Incidence.sideRight.family)
    #expect(LightGeometry.Incidence.backLeft.family == LightGeometry.Incidence.backRight.family)
    #expect(LightGeometry.Incidence.back.family == .back)

    // 順光から逆光へ単調に並ぶこと（色のグラデーションはこの順序に対応させている）
    let order = LightGeometry.IncidenceFamily.allCases.map(\.rawValue)
    #expect(order == order.sorted())
  }
}
