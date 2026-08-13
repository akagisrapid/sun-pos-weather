import Foundation
import SwiftData

@Model
final class ShootingSpot {
  var id: UUID
  var name: String
  var latitude: Double
  var longitude: Double
  @Attribute(originalName: "trainAzimuth") var subjectAzimuth: Double
  var cameraAzimuth: Double
  var createdAt: Date
  // NOTE: 既存データは railway 扱いとして軽量マイグレーション（旧仕様が鉄道特化のため）。
  // リリース後にケースを増やす場合は VersionedSchema 化を検討すること。
  var genreRaw: String = SpotGenre.railway.rawValue
  var lastFetchedAt: Date?
  // 地形の遮蔽（稜線の仰角、度）。0 ＝ 遮蔽なしで従来どおりの幾何学的地平線。
  // 日の出側と日の入り側で別に持つ（西に山・東は開けた谷という地点がありふれているため）
  var sunriseRidgeElevation: Double = 0
  var sunsetRidgeElevation: Double = 0
  @Relationship(deleteRule: .cascade) var forecasts: [HourlyForecast]

  var genre: SpotGenre {
    get { SpotGenre(rawValue: genreRaw) ?? .railway }
    set { genreRaw = newValue.rawValue }
  }

  init(
    name: String, latitude: Double, longitude: Double,
    subjectAzimuth: Double = 0, cameraAzimuth: Double = 0,
    genre: SpotGenre = .railway
  ) {
    self.id = UUID()
    self.name = name
    self.latitude = latitude
    self.longitude = longitude
    self.subjectAzimuth = subjectAzimuth
    self.cameraAzimuth = cameraAzimuth
    self.createdAt = Date()
    self.genreRaw = genre.rawValue
    self.lastFetchedAt = nil
    self.forecasts = []
  }
}
