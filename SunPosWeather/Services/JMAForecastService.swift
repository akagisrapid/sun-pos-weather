import Foundation

/// 気象庁が発表した予報（府県天気予報・週間天気予報）の写し。
///
/// **転載なので、値を足したり変えたりしない。** 天気の文章から雲量を推定する、6時間ごとの
/// 降水確率を1時間ごとに割る、といった処理は「独自の予想」になる
/// （docs/design-notes.md「気象庁の発表予報は転載に徹する」）
nonisolated struct JMAForecast: Codable, Equatable {
  nonisolated struct RainChance: Codable, Equatable {
    /// 6時間の区切りの始まり
    let start: Date
    let percent: Int
  }

  nonisolated struct Day: Codable, Equatable, Identifiable {
    var id: Date { date }
    /// 日本時間でのその日の 0 時
    let date: Date
    let weatherCode: String
    /// 府県天気予報の本文。週間予報しか無い日は nil
    let weatherText: String?
    let rainChances: [RainChance]
    /// 週間予報の日ごとの降水確率。発表されていない日は nil（0% ではない）
    let dailyRainChance: Int?
    /// 週間予報の信頼度（A / B / C）
    let reliability: String?
    /// 予報の対象区域。府県天気予報と週間予報で区域の広さが違うので、日ごとに持つ
    let areaName: String
    let publishingOffice: String
    let reportedAt: Date
  }

  let days: [Day]
  let sourceURL: URL
  let fetchedAt: Date

  /// `date` の日の予報。発表が無い日は nil（前後の日で代用しない）
  func day(on date: Date, calendar: Calendar) -> Day? {
    days.first { calendar.isDate($0.date, inSameDayAs: date) }
  }
}

nonisolated extension JMAForecast.Day {
  /// 天気コードの名称（「晴後曇」）。表に無いコードは「—」
  var weatherLabel: String { JMAForecastService.weatherLabel(code: weatherCode) ?? "—" }
}

/// 気象庁の予報区域の対応表（`area.json`）のうち使う部分
nonisolated struct JMAAreaTable: Decodable {
  nonisolated struct Area: Decodable {
    let name: String
    let parent: String?
  }

  /// 予報区域（市町村、または市町村を分けた区域）の選択肢
  nonisolated struct City: Identifiable, Equatable {
    let id: String
    let name: String
  }

  let offices: [String: Area]
  let class10s: [String: Area]
  let class15s: [String: Area]
  let class20s: [String: Area]

  /// 市町村コード（5桁）に対応する区域。複数返るのは、1つの市町村が**違う予報区域**に
  /// またがっているとき（仙台市・郡山市など）で、どちらかは座標だけでは決められない
  func cities(municipalityCode: String) -> [City] {
    let groups = Dictionary(grouping: class20s.keys) { String($0.prefix(5)) }
    // 政令指定都市は区のコードが返るが、気象庁の表には市で載っていることがある。
    // 市のコードは区のコードの直前にあるので、同じ府県で最も近い小さいコードを採る
    let isWard = municipalityCode.dropFirst(2).first == "1"
    let key =
      groups[municipalityCode] != nil
      ? municipalityCode
      : groups.keys.filter {
        isWard && $0.prefix(3) == municipalityCode.prefix(3) && $0 < municipalityCode
      }.max()
    guard let key, let codes = groups[key]?.sorted(), let first = codes.first else { return [] }

    let regions = Set(codes.compactMap(forecastArea(cityCode:)))
    return (regions.count > 1 ? codes : [first]).map {
      City(id: $0, name: class20s[$0]?.name ?? $0)
    }
  }

  /// 府県天気予報の区域（一次細分区域）のコード
  func forecastArea(cityCode: String) -> String? {
    class20s[cityCode]?.parent.flatMap { class15s[$0]?.parent }
  }
}

