import CoreLocation
import Foundation

extension CLLocationCoordinate2D {
  func offset(bearing degrees: Double, meters: Double) -> CLLocationCoordinate2D {
    let R = 6_371_000.0
    let b = degrees * .pi / 180
    let lat1 = latitude * .pi / 180
    let lon1 = longitude * .pi / 180
    let d = meters / R
    let lat2 = asin(sin(lat1) * cos(d) + cos(lat1) * sin(d) * cos(b))
    let lon2 = lon1 + atan2(sin(b) * sin(d) * cos(lat1), cos(d) - sin(lat1) * sin(lat2))
    return CLLocationCoordinate2D(latitude: lat2 * 180 / .pi, longitude: lon2 * 180 / .pi)
  }

  /// self から見た coordinate 方向の方位角（真北0°・時計回り）
  func bearing(to coordinate: CLLocationCoordinate2D) -> Double {
    let lat1 = latitude * .pi / 180
    let lon1 = longitude * .pi / 180
    let lat2 = coordinate.latitude * .pi / 180
    let lon2 = coordinate.longitude * .pi / 180
    let dLon = lon2 - lon1
    let y = sin(dLon) * cos(lat2)
    let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
    let degrees = atan2(y, x) * 180 / .pi
    return (degrees + 360).truncatingRemainder(dividingBy: 360)
  }
}

extension Calendar {
  /// その日（date を含むカレンダー日）の実際の長さ（分）。
  ///
  /// 夏時間の切り替え日は 23 時間 / 25 時間になる。24 時間固定で走査すると、
  /// 春の切り替え日は翌日へ 1 時間はみ出し（＝翌朝の予報が今日のチャート左端に描かれる）、
  /// 秋の切り替え日は最後の 1 時間を取りこぼす。国内では起きないが、
  /// 夏時間のある地域では日の入りや雲量の推移がそのぶんずれる
  func minutesInDay(containing date: Date) -> Int {
    let start = startOfDay(for: date)
    let next = self.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
    return Int(next.timeIntervalSince(start) / 60)
  }
}

extension Date {
  /// 「08/25(月)」。日付表示はアプリ全体でこの様式に揃える（曜日は日本語）
  var dayLabel: String { Self.dayFormatter.string(from: self) }

  /// 「2026/08/25(月)」。年をまたぐ選択があり得る画面（日付ピッカーのある画面）で使う
  var fullDayLabel: String { Self.fullDayFormatter.string(from: self) }

  private static let dayFormatter = formatter("MM/dd(E)")
  private static let fullDayFormatter = formatter("yyyy/MM/dd(E)")

  private static func formatter(_ format: String) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "ja_JP")
    f.dateFormat = format
    return f
  }
}
