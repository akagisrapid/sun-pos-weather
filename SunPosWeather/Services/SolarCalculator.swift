import Foundation

struct SolarPosition {
  let azimuth: Double
  let elevation: Double
}

enum SolarCalculator {
  // NOAA General Solar Position Calculations
  static func position(latitude: Double, longitude: Double, date: Date) -> SolarPosition {
    let calendar = Calendar(identifier: .gregorian)
    let utc = calendar.dateComponents(in: .gmt, from: date)

    let year = Double(utc.year!)
    let month = Double(utc.month!)
    let day = Double(utc.day!)
    let hourUTC = Double(utc.hour!) + Double(utc.minute!) / 60.0 + Double(utc.second!) / 3600.0

    // Julian Day
    let A = floor((14 - month) / 12)
    let Y = year + 4800 - A
    let M = month + 12 * A - 3
    let jdn =
      day + floor((153 * M + 2) / 5) + 365 * Y + floor(Y / 4) - floor(Y / 100) + floor(Y / 400)
      - 32045
    let jd = jdn + hourUTC / 24.0 - 0.5

    let jc = (jd - 2451545.0) / 36525.0

    let L0 = (280.46646 + jc * (36000.76983 + jc * 0.0003032)).truncatingRemainder(dividingBy: 360)
    let mSun = 357.52911 + jc * (35999.05029 - 0.0001537 * jc)
    let mRad = mSun.toRadians

    let C =
      sin(mRad) * (1.914602 - jc * (0.004817 + 0.000014 * jc))
      + sin(2 * mRad) * (0.019993 - 0.000101 * jc)
      + sin(3 * mRad) * 0.000289

    let sunLon = L0 + C
    let omega = 125.04 - 1934.136 * jc
    let lambda = sunLon - 0.00569 - 0.00478 * sin(omega.toRadians)

    let eps0 =
      23.0 + (26.0 + (21.448 - jc * (46.8150 + jc * (0.00059 - jc * 0.001813))) / 60.0) / 60.0
    let eps = eps0 + 0.00256 * cos(omega.toRadians)

    let sinDec = sin(eps.toRadians) * sin(lambda.toRadians)
    let dec = asin(sinDec).toDegrees

    let y = tan((eps / 2).toRadians)
    let ecc = 0.016708634 - jc * (0.000042037 + 0.0000001267 * jc)
    let eqTime =
      4
      * (y * sin(2 * L0.toRadians)
      - 2 * ecc * sin(mSun.toRadians)
      + 4 * ecc * y * sin(mSun.toRadians) * cos(2 * L0.toRadians)
      - 0.5 * y * y * sin(4 * L0.toRadians)
      - 1.25 * ecc * ecc * sin(2 * mSun.toRadians)).toDegrees

    // True solar time (minutes) and hour angle
    let tst = (hourUTC * 60 + eqTime + longitude * 4).truncatingRemainder(dividingBy: 1440)
    var ha = tst / 4 - 180
    if ha < -180 { ha += 360 }

    let latRad = latitude.toRadians
    let decRad = dec.toRadians
    let cosZenith = sin(latRad) * sin(decRad) + cos(latRad) * cos(decRad) * cos(ha.toRadians)
    let zenith = acos(max(-1, min(1, cosZenith))).toDegrees
    let elevation = 90 - zenith

    let cosAz =
      (sin(latRad) * cos(zenith.toRadians) - sin(decRad)) / (cos(latRad) * sin(zenith.toRadians))
    let rawAz = acos(max(-1, min(1, cosAz))).toDegrees
    let azimuth: Double
    if ha > 0 {
      azimuth = (rawAz + 180).truncatingRemainder(dividingBy: 360)
    } else {
      azimuth = (540 - rawAz).truncatingRemainder(dividingBy: 360)
    }

    return SolarPosition(azimuth: azimuth, elevation: elevation)
  }

  // MARK: - Sunrise / Sunset

  /// 大気差＋太陽視半径を考慮した日の出・日の入りの仰角しきい値（遮蔽の無い地平線）
  private static let sunriseSunsetElevation = -0.833

