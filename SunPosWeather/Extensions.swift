import CoreLocation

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
  /// 端末の暦設定のまま、タイムゾーンだけを差し替えたカレンダー。
  /// 「その日」「何時」は撮影地点の現地時刻で数えるので、`Calendar.current` をそのまま使わない
  static func current(in timeZone: TimeZone) -> Calendar {
    var calendar = Calendar.current
    calendar.timeZone = timeZone
    return calendar
  }

  /// 予報のチップに出す日付。「今日」「明日」以外は「8/8(土)」。
  /// 年は入れない（予報は7日先までなので年をまたいでも読み違えない）
  func relativeDayLabel(for day: Date) -> String {
    let today = startOfDay(for: Date())
    switch dateComponents([.day], from: today, to: startOfDay(for: day)).day {
    case 0: return String(localized: "今日")
    case 1: return String(localized: "明日")
    default:
      return day.formatted(
        Date.FormatStyle(timeZone: timeZone).month(.defaultDigits).day().weekday(.abbreviated))
    }
  }

  /// 0 時からの経過時間（時、分を小数で含む）。チャートの横軸やスライダーの値
  func hourValue(of date: Date) -> Double {
    Double(component(.hour, from: date)) + Double(component(.minute, from: date)) / 60
  }
}

extension Date {
  /// 指定タイムゾーンでの「14:05」形式の時刻
  func shortTime(in timeZone: TimeZone) -> String {
    formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: timeZone))
  }
}

extension TimeZone {
  /// 端末と時差がある地点でだけ出す「現地 GMT+1」表示。時差が無ければ nil（出す意味が無い）
  func localTimeNote(at date: Date) -> String? {
    guard secondsFromGMT(for: date) != TimeZone.current.secondsFromGMT(for: date) else {
      return nil
    }
    return String(localized: "現地 \(abbreviation(for: date) ?? identifier)")
  }
}

extension Calendar {
  /// チャートの時刻目盛り（0・6・12・18・24 時）の表記。端末の言語と 12/24 時間制に従う
  /// （英語なら「6 AM」、日本語なら「6時」）。24 時は翌 0 時として表記する
  func hourAxisLabel(_ hour: Int) -> String {
    guard let date = date(bySettingHour: hour % 24, minute: 0, second: 0, of: Date()) else {
      return "\(hour)"
    }
    return date.formatted(Date.FormatStyle(timeZone: timeZone).hour())
  }
}

extension Double {
  /// メートルで持っている**身近な長さ**（影・被写体の高さ）を地域の単位系で出す。
  /// 米英ではフィートになる。有効数字 2 桁（「5.7 m」「24 m」「19 ft」）
  func lengthText(locale: Locale = .autoupdatingCurrent) -> String {
    Measurement(value: self, unit: UnitLength.meters).formatted(
      .measurement(width: .abbreviated, usage: .general, numberFormatStyle: Self.twoDigits)
        .locale(locale))
  }

  /// メートルで持っている**遠い距離**（視程）を地域の単位系で出す。
  /// 米国ではマイルになる（「850 m」「12 km」「0.53 mi」）
  func distanceText(locale: Locale = .autoupdatingCurrent) -> String {
    Measurement(value: self, unit: UnitLength.meters).formatted(
      .measurement(width: .abbreviated, usage: .road, numberFormatStyle: Self.twoDigits)
        .locale(locale))
  }

  private static let twoDigits = FloatingPointFormatStyle<Double>.number.precision(
    .significantDigits(1...2))
}

/// 1 カラムの中身の上限幅。iPad の広い画面でそのまま広げると、正方形で描く俯瞰図が
/// 画面からはみ出し、3D と地図は横に間延びする。iPhone は最も広い端末でも 440pt 程度なので
/// この値には掛からない（＝iPhone の見た目は変わらない）
enum Layout {
  static let contentMaxWidth: CGFloat = 560
}
