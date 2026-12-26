import Foundation
import Testing

@testable import SunPosWeather

struct JMAForecastServiceTests {

  /// 2026-12-24 17時発表の東京都のファイルを、使う項目だけに縮めたもの
  private let report = Data(
    """
    [{"publishingOffice":"気象庁","reportDatetime":"2026-12-24T17:00:00+09:00","timeSeries":[
      {"timeDefines":["2026-12-24T17:00:00+09:00","2026-12-25T00:00:00+09:00"],"areas":[
        {"area":{"name":"東京地方","code":"130010"},"weatherCodes":["111","203"],
         "weathers":["晴れ　夜遅く　くもり","くもり　朝　から　夕方　雨"]},
        {"area":{"name":"伊豆諸島北部","code":"130020"},"weatherCodes":["201","203"],
         "weathers":["くもり","くもり"]}]},
      {"timeDefines":["2026-12-24T18:00:00+09:00","2026-12-25T00:00:00+09:00",
         "2026-12-25T06:00:00+09:00"],"areas":[
        {"area":{"name":"東京地方","code":"130010"},"pops":["0","20","90"]}]}]},
     {"publishingOffice":"気象庁","reportDatetime":"2026-12-24T11:00:00+09:00","timeSeries":[
      {"timeDefines":["2026-12-25T00:00:00+09:00","2026-12-26T00:00:00+09:00"],"areas":[
        {"area":{"name":"伊豆諸島北部","code":"130020"},"weatherCodes":["203","201"],
         "pops":["","30"],"reliabilities":["","B"]},
        {"area":{"name":"東京地方","code":"130010"},"weatherCodes":["200","101"],
         "pops":["","40"],"reliabilities":["","A"]}]}]}]
    """.utf8)

  private func parse(area: String = "130010") throws -> JMAForecast {
    try JMAForecastService.parse(
      report, area: area, weekAreas: ["130010"], officeName: "東京都",
      sourceURL: URL(string: "https://www.jma.go.jp/")!, fetchedAt: Date(timeIntervalSince1970: 0))
  }

  @Test func publishedForecastIsKeptVerbatim() throws {
    let days = try parse().days
    #expect(days.map(\.weatherCode) == ["111", "203", "101"])
    #expect(days[0].weatherText == "晴れ　夜遅く　くもり")
    #expect(days[0].rainChances.map(\.percent) == [0])
    #expect(days[1].rainChances.map(\.percent) == [20, 90])
    #expect(days[0].areaName == "東京都 東京地方")
  }

  @Test func unpublishedRainChanceIsNotZero() throws {
    let days = try parse().days
    #expect(days[1].dailyRainChance == nil)
    #expect(days[2].dailyRainChance == 40)
    #expect(days[2].weatherText == nil)
  }

  @Test func eachDayCarriesItsOwnReportTime() throws {
    // 府県天気予報と週間予報は発表時刻が違うことがある
    let days = try parse().days
    #expect(days[2].reportedAt == days[0].reportedAt.addingTimeInterval(-6 * 3600))
  }

  @Test func dayWithoutForecastIsNotFilledFromNeighbors() throws {
    let forecast = try parse()
    let calendar = Calendar.current(in: JMAForecastService.timeZone)
    let last = try #require(forecast.days.last)
    // 夜遅い時刻でも、その日の予報を返す
    #expect(
      forecast.day(on: last.date.addingTimeInterval(23.75 * 3600), calendar: calendar) == last)
    #expect(forecast.day(on: last.date.addingTimeInterval(24 * 3600), calendar: calendar) == nil)
  }

  @Test func unknownAreaIsAnErrorNotAnotherAreasForecast() {
    #expect(throws: JMAForecastService.JMAError.invalidResponse) { try parse(area: "999999") }
  }

  // MARK: - 区域

  private func table() throws -> JMAAreaTable {
    try JSONDecoder().decode(
      JMAAreaTable.self,
      from: Data(
        """
        {"offices":{},"class10s":{},
         "class15s":{"A":{"name":"a","parent":"040010"},"B":{"name":"b","parent":"040020"},
                     "C":{"name":"c","parent":"140010"}},
         "class20s":{"0410001":{"name":"仙台市東部","parent":"A"},
                     "0410002":{"name":"仙台市西部","parent":"B"},
                     "0420200":{"name":"石巻市","parent":"A"},
                     "1410011":{"name":"横浜市北部","parent":"C"},
                     "1410012":{"name":"横浜市南部","parent":"C"},
                     "1413000":{"name":"川崎市","parent":"C"}}}
        """.utf8))
  }

  @Test func wardsResolveToTheirCity() throws {
    let table = try table()
    // 横浜市中区・川崎市中原区。横浜は区域が分かれていても予報区域は同じなので選ばせない
    #expect(table.cities(municipalityCode: "14104").map(\.id) == ["1410011"])
    #expect(table.cities(municipalityCode: "14133").map(\.id) == ["1413000"])
    #expect(table.cities(municipalityCode: "04202").map(\.id) == ["0420200"])
  }

  @Test func cityAcrossTwoForecastAreasNeedsAChoice() throws {
    // 仙台市青葉区は東部・西部のどちらか座標だけでは決められない
    #expect(try table().cities(municipalityCode: "04101").count == 2)
  }

  @Test func unknownMunicipalityIsNotGuessed() throws {
    #expect(try table().cities(municipalityCode: "04999").isEmpty)
    #expect(try table().cities(municipalityCode: "13101").isEmpty)
  }

  @Test func weatherCodesAreBundled() {
    #expect(JMAForecastService.weatherLabel(code: "111") == "晴後曇")
    #expect(JMAForecastService.weatherLabel(code: "999") == nil)
  }
}
