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

  /// 時間軸は予報ではなく時刻から作る。隣の日の予報がこの日の行に混ざらないこと
  @Test func conditionsCoverTheDayAndTakeOnlyThatDaysForecast() {
    let spot = makeSpot()
    let (cal, day1) = jstDay(year: 2026, month: 6, day: 21, hour: 8)
    let day2 = cal.date(byAdding: .day, value: 1, to: day1)!

    let f1 = HourlyForecast(time: day1, cloudCover: 20, precipitationProbability: 0)
    f1.spot = spot
    spot.forecasts.append(f1)
    let f2 = HourlyForecast(time: day2, cloudCover: 80, precipitationProbability: 0)
    f2.spot = spot
    spot.forecasts.append(f2)

    let conditions = SunConditionCalculator.conditions(for: spot, on: day1)
    #expect(conditions.count == 24)
    #expect(conditions.allSatisfy { Calendar.current.isDate($0.time, inSameDayAs: day1) })
    #expect(conditions.first { $0.time == day1 }?.cloudCover == 20)
    #expect(conditions.compactMap(\.cloudCover) == [20])
  }

  /// 予報は 7 日先までしか無いが、太陽位置は任意の日付で計算できる。
  /// 予報の無い日で行がゼロになると、8 日目以降の詳細画面が空になる
  @Test func conditionsBeyondForecastRangeStillHaveSunPositions() {
    let spot = makeSpot()
    let (cal, today) = jstDay(year: 2026, month: 6, day: 21, hour: 8)
    let forecast = HourlyForecast(time: today, cloudCover: 20, precipitationProbability: 0)
    forecast.spot = spot
    spot.forecasts.append(forecast)

    let farDay = cal.date(byAdding: .day, value: 30, to: today)!
    let conditions = SunConditionCalculator.conditions(for: spot, on: farDay)

    #expect(conditions.count == 24)
    #expect(conditions.allSatisfy { $0.cloudCover == nil })
    #expect(conditions.contains { $0.sunElevation > 0 })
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

  /// 予報は1時間刻み、俯瞰図と自動再生は15分刻み。最近傍のままだと雲量が階段状に飛び、
  /// 影の濃さ・空の色・3D の光量まで一緒に段付きで変わる
  @Test func forecastIsInterpolatedBetweenAdjacentHours() throws {
    let spot = makeSpot()
    let (cal, day) = jstDay(year: 2026, month: 6, day: 21, hour: 8)
    let nextHour = cal.date(byAdding: .hour, value: 1, to: day)!
    for (time, cloud, rain) in [(day, 20, 0), (nextHour, 80, 40)] {
      let forecast = HourlyForecast(
        time: time, cloudCover: cloud, precipitationProbability: rain)
      forecast.spot = spot
      spot.forecasts.append(forecast)
    }

    let quarter = cal.date(byAdding: .minute, value: 15, to: day)!
    let atQuarter = try #require(
      SunConditionCalculator.interpolatedForecast(in: spot.forecasts, at: quarter))
    #expect(atQuarter.cloudCover == 35)
    #expect(atQuarter.precipitationProbability == 10)

    // 予報の時刻ちょうどでは、その予報の値がそのまま出る
    let onTheHour = try #require(
      SunConditionCalculator.interpolatedForecast(in: spot.forecasts, at: day))
    #expect(onTheHour.cloudCover == 20)
  }

  /// 予報範囲の端や欠測をまたいで補間すると、根拠の無い中間値を作ってしまう。
  /// 片側しか無ければ最近傍、どちらも遠ければ nil に落ちること
  @Test func interpolationDoesNotBridgeGapsBeyondTolerance() {
    let spot = makeSpot()
    let (cal, day) = jstDay(year: 2026, month: 6, day: 21, hour: 8)
    let nearTime = cal.date(byAdding: .minute, value: 20, to: day)!
    let farTime = cal.date(byAdding: .hour, value: 6, to: day)!
    for (time, cloud) in [(nearTime, 30), (farTime, 90)] {
      let forecast = HourlyForecast(time: time, cloudCover: cloud, precipitationProbability: 0)
      forecast.spot = spot
      spot.forecasts.append(forecast)
    }

    // 手前に予報が無く、次の予報まで 6 時間空いている → 近い側の値をそのまま使う
    #expect(
      SunConditionCalculator.interpolatedForecast(in: spot.forecasts, at: day)?.cloudCover == 30)

    // どちらの予報からも 1 時間以上離れた時刻は「予報なし」
    let gap = cal.date(byAdding: .hour, value: 3, to: day)!
    #expect(SunConditionCalculator.interpolatedForecast(in: spot.forecasts, at: gap) == nil)
  }

  /// 視程は補間するが、天気コードのような分類は補間しない
  /// （「晴れ」と「霧」の中間は存在しないので、近い側のものを採る）
  @Test func visibilityIsInterpolatedButConditionCodeIsNot() throws {
    let spot = makeSpot()
    let (cal, day) = jstDay(year: 2026, month: 6, day: 21, hour: 8)
    let nextHour = cal.date(byAdding: .hour, value: 1, to: day)!
    let points = [
      (day, 2000.0, "foggy"),
      (nextHour, 20000.0, "clear"),
    ]
    for (time, visibility, code) in points {
      let forecast = HourlyForecast(
        time: time, cloudCover: 50, precipitationProbability: 0,
        visibilityMeters: visibility, conditionCode: code)
      forecast.spot = spot
      spot.forecasts.append(forecast)
    }

    let quarter = cal.date(byAdding: .minute, value: 15, to: day)!
    let value = try #require(
      SunConditionCalculator.interpolatedForecast(in: spot.forecasts, at: quarter))
    #expect(value.visibilityMeters == 6500)
    #expect(value.conditionCode == "foggy")

    let threeQuarters = cal.date(byAdding: .minute, value: 45, to: day)!
    let later = try #require(
      SunConditionCalculator.interpolatedForecast(in: spot.forecasts, at: threeQuarters))
    #expect(later.conditionCode == "clear")
  }

  /// 片側の視程が欠けているときに 0 と見なすと、存在しない濃霧を作り出してしまう
  @Test func missingVisibilityOnOneSideDoesNotDragTowardZero() throws {
    let spot = makeSpot()
    let (cal, day) = jstDay(year: 2026, month: 6, day: 21, hour: 8)
    let nextHour = cal.date(byAdding: .hour, value: 1, to: day)!
    let withValue = HourlyForecast(
      time: day, cloudCover: 20, precipitationProbability: 0, visibilityMeters: 18000)
    withValue.spot = spot
    let withoutValue = HourlyForecast(
      time: nextHour, cloudCover: 20, precipitationProbability: 0)
    withoutValue.spot = spot
    spot.forecasts.append(contentsOf: [withValue, withoutValue])

    let quarter = cal.date(byAdding: .minute, value: 15, to: day)!
    let value = try #require(
      SunConditionCalculator.interpolatedForecast(in: spot.forecasts, at: quarter))
    #expect(value.visibilityMeters == 18000)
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
