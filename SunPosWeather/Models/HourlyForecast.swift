import Foundation
import SwiftData

@Model
final class HourlyForecast {
  var time: Date
  var cloudCover: Int
  var precipitationProbability: Int
  var spot: ShootingSpot?

  init(time: Date, cloudCover: Int, precipitationProbability: Int) {
    self.time = time
    self.cloudCover = cloudCover
    self.precipitationProbability = precipitationProbability
  }
}
