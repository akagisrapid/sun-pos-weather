import Foundation

/// カメラ・被写体・太陽の方位関係から「光がどちら側から当たるか」を導く幾何計算。
///
/// ここで返すのは事実の分類（順光・逆光・サイド光は入射角の呼び名）であって、
/// 良し悪しの判定ではない。撮り鉄は順光を、ポートレートは逆光を求めるため、
/// どの入射が「良い」かはジャンルによって正反対になる。
enum LightGeometry {

  /// カメラの向きを基準にした、太陽光の入射方向の区分。
  /// カメラが被写体を見ている前提で、被写体のどちら側が照らされるかを表す。
  enum Incidence: String {
    /// 太陽がカメラの背後。被写体の正面（カメラ向きの面）が照らされる
    case front
    case frontLeft
    case frontRight
    /// 太陽がカメラの真横。被写体の側面が照らされ、反対側に濃い影ができる
    case sideLeft
    case sideRight
    case backLeft
    case backRight
    /// 太陽がカメラの正面。被写体のカメラ向きの面が影になる
    case back

    var label: String {
      switch self {
      case .front: return String(localized: "順光")
      case .frontLeft: return String(localized: "左からの半順光")
      case .frontRight: return String(localized: "右からの半順光")
      case .sideLeft: return String(localized: "左からのサイド光")
      case .sideRight: return String(localized: "右からのサイド光")
      case .backLeft: return String(localized: "左からの半逆光")
      case .backRight: return String(localized: "右からの半逆光")
      case .back: return String(localized: "逆光")
      }
    }

    /// 8 区分を 3 つに束ねた粗い区分。時間帯として帯に塗り分けるときに使う。
    /// 45° 刻みの 8 色が横に並んでも読めないので、「どちら側から」だけを残す
    var group: IncidenceGroup {
      switch self {
      case .front, .frontLeft, .frontRight: return .front
      case .sideLeft, .sideRight: return .side
      case .backLeft, .backRight, .back: return .back
      }
    }

    /// 被写体のカメラ向きの面がどれだけ照らされるかを短く言い添える補足。
    /// 「良い/悪い」ではなく、面の明暗という事実だけを述べる
    var faceDescription: String {
      switch self {
      case .front: return String(localized: "正面が全面的に照らされる")
      case .frontLeft, .frontRight: return String(localized: "正面が照らされ、片側にわずかな影")
      case .sideLeft, .sideRight: return String(localized: "正面の半分が影になる")
      case .backLeft, .backRight: return String(localized: "正面のほとんどが影になる")
      case .back: return String(localized: "正面が影、輪郭が光る")
      }
    }
  }

  /// 入射区分を「どちら側から」だけに束ねた 3 区分。
  ///
  /// これも良し悪しではない。**順光を待つ人と逆光を待つ人が同じアプリを使う**ので、
  /// 帯の色分けでどれかを強調したり、順光だけを抜き出して並べたりしないこと
  enum IncidenceGroup: String {
    case front
    case side
    case back

    var label: String {
      switch self {
      case .front: return String(localized: "順光")
      case .side: return String(localized: "サイド光")
      case .back: return String(localized: "逆光")
      }
    }
  }

  /// 地面に落ちる影の出方。雲量だけで決まる。
  ///
  /// 「順光」だけでは、その光が硬いのか無いのかが分からない。曇天の順光と快晴の順光は
  /// 写真としてまったく別物なので、光線（どちらから）と天気（どんな光か）を
  /// 一続きの言葉で言えるようにするための区分。
  ///
  /// これは良し悪しの判定ではなく、雲量から導かれる見え方の記述。硬い影を求める人も
  /// 影の出ない曇天を求める人もいるので、どれが望ましいかは言わない。
  ///
  /// case 名に `none` を使わないのは、`Optional.none` と紛れるため
  enum ShadowSharpness {
    /// 直射が支配的。輪郭のはっきりした影が出る
    case crisp
    /// 雲を通った光が混ざる。影は出るが輪郭が緩む
    case soft
    /// 直射がほぼ残らない。地面に影が出ない
    case absent
    /// 雲量の予報が無く、影の出方を判断できない
    case unknown

    var label: String {
      switch self {
      case .crisp: return String(localized: "くっきりした影")
      case .soft: return String(localized: "輪郭の柔らかい影")
      case .absent: return String(localized: "影は出ない")
      case .unknown: return String(localized: "影の出方は不明")
      }
    }
  }

