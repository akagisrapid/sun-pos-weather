import RealityKit
import UIKit
import simd

/// SolarCalculator / SunConditionCalculator の角度系（真北0°・時計回り、地平線0°・天頂90°）を
/// RealityKit のワールド座標（Z+=北、X+=東、Y+=上）へブリッジする変換群。
enum SunLightTransform {
  /// 太陽の方位角・仰角から、DirectionalLight を「太陽の方向」に向ける回転を求める。
  /// DirectionalLight はローカル -Z 方向へ光を放つため、ローカル +Z が太陽のある方向を
  /// 向くように回転させれば、光は自動的にその逆方向（地面向き）へ射す。
  static func lightRotation(sunAzimuth: Double, sunElevation: Double) -> simd_quatf {
    rotation(azimuth: sunAzimuth, elevation: sunElevation)
  }

  /// 被写体（列車など）の進行方位角から、モデルをその方角へ向ける回転を求める。
  /// TrainSceneBuilder の軌道はローカル +Z を進行方向としているため、水平回転のみでよい。
  static func subjectRotation(azimuth: Double) -> simd_quatf {
    rotation(azimuth: azimuth, elevation: 0)
  }

  /// 天空光を表すライトの回転。真上から下向きに当てて、太陽が作る影の向きと競合させない
  static func skylightRotation() -> simd_quatf {
    rotation(azimuth: 0, elevation: 90)
  }

  private static func rotation(azimuth: Double, elevation: Double) -> simd_quatf {
    let azRad = Float(azimuth * .pi / 180)
    let elRad = Float(elevation * .pi / 180)
    let direction = SIMD3<Float>(
      sin(azRad) * cos(elRad),
      sin(elRad),
      cos(azRad) * cos(elRad)
    )
    return simd_quatf(from: [0, 0, 1], to: normalize(direction))
  }

  /// 太陽仰角・雲量から直射光（DirectionalLight）を組み立てる。
  ///
  /// 天空光との強度差が小さいと、時刻を動かしても陰影がほとんど変わらず「どちらから光が
  /// 当たっているか」が読めなくなる。そのため直射光は天空光より一桁強く取り、
  /// 雲量が増えるほど直射を大きく落とす（落ちた分は skylightComponent 側が拾う）。
  static func sunlightComponent(sunElevation: Double, cloudCover: Int) -> DirectionalLightComponent
  {
    var light = DirectionalLightComponent()
    guard sunElevation > 0 else {
      light.intensity = 0
      return light
    }
    // 低い太陽は大気を長く通るぶん弱くなる
    let elevationFactor = Float(min(1, max(0.05, sin(sunElevation * .pi / 180) * 1.5)))
    // 曇天では直射がほぼ消える（＝影が出ない）という、実際の見え方に合わせる。
    // 減衰そのものは俯瞰図と共有する（同じ時刻で 2D と 3D の光の強さが食い違わないように）
    let cloudFactor = Float(LightGeometry.directSunFraction(cloudCover: cloudCover))
    light.intensity = 14000 * elevationFactor * cloudFactor
    light.color = sunlightColor(sunElevation: sunElevation)
    return light
  }

  /// 空全体からの回り込み光。直射が無い夜間・曇天でも被写体が見える最低限を確保する。
  /// 雲が多いほど強め（曇天は空全体が光源になる）、太陽が沈むほど弱く青くする。
  static func skylightComponent(sunElevation: Double, cloudCover: Int) -> DirectionalLightComponent
  {
    var light = DirectionalLightComponent()
    // 薄明（-6°）から日の出にかけて立ち上がる
    let dayFactor = Float(min(1, max(0, (sunElevation + 6) / 12)))
    let cloudBoost = 1 + Float(cloudCover) / 100 * 1.2
    light.intensity = (200 + 1400 * dayFactor) * cloudBoost
    light.color =
      sunElevation > 0
      ? .init(white: 0.9, alpha: 1) : .init(red: 0.55, green: 0.62, blue: 0.9, alpha: 1)
    return light
  }

  /// 太陽光の色。仰角が低いほど橙に寄せる（時刻変化を色でも見せる）
  private static func sunlightColor(sunElevation: Double) -> DirectionalLightComponent.Color {
    let warmth = Float(min(1, max(0, (20 - sunElevation) / 20)))
    return .init(
      red: CGFloat(1.0),
      green: CGFloat(1.0 - 0.42 * warmth),
      blue: CGFloat(1.0 - 0.72 * warmth),
      alpha: 1)
  }
}
