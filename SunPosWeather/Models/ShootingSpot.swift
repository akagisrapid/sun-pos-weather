import Foundation
import SwiftData

@Model
final class ShootingSpot {
  var id: UUID
  var name: String
  var latitude: Double
  var longitude: Double
  @Attribute(originalName: "trainAzimuth") var subjectAzimuth: Double
  /// カメラが向いている方位。**nil は「まだ決めていない」**（0 は真北を向いていることを意味する）。
  /// 地図タップの即時登録（`SpotMapView.quickSave`）は向きを聞かずに地点を作るので、
  /// 既定値を 0 にすると全地点が「真北を向いている」ことになり、一覧の順光・逆光ラベルが
  /// 決めてもいない値を根拠に並ぶ。未設定を未設定として持ち、決まるまで光の向きを語らない
  var cameraAzimuth: Double?
  var createdAt: Date
  // NOTE: 既存データは railway 扱いとして軽量マイグレーション（旧仕様が鉄道特化のため）。
  // リリース後にケースを増やす場合は VersionedSchema 化を検討すること。
  var genreRaw: String = SpotGenre.railway.rawValue
  var lastFetchedAt: Date?
  // 地形の遮蔽（稜線の仰角、度）。0 ＝ 遮蔽なしで従来どおりの幾何学的地平線。
  // 日の出側と日の入り側で別に持つ（西に山・東は開けた谷という地点がありふれているため）
  var sunriseRidgeElevation: Double = 0
  var sunsetRidgeElevation: Double = 0
  /// 地点の現地タイムゾーン（IANA 識別子）。**日付・時刻はすべてこれで数える**（東京の端末で
  /// ロンドンの地点を見ても、スライダーの 16:00 はロンドンの 16:00）。
  /// nil は「まだ引けていない」で、`resolveTimeZoneIfNeeded()` が逆ジオコーディングで埋める。
  /// それまでは端末のタイムゾーンで代用する（圏外でも画面は出せる）
  var timeZoneIdentifier: String? = nil
  /// 気象庁の予報区域を引くための市町村コード（`JMAAreaTable` の class20）。nil は未取得
  var jmaCityCode: String? = nil
  /// 気象庁の発表予報の写し（`JMAForecast` の JSON）。圏外でも読めるよう地点に残す
  var jmaForecastData: Data? = nil
  @Relationship(deleteRule: .cascade) var forecasts: [HourlyForecast]

  var genre: SpotGenre {
    get { SpotGenre(rawValue: genreRaw) ?? .railway }
    set { genreRaw = newValue.rawValue }
  }

  var jmaForecast: JMAForecast? {
    get { jmaForecastData.flatMap { try? JSONDecoder().decode(JMAForecast.self, from: $0) } }
    set { jmaForecastData = newValue.flatMap { try? JSONEncoder().encode($0) } }
  }

  var timeZone: TimeZone {
    timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
  }

  var calendar: Calendar { .current(in: timeZone) }

  init(
    name: String, latitude: Double, longitude: Double,
    subjectAzimuth: Double = 0, cameraAzimuth: Double? = nil,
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