  /// 大気の抜け具合。視程（メートル）だけで決まる。
  ///
  /// 雲量と影の出方だけでは「快晴なのに遠景が白く霞んで抜けない」日を表現できない。
  /// 雲は光の**強さ**を決め、視程は光の**届く距離**を決める別々の変数なので、
  /// `ShadowSharpness` に混ぜず独立した語彙にしてある。
  ///
  /// これも良し悪しの判定ではない。抜けた空を求める人もいれば、霞んだ空気感を狙う人もいる
  enum Clarity {
    /// 遠景まで見通せる
    case clear
    /// 遠景がやや白む
    case slightHaze
    /// 遠景が霞む
    case haze
    /// 数百 m 先が見えない
    case fog
    /// 視程の予報が無い
    case unknown

    var label: String {
      switch self {
      case .clear: return String(localized: "遠景まで抜ける")
      case .slightHaze: return String(localized: "遠景がやや白む")
      case .haze: return String(localized: "遠景が霞む")
      case .fog: return String(localized: "霧")
      case .unknown: return String(localized: "視程の予報なし")
      }
    }
  }

  /// 視程から大気の抜け具合を分類する。境界は気象通報で使われる区分に合わせてある
  /// （霧 = 1km 未満、もや = 10km 未満）
  static func clarity(visibilityMeters: Double?) -> Clarity {
    guard let visibilityMeters else { return .unknown }
    switch visibilityMeters {
    case ..<1000: return .fog
    case ..<10000: return .haze
    case ..<20000: return .slightHaze
    default: return .clear
    }
  }

  /// 太陽が地平線より下にあるかを含めた、その時刻の光の状態
  enum Illumination {
    /// 太陽が地平線上にある。入射区分を持つ
    case sunlit(Incidence)
    /// 太陽が地平線下。方位はあるが直射光は無い
    case belowHorizon
    /// 太陽は地平線上にあるが、稜線（山・ビルなどの遮蔽物）に隠れて直射光が届かない
    case occludedByRidge
    /// 太陽は出ているが、地点のカメラ向きが未設定で入射区分を決められない。
    /// 既定値の 0°（真北）で代用すると、決めてもいない向きを根拠に順光・逆光を語ることになる
    case cameraUnset

    var incidence: Incidence? {
      if case .sunlit(let value) = self { return value }
      return nil
    }

    /// 直射光があるか（＝影の話ができるか）。カメラ向きが未設定でも太陽は出ている
    var hasDirectSun: Bool {
      switch self {
      case .belowHorizon, .occludedByRidge: return false
      case .sunlit, .cameraUnset: return true
      }
    }

    var label: String {
      switch self {
      case .sunlit(let incidence): return incidence.label
      case .belowHorizon: return String(localized: "直射光なし")
      case .occludedByRidge: return String(localized: "稜線に隠れている")
      case .cameraUnset: return String(localized: "カメラ向き未設定")
      }
    }
  }

  /// カメラ方位と太陽方位から入射区分を求める。
  /// - Parameters:
  ///   - cameraAzimuth: カメラが向いている方位（真北0°・時計回り）。**nil は「未設定」**で、
  ///     0°（真北）に落とさず `.cameraUnset` を返す。順光・逆光を語る画面はすべてここを通るので、
  ///     未設定の地点で光の向きが言い切られるのをこの一点で止められる
  ///   - sunAzimuth: 太陽の方位（同上）
  ///   - sunElevation: 太陽の仰角。0°以下では直射光が無いものとして扱う
  ///   - isOccludedByRidge: 稜線（山・ビルなどの遮蔽物）に隠れて直射光が届かないか。
  ///     `isOccludedByRidge(sunAzimuth:sunElevation:sunriseRidge:sunsetRidge:)` で求める
  static func illumination(
    cameraAzimuth: Double?, sunAzimuth: Double, sunElevation: Double,
    isOccludedByRidge: Bool = false
  ) -> Illumination {
    // 地平線下の判定を先に置く。太陽が出ていないことはカメラ向きを知らなくても言える
    guard sunElevation > 0 else { return .belowHorizon }
    guard !isOccludedByRidge else { return .occludedByRidge }
    guard let cameraAzimuth else { return .cameraUnset }
    return .sunlit(incidence(cameraAzimuth: cameraAzimuth, sunAzimuth: sunAzimuth))
  }

