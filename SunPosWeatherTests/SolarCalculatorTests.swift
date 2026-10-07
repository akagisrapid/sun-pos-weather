import Foundation
import Testing

@testable import SunPosWeather

struct SolarCalculatorTests {
  private let tokyoLatitude = 35.6812
  private let tokyoLongitude = 139.7671
  private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

  @Test func summerSolsticeHasLongDaylight() {
    withJSTDefault {
      let date = referenceDate(year: 2026, month: 6, day: 21)
      let times = SolarCalculator.sunTimes(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date, timeZone: tokyo)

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
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date, timeZone: tokyo)

      guard let sunrise = times.sunrise, let sunset = times.sunset else {
        Issue.record("この緯度では冬至に日の出・日の入りが両方存在するはず")
        return
      }
      let daylightHours = sunset.timeIntervalSince(sunrise) / 3600
      // 東京の冬至の昼の長さは約9時間45分
      #expect(abs(daylightHours - 9.75) < 0.3)
    }
  }

  /// 昼の長さだけを見るテストでは、南中そのものがずれる誤り（均時差の計算ミス）を見逃す。
  /// 均時差が大きい2月（約 -14 分）と11月（約 +16 分）で、時刻そのものを国立天文台の
  /// 暦要項（2026年・東京の日出入）と照合する
  @Test(arguments: [
    (2026, 2, 10, "6:33", "17:17"),
    (2026, 11, 7, "6:08", "16:41"),
  ])
  func sunTimesMatchAlmanacWhenEquationOfTimeIsLarge(
    year: Int, month: Int, day: Int, sunrise: String, sunset: String
  ) {
    withJSTDefault {
      let times = SolarCalculator.sunTimes(
        latitude: tokyoLatitude, longitude: tokyoLongitude,
        date: referenceDate(year: year, month: month, day: day), timeZone: tokyo)
      #expect(minutesApart(times.sunrise, year, month, day, sunrise) < 3)
      #expect(minutesApart(times.sunset, year, month, day, sunset) < 3)
    }
  }

  @Test func sunriseElevationCrossesThreshold() {
    withJSTDefault {
      let date = referenceDate(year: 2026, month: 3, day: 20)
      let times = SolarCalculator.sunTimes(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date, timeZone: tokyo)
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
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date, timeZone: tokyo)
      let windows = SolarCalculator.goldenHourWindows(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date, timeZone: tokyo)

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
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date, timeZone: tokyo)
      let westRidge = SolarCalculator.sunTimes(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date, timeZone: tokyo, sunsetRidge: 10)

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

  /// AR でタップした画面上の点を方位・仰角へ戻す変換が、描画に使う変換の逆になっていること。
  /// ここが片方向でもずれると、軌道は正しい位置に描かれるのにタップだけが別の空を指す
  @Test func skyDirectionRoundTripsThroughWorldCoordinates() {
    for azimuth in stride(from: 0.0, to: 360.0, by: 37.0) {
      for elevation in [-2.0, 0.0, 12.5, 45.0, 80.0] {
        let direction = SunLightTransform.worldDirection(azimuth: azimuth, elevation: elevation)
        let back = SunLightTransform.azimuthElevation(from: direction)
        #expect(LightGeometry.angularDifference(back.azimuth, azimuth) < 0.01)
        #expect(abs(back.elevation - elevation) < 0.01)
      }
    }
  }

  /// 軌道は日の出から日の入りまで時刻順に並び、稜線の判定に使える仰角だけを含む
  @Test func dayTrackCoversDaylightInChronologicalOrder() {
    withJSTDefault {
      let date = referenceDate(year: 2026, month: 3, day: 21)
      let track = SolarCalculator.dayTrack(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: date, timeZone: tokyo)

      #expect(!track.isEmpty)
      #expect(zip(track, track.dropFirst()).allSatisfy { $0.time < $1.time })
      #expect(track.allSatisfy { $0.elevation >= -2 })
      // 春分の東京は昼が約12時間。5分刻みで -2° 以上を拾うので 145 点前後になる
      #expect(abs(track.count - 148) < 12)
    }
  }

  /// 日の区切りは端末ではなく地点のタイムゾーンで決まる。端末が東京のままロンドンの夏至を
  /// 引いても、日の出は現地 4 時台・日の入りは同じ日の 21 時台になる（端末基準で区切ると
  /// 東京の 0 時＝ロンドンの前日 16 時から数えるので、前日の日の入りを拾ってしまう）
  @Test func sunTimesFollowTheSpotTimeZoneNotTheDevice() {
    withJSTDefault {
      let london = TimeZone(identifier: "Europe/London")!
      var cal = Calendar(identifier: .gregorian)
      cal.timeZone = london
      let date = cal.date(from: DateComponents(year: 2026, month: 6, day: 21, hour: 12))!
      let times = SolarCalculator.sunTimes(
        latitude: 51.5074, longitude: -0.1278, date: date, timeZone: london)

      guard let sunrise = times.sunrise, let sunset = times.sunset else {
        Issue.record("ロンドンの夏至には日の出・日の入りが両方存在するはず")
        return
      }
      #expect(sunrise < sunset)
      #expect(cal.component(.hour, from: sunrise) == 4)
      #expect(cal.component(.hour, from: sunset) == 21)
      #expect(cal.isDate(sunrise, inSameDayAs: date))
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

  private func minutesApart(_ date: Date?, _ year: Int, _ month: Int, _ day: Int, _ hm: String)
    -> Double
  {
    guard let date else { return .infinity }
    let parts = hm.split(separator: ":").compactMap { Int($0) }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tokyo
    let expected = cal.date(
      from: DateComponents(year: year, month: month, day: day, hour: parts[0], minute: parts[1]))!
    return abs(date.timeIntervalSince(expected)) / 60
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
