import CoreLocation
import Foundation

// ⚠️ アプリ本体と Widget Extension の両方のターゲットに含めること
// (JudgeMethod を使うので StationForecast.swift も両方に含める)

enum ForecastLocationSource: String, Codable, Sendable {
    case current   // 現在地
    case fixed     // 指定した地点
}

struct SavedPlace: Codable, Equatable, Sendable {
    var name: String
    var latitude: Double
    var longitude: Double

    var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

struct ForecastSettings: Codable, Equatable, Sendable {
    var source: ForecastLocationSource = .current
    var place: SavedPlace?
    var stationName: String = "当駅"
    var method: JudgeMethod = .trend

    init() {}

    // 項目を追加しても、以前保存した設定が読めなくならないようにする
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source      = try c.decodeIfPresent(ForecastLocationSource.self, forKey: .source) ?? .current
        place       = try c.decodeIfPresent(SavedPlace.self, forKey: .place)
        stationName = try c.decodeIfPresent(String.self, forKey: .stationName) ?? "当駅"
        method      = try c.decodeIfPresent(JudgeMethod.self, forKey: .method) ?? .trend
    }
}

enum SharedStore {
    /// 両ターゲットで同じ App Group を有効にしておく
    static let appGroupID = "group.shuya.SunPosWeather"
    static let widgetKind = "StationWeatherWidget"

    private static var defaults: UserDefaults { UserDefaults(suiteName: appGroupID) ?? .standard }
    private static let settingsKey = "forecastSettings"
    private static let lastLocationKey = "lastKnownLocation"

    // MARK: 設定

    static func loadSettings() -> ForecastSettings {
        guard let data = defaults.data(forKey: settingsKey),
              let s = try? JSONDecoder().decode(ForecastSettings.self, from: data)
        else { return ForecastSettings() }
        return s
    }

    static func saveSettings(_ settings: ForecastSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: settingsKey)
    }

    // MARK: 最終位置(ウィジェットで現在地が取れないときの予備)

    private struct StoredLocation: Codable {
        let latitude: Double
        let longitude: Double
        let timestamp: Date
    }

    static func saveLastLocation(_ loc: CLLocation) {
        let stored = StoredLocation(latitude: loc.coordinate.latitude,
                                    longitude: loc.coordinate.longitude,
                                    timestamp: loc.timestamp)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: lastLocationKey)
    }

    /// maxAge より古い位置は使わない(20km圏の予報なので数時間程度なら許容)
    static func lastLocation(maxAge: TimeInterval = 6 * 3600) -> CLLocation? {
        guard let data = defaults.data(forKey: lastLocationKey),
              let s = try? JSONDecoder().decode(StoredLocation.self, from: data),
              Date.now.timeIntervalSince(s.timestamp) < maxAge
        else { return nil }
        return CLLocation(coordinate: .init(latitude: s.latitude, longitude: s.longitude),
                          altitude: 0, horizontalAccuracy: 1000, verticalAccuracy: -1,
                          timestamp: s.timestamp)
    }
}
