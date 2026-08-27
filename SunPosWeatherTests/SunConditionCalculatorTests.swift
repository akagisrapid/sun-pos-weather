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

  // MARK: - 入射区分の時間帯

  /// 実際の 1 日（15 分刻み 96 点）を畳んだときの形。
  /// 東を向いたカメラなら、朝は太陽が正面（逆光）、夕方は背後（順光）になる
  @Test func incidenceWindowsFoldADayIntoContiguousBands() {
    let (cal, day) = jstDay(year: 2026, month: 6, day: 21)
    let conditions = (0..<96).map { index -> SunCondition in
      let time = cal.date(byAdding: .minute, value: index * 15, to: day)!
      return SunConditionCalculator.condition(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: time, cloudCover: nil)
    }

    let windows = SunConditionCalculator.incidenceWindows(in: conditions, cameraAzimuth: 90)
    #expect(windows.count >= 3)

    // 隣り合う時間帯に隙間を作らない（帯として並べるので、境目が抜けると読めなくなる）
    for (previous, next) in zip(windows, windows.dropFirst()) {
      #expect(previous.interval.end == next.interval.start)
    }
    // 同じ区分が連続して 2 つに割れていない
    #expect(zip(windows, windows.dropFirst()).allSatisfy { $0.group != $1.group })

    let morning = windows.first {
      $0.interval.contains(cal.date(byAdding: .hour, value: 7, to: day)!)
    }
    let evening = windows.first {
      $0.interval.contains(cal.date(byAdding: .hour, value: 17, to: day)!)
    }
    #expect(morning?.group == .back)
    #expect(evening?.group == .front)

    // 深夜は直射光が無いので、どの時間帯にも含まれない
    let midnight = cal.date(byAdding: .hour, value: 1, to: day)!
    #expect(!windows.contains { $0.interval.contains(midnight) })
  }

  /// カメラ向き未設定の地点で「順光の時間帯」を並べると、決めてもいない
  /// 0°（真北）を根拠に時刻を言うことになる
  @Test func incidenceWindowsAreEmptyWhenCameraAzimuthIsUnset() {
    let (cal, day) = jstDay(year: 2026, month: 6, day: 21)
    let conditions = (0..<96).map { index -> SunCondition in
      let time = cal.date(byAdding: .minute, value: index * 15, to: day)!
      return SunConditionCalculator.condition(
        latitude: tokyoLatitude, longitude: tokyoLongitude, date: time, cloudCover: nil)
    }
    #expect(SunConditionCalculator.incidenceWindows(in: conditions, cameraAzimuth: nil).isEmpty)
  }

  /// 7 日 × 時刻のグリッドを撤回した理由（週内では太陽方位が動かない）の裏返しで、
  /// **月なら動く**ことを検算する。東京で真北を向いたカメラは、夏は日の出・日の入りの
  /// 太陽が北寄り（方位 60°/300° 付近）に来るので逆光の時間帯を持つが、冬の太陽は
  /// 方位 118°〜242° の範囲しか通らないので逆光にならない
  @Test func monthlyIncidenceWindowsMoveAcrossTheYear() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    let rows = SunConditionCalculator.monthlyIncidenceWindows(
      latitude: tokyoLatitude, longitude: tokyoLongitude, cameraAzimuth: 0, year: 2026,
      calendar: cal)

    #expect(rows.count == 12)
    #expect(rows.map(\.month) == Array(1...12))

    let june = rows.first { $0.month == 6 }!
    let december = rows.first { $0.month == 12 }!
    #expect(june.windows.contains { $0.group == .back })
    #expect(!december.windows.contains { $0.group == .back })
    // どの月も太陽は出るので、時間帯そのものは 12 か月とも存在する
    #expect(rows.allSatisfy { !$0.windows.isEmpty })
  }

  /// カメラ向きが未設定なら、年間の枠でも「順光の時期」を語らない
  @Test func monthlyIncidenceWindowsAreEmptyWhenCameraAzimuthIsUnset() {
    #expect(
      SunConditionCalculator.monthlyIncidenceWindows(
        latitude: tokyoLatitude, longitude: tokyoLongitude, cameraAzimuth: nil, year: 2026
      ).isEmpty)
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
