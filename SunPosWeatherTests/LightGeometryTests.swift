import Foundation
import Testing

@testable import SunPosWeather

struct LightGeometryTests {

  // MARK: - 入射区分

  @Test func sunBehindCameraIsFrontLight() {
    // カメラが北（0°）を向き、太陽が南（180°）＝真後ろ → 順光
    #expect(LightGeometry.incidence(cameraAzimuth: 0, sunAzimuth: 180) == .front)
  }

  @Test func sunInFrontOfCameraIsBackLight() {
    // カメラが向いている先に太陽がある → 逆光
    #expect(LightGeometry.incidence(cameraAzimuth: 0, sunAzimuth: 0) == .back)
    #expect(LightGeometry.incidence(cameraAzimuth: 270, sunAzimuth: 270) == .back)
  }

  @Test func sunAtRightAngleIsSideLight() {
    // カメラが北向き、太陽が東（右手90°）→ 右からのサイド光
    #expect(LightGeometry.incidence(cameraAzimuth: 0, sunAzimuth: 90) == .sideRight)
    // 太陽が西（左手90°）→ 左からのサイド光
    #expect(LightGeometry.incidence(cameraAzimuth: 0, sunAzimuth: 270) == .sideLeft)
  }

  @Test func halfBackAndHalfFrontLight() {
    #expect(LightGeometry.incidence(cameraAzimuth: 0, sunAzimuth: 45) == .backRight)
    #expect(LightGeometry.incidence(cameraAzimuth: 0, sunAzimuth: 315) == .backLeft)
    #expect(LightGeometry.incidence(cameraAzimuth: 0, sunAzimuth: 135) == .frontRight)
    #expect(LightGeometry.incidence(cameraAzimuth: 0, sunAzimuth: 225) == .frontLeft)
  }

  @Test func incidenceWrapsAcrossNorth() {
    // カメラが北西寄り（350°）、太陽が北東寄り（10°）＝相対 +20° → 逆光のまま
    #expect(LightGeometry.incidence(cameraAzimuth: 350, sunAzimuth: 10) == .back)
    // 相対 +90° → 右サイド
    #expect(LightGeometry.incidence(cameraAzimuth: 350, sunAzimuth: 80) == .sideRight)
  }

  // MARK: - 相対方位

  @Test func relativeBearingIsSignedAndWithinHalfTurn() {
    #expect(LightGeometry.relativeBearing(cameraAzimuth: 0, sunAzimuth: 90) == 90)
    #expect(LightGeometry.relativeBearing(cameraAzimuth: 0, sunAzimuth: 270) == -90)
    #expect(LightGeometry.relativeBearing(cameraAzimuth: 350, sunAzimuth: 10) == 20)
    #expect(LightGeometry.relativeBearing(cameraAzimuth: 10, sunAzimuth: 350) == -20)
  }

  // MARK: - 方位の正規化

  @Test func azimuthWrapsIntoZeroToThreeSixty() {
    // 3D を回し続けると角度が範囲外へ出ていくため、保存前に畳む
    #expect(LightGeometry.normalizedAzimuth(370) == 10)
    #expect(LightGeometry.normalizedAzimuth(-10) == 350)
    #expect(LightGeometry.normalizedAzimuth(-370) == 350)
    #expect(LightGeometry.normalizedAzimuth(0) == 0)
  }

  @Test func angularDifferenceTakesTheShortWayAround() {
    // 359° と 1° の差は 2° であって 358° ではない
    #expect(LightGeometry.angularDifference(359, 1) == 2)
    #expect(LightGeometry.angularDifference(10, 350) == 20)
    #expect(LightGeometry.angularDifference(90, 270) == 180)
    #expect(LightGeometry.angularDifference(45, 45) == 0)
  }

  @Test func angularDifferenceIgnoresFullTurns() {
    // 3D を一周回して戻ってきた視点は、登録値と「違う向き」ではない
    #expect(LightGeometry.angularDifference(400, 40) == 0)
    #expect(LightGeometry.angularDifference(-320, 40) == 0)
  }

  // MARK: - 地平線下

  @Test func belowHorizonHasNoIncidence() {
    let illumination = LightGeometry.illumination(
      cameraAzimuth: 0, sunAzimuth: 180, sunElevation: -3)
    #expect(illumination.incidence == nil)
    #expect(illumination.label == "直射光なし")
  }

  @Test func aboveHorizonCarriesIncidence() {
    let illumination = LightGeometry.illumination(
      cameraAzimuth: 0, sunAzimuth: 180, sunElevation: 30)
    #expect(illumination.incidence == .front)
    #expect(illumination.label == "順光")
  }

