import Foundation
import Testing

@testable import SunPosWeather

/// 1 日を 24 時間固定で走査していると、夏時間の切り替え日に日の入り・雲量の推移がずれる。
/// 走査側（`SolarCalculator` / `SunConditionCalculator` / `InteractiveSimulatorView`）は
/// すべてこの 1 つの計算を通すので、ここだけを押さえておけばよい
struct CalendarDayLengthTests {
  private func calendar(_ identifier: String) -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: identifier)!
    return cal
  }

  @Test func ordinaryDayIsTwentyFourHours() {
    let cal = calendar("Asia/Tokyo")
    let day = cal.date(from: DateComponents(year: 2026, month: 6, day: 21))!
    #expect(cal.minutesInDay(containing: day) == 24 * 60)
  }

  /// 春の切り替え日（米国は 3 月第 2 日曜の 2:00 → 3:00）は 23 時間
  @Test func springForwardDayIsShorter() {
    let cal = calendar("America/New_York")
    let day = cal.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 12))!
    #expect(cal.minutesInDay(containing: day) == 23 * 60)
  }

  /// 秋の切り替え日（11 月第 1 日曜の 2:00 → 1:00）は 25 時間
  @Test func fallBackDayIsLonger() {
    let cal = calendar("America/New_York")
    let day = cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 12))!
    #expect(cal.minutesInDay(containing: day) == 25 * 60)
  }
}
