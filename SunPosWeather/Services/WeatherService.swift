import CoreLocation
import Foundation
import SwiftData
import WeatherKit

/// SwiftData に保存せずに扱う予報の一点。地図プレビューのような「まだ地点ではない座標」で使う
struct ForecastSample: ForecastPoint {
  let time: Date
  let cloudCover: Int
  let precipitationProbability: Int
  var visibilityMeters: Double? = nil
  var conditionCode: String? = nil
}

enum WeatherService {
  static let cacheInterval: TimeInterval = 3600
  private static let maxConcurrentFetches = 3

  static func fetch(latitude: Double, longitude: Double) async throws -> [ForecastSample] {
    let location = CLLocation(latitude: latitude, longitude: longitude)
    let now = Date()
    let hourly = try await WeatherKit.WeatherService.shared.weather(
      for: location,
      including: .hourly(
        startDate: now, endDate: Calendar.current.date(byAdding: .day, value: 7, to: now)!))

    return hourly.forecast.map { hour in
      ForecastSample(
        time: hour.date,
        cloudCover: Int((hour.cloudCover * 100).rounded()),
        precipitationProbability: Int((hour.precipitationChance * 100).rounded()),
        // 視程は単位付きで返ってくる。メートルに正規化してから保存する
        visibilityMeters: hour.visibility.converted(to: .meters).value,
        conditionCode: hour.condition.rawValue
      )
    }
  }

  /// 未登録座標（地図タップのプレビュー）用の取得。SwiftData には一切書かない。
  /// 地図を連続タップしても API を叩き続けないよう、約 1km メッシュに丸めたキーで
  /// cacheInterval の間だけメモリに保持する
  @MainActor private static var previewCache:
    [String: (fetchedAt: Date, samples: [ForecastSample])] = [:]
  private static let previewCacheLimit = 32

  /// - Returns: 予報と、それを**実際に取得した時刻**。キャッシュから返すときは当時の時刻を返す
  ///   （呼び出し時刻を返すと、1時間前のキャッシュを「たった今取得」と表示してしまう）
  @MainActor
  static func previewForecast(latitude: Double, longitude: Double) async throws -> (
    fetchedAt: Date, samples: [ForecastSample]
  ) {
    let key = String(format: "%.2f,%.2f", latitude, longitude)
    if let cached = previewCache[key], Date().timeIntervalSince(cached.fetchedAt) < cacheInterval {
      return (cached.fetchedAt, cached.samples)
    }

    let samples = try await fetch(latitude: latitude, longitude: longitude)
    if previewCache.count >= previewCacheLimit,
      let oldest = previewCache.min(by: { $0.value.fetchedAt < $1.value.fetchedAt })?.key
    {
      previewCache.removeValue(forKey: oldest)
    }
    let fetchedAt = Date()
    previewCache[key] = (fetchedAt, samples)
    return (fetchedAt, samples)
  }

  /// 進行中の取得を地点単位で防ぐガード（一覧の自動取得と詳細画面の手動取得の競合を防止）
  @MainActor private static var inFlightSpotIDs: Set<UUID> = []

  /// 単一地点の天気を取得し、既存 forecasts を成功時のみ置き換える
  @MainActor
  static func refresh(spot: ShootingSpot, context: ModelContext) async throws {
    guard !inFlightSpotIDs.contains(spot.id) else { return }
    inFlightSpotIDs.insert(spot.id)
    defer { inFlightSpotIDs.remove(spot.id) }

    let data = try await fetch(latitude: spot.latitude, longitude: spot.longitude)
    store(data, into: spot, context: context)
    try? context.save()
  }

  /// 取得結果で既存 forecasts を置き換える。**取得に成功した後にだけ呼ぶこと**
  /// （先に消してから取得すると、圏外で失敗したときに手元の予報まで失われる）。
  /// 保存する項目が増えたときに片方の経路だけ取りこぼさないよう、単一地点の取得と
  /// 一括同期で同じ関数を通す
  @MainActor
  private static func store(
    _ data: [ForecastSample], into spot: ShootingSpot, context: ModelContext
  ) {
    for forecast in spot.forecasts { context.delete(forecast) }
    for entry in data {
      let forecast = HourlyForecast(
        time: entry.time,
        cloudCover: entry.cloudCover,
        precipitationProbability: entry.precipitationProbability,
        visibilityMeters: entry.visibilityMeters,
        conditionCode: entry.conditionCode
      )
      forecast.spot = spot
      context.insert(forecast)
    }
    spot.lastFetchedAt = Date()
  }

  /// 複数地点をキャッシュ判定つきで並列取得。失敗した地点のみ [UUID: Error] で返す
  @discardableResult
  @MainActor
  static func syncAll(
    spots: [ShootingSpot], context: ModelContext, force: Bool = false
  ) async -> [UUID: Error] {
    let now = Date()
    let targets = spots.filter { spot in
      force || spot.lastFetchedAt == nil
        || now.timeIntervalSince(spot.lastFetchedAt!) > cacheInterval
    }
    guard !targets.isEmpty else { return [:] }

    var errors: [UUID: Error] = [:]
    var index = 0

    await withTaskGroup(of: (UUID, Result<[ForecastSample], Error>).self) { group in
      func addNext() {
        guard index < targets.count else { return }
        let spot = targets[index]
        index += 1
        group.addTask {
          do {
            let data = try await fetch(latitude: spot.latitude, longitude: spot.longitude)
            return (spot.id, .success(data))
          } catch {
            return (spot.id, .failure(error))
          }
        }
      }

      for _ in 0..<min(maxConcurrentFetches, targets.count) { addNext() }

      while let (spotID, result) = await group.next() {
        if let spot = targets.first(where: { $0.id == spotID }) {
          switch result {
          case .success(let data):
            store(data, into: spot, context: context)
          case .failure(let error):
            errors[spotID] = error
          }
        }
        addNext()
      }
    }

    try? context.save()
    return errors
  }
}
