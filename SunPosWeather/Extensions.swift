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