  /// 太陽が地平線上にあっても、稜線（山・ビルなどの遮蔽物）に隠れて直射光が届かないか。
  ///
  /// `ShootingSpot.sunriseRidgeElevation` / `sunsetRidgeElevation`（東側・西側それぞれ 1 つの
  /// 遮蔽仰角）をそのまま流用する。太陽が真南（180°）より東なら日の出側、西なら日の入り側の
  /// 値と比較する — `SolarCalculator.sunTimes` が日の出・日の入りの時刻を決めるのと同じ考え方を
  /// 一日の任意の時刻へ広げたもの。
  ///
  /// **方位ごとに遮蔽の高さが変わる地点（特定方位だけを隠すビルなど）は表現できない**
  /// （東半分・西半分それぞれ一律の仰角として扱う、山向けの粗い近似）
  static func isOccludedByRidge(
    sunAzimuth: Double, sunElevation: Double, sunriseRidge: Double, sunsetRidge: Double
  ) -> Bool {
    let ridge = sunAzimuth < 180 ? sunriseRidge : sunsetRidge
    return ridge > 0 && sunElevation < ridge
  }

  /// 方位を 0..<360 に畳む。3D をぐるぐる回すと角度が範囲外へ出ていくため、
  /// 保存前・比較前にこれを通す
  static func normalizedAzimuth(_ azimuth: Double) -> Double {
    let value = azimuth.truncatingRemainder(dividingBy: 360)
    return value < 0 ? value + 360 : value
  }

  /// 2 つの方位の差を 0...180 で返す。359° と 1° の差は 2° であって 358° ではない
  static func angularDifference(_ lhs: Double, _ rhs: Double) -> Double {
    let diff = abs(normalizedAzimuth(lhs) - normalizedAzimuth(rhs))
    return min(diff, 360 - diff)
  }

  /// カメラの向きを 0° としたときの太陽の相対方位を -180...180 で返す。
  /// 正がカメラから見て右手側、負が左手側
  static func relativeBearing(cameraAzimuth: Double, sunAzimuth: Double) -> Double {
    let diff = (sunAzimuth - cameraAzimuth).truncatingRemainder(dividingBy: 360)
    if diff > 180 { return diff - 360 }
    if diff < -180 { return diff + 360 }
    return diff
  }

  static func incidence(cameraAzimuth: Double, sunAzimuth: Double) -> Incidence {
    // 相対方位 0° はカメラが向いている先に太陽がある状態＝逆光。
    // 180° は太陽が背後＝順光。45° 刻みの 8 区分に丸める
    let relative = relativeBearing(cameraAzimuth: cameraAzimuth, sunAzimuth: sunAzimuth)
    let magnitude = abs(relative)
    let isRight = relative >= 0

    switch magnitude {
    case ..<22.5: return .back
    case ..<67.5: return isRight ? .backRight : .backLeft
    case ..<112.5: return isRight ? .sideRight : .sideLeft
    case ..<157.5: return isRight ? .frontRight : .frontLeft
    default: return .front
    }
  }

  /// 被写体が地面に落とす影の方位（真北0°・時計回り）。太陽の真反対側へ伸びる
  static func shadowAzimuth(sunAzimuth: Double) -> Double {
    (sunAzimuth + 180).truncatingRemainder(dividingBy: 360)
  }

  /// 被写体の高さを 1 としたときの影の長さ（= 1/tan(仰角)）。
  /// 仰角が 0 以下、あるいは極端に低いと影は無限に伸びるため上限で頭打ちにする
  static func shadowLengthRatio(sunElevation: Double, maxRatio: Double = 6) -> Double? {
    guard sunElevation > 0 else { return nil }
    let ratio = 1 / tan(sunElevation * .pi / 180)
    return min(maxRatio, max(0, ratio))
  }

  /// 影が実際に何メートル伸びるか。`shadowLengthRatio` に被写体の実高を掛けるだけ。
  ///
  /// 図の中の影は無次元（被写体マーカーの何倍か）でしか読めないので、「17 時の影は
  /// 列車の 11m 先まで伸びる」を言えるようにするためのもの。高さは
  /// `SpotGenre.subjectHeightMeters` が持ち、**3D の見た目の高さとは別物**。
  ///
  /// - Parameter subjectHeightMeters: nil（風景など代表値を置けないジャンル）では nil を返す。
  ///   適当な高さを仮定すると、地点ごとに違うはずの長さを断定してしまう
  /// - Returns: `isCapped` は上限で頭打ちになったことを示す。太陽が低いほど影は際限なく
  ///   伸びるので、頭打ちの値をそのまま「24m」と言い切らず「24m 以上」と断るために返す
  static func shadowLength(
    sunElevation: Double, subjectHeightMeters: Double?, maxRatio: Double = 6
  ) -> (meters: Double, isCapped: Bool)? {
    guard let height = subjectHeightMeters,
      let ratio = shadowLengthRatio(sunElevation: sunElevation, maxRatio: .infinity)
    else { return nil }
    return (min(ratio, maxRatio) * height, ratio > maxRatio)
  }

