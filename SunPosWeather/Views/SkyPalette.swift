import SwiftUI

/// 太陽仰角と雲量から空の色を引く共通パレット。
///
/// 光線シミュレーターは時刻を動かしたときに「絵が変わった」ことが一目で分かる必要がある。
/// 太陽の位置だけを動かしても変化が小さいため、背景色そのものを仰角に連動させている。
/// 配色は薄明区分（`SunCondition.elevationPhaseLabel`）と段の切れ目を揃えてある。
///
/// **雲量も同じ理由で効かせる。** 快晴の青も夕焼けの橙も、雲に覆われれば灰色にしか見えない。
/// 曇天でゴールデンタイムの橙が出ていると、図が実際の見え方と食い違うだけでなく、
/// 雲量を変えても絵が変わらないという A-1 と同じ問題がここにも残る
enum SkyPalette {

  /// 色を成分のまま保持する中間表現。
  /// SwiftUI の Color は成分を取り出せないため、雲量による混色は変換前に済ませる
  struct SkyColor: Equatable {
    var red: Double
    var green: Double
    var blue: Double

    var color: Color { Color(red: red, green: green, blue: blue) }

    /// 無彩色に見えるか（彩度がほぼ無い）。曇天の色を検証するために使う
    var isNearlyGray: Bool {
      let maximum = max(red, green, blue)
      let minimum = min(red, green, blue)
      return maximum - minimum < 0.04
    }
  }

  // MARK: - 俯瞰図の円盤

  /// 俯瞰図の円盤を塗る色と、その縁の色
  static func disc(for sunElevation: Double, cloudCover: Int?) -> (fill: SkyColor, edge: SkyColor) {
    if isUnknownDaylight(sunElevation, cloudCover: cloudCover) { return (gray(0.95), gray(0.55)) }
    let base = clearSkyDisc(for: sunElevation)
    return (
      overcast(base.fill, cloudCover: cloudCover), overcast(base.edge, cloudCover: cloudCover)
    )
  }

  private static func clearSkyDisc(for sunElevation: Double) -> (fill: SkyColor, edge: SkyColor) {
    switch sunElevation {
    case ..<(-18): return (SkyColor(red: 0.05, green: 0.06, blue: 0.13), gray(0.35))
    case ..<(-12): return (SkyColor(red: 0.07, green: 0.09, blue: 0.20), gray(0.40))
    case ..<(-6): return (SkyColor(red: 0.10, green: 0.13, blue: 0.28), gray(0.45))
    case ..<0: return (SkyColor(red: 0.20, green: 0.24, blue: 0.45), gray(0.55))
    case ..<5: return (SkyColor(red: 0.98, green: 0.78, blue: 0.55), gray(0.55))
    case ..<20: return (SkyColor(red: 1.0, green: 0.88, blue: 0.68), gray(0.55))
    case ..<45: return (SkyColor(red: 0.86, green: 0.92, blue: 0.98), gray(0.55))
    default: return (SkyColor(red: 0.78, green: 0.88, blue: 0.98), gray(0.55))
    }
  }

  // MARK: - 3D ビューの背景

  /// 3D ビューの背景に敷く天頂→地平のグラデーション
  static func backgroundGradient(for sunElevation: Double, cloudCover: Int?) -> LinearGradient {
    LinearGradient(
      colors: backgroundColors(for: sunElevation, cloudCover: cloudCover).map(\.color),
      startPoint: .top, endPoint: .bottom)
  }

  /// グラデーションの段。曇るほど彩度が落ちるだけでなく、天頂と地平の差そのものが縮む
  /// （快晴の空は上下で色が大きく違うが、曇天は一様な灰色になる）
  static func backgroundColors(for sunElevation: Double, cloudCover: Int?) -> [SkyColor] {
    if isUnknownDaylight(sunElevation, cloudCover: cloudCover) { return [gray(0.86), gray(0.95)] }
    let base = clearSkyBackground(for: sunElevation).map { overcast($0, cloudCover: cloudCover) }
    guard let cloudCover, !base.isEmpty else { return base }

    let cover = coverRatio(cloudCover)
    let flattening = cover * 0.7
    let average = SkyColor(
      red: base.map(\.red).reduce(0, +) / Double(base.count),
      green: base.map(\.green).reduce(0, +) / Double(base.count),
      blue: base.map(\.blue).reduce(0, +) / Double(base.count))
    return base.map { blend($0, toward: average, amount: flattening) }
  }

