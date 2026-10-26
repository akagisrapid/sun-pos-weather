import AppIntents
import CoreLocation
import WeatherKit
import WidgetKit

// MARK: - 設定(ウィジェット長押し→編集)

enum JudgeMode: String, AppEnum {
    case app, trend, forecast

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "判定方法"
    static let caseDisplayRepresentations: [JudgeMode: DisplayRepresentation] = [
        .app: "アプリの設定に従う",
        .trend: "気圧の変化量(過去3時間)",
        .forecast: "予報気圧(10時間後)",
    ]
}

enum LocationMode: String, AppEnum {
    case app, current, specified

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "地点"
    static let caseDisplayRepresentations: [LocationMode: DisplayRepresentation] = [
        .app: "アプリの設定に従う",
        .current: "現在地",
        .specified: "指定した地点",
    ]
}

struct StationWeatherIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "駅の天気予報"
    static let description = IntentDescription("気圧の変化から10時間後の天気を予測します")

    @Parameter(title: "地点", default: .app)
    var mode: LocationMode

    @Parameter(title: "指定地点")
    var place: CLPlacemark?

    /// フッターの「〇〇中心20Km圏内」に入る名前(例: 桶川駅)
    @Parameter(title: "駅名", default: "当駅")
    var stationName: String

    @Parameter(title: "判定方法", default: .app)
    var judgeMode: JudgeMode

    static var parameterSummary: some ParameterSummary {
        Switch(\.$mode) {
            Case(.specified) { Summary { \.$mode; \.$place; \.$stationName; \.$judgeMode } }
            Case(.current)   { Summary { \.$mode; \.$stationName; \.$judgeMode } }
            DefaultCase      { Summary { \.$mode; \.$judgeMode } }   // 駅名もアプリ側の設定を使う
        }
    }
}

// MARK: - Entry

struct StationWeatherEntry: TimelineEntry {
    enum Status: Sendable { case ok, noLocation, failed }

    let date: Date
    let forecast: StationForecast?
    let reading: PressureReading?
    let stationName: String
    let status: Status

    static func sample(_ f: StationForecast = .worse) -> Self {
        .init(date: .now, forecast: f,
              reading: .init(current: 1006.4, delta: -1.6, method: .trend),
              stationName: "当駅", status: .ok)
    }
}

// MARK: - Provider

struct StationWeatherProvider: AppIntentTimelineProvider {
    private let judge = ForecastJudge()

    func placeholder(in context: Context) -> StationWeatherEntry { .sample() }

    func snapshot(for configuration: StationWeatherIntent, in context: Context) async -> StationWeatherEntry {
        context.isPreview ? .sample() : await makeEntry(configuration)
    }

    func timeline(for configuration: StationWeatherIntent, in context: Context) async -> Timeline<StationWeatherEntry> {
        let entry = await makeEntry(configuration)
        let next = Date.now.addingTimeInterval(30 * 60)
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func makeEntry(_ config: StationWeatherIntent) async -> StationWeatherEntry {
        let location: CLLocation?
        let rawName: String

        switch config.mode {
        case .app:
            let settings = SharedStore.loadSettings()
            rawName = settings.stationName
            location = switch settings.source {
            case .current: await WidgetLocationFetcher.currentLocation()
            case .fixed:   settings.place?.location
            }
        case .current:
            rawName = config.stationName
            location = await WidgetLocationFetcher.currentLocation()
        case .specified:
            rawName = config.stationName
            location = config.place?.location
        }

        let name = rawName.isEmpty ? "当駅" : rawName

        let method: JudgeMethod = switch config.judgeMode {
        case .app:      SharedStore.loadSettings().method
        case .trend:    .trend
        case .forecast: .forecast
        }

        guard let location else {
            return .init(date: .now, forecast: nil, reading: nil, stationName: name, status: .noLocation)
        }

        do {
            let reading = try await PressureService.fetch(at: location, method: method)
            return .init(date: .now, forecast: judge.judge(reading), reading: reading,
                         stationName: name, status: .ok)
        } catch {
            return .init(date: .now, forecast: nil, reading: nil, stationName: name, status: .failed)
        }
    }
}

// MARK: - WeatherKit

enum PressureService {
    enum Failure: Error { case noData }

    static func fetch(at location: CLLocation, method: JudgeMethod) async throws -> PressureReading {
        let now = Date.now
        // trend: 4時間前〜1時間後 / forecast: 現在〜11時間後
        let range: (start: Date, end: Date) = switch method {
        case .trend:    (now.addingTimeInterval(-4 * 3600), now.addingTimeInterval(3600))
        case .forecast: (now, now.addingTimeInterval(11 * 3600))
        }

        let (current, hourly) = try await WeatherService.shared.weather(
            for: location,
            including: .current,
            .hourly(startDate: range.start, endDate: range.end)
        )
        let nowHPa = current.pressure.converted(to: .hectopascals).value

        switch method {
        case .trend:
            // 現在気圧と約3時間前の気圧から、3時間あたりの変化量を求める
            let target = now.addingTimeInterval(-3 * 3600)
            guard let past = closest(in: hourly.filter { $0.date < now }, to: target)
            else { throw Failure.noData }
            let hours = now.timeIntervalSince(past.date) / 3600
            guard hours > 0.5 else { throw Failure.noData }
            let pastHPa = past.pressure.converted(to: .hectopascals).value
            return PressureReading(current: nowHPa, delta: (nowHPa - pastHPa) / hours * 3, method: .trend)

        case .forecast:
            // 10時間後の予報気圧と現在気圧の差
            let target = now.addingTimeInterval(10 * 3600)
            guard let future = closest(in: Array(hourly), to: target),
                  abs(future.date.timeIntervalSince(target)) < 90 * 60
            else { throw Failure.noData }
            let futureHPa = future.pressure.converted(to: .hectopascals).value
            return PressureReading(current: nowHPa, delta: futureHPa - nowHPa, method: .forecast)
        }
    }

    private static func closest(in hours: [HourWeather], to target: Date) -> HourWeather? {
        hours.min { abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target)) }
    }
}

// MARK: - 位置情報(ウィジェット用)

@MainActor
final class WidgetLocationFetcher: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    static func currentLocation() async -> CLLocation? {
        let fetcher = WidgetLocationFetcher()
        // ウィジェットで取れなければ、アプリが保存した最終位置を使う
        return await fetcher.fetch() ?? SharedStore.lastLocation()
    }

    private func fetch() async -> CLLocation? {
        // 15分以内のキャッシュがあればそれを使う(20km圏の予報なので十分)
        if let loc = manager.location, loc.timestamp.timeIntervalSinceNow > -15 * 60 {
            return loc
        }
        guard manager.isAuthorizedForWidgetUpdates else { return manager.location }

        return await withCheckedContinuation { cont in
            continuation = cont
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyKilometer
            manager.requestLocation()
        }
    }

    private func finish(_ loc: CLLocation?) {
        continuation?.resume(returning: loc ?? manager.location)
        continuation = nil
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let loc = locations.last
        Task { @MainActor in self.finish(loc) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }
}