enum JMAForecastService {
  enum JMAError: Error, Equatable {
    /// 国外・海上など、予報区域を特定できない場所
    case outsideCoverage
    /// 市町村が複数の予報区域にまたがる。使う人に選んでもらう
    case needsAreaChoice([JMAAreaTable.City])
    case invalidResponse
  }

  static let timeZone = TimeZone(identifier: "Asia/Tokyo")!

  // 気象庁ホームページの予報ページが読んでいるファイル。公開 API としての保証は無く、
  // 予告なく変わりうる。読めなければエラーにして手元の予報を残す
  private static let host = "https://www.jma.go.jp/bosai"

  /// 地点の予報を取り直す。**成功してから差し替える**ので、圏外で失敗しても手元の予報は残る
  @MainActor
  static func refresh(spot: ShootingSpot) async throws {
    async let areaData = data(from: "\(host)/common/const/area.json")
    async let weekData = data(from: "\(host)/forecast/const/week_area05.json")
    let table = try await JSONDecoder().decode(JMAAreaTable.self, from: areaData)
    let weekAreas = try await JSONDecoder().decode([String: [String]].self, from: weekData)

    // 保存済みの区域が表から消えていたら（市町村の再編など）引き直す
    var cityCode = spot.jmaCityCode
    if cityCode.flatMap(table.forecastArea(cityCode:)) == nil {
      let municipality = try await municipalityCode(
        latitude: spot.latitude, longitude: spot.longitude)
      let cities = municipality.map(table.cities(municipalityCode:)) ?? []
      guard let first = cities.first else { throw JMAError.outsideCoverage }
      guard cities.count == 1 else { throw JMAError.needsAreaChoice(cities) }
      cityCode = first.id
    }

    guard let cityCode, let area = table.forecastArea(cityCode: cityCode),
      let office = table.class10s[area]?.parent, let officeName = table.offices[office]?.name
    else { throw JMAError.invalidResponse }

    // 十勝と奄美は単独のファイルが無く、隣の区域の発表にまとめられている
    let file = ["014030": "014100", "460040": "460100"][office] ?? office
    let forecast = try parse(
      try await data(from: "\(host)/forecast/data/forecast/\(file).json"),
      area: area, weekAreas: weekAreas[area] ?? [], officeName: officeName,
      sourceURL: URL(string: "\(host)/forecast/#area_type=offices&area_code=\(office)")!,
      fetchedAt: Date())
    spot.jmaCityCode = cityCode
    spot.jmaForecast = forecast
  }

  // MARK: - 解析

  private struct Report: Decodable {
    struct Series: Decodable {
      struct Entry: Decodable {
        struct Area: Decodable {
          let name: String
          let code: String
        }
        let area: Area
        let weatherCodes: [String]?
        let weathers: [String]?
        let pops: [String]?
        let reliabilities: [String]?
      }
      let timeDefines: [Date]
      let areas: [Entry]
    }
    let publishingOffice: String
    let reportDatetime: Date
    let timeSeries: [Series]
  }