  /// 稜線の仰角（度）から実際に使うしきい値を決める。
  /// 0 以下は「遮蔽なし」＝幾何学的地平線を意味する（山の高さ 0° と -0.833° の差は約 3 分で、
  /// スライダーの左端を平地として扱っても実害が無い）
  private static func threshold(ridgeElevation: Double) -> Double {
    ridgeElevation > 0 ? ridgeElevation : sunriseSunsetElevation
  }

  /// 指定日（カレンダー日、ローカルタイムゾーン基準）の日の出・日の入り時刻。
  /// 既存の position() を 10 分刻みでスキャンし、しきい値を跨ぐ区間を二分法で詰める。
  /// 白夜・極夜など一日中跨がない場合は該当する方が nil になる。
  ///
  /// `sunriseRidge` / `sunsetRidge` は地形の遮蔽（稜線の仰角、度）。**日の出側と日の入り側で
  /// 別の値を取る** — 西に山・東は開けた谷という地点はありふれていて、1 つの値を両方に効かせると
  /// 日の入りの嘘を日の出の嘘に付け替えるだけになる
  static func sunTimes(
    latitude: Double, longitude: Double, date: Date,
    sunriseRidge: Double = 0, sunsetRidge: Double = 0
  ) -> SunTimes {
    let calendar = Calendar.current
    let dayStart = calendar.startOfDay(for: date)
    let stepMinutes = 10
    let totalSteps = calendar.minutesInDay(containing: date) / stepMinutes
    let riseThreshold = threshold(ridgeElevation: sunriseRidge)
    let setThreshold = threshold(ridgeElevation: sunsetRidge)

    var samples: [(time: Date, elevation: Double)] = []
    samples.reserveCapacity(totalSteps + 1)
    for i in 0...totalSteps {
      guard let t = calendar.date(byAdding: .minute, value: i * stepMinutes, to: dayStart) else {
        continue
      }
      let elevation = position(latitude: latitude, longitude: longitude, date: t).elevation
      samples.append((t, elevation))
    }

    var sunrise: Date?
    var sunset: Date?
    for i in 1..<samples.count {
      let prev = samples[i - 1]
      let curr = samples[i]
      if sunrise == nil, prev.elevation < riseThreshold, curr.elevation >= riseThreshold {
        sunrise = refineCrossing(
          latitude: latitude, longitude: longitude, from: prev.time, to: curr.time, rising: true,
          threshold: riseThreshold)
      }
      if sunset == nil, prev.elevation >= setThreshold, curr.elevation < setThreshold {
        sunset = refineCrossing(
          latitude: latitude, longitude: longitude, from: prev.time, to: curr.time, rising: false,
          threshold: setThreshold)
      }
    }

    return SunTimes(sunrise: sunrise, sunset: sunset)
  }

  // MARK: - Golden Hour

  /// 指定日のうち太陽仰角が 0〜20°（ゴールデンタイム）にある連続区間。
  /// sunTimes と同じ 10 分刻みサンプリングで検出するため、境界は分単位の精度
  static func goldenHourWindows(
    latitude: Double, longitude: Double, date: Date,
    minElevation: Double = 0, maxElevation: Double = 20
  ) -> [DateInterval] {
    let calendar = Calendar.current
    let dayStart = calendar.startOfDay(for: date)
    let stepMinutes = 10
    let totalSteps = calendar.minutesInDay(containing: date) / stepMinutes

    var windows: [DateInterval] = []
    var windowStart: Date?
    var previousTime: Date?

    for i in 0...totalSteps {
      guard let t = calendar.date(byAdding: .minute, value: i * stepMinutes, to: dayStart) else {
        continue
      }
      let elevation = position(latitude: latitude, longitude: longitude, date: t).elevation
      let inWindow = elevation >= minElevation && elevation <= maxElevation

      if inWindow, windowStart == nil {
        windowStart = t
      } else if !inWindow, let start = windowStart {
        windows.append(DateInterval(start: start, end: previousTime ?? t))
        windowStart = nil
      }
      previousTime = t
    }
    if let start = windowStart, let end = previousTime {
      windows.append(DateInterval(start: start, end: end))
    }
    return windows
  }

  // MARK: - 光の向きの推移

