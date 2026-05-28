import Foundation

enum WeatherService {
  private struct Response: Codable {
    let hourly: Hourly
    struct Hourly: Codable {
      let time: [String]
      let cloudCover: [Int]
      let precipitationProbability: [Int]
      enum CodingKeys: String, CodingKey {
        case time
        case cloudCover = "cloud_cover"
        case precipitationProbability = "precipitation_probability"
      }
    }
  }

  static func fetch(latitude: Double, longitude: Double) async throws -> [(
    time: Date, cloudCover: Int, precipitationProbability: Int
  )] {
    var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
    components.queryItems = [
      .init(name: "latitude", value: String(format: "%.6f", latitude)),
      .init(name: "longitude", value: String(format: "%.6f", longitude)),
      .init(name: "hourly", value: "cloud_cover,precipitation_probability"),
      .init(name: "timezone", value: "auto"),
      .init(name: "forecast_days", value: "7"),
    ]

    let (data, _) = try await URLSession.shared.data(from: components.url!)
    let response = try JSONDecoder().decode(Response.self, from: data)

    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [
      .withInternetDateTime, .withDashSeparatorInDate, .withColonSeparatorInTime,
    ]

    return zip(response.hourly.time.indices, response.hourly.time).compactMap { i, timeStr in
      guard let date = formatter.date(from: timeStr + ":00") else { return nil }
      return (
        time: date,
        cloudCover: response.hourly.cloudCover[i],
        precipitationProbability: response.hourly.precipitationProbability[i]
      )
    }
  }
}
