import Foundation
import SwiftData

@Model
final class ShootingSpot {
  var id: UUID
  var name: String
  var latitude: Double
  var longitude: Double
  var trainAzimuth: Double
  var cameraAzimuth: Double
  var createdAt: Date
  @Relationship(deleteRule: .cascade) var forecasts: [HourlyForecast]

  init(
    name: String, latitude: Double, longitude: Double,
    trainAzimuth: Double = 0, cameraAzimuth: Double = 0
  ) {
    self.id = UUID()
    self.name = name
    self.latitude = latitude
    self.longitude = longitude
    self.trainAzimuth = trainAzimuth
    self.cameraAzimuth = cameraAzimuth
    self.createdAt = Date()
    self.forecasts = []
  }
}
