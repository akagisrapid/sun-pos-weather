import RealityKit
import UIKit
import simd

/// SolarCalculator / SunConditionCalculator の角度系（真北0°・時計回り、地平線0°・天頂90°）を
/// RealityKit のワールド座標（**X+=東、Y+=上、Z+=南**）へブリッジする変換群。
///
/// **北は Z+ ではなく Z− であること。** RealityKit は右手系で、観察者の右手方向は
/// 「前方 × 上」で決まる。Z+ を北と置くと北を向いたときの右手が西になり、シーン全体が
/// 東西の鏡像になる（方位マーカーも列車も同じ定義を共有するので内部的には一貫して見え、
/// 「N の方を向く」ことだけは合っているため気付きにくい）。
///
///     Z+ = 北: (0,0,1) × (0,1,0) = (-1,0,0) = 西  ← 鏡像
///     Z+ = 南: (0,0,-1) × (0,1,0) = (1,0,0) = 東  ← 正しい
enum SunLightTransform {
  /// 方位角・仰角をワールドの方向ベクトルへ変換する。
  /// 3D 側で方位を扱うときは必ずここを通すこと（カメラ位置もライトの向きも同じ変換を使う）
  static func worldDirection(azimuth: Double, elevation: Double) -> SIMD3<Float> {
    let azRad = Float(azimuth * .pi / 180)
    let elRad = Float(elevation * .pi / 180)
    return SIMD3<Float>(
      sin(azRad) * cos(elRad),
      sin(elRad),
      -cos(azRad) * cos(elRad)
    )
  }

  /// `worldDirection` の逆変換。ワールドの方向ベクトルから方位角・仰角を戻す。
  ///
  /// AR でタップされた画面座標をレイに変換したあと、それが空のどこを指しているかを知るのに使う。
  /// ARKit の `.gravityAndHeading` はワールドを **X+=東、Y+=上、Z+=南** に揃えるので、
  /// この座標系がそのまま通用する（3D シーンと AR で別の変換を持たないこと）
  static func azimuthElevation(from direction: SIMD3<Float>) -> (azimuth: Double, elevation: Double)
  {
    let d = normalize(direction)
    let azimuth = (Double(atan2(d.x, -d.z)) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    let elevation = Double(asin(max(-1, min(1, d.y)))) * 180 / .pi
    return (azimuth, elevation)
  }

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

  /// ローカル +Z を、指定した方位・仰角の方向へ向ける回転。
  ///
  /// ヨー（Y 軸まわり）とピッチ（X 軸まわり）の合成で組む。`simd_quatf(from:to:)` は
  /// 始点と終点が正反対のとき回転軸が定まらず、水平回転のはずが上下反転を返すことがある。
  /// 北が Z− になったことで方位 0° がちょうどその正反対のケースに当たるため、
  /// 最短回転に頼らず軸を明示して作る
  private static func rotation(azimuth: Double, elevation: Double) -> simd_quatf {
    // ローカル +Z（南）を基準に、方位 0°（北）は 180° のヨーになる
    let yaw = simd_quatf(angle: Float((180 - azimuth) * .pi / 180), axis: [0, 1, 0])
    // 仰角は先にローカルで持ち上げてからヨーで回す（符号は +Z を +Y 側へ倒す向き）
    let pitch = simd_quatf(angle: Float(-elevation * .pi / 180), axis: [1, 0, 0])
    return yaw * pitch
  }

  /// 太陽仰角・雲量から直射光（DirectionalLight）を組み立てる。
  ///
  /// 天空光との強度差が小さいと、時刻を動かしても陰影がほとんど変わらず「どちらから光が
  /// 当たっているか」が読めなくなる。そのため直射光は天空光より一桁強く取り、
  /// 雲量が増えるほど直射を大きく落とす（落ちた分は skylightComponent 側が拾う）。
  /// cloudCover が nil（予報なし）のときは減衰を仮定せず快晴と同じ光量にする。
  /// 0（快晴）で代替すると「予報が無い」と「快晴の予報がある」が区別できなくなるため、
  /// Optional のまま受けて `LightGeometry.directSunFraction` に判断を委ねる
  static func sunlightComponent(
    sunElevation: Double, cloudCover: Int?, isOccludedByRidge: Bool = false
  ) -> DirectionalLightComponent {
    var light = DirectionalLightComponent()
    guard sunElevation > 0 else {
      light.intensity = 0
      return light
    }
    // 低い太陽は大気を長く通るぶん弱くなる
    let elevationFactor = Float(min(1, max(0.05, sin(sunElevation * .pi / 180) * 1.5)))
    // 曇天では直射がほぼ消える（＝影が出ない）という、実際の見え方に合わせる。
    // 減衰そのものは俯瞰図と共有する（同じ時刻で 2D と 3D の光の強さが食い違わないように）
    let cloudFactor = Float(
      LightGeometry.directSunFraction(cloudCover: cloudCover, isOccludedByRidge: isOccludedByRidge))
    // 雲量が分からないときは半分に落とし、影を薄くする（濃さまで言い切らない。
    // 俯瞰図の「輪郭だけの影」にあたる）。光の向きは読めるだけ残す
    light.intensity = 14000 * elevationFactor * cloudFactor * (cloudCover == nil ? 0.5 : 1)
    // 雲量が分からないときは夕日の橙に寄せない（俯瞰図と同じ扱い）
    light.color = cloudCover == nil ? .white : sunlightColor(sunElevation: sunElevation)
    return light
  }

  /// 空全体からの回り込み光。直射が無い夜間・曇天でも被写体が見える最低限を確保する。
  /// 雲が多いほど強め（曇天は空全体が光源になる）、太陽が沈むほど弱く青くする。
  /// cloudCover が nil（雲量が分からない）の日中は快晴と曇天の中間にする。直射光を落とした分、
  /// 絵が暗くならないようにするため
  static func skylightComponent(sunElevation: Double, cloudCover: Int?) -> DirectionalLightComponent
  {
    var light = DirectionalLightComponent()
    // 薄明（-6°）から日の出にかけて立ち上がる
    let dayFactor = Float(min(1, max(0, (sunElevation + 6) / 12)))
    let cloudBoost = 1 + Float(cloudCover ?? (sunElevation > 0 ? 50 : 0)) / 100 * 1.2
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