  /// カメラ向きに対する入射区分（順光・サイド光・逆光…）が、その日どの時間帯に当たるか。
  ///
  /// 「この地点は何時ごろ順光か」は 1 時間ごとの行をスクロールして探すものではないので、
  /// 区分が切り替わる時刻だけを取り出す。**順位は付けない** — 順光を求める人も逆光を
  /// 求める人もいる（CLAUDE.md「設計方針: スコアを持たない」）。
  ///
  /// 走査するのは日の出〜日の入り（稜線の遮蔽を含む）の間だけ。直射光が無い時間帯に
  /// 入射区分を言うのは嘘になる。白夜・極夜は空配列。
  /// 区切りは 10 分精度（`goldenHourWindows` と同じ刻み）
  static func incidenceWindows(
    latitude: Double, longitude: Double, date: Date, cameraAzimuth: Double,
    sunriseRidge: Double = 0, sunsetRidge: Double = 0
  ) -> [IncidenceWindow] {
    let times = sunTimes(
      latitude: latitude, longitude: longitude, date: date,
      sunriseRidge: sunriseRidge, sunsetRidge: sunsetRidge)
    guard let sunrise = times.sunrise, let sunset = times.sunset, sunrise < sunset else {
      return []
    }

    func incidence(at time: Date) -> LightGeometry.Incidence {
      LightGeometry.incidence(
        cameraAzimuth: cameraAzimuth,
        sunAzimuth: position(latitude: latitude, longitude: longitude, date: time).azimuth)
    }

    var windows: [IncidenceWindow] = []
    var current = incidence(at: sunrise)
    var windowStart = sunrise
    var time = sunrise

    while time < sunset {
      time = min(time.addingTimeInterval(600), sunset)
      let next = incidence(at: time)
      guard next != current else { continue }
      windows.append(
        IncidenceWindow(incidence: current, interval: DateInterval(start: windowStart, end: time)))
      current = next
      windowStart = time
    }
    windows.append(
      IncidenceWindow(incidence: current, interval: DateInterval(start: windowStart, end: sunset)))
    return windows
  }

  // MARK: - 日周軌道

  /// 指定日の太陽の軌道を、時刻つきで返す。AR のカメラ映像に軌道を重ねて描くためのもの。
  ///
  /// 地平線のわずかに下（-2°）まで含めるのは、稜線が地平線より低く見える地点
  /// （海や谷を見下ろす撮影地）でも軌道と稜線の交点を取れるようにするため
  static func dayTrack(latitude: Double, longitude: Double, date: Date) -> [SunTrackPoint] {
    let minElevation = -2.0
    let calendar = Calendar.current
    let dayStart = calendar.startOfDay(for: date)
    return stride(from: 0, through: calendar.minutesInDay(containing: date), by: 5).compactMap {
      minutes in
      guard let t = calendar.date(byAdding: .minute, value: minutes, to: dayStart) else {
        return nil
      }
      let p = position(latitude: latitude, longitude: longitude, date: t)
      guard p.elevation >= minElevation else { return nil }
      return SunTrackPoint(time: t, azimuth: p.azimuth, elevation: p.elevation)
    }
  }

  private static func refineCrossing(
    latitude: Double, longitude: Double, from start: Date, to end: Date, rising: Bool,
    threshold: Double
  ) -> Date {
    var lo = start
    var hi = end
    for _ in 0..<12 {
      let mid = lo.addingTimeInterval(hi.timeIntervalSince(lo) / 2)
      let elevation = position(latitude: latitude, longitude: longitude, date: mid).elevation
      let isBelowThreshold = elevation < threshold
      if rising {
        if isBelowThreshold { lo = mid } else { hi = mid }
      } else {
        if isBelowThreshold { hi = mid } else { lo = mid }
      }
    }
    return lo.addingTimeInterval(hi.timeIntervalSince(lo) / 2)
  }
}

struct SunTimes {
  let sunrise: Date?
  let sunset: Date?
}

/// 入射区分が続く時間帯。`SolarCalculator.incidenceWindows` が返す
struct IncidenceWindow: Identifiable {
  var id: Date { interval.start }
  let incidence: LightGeometry.Incidence
  let interval: DateInterval
}

/// 太陽の軌道上の 1 点（`SolarPosition` に時刻を添えたもの）
struct SunTrackPoint {
  let time: Date
  let azimuth: Double
  let elevation: Double
}

extension Double {
  fileprivate var toRadians: Double { self * .pi / 180 }
  fileprivate var toDegrees: Double { self * 180 / .pi }
}
