import Foundation

/// 「7日 × 時刻」グリッドの1マス。1地点・1時刻の光の向きと天気を持つ
struct WeekLightCell: Identifiable {
  var id: Date { date }
  let date: Date
  let hour: Int
  let sunElevation: Double
  let illumination: LightGeometry.Illumination
  /// nil は予報なし。**0（快晴）と描き分けること**（CLAUDE.md「予報の『無い』を 0 と混同しない」）
  let cloudCover: Int?
}

struct WeekLightDay: Identifiable {
  var id: Date { day }
  let day: Date
  let cells: [WeekLightCell]
}

/// 同一地点を「日 × 時刻」の面で見るためのグリッドを組む。
///
/// 比較画面はもともと地点を横に並べるだけで、**同じ地点の日をまたぐ比較ができなかった**。
/// 予報は7日分あるのに、いつ行くかを決めるには日付を1日ずつ切り替えて見比べるしかない。
///
/// セルが持つのは光の向き（入射区分）と雲量という事実だけで、**順位は付けない**。
/// 「おすすめの日」を作った時点で、順光を求める人と逆光を求める人のどちらかを誤誘導する
/// （CLAUDE.md「設計方針: スコアを持たない」）。
enum WeekLightGridBuilder {
  /// - Parameters:
  ///   - cameraAzimuth: 入射区分の基準。地点に登録されたカメラ向きを渡す
  ///   - hours: 表示する時刻の範囲。`daylightHours(...)` で求めたものを渡す
  static func days<F: ForecastPoint>(
    latitude: Double, longitude: Double, cameraAzimuth: Double, forecasts: [F],
    from start: Date, dayCount: Int = 7, hours: ClosedRange<Int>, calendar: Calendar = .current
  ) -> [WeekLightDay] {
    let firstDay = calendar.startOfDay(for: start)

    return (0..<dayCount).compactMap { offset in
      guard let day = calendar.date(byAdding: .day, value: offset, to: firstDay) else { return nil }

      let cells = hours.compactMap { hour -> WeekLightCell? in
        guard let date = calendar.date(byAdding: .hour, value: hour, to: day) else { return nil }
        let solar = SolarCalculator.position(latitude: latitude, longitude: longitude, date: date)
        return WeekLightCell(
          date: date,
          hour: hour,
          sunElevation: solar.elevation,
          illumination: LightGeometry.illumination(
            cameraAzimuth: cameraAzimuth, sunAzimuth: solar.azimuth,
            sunElevation: solar.elevation),
          cloudCover: SunConditionCalculator.interpolatedForecast(in: forecasts, at: date)?
            .cloudCover
        )
      }
      return WeekLightDay(day: day, cells: cells)
    }
  }

  /// 週を通して太陽が出ている時間帯（前後に1時間の余白つき）。
  ///
  /// 24 時間すべてを並べると、横に長いだけで大半が夜のマスになる。かといって「6〜18時」の
  /// ような固定枠にすると、緯度と季節で日の長さが倍近く変わるぶんがはみ出す。
  /// 余白を足すのは、日の出直前・日の入り直後の低い光を切り落とさないため
  static func daylightHours(
    latitude: Double, longitude: Double, from start: Date, dayCount: Int = 7,
    calendar: Calendar = .current, margin: Int = 1
  ) -> ClosedRange<Int> {
    let firstDay = calendar.startOfDay(for: start)
    var earliest: Int?
    var latest: Int?

    for offset in 0..<dayCount {
      guard let day = calendar.date(byAdding: .day, value: offset, to: firstDay),
        // 日の出・日の入りの算出には正午を渡す（0 時だと前日側を拾う実装差に巻き込まれる）
        case let times = SolarCalculator.sunTimes(
          latitude: latitude, longitude: longitude, date: day.addingTimeInterval(12 * 3600)),
        let sunrise = times.sunrise, let sunset = times.sunset
      else { continue }

      let sunriseHour = calendar.component(.hour, from: sunrise)
      let sunsetHour = calendar.component(.hour, from: sunset)
      earliest = min(earliest ?? sunriseHour, sunriseHour)
      latest = max(latest ?? sunsetHour, sunsetHour)
    }

    // 白夜・極夜で日の出入りが定まらない地点では、丸1日を並べるほかない
    guard let earliest, let latest else { return 0...23 }
    return max(0, earliest - margin)...min(23, latest + margin)
  }
}
