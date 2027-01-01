import Foundation
import Testing

@testable import SunPosWeather

struct SkyPaletteTests {

  // MARK: - 雲量による彩度の低下

  @Test func overcastSkyLosesItsColor() {
    // 日中の青空も、全天曇りならほぼ無彩色になる
    let clear = SkyPalette.disc(for: 30, cloudCover: 0)
    let overcast = SkyPalette.disc(for: 30, cloudCover: 100)
    #expect(!clear.fill.isNearlyGray)
    #expect(overcast.fill.isNearlyGray)
  }

  @Test func goldenHourOrangeDisappearsUnderThickCloud() {
    // 曇天でゴールデンタイムの橙が出ていると、実際の見え方と食い違う
    let clear = SkyPalette.disc(for: 10, cloudCover: 0)
    let overcast = SkyPalette.disc(for: 10, cloudCover: 100)
    let clearWarmth = clear.fill.red - clear.fill.blue
    let overcastWarmth = overcast.fill.red - overcast.fill.blue
    #expect(clearWarmth > 0.25)
    #expect(overcastWarmth < 0.05)
  }

  @Test func saturationFallsMonotonicallyWithCloudCover() {
    func saturation(_ cover: Int) -> Double {
      let fill = SkyPalette.disc(for: 30, cloudCover: cover).fill
      return max(fill.red, fill.green, fill.blue) - min(fill.red, fill.green, fill.blue)
    }
    #expect(saturation(0) > saturation(40))
    #expect(saturation(40) > saturation(80))
    #expect(saturation(80) > saturation(100))
  }

  @Test func cloudsDimTheSkyWithoutBlackingItOut() {
    // 曇天の日中は暗いが真っ暗ではない
    let overcast = SkyPalette.disc(for: 30, cloudCover: 100).fill
    #expect(overcast.red > 0.5)
    #expect(overcast.red < SkyPalette.disc(for: 30, cloudCover: 0).fill.red)
  }

  // MARK: - 予報なし

  @Test func missingCloudCoverIsNeitherClearNorOvercast() {
    // 雲量が分からない日中は無彩色にする。青空・夕焼けにも、曇天の暗い灰色にも見せない
    for elevation in [0.0, 3, 10, 30, 60] {
      let fill = SkyPalette.disc(for: elevation, cloudCover: nil).fill
      #expect(fill.isNearlyGray)
      #expect(fill.red > SkyPalette.disc(for: elevation, cloudCover: 100).fill.red)
      for color in SkyPalette.backgroundColors(for: elevation, cloudCover: nil) {
        #expect(color.isNearlyGray)
      }
    }
  }

  @Test func missingCloudCoverKeepsNightAndTwilightColors() {
    // 太陽が地平線下の暗さは雲量によらない
    for elevation in [-30.0, -15, -8, -3] {
      #expect(
        SkyPalette.disc(for: elevation, cloudCover: nil).fill
          == SkyPalette.disc(for: elevation, cloudCover: 0).fill)
      #expect(
        SkyPalette.backgroundColors(for: elevation, cloudCover: nil)
          == SkyPalette.backgroundColors(for: elevation, cloudCover: 0))
    }
  }

  // MARK: - 背景グラデーション

  @Test func overcastBackgroundFlattensTopToBottom() {
    // 快晴の空は天頂と地平で色が大きく違うが、曇天は一様な灰色になる
    func spread(_ cover: Int) -> Double {
      let colors = SkyPalette.backgroundColors(for: 30, cloudCover: cover)
      guard let first = colors.first, let last = colors.last else { return 0 }
      return abs(first.red - last.red) + abs(first.green - last.green) + abs(first.blue - last.blue)
    }
    #expect(spread(0) > spread(100))
  }

  @Test func nightSkyBarelyChangesWithClouds() {
    // 夜はもともと暗く彩度も無いため、雲量で大きく変わらないのが正しい
    let clear = SkyPalette.disc(for: -25, cloudCover: 0).fill
    let overcast = SkyPalette.disc(for: -25, cloudCover: 100).fill
    let difference =
      abs(clear.red - overcast.red) + abs(clear.green - overcast.green)
      + abs(clear.blue - overcast.blue)
    #expect(difference < 0.15)
  }

  // MARK: - 仰角の段

  @Test func discStillFollowsSunElevation() {
    // 雲量を足しても、仰角による段の切り替えは残っている
    #expect(
      SkyPalette.disc(for: -25, cloudCover: 0).fill != SkyPalette.disc(for: 30, cloudCover: 0).fill)
    #expect(SkyPalette.isDark(-1))
    #expect(!SkyPalette.isDark(1))
  }
}