  // MARK: - 影

  @Test func shadowPointsAwayFromSun() {
    #expect(LightGeometry.shadowAzimuth(sunAzimuth: 90) == 270)
    #expect(LightGeometry.shadowAzimuth(sunAzimuth: 200) == 20)
    #expect(LightGeometry.shadowAzimuth(sunAzimuth: 0) == 180)
  }

  @Test func shadowIsLongerWhenSunIsLow() {
    let low = LightGeometry.shadowLengthRatio(sunElevation: 10)
    let high = LightGeometry.shadowLengthRatio(sunElevation: 60)
    #expect(low != nil && high != nil)
    #expect(low! > high!)
  }

  @Test func shadowAtFortyFiveDegreesEqualsSubjectHeight() {
    let ratio = LightGeometry.shadowLengthRatio(sunElevation: 45)
    #expect(ratio != nil)
    #expect(abs(ratio! - 1) < 0.0001)
  }

  @Test func shadowLengthIsCappedForVeryLowSun() {
    // 仰角がほぼ 0 では 1/tan が発散するため、上限で頭打ちにする
    let ratio = LightGeometry.shadowLengthRatio(sunElevation: 0.1, maxRatio: 6)
    #expect(ratio == 6)
  }

  /// 45° では影は被写体の高さと同じ長さになる。実寸表示はこの倍率に実高を掛けるだけ
  @Test func shadowLengthInMetersUsesSubjectHeight() {
    let shadow = LightGeometry.shadowLength(sunElevation: 45, subjectHeightMeters: 4.1)
    #expect(shadow != nil)
    #expect(abs(shadow!.meters - 4.1) < 0.001)
    #expect(!shadow!.isCapped)
  }

  /// 頭打ちになったことを呼び出し側が知れないと、「24m」と言い切ってしまう
  @Test func shadowLengthReportsWhenCapped() {
    let shadow = LightGeometry.shadowLength(sunElevation: 0.1, subjectHeightMeters: 4.1)
    #expect(shadow?.isCapped == true)
    #expect(abs((shadow?.meters ?? 0) - 24.6) < 0.001)
  }

  /// 高さの代表値を置けないジャンル（風景）は実寸を出さない。
  /// 適当な高さを仮定すると、地点ごとに違うはずの長さを断定することになる
  @Test func shadowLengthIsUnavailableWithoutSubjectHeight() {
    #expect(LightGeometry.shadowLength(sunElevation: 45, subjectHeightMeters: nil) == nil)
    #expect(LightGeometry.shadowLength(sunElevation: -5, subjectHeightMeters: 4.1) == nil)
  }

  @Test func noShadowBelowHorizon() {
    #expect(LightGeometry.shadowLengthRatio(sunElevation: 0) == nil)
    #expect(LightGeometry.shadowLengthRatio(sunElevation: -5) == nil)
  }

  // MARK: - 雲量による直射光の減衰

  @Test func clearSkyKeepsFullDirectSun() {
    #expect(LightGeometry.directSunFraction(cloudCover: 0) == 1)
  }

  @Test func directSunDecreasesAsCloudsIncrease() {
    let clear = LightGeometry.directSunFraction(cloudCover: 10)
    let partly = LightGeometry.directSunFraction(cloudCover: 50)
    let overcast = LightGeometry.directSunFraction(cloudCover: 100)
    #expect(clear > partly)
    #expect(partly > overcast)
  }

  @Test func overcastLeavesAlmostNoDirectSun() {
    // 曇天でも完全な 0 にはしない（俯瞰図の描画がすべて消えると図として読めなくなる）
    let overcast = LightGeometry.directSunFraction(cloudCover: 100)
    #expect(overcast > 0)
    #expect(overcast < 0.1)
  }

  @Test func missingForecastIsNotTreatedAsOvercast() {
    // 予報なしは減衰を仮定できない。0%（快晴）と同じ 1 を返し、
    // 「快晴」との区別は呼び出し側の描き分けが担う
    #expect(LightGeometry.directSunFraction(cloudCover: nil) == 1)
  }