  /// 発表ファイル（府県天気予報と週間予報の2本立て）を日ごとに並べ直す。
  /// 同じ日が両方にあるときは、細かい府県天気予報の文章を採る
  /// internal（private でない）のはテストから直接呼ぶため
  static func parse(
    _ data: Data, area: String, weekAreas: [String], officeName: String,
    sourceURL: URL, fetchedAt: Date
  ) throws -> JMAForecast {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let reports = try decoder.decode([Report].self, from: data)
    let calendar = Calendar.current(in: timeZone)

    guard let short = reports.first, let weather = short.timeSeries.first,
      let entry = weather.areas.first(where: { $0.area.code == area }),
      let codes = entry.weatherCodes
    else { throw JMAError.invalidResponse }

    let rainChances: [JMAForecast.RainChance] = short.timeSeries.flatMap { series in
      let pops = series.areas.first { $0.area.code == area }?.pops ?? []
      return zip(series.timeDefines, pops).compactMap { start, value in
        Int(value).map { JMAForecast.RainChance(start: start, percent: $0) }
      }
    }

    let week = reports.dropFirst().first
    let weekSeries = week?.timeSeries.first
    let weekEntry = weekSeries.flatMap { series in
      series.areas.count == 1
        ? series.areas.first : series.areas.first { weekAreas.contains($0.area.code) }
    }

    func value(_ values: [String]?, _ index: Int?) -> String? {
      guard let values, let index, values.indices.contains(index), !values[index].isEmpty
      else { return nil }
      return values[index]
    }
    func weekIndex(_ day: Date) -> Int? {
      weekSeries?.timeDefines.firstIndex { calendar.isDate($0, inSameDayAs: day) }
    }
    func fullName(_ name: String) -> String {
      // 「東部」だけでは分からないので府県名を添える（「宮城県 東部」）
      guard let last = officeName.last, "都府県".contains(last), !name.hasPrefix(officeName)
      else { return name }
      return "\(officeName) \(name)"
    }

    var days = zip(weather.timeDefines, codes).enumerated().map { index, element in
      let day = calendar.startOfDay(for: element.0)
      return JMAForecast.Day(
        date: day, weatherCode: element.1, weatherText: value(entry.weathers, index),
        rainChances: rainChances.filter { calendar.isDate($0.start, inSameDayAs: day) },
        dailyRainChance: value(weekEntry?.pops, weekIndex(day)).flatMap(Int.init),
        reliability: value(weekEntry?.reliabilities, weekIndex(day)),
        areaName: fullName(entry.area.name), publishingOffice: short.publishingOffice,
        reportedAt: short.reportDatetime)
    }
    if let week, let weekSeries, let weekEntry {
      for (index, time) in weekSeries.timeDefines.enumerated() {
        let day = calendar.startOfDay(for: time)
        guard !days.contains(where: { $0.date == day }),
          let code = value(weekEntry.weatherCodes, index)
        else { continue }
        days.append(
          JMAForecast.Day(
            date: day, weatherCode: code, weatherText: nil, rainChances: [],
            dailyRainChance: value(weekEntry.pops, index).flatMap(Int.init),
            reliability: value(weekEntry.reliabilities, index),
            areaName: fullName(weekEntry.area.name), publishingOffice: week.publishingOffice,
            reportedAt: week.reportDatetime))
      }
    }
    return JMAForecast(
      days: days.sorted { $0.date < $1.date }, sourceURL: sourceURL, fetchedAt: fetchedAt)
  }

  // MARK: - 天気コード

  /// 気象庁の予報ページが使っている天気コードの名称（日本語・英語）。表に無いコードは nil
  static func weatherLabel(code: String) -> String? {
    let names = weatherNames[code]
    let isJapanese = Bundle.main.preferredLocalizations.first == "ja"
    return isJapanese ? names?.first : names?.last?.capitalized
  }

  private static let weatherNames: [String: [String]] = {
    guard let url = Bundle.main.url(forResource: "JMAWeatherCodes", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return [:] }
    return (try? JSONDecoder().decode([String: [String]].self, from: data)) ?? [:]
  }()

  // MARK: - 通信

  /// 座標の市町村コード（国土地理院の逆ジオコーダ）。海上・国外は nil
  private static func municipalityCode(latitude: Double, longitude: Double) async throws -> String?
  {
    struct Response: Decodable {
      struct Results: Decodable { let muniCd: String }
      let results: Results?
    }
    // 明らかに国外の座標は送らない
    guard (20...46).contains(latitude), (122...154).contains(longitude) else { return nil }
    let data = try await data(
      from: "https://mreversegeocoder.gsi.go.jp/reverse-geocoder/LonLatToAddress"
        + "?lat=\(latitude)&lon=\(longitude)")
    return try JSONDecoder().decode(Response.self, from: data).results?.muniCd
  }

  private static func data(from string: String) async throws -> Data {
    guard let url = URL(string: string) else { throw JMAError.invalidResponse }
    let (data, response) = try await URLSession.shared.data(from: url)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw JMAError.invalidResponse }
    return data
  }
}
