import CoreLocation
import Foundation
import WeatherKit

enum WeatherService {
  static func fetch(latitude: Double, longitude: Double) async throws -> [(
    time: Date, cloudCover: Int, precipitationProbability: Int
  )] {
    let location = CLLocation(latitude: latitude, longitude: longitude)
    let now = Date()
    let hourly = try await WeatherKit.WeatherService.shared.weather(
      for: location,
      including: .hourly(
        startDate: now, endDate: Calendar.current.date(byAdding: .day, value: 7, to: now)!))

    return hourly.forecast.map { hour in
      (
        time: hour.date,
        cloudCover: Int((hour.cloudCover * 100).rounded()),
        precipitationProbability: Int((hour.precipitationChance * 100).rounded())
      )
    }
  }
}
