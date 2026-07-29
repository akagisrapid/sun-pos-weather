import CoreLocation
import Foundation
import SwiftData
import WeatherKit

/// SwiftData に保存せずに扱う予報の一点。地図プレビューのような「まだ地点ではない座標」で使う
struct ForecastSample: ForecastPoint {
  let time: Date
  let cloudCover: Int
  let precipitationProbability: Int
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
        precipitationProbability: Int((hour.precipitationChance * 100).rounded())
      )
    }
  }

  /// 未登録座標（地図タップのプレビュー）用の取得。SwiftData には一切書かない。
  /// 地図を連続タップしても API を叩き続けないよう、約 1km メッシュに丸めたキーで
  /// cacheInterval の間だけメモリに保持する
  @MainActor private static var previewCache:
    [String: (fetchedAt: Date, samples: [ForecastSample])] = [:]
  private static let previewCacheLimit = 32

  @MainActor
  static func previewForecast(latitude: Double, longitude: Double) async throws -> [ForecastSample]
  {
    let key = String(format: "%.2f,%.2f", latitude, longitude)
    if let cached = previewCache[key], Date().timeIntervalSince(cached.fetchedAt) < cacheInterval {
      return cached.samples
    }

    let samples = try await fetch(latitude: latitude, longitude: longitude)
    if previewCache.count >= previewCacheLimit,
      let oldest = previewCache.min(by: { $0.value.fetchedAt < $1.value.fetchedAt })?.key
    {
      previewCache.removeValue(forKey: oldest)
    }
    previewCache[key] = (Date(), samples)
    return samples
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
    for forecast in spot.forecasts { context.delete(forecast) }
    for entry in data {
      let forecast = HourlyForecast(
        time: entry.time,
        cloudCover: entry.cloudCover,
        precipitationProbability: entry.precipitationProbability
      )
      forecast.spot = spot
      context.insert(forecast)
    }
    spot.lastFetchedAt = Date()
    try? context.save()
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
            for forecast in spot.forecasts { context.delete(forecast) }
            for entry in data {
              let forecast = HourlyForecast(
                time: entry.time,
                cloudCover: entry.cloudCover,
                precipitationProbability: entry.precipitationProbability
              )
              forecast.spot = spot
              context.insert(forecast)
            }
            spot.lastFetchedAt = Date()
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
