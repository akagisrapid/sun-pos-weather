import CoreLocation
import MapKit

/// 座標から現地タイムゾーンを引く。経度から時差を割り出すと国境や夏時間で外れるので、
/// MapKit の逆ジオコーディングが返すタイムゾーンを使う（ネットワークが要る。失敗は nil）
enum TimeZoneLookup {
  static func timeZone(latitude: Double, longitude: Double) async -> TimeZone? {
    guard
      let request = MKReverseGeocodingRequest(
        location: CLLocation(latitude: latitude, longitude: longitude))
    else { return nil }
    return try? await request.mapItems.first?.timeZone
  }
}

extension ShootingSpot {
  /// タイムゾーン未取得の地点だけ引いて保存する。一度決まれば座標は動かないので引き直さない
  @MainActor
  func resolveTimeZoneIfNeeded() async {
    guard timeZoneIdentifier == nil,
      let timeZone = await TimeZoneLookup.timeZone(latitude: latitude, longitude: longitude)
    else { return }
    timeZoneIdentifier = timeZone.identifier
  }
}