  private static func clearSkyBackground(for sunElevation: Double) -> [SkyColor] {
    switch sunElevation {
    case ..<(-18):
      return [
        SkyColor(red: 0.02, green: 0.03, blue: 0.09), SkyColor(red: 0.05, green: 0.06, blue: 0.14),
      ]
    case ..<(-6):
      return [
        SkyColor(red: 0.05, green: 0.07, blue: 0.20), SkyColor(red: 0.14, green: 0.16, blue: 0.34),
      ]
    case ..<0:
      return [
        SkyColor(red: 0.10, green: 0.16, blue: 0.38), SkyColor(red: 0.36, green: 0.32, blue: 0.50),
      ]
    case ..<5:
      return [
        SkyColor(red: 0.24, green: 0.42, blue: 0.70), SkyColor(red: 0.97, green: 0.62, blue: 0.36),
      ]
    case ..<20:
      return [
        SkyColor(red: 0.30, green: 0.55, blue: 0.85), SkyColor(red: 1.0, green: 0.80, blue: 0.55),
      ]
    default:
      return [
        SkyColor(red: 0.20, green: 0.45, blue: 0.85), SkyColor(red: 0.70, green: 0.85, blue: 0.97),
      ]
    }
  }

  // MARK: - 雲量の適用

  /// 太陽は出ているが雲量が分からないか。このとき空は無彩色にする。青空や夕焼けの色で塗ると、
  /// 気象庁が「雨」と発表している日まで晴れて見える。曇天の灰色（もっと暗い）にもしない。
  /// 太陽が地平線下の暗さは雲量によらないので、夜と薄明の色はそのまま使う
  private static func isUnknownDaylight(_ sunElevation: Double, cloudCover: Int?) -> Bool {
    cloudCover == nil && !isDark(sunElevation)
  }

  /// 雲量を反映した色。彩度を落として灰色へ寄せ、あわせてわずかに暗くする。
  ///
  /// nil（雲量が分からない）は色を変えずに返す。日中は `isUnknownDaylight` が先に無彩色へ
  /// 分けるので、ここへ来る nil は夜と薄明だけ
  static func overcast(_ base: SkyColor, cloudCover: Int?) -> SkyColor {
    guard let cloudCover else { return base }
    let cover = coverRatio(cloudCover)
    // 雲は色を奪うが、明るさまでは奪いきらない（曇天の日中は暗いが真っ暗ではない）
    let luminance = 0.299 * base.red + 0.587 * base.green + 0.114 * base.blue
    let desaturated = blend(
      base, toward: SkyColor(red: luminance, green: luminance, blue: luminance),
      amount: cover * 0.85)
    let dimming = 1 - cover * 0.18
    return SkyColor(
      red: desaturated.red * dimming,
      green: desaturated.green * dimming,
      blue: desaturated.blue * dimming)
  }

  private static func coverRatio(_ cloudCover: Int) -> Double {
    Double(min(100, max(0, cloudCover))) / 100
  }

  private static func blend(_ from: SkyColor, toward to: SkyColor, amount: Double) -> SkyColor {
    SkyColor(
      red: from.red + (to.red - from.red) * amount,
      green: from.green + (to.green - from.green) * amount,
      blue: from.blue + (to.blue - from.blue) * amount)
  }

  private static func gray(_ white: Double) -> SkyColor {
    SkyColor(red: white, green: white, blue: white)
  }

  /// 空が暗い（太陽が地平線下）か。図の上に載せる文字色の切り替えに使う
  static func isDark(_ sunElevation: Double) -> Bool { sunElevation < 0 }
}