  @Test func outOfRangeCloudCoverIsClamped() {
    #expect(LightGeometry.directSunFraction(cloudCover: -20) == 1)
    #expect(
      LightGeometry.directSunFraction(cloudCover: 140)
        == LightGeometry.directSunFraction(cloudCover: 100))
  }

  // MARK: - 影の出方の分類

  @Test func shadowSharpnessFollowsCloudCover() {
    #expect(LightGeometry.shadowSharpness(cloudCover: 0) == .crisp)
    #expect(LightGeometry.shadowSharpness(cloudCover: 30) == .crisp)
    #expect(LightGeometry.shadowSharpness(cloudCover: 60) == .soft)
    #expect(LightGeometry.shadowSharpness(cloudCover: 95) == .absent)
  }

  @Test func missingForecastHasUnknownSharpness() {
    // 予報が無いときに「くっきりした影」と言い切らない
    #expect(LightGeometry.shadowSharpness(cloudCover: nil) == .unknown)
  }

  @Test func sharpnessBoundariesMatchDirectSunFraction() {
    // 描画（SimulatorCanvas）も文言もこの区分を共有するため、境界が動いたら気付けるようにする
    for cover in 0...100 {
      let fraction = LightGeometry.directSunFraction(cloudCover: cover)
      let sharpness = LightGeometry.shadowSharpness(cloudCover: cover)
      switch sharpness {
      case .crisp: #expect(fraction >= 0.6)
      case .soft: #expect(fraction >= 0.2 && fraction < 0.6)
      case .absent: #expect(fraction < 0.2)
      case .unknown: Issue.record("雲量 \(cover)% で unknown になった")
      }
    }
  }

  // MARK: - 説明文

  @Test func descriptionMentionsFaceOnlyWhenShadowsAreCrisp() {
    let sunlit = LightGeometry.illumination(
      cameraAzimuth: 0, sunAzimuth: 180, sunElevation: 30)

    // 快晴では面の明暗まで踏み込む
    let clear = LightGeometry.description(illumination: sunlit, cloudCover: 10)
    #expect(clear.contains("順光"))
    #expect(clear.contains("正面が全面的に照らされる"))

    // 曇天で「正面が全面的に照らされる」と言うと嘘になる
    let overcast = LightGeometry.description(illumination: sunlit, cloudCover: 95)
    #expect(overcast.contains("順光"))
    #expect(overcast.contains("影は出ない"))
    #expect(!overcast.contains("正面が全面的に照らされる"))
  }

  @Test func descriptionSaysUnknownWhenForecastIsMissing() {
    let sunlit = LightGeometry.illumination(
      cameraAzimuth: 0, sunAzimuth: 180, sunElevation: 30)
    let text = LightGeometry.description(illumination: sunlit, cloudCover: nil)
    #expect(text.contains("順光"))
    #expect(text.contains("不明"))
  }

  /// 雲量をもともと出さない提供元では、影のことは言わず向きだけを言う（快晴の文言にもしない）
  @Test func descriptionOmitsShadowsWhenCloudCoverIsNeverPublished() {
    for camera in [0.0, nil] {
      let sunlit = LightGeometry.illumination(
        cameraAzimuth: camera, sunAzimuth: 180, sunElevation: 30)
      #expect(
        LightGeometry.description(
          illumination: sunlit, cloudCover: nil, publishesCloudCover: false) == sunlit.label)
    }
    // 直射光が無いことは雲量と関係なく言う
    let dark = LightGeometry.illumination(cameraAzimuth: 0, sunAzimuth: 180, sunElevation: -4)
    #expect(
      LightGeometry.description(illumination: dark, cloudCover: nil, publishesCloudCover: false)
        == LightGeometry.description(illumination: dark, cloudCover: nil))
  }

  @Test func descriptionIgnoresCloudsBelowHorizon() {
    // 地平線下では雲量に関係なく直射光が無い
    let dark = LightGeometry.illumination(cameraAzimuth: 0, sunAzimuth: 180, sunElevation: -4)
    #expect(
      LightGeometry.description(illumination: dark, cloudCover: 0)
        == LightGeometry.description(illumination: dark, cloudCover: 100))
  }

  // MARK: - カメラ向き未設定

  /// カメラ向きが決まっていない地点で 0°（真北）に落とすと、決めてもいない向きを根拠に
  /// 順光・逆光を語ることになる。未設定は未設定のまま扱う
  @Test func unsetCameraAzimuthDoesNotFallBackToNorth() {
    let unset = LightGeometry.illumination(
      cameraAzimuth: nil, sunAzimuth: 180, sunElevation: 30)
    let north = LightGeometry.illumination(cameraAzimuth: 0, sunAzimuth: 180, sunElevation: 30)

    #expect(unset.incidence == nil)
    #expect(north.incidence == .front)
    #expect(unset.label != north.label)
    // 影の出方は雲量だけで決まるので、向きが未設定でも太陽が出ていれば言える
    #expect(unset.hasDirectSun)
    let text = LightGeometry.description(illumination: unset, cloudCover: 10)
    #expect(text.contains("未設定"))
    #expect(text.contains(LightGeometry.ShadowSharpness.crisp.label))
  }

  /// 太陽が出ていないことはカメラ向きを知らなくても言える。未設定より地平線下が優先
  @Test func belowHorizonWinsOverUnsetCamera() {
    let night = LightGeometry.illumination(cameraAzimuth: nil, sunAzimuth: 180, sunElevation: -4)
    #expect(!night.hasDirectSun)
    #expect(night.label == LightGeometry.Illumination.belowHorizon.label)
  }

  // MARK: - 稜線による遮蔽

  @Test func lowSunIsOccludedByRidgeOnItsOwnSide() {
    // 太陽は東（方位90°）で仰角5° → 日の出側の稜線10°より低いので隠れている
    #expect(
      LightGeometry.isOccludedByRidge(
        sunAzimuth: 90, sunElevation: 5, sunriseRidge: 10, sunsetRidge: 0))
    // 西側の稜線は日の出側には効かない
    #expect(
      !LightGeometry.isOccludedByRidge(
        sunAzimuth: 90, sunElevation: 5, sunriseRidge: 0, sunsetRidge: 30))
  }

  @Test func sunAboveRidgeCrestIsNotOccluded() {
    #expect(
      !LightGeometry.isOccludedByRidge(
        sunAzimuth: 270, sunElevation: 20, sunriseRidge: 0, sunsetRidge: 15))
  }

  @Test func zeroRidgeElevationMeansNoOcclusion() {
    // 0 は「遮蔽なし」。仰角がほぼ0でも隠れない
    #expect(
      !LightGeometry.isOccludedByRidge(
        sunAzimuth: 90, sunElevation: 0.5, sunriseRidge: 0, sunsetRidge: 0))
  }

  @Test func occludedByRidgeHasNoDirectLight() {
    let illumination = LightGeometry.illumination(
      cameraAzimuth: 0, sunAzimuth: 90, sunElevation: 5, isOccludedByRidge: true)
    guard case .occludedByRidge = illumination else {
      Issue.record("occludedByRidge を期待したが \(illumination) だった")
      return
    }
    #expect(!illumination.hasDirectSun)
    #expect(illumination.incidence == nil)
    #expect(LightGeometry.directSunFraction(cloudCover: 0, isOccludedByRidge: true) == 0)
    #expect(
      LightGeometry.shadowSharpness(cloudCover: 0, isOccludedByRidge: true) == .absent)
  }

  @Test func occludedByRidgeIsDistinctFromBelowHorizon() {
    // どちらも「直射光なし」だが、稜線に隠れているのと太陽が沈んでいるのは別の事実
    let occluded = LightGeometry.illumination(
      cameraAzimuth: 0, sunAzimuth: 90, sunElevation: 5, isOccludedByRidge: true)
    let night = LightGeometry.illumination(cameraAzimuth: 0, sunAzimuth: 90, sunElevation: -5)
    #expect(occluded.label != night.label)
  }

  // MARK: - 視程（大気の抜け）

  @Test func clarityFollowsVisibility() {
    #expect(LightGeometry.clarity(visibilityMeters: 500) == .fog)
    #expect(LightGeometry.clarity(visibilityMeters: 4000) == .haze)
    #expect(LightGeometry.clarity(visibilityMeters: 15000) == .slightHaze)
    #expect(LightGeometry.clarity(visibilityMeters: 30000) == .clear)
  }

  /// 視程の予報が無いことを「抜けている」と言ってしまうと、雲量 nil を快晴と
  /// 混同しないようにしている方針と矛盾する
  @Test func missingVisibilityIsUnknownNotClear() {
    #expect(LightGeometry.clarity(visibilityMeters: nil) == .unknown)
    #expect(LightGeometry.clarity(visibilityMeters: nil).label != LightGeometry.Clarity.clear.label)
  }

  /// 抜けている日に毎回「遠景まで抜ける」と書いても情報にならず、
  /// 霞んだ日の一言が埋もれる。足すのは実際に遠景が失われるときだけ
  @Test func descriptionMentionsHazeOnlyWhenDistanceIsLost() {
    let sunlit = LightGeometry.illumination(cameraAzimuth: 0, sunAzimuth: 180, sunElevation: 30)
    let base = LightGeometry.description(illumination: sunlit, cloudCover: 10)

    #expect(
      LightGeometry.description(illumination: sunlit, cloudCover: 10, visibilityMeters: 30000)
        == base)
    #expect(
      LightGeometry.description(illumination: sunlit, cloudCover: 10, visibilityMeters: nil) == base
    )

    let hazy = LightGeometry.description(
      illumination: sunlit, cloudCover: 10, visibilityMeters: 4000)
    #expect(hazy.hasPrefix(base))
    #expect(hazy.contains("霞む"))
  }
}
