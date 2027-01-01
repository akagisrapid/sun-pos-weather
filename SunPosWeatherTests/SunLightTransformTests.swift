import RealityKit
import Testing

@testable import SunPosWeather

@MainActor
struct SunLightTransformTests {
  /// 雲量が分からない日中は、向きが読める直射光を残しつつ、快晴より影を薄くする
  @Test func unknownCloudCoverKeepsDirectionWithPalerShadow() {
    func directToSky(_ cloudCover: Int?) -> Float {
      SunLightTransform.sunlightComponent(sunElevation: 30, cloudCover: cloudCover).intensity
        / SunLightTransform.skylightComponent(sunElevation: 30, cloudCover: cloudCover).intensity
    }
    #expect(directToSky(nil) < directToSky(0))
    #expect(directToSky(nil) > directToSky(100))
  }

  /// 夜の明るさは雲量が分からなくても変えない
  @Test func unknownCloudCoverDoesNotBrightenNight() {
    #expect(
      SunLightTransform.skylightComponent(sunElevation: -10, cloudCover: nil).intensity
        == SunLightTransform.skylightComponent(sunElevation: -10, cloudCover: 0).intensity)
  }
}
