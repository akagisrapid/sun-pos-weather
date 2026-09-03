import CoreLocation
import Foundation

/// 周辺の地形から稜線（山などの遮蔽物）の仰角を推定する。
///
/// Apple のフレームワークには任意地点の標高を取る API が無いため、公開の地形標高 API
/// （Open Topo Data、SRTM 90m）を使う。WeatherKit と同じく API キーは要らないが、
/// サードパーティの無料公開インスタンスなので不安定・低速なことがある — 失敗しても
/// 呼び出し側の既存の値は変えない（`SpotDirectionEditPanel` が失敗をエラー文言で示すだけに留める）。
/// SRTM は南北緯60度あたりより極寄りの地域を覆っていないため、該当する地点は
/// 標高が得られず（`elevation: null`）サンプルから除外される
///
/// 太陽が実際に昇り沈みする方位は季節で振れる（東京で夏至60°付近〜冬至120°付近）ため、
/// 正東・正西を挟んで ±20° の 3 方位 × 5 距離（1〜40km）をサンプルし、
/// 最も高く見える角度を「その側の稜線」として返す。
///
/// **`ShootingSpot` が日の出側・日の入り側それぞれ1つの仰角しか持たないことに合わせた
/// 粗い推定**であり、精密な地形プロファイルではない（特定方位だけを隠すビル1棟のような
/// 遮蔽物は表現できない、という既存の制約はそのまま）
enum TerrainElevationService {
  struct RidgeEstimate {
    let sunriseRidgeElevation: Double
    let sunsetRidgeElevation: Double
  }

  enum ElevationError: Error {
    /// サンプル点の数と応答の件数が合わない、または地点そのものの標高が得られない
    /// （SRTM の非対応域など）。後者は基準点が無いと角度を計算できないため続行できない
    case invalidResponse
  }

  private static let sampleDistancesMeters: [Double] = [1_000, 3_000, 8_000, 20_000, 40_000]
  private static let sunriseAzimuths: [Double] = [70, 90, 110]
  private static let sunsetAzimuths: [Double] = [250, 270, 290]
  private static let host = "https://api.opentopodata.org/v1/srtm90m"

  static func estimateRidge(latitude: Double, longitude: Double) async throws -> RidgeEstimate {
    let origin = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    let sunrisePoints = samplePoints(from: origin, azimuths: sunriseAzimuths)
    let sunsetPoints = samplePoints(from: origin, azimuths: sunsetAzimuths)

    let elevations = try await elevations(at: [origin] + sunrisePoints + sunsetPoints)
    guard let originElevation = elevations[0] else { throw ElevationError.invalidResponse }
    let sunriseElevations = Array(elevations[1..<(1 + sunrisePoints.count)])
    let sunsetElevations = Array(elevations[(1 + sunrisePoints.count)...])

    return RidgeEstimate(
      sunriseRidgeElevation: maxBlockingAngle(
        originElevation: originElevation, sampleElevations: sunriseElevations),
      sunsetRidgeElevation: maxBlockingAngle(
        originElevation: originElevation, sampleElevations: sunsetElevations)
    )
  }

  /// internal（private でない）のはテストから直接呼ぶため
  static func samplePoints(from origin: CLLocationCoordinate2D, azimuths: [Double])
    -> [CLLocationCoordinate2D]
  {
    azimuths.flatMap { azimuth in
      sampleDistancesMeters.map { origin.offset(bearing: azimuth, meters: $0) }
    }
  }

  /// サンプル点のうち、地点から見て最も高く見える角度（= atan((標高差) / 距離)）。
  /// 標高が取れなかった点（nil）は除外する。標高差が負や、遮蔽にならない点は 0 に丸める。
  /// サンプル点は `samplePoints` と同じ順（方位ごとに `sampleDistancesMeters` の順）で並ぶ前提
  /// internal（private でない）のはテストから直接呼ぶため
  static func maxBlockingAngle(originElevation: Double, sampleElevations: [Double?])
    -> Double
  {
    var maxAngle = 0.0
    for (index, elevation) in sampleElevations.enumerated() {
      guard let elevation else { continue }
      let distance = sampleDistancesMeters[index % sampleDistancesMeters.count]
      let angle = atan2(elevation - originElevation, distance) * 180 / .pi
      maxAngle = max(maxAngle, angle)
    }
    return max(0, maxAngle)
  }

  /// Open Topo Data は `locations=lat,lng|lat,lng|...` の GET で最大 100 点/リクエストを返す
  /// （サンプル数はこの上限に十分収まる）。応答順は要求順と一致する
  private static func elevations(at points: [CLLocationCoordinate2D]) async throws -> [Double?] {
    struct ResponseResult: Decodable {
      let elevation: Double?
    }
    struct ResponseBody: Decodable {
      let results: [ResponseResult]
    }

    var components = URLComponents(string: host)!
    let locations = points.map { "\($0.latitude),\($0.longitude)" }.joined(separator: "|")
    components.queryItems = [URLQueryItem(name: "locations", value: locations)]
    guard let url = components.url else { throw ElevationError.invalidResponse }

    let (data, _) = try await URLSession.shared.data(from: url)
    let decoded = try JSONDecoder().decode(ResponseBody.self, from: data)
    guard decoded.results.count == points.count else { throw ElevationError.invalidResponse }
    return decoded.results.map { $0.elevation }
  }
}