  /// 雲量から、直射光がどれだけ残るかの割合（0.08...1）。
  ///
  /// 影の濃さ・光線の見え方・被写体の明暗差は、どれもこの一つの割合から導く。
  /// 表現ごとに別の係数を持たせると、同じ時刻の絵で「影は濃いのに面の明暗差が無い」
  /// といった食い違いが出るため、光の強さに関わる表現はすべてここを通す。
  ///
  /// nil（予報なし）は減衰を仮定できないので 1 を返す。これは「快晴」と断定したのではなく
  /// 未確定という意味なので、呼び出し側は快晴の絵にせず向きだけを描くこと（影は輪郭だけなど）。
  ///
  /// 減衰の式は 3D の直射光（`SunLightTransform.sunlightComponent`）と揃えてある。
  /// 俯瞰図と 3D で同じ時刻の光の強さが食い違うと、どちらが正しいのか読めなくなる
  ///
  /// `isOccludedByRidge` が true のときは雲量に関わらず 0（稜線が直射光をすべて遮る）
  static func directSunFraction(cloudCover: Int?, isOccludedByRidge: Bool = false) -> Double {
    guard !isOccludedByRidge else { return 0 }
    guard let cloudCover else { return 1 }
    let ratio = Double(min(100, max(0, cloudCover))) / 100
    return max(0.08, 1 - ratio * 0.92)
  }

  /// 雲量から影の出方を分類する。
  ///
  /// **描画の閾値もここを使うこと。** 俯瞰図が影を描くかどうかと、画面の文字が
  /// 「影は出ない」と言うかどうかが別々の数値で決まっていると、絵と言葉が食い違う。
  /// 境界は directSunFraction 換算で crisp ≧ 0.6（雲量 43% 以下）、soft ≧ 0.2（同 87% 以下）
  static func shadowSharpness(cloudCover: Int?, isOccludedByRidge: Bool = false) -> ShadowSharpness
  {
    guard !isOccludedByRidge else { return .absent }
    guard cloudCover != nil else { return .unknown }
    switch directSunFraction(cloudCover: cloudCover) {
    case 0.6...: return .crisp
    case 0.2...: return .soft
    default: return .absent
    }
  }

  /// 光の向きと質を一続きにした説明文。
  ///
  /// 俯瞰図・3D・一覧のどこでも同じ言い回しになるよう、文言の組み立てはここに集約する。
  /// 「順光」と言いながら曇天で影が出ない、という食い違いを防ぐのが主目的で、
  /// 影が出る場合にだけ面の明暗（faceDescription）まで踏み込む
  /// - Parameter visibilityMeters: 視程。**抜けているときは何も足さない**。
  ///   毎回「遠景まで抜ける」と書いても情報にならず、霞んでいる日の警告色が薄れる。
  ///   足すのは実際に遠景が失われる `haze` / `fog` のときだけ
  /// - Parameter publishesCloudCover: 予報の提供元が雲量を出しているか。気象庁の発表予報のように
  ///   もともと雲量が無いなら、毎回「影の出方は不明」と断らず、光の向きだけを言う
  static func description(
    illumination: Illumination, cloudCover: Int?, visibilityMeters: Double? = nil,
    publishesCloudCover: Bool = true
  ) -> String {
    let base =
      publishesCloudCover || cloudCover != nil || !illumination.hasDirectSun
      ? directionDescription(illumination: illumination, cloudCover: cloudCover)
      : illumination.label
    switch clarity(visibilityMeters: visibilityMeters) {
    case .haze, .fog:
      return String(localized: "\(base) ・ \(clarity(visibilityMeters: visibilityMeters).label)")
    case .clear, .slightHaze, .unknown:
      return base
    }
  }

  private static func directionDescription(illumination: Illumination, cloudCover: Int?) -> String {
    switch illumination {
    case .belowHorizon:
      return String(localized: "太陽は地平線の下（直射光なし）")
    case .occludedByRidge:
      return String(localized: "太陽は稜線の下（直射光なし）")
    case .cameraUnset:
      // 光の質（影の出方）は雲量だけで決まるのでカメラ向きが無くても言える。
      // 言えないのは向き（順光・逆光）だけなので、そこだけを未設定と断る
      return String(localized: "カメラ向き未設定 ・ \(shadowSharpness(cloudCover: cloudCover).label)")
    case .sunlit(let incidence):
      let sharpness = shadowSharpness(cloudCover: cloudCover)
      switch sharpness {
      case .crisp:
        // 明暗差がはっきり出るときだけ、どの面が照らされるかまで言う
        return String(localized: "\(incidence.label) ・ \(incidence.faceDescription)")
      case .soft, .absent, .unknown:
        return String(localized: "\(incidence.label) ・ \(sharpness.label)")
      }
    }
  }
}
