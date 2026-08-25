import CoreLocation
import Foundation

/// 端末がいま向いている方位（真方位）。**現地で構えた向きをそのまま登録するためだけ**の薄いラッパ。
///
/// カメラ向きも被写体の軸も、度数のスライダーだけで決めるものではない。撮影地に立って
/// 構図の方向へスマホを向ければ、その値がそのまま答えになる。
///
/// **磁気方位（`magneticHeading`）へフォールバックしないこと。** 太陽の方位は真方位なので、
/// 偏角（日本で 7〜9° 西）のぶんずれた向きを保存すると、そのまま順光の時刻がずれる
/// （低い太陽では方位が 8°/h 前後しか動かないため、5° のずれが 35 分になる）。
/// 真方位が出るまでは取り込ませない方が正しい。
///
/// 真方位の算出には測位（偏角の補正）が要る。許可は地図の `UserAnnotation` と同じ
/// `NSLocationWhenInUseUsageDescription` で足りる
@Observable
final class CompassHeading: NSObject, CLLocationManagerDelegate {
  /// 端末が向いている真方位（真北0°・時計回り）。取れていない間は nil
  private(set) var trueHeading: Double?

  private let manager = CLLocationManager()

  override init() {
    super.init()
    manager.delegate = self
  }

  /// 画面を開いている間だけ回す（コンパスを回しっぱなしにすると電池を食う）
  func start() {
    guard CLLocationManager.headingAvailable() else { return }
    manager.requestWhenInUseAuthorization()
    // 真方位は磁北から偏角を引いて出すので、測位できていないと得られない
    manager.startUpdatingLocation()
    manager.startUpdatingHeading()
  }

  func stop() {
    manager.stopUpdatingHeading()
    manager.stopUpdatingLocation()
    trueHeading = nil
  }

  func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
    // 測位が済むまで trueHeading は負値で来る。その間は「取れていない」として扱う
    trueHeading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : nil
  }
}
