import RealityKit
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
  /// TrainSceneBuilder の列車モデルはローカル +Z を前面としているため、水平回転のみでよい。
  static func subjectRotation(azimuth: Double) -> simd_quatf {
    rotation(azimuth: azimuth, elevation: 0)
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

  /// 太陽仰角・雲量から DirectionalLight の強度を組み立てる。
  /// 仰角0°以下（夜間・薄明前）は光をほぼ無くし、雲量が多いほど強度を弱める。
  static func sunlightComponent(sunElevation: Double, cloudCover: Int) -> DirectionalLightComponent
  {
    var light = DirectionalLightComponent()
    guard sunElevation > 0 else {
      light.intensity = 0
      return light
    }
    let elevationFactor = min(1, Float(sunElevation) / 30)
    let cloudFactor = 1 - Float(cloudCover) / 100 * 0.75
    light.intensity = 6000 * elevationFactor * max(0.2, cloudFactor)
    return light
  }
}
