import Foundation
import Testing

@testable import SunPosWeather

struct SolarCalculatorTests {
  private let tokyoLatitude = 35.6812
  private let tokyoLongitude = 139.7671

  @Test func summerSolsticeHasLongDaylight() {
    withJSTDefault {
      let date = referenceDate(year: 2026, month: 6, day: 21)
      let times = SolarCalculator.sunTimes(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date)

      guard let sunrise = times.sunrise, let sunset = times.sunset else {
        Issue.record("この緯度では夏至に日の出・日の入りが両方存在するはず")
        return
      }
      let daylightHours = sunset.timeIntervalSince(sunrise) / 3600
      // 東京の夏至の昼の長さは約14時間25分
      #expect(abs(daylightHours - 14.42) < 0.3)
    }
  }

  @Test func winterSolsticeHasShortDaylight() {
    withJSTDefault {
      let date = referenceDate(year: 2026, month: 12, day: 21)
      let times = SolarCalculator.sunTimes(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date)

      guard let sunrise = times.sunrise, let sunset = times.sunset else {
        Issue.record("この緯度では冬至に日の出・日の入りが両方存在するはず")
        return
      }
      let daylightHours = sunset.timeIntervalSince(sunrise) / 3600
      // 東京の冬至の昼の長さは約9時間45分
      #expect(abs(daylightHours - 9.75) < 0.3)
    }
  }

  @Test func sunriseElevationCrossesThreshold() {
    withJSTDefault {
      let date = referenceDate(year: 2026, month: 3, day: 20)
      let times = SolarCalculator.sunTimes(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date)
      guard let sunrise = times.sunrise else {
        Issue.record("春分には日の出が存在するはず")
        return
      }
      let before = SolarCalculator.position(
        latitude: tokyoLatitude, longitude: tokyoLongitude,
        date: sunrise.addingTimeInterval(-120)
      ).elevation
      let after = SolarCalculator.position(
        latitude: tokyoLatitude, longitude: tokyoLongitude,
        date: sunrise.addingTimeInterval(120)
      ).elevation
      #expect(before < -0.833)
      #expect(after > -0.833)
    }
  }

  @Test func goldenHourWindowsFallWithinDaylight() {
    withJSTDefault {
      let date = referenceDate(year: 2026, month: 6, day: 21)
      let times = SolarCalculator.sunTimes(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date)
      let windows = SolarCalculator.goldenHourWindows(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date)

      guard let sunrise = times.sunrise, let sunset = times.sunset else {
        Issue.record("この緯度では夏至に日の出・日の入りが両方存在するはず")
        return
      }
      // 朝夕それぞれ1つずつ、ゴールデンタイム区間が見つかるはず
      #expect(windows.count == 2)
      for window in windows {
        #expect(window.start >= sunrise.addingTimeInterval(-600))
        #expect(window.end <= sunset.addingTimeInterval(600))
      }
    }
  }

  /// 稜線の遮蔽は日の出を遅らせ日の入りを早める。日の出側と日の入り側は独立に効く
  @Test func ridgeElevationShortensDaylightOnEachSideIndependently() {
    withJSTDefault {
      let date = referenceDate(year: 2026, month: 3, day: 21)
      let flat = SolarCalculator.sunTimes(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date)
      let westRidge = SolarCalculator.sunTimes(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date, sunsetRidge: 10)

      guard let flatRise = flat.sunrise, let flatSet = flat.sunset,
        let ridgeRise = westRidge.sunrise, let ridgeSet = westRidge.sunset
      else {
        Issue.record("東京の春分には日の出・日の入りが両方存在するはず")
        return
      }

      // 日の入り側だけに稜線を置いたので、日の出は動かない
      #expect(abs(ridgeRise.timeIntervalSince(flatRise)) < 1)
      // 春分の東京では太陽が沈む前後の仰角変化はおよそ 12°/h なので、10° の稜線は 45 分以上早める
      let earlier = flatSet.timeIntervalSince(ridgeSet) / 60
      #expect(earlier > 45)
      #expect(earlier < 90)
    }
  }

  private func referenceDate(year: Int, month: Int, day: Int) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    var comps = DateComponents()
    comps.year = year
    comps.month = month
    comps.day = day
    comps.hour = 12
    return cal.date(from: comps)!
  }

  /// SolarCalculator.sunTimes は Calendar.current（システムのデフォルトタイムゾーン）で
  /// 「その日」の範囲を決定するため、テスト実行環境のタイムゾーンに依存せず
  /// 決定的に検証できるよう一時的に Asia/Tokyo に固定する
  private func withJSTDefault(_ body: () -> Void) {
    let original = NSTimeZone.default
    NSTimeZone.default = TimeZone(identifier: "Asia/Tokyo")!
    defer { NSTimeZone.default = original }
    body()
  }
}
