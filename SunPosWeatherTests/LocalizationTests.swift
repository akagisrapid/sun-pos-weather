import Foundation
import Testing

@testable import SunPosWeather

/// 日本語を原文に、英訳を String Catalog に持たせている。カタログがバンドルに入っていないと
/// ビルドは通ったまま英語環境で日本語が出るので、英訳が引けることだけは固定しておく
struct LocalizationTests {
  @Test func englishTranslationIsBundled() throws {
    let path = try #require(Bundle.main.path(forResource: "en", ofType: "lproj"))
    let en = try #require(Bundle(path: path))
    #expect(en.localizedString(forKey: "順光", value: nil, table: nil) == "Front light")
    #expect(
      en.localizedString(forKey: "NSCameraUsageDescription", value: nil, table: "InfoPlist")
        .hasPrefix("The camera"))
  }

  /// 長さは地域の単位系で出す。米国でメートル、日本でフィートが出たら読めない。
  /// 影（身近な長さ）と視程（遠い距離）で `usage` を分けてあるので、両方を固定する
  @Test func lengthsFollowTheRegionMeasurementSystem() {
    let japan = Locale(identifier: "ja_JP")
    let us = Locale(identifier: "en_US")
    #expect(5.7.lengthText(locale: japan) == "5.7 m")
    #expect(5.7.lengthText(locale: us) == "19 ft")
    #expect(12000.0.distanceText(locale: japan) == "12 km")
    #expect(12000.0.distanceText(locale: us) == "7.5 mi")
  }
}
