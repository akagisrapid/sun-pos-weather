import CoreLocation
import Foundation
import Testing

@testable import SunPosWeather

struct TerrainElevationServiceTests {

  // MARK: - 遮蔽角の計算

  @Test func flatTerrainHasNoBlockingAngle() {
    let angle = TerrainElevationService.maxBlockingAngle(
      originElevation: 100, sampleElevations: [100, 100, 100])
    #expect(angle == 0)
  }

  @Test func higherTerrainProducesPositiveAngle() {
    // 1000m 先に標高差 1000m の山 → 45°
    let angle = TerrainElevationService.maxBlockingAngle(
      originElevation: 0, sampleElevations: [1_000])
    #expect(abs(angle - 45) < 0.001)
  }

  @Test func closerLowerHillCanBeatFartherTallerMountain() {
    // 「一番高い/一番遠い点」ではなく「一番急に見える点（標高差/距離が最大の点）」を拾う。
    // 1000m 先・標高差 800m の丘（atan(800/1000) ≈ 38.7°）の方が、40000m 先・
    // 標高差 3000m の山（atan(3000/40000) ≈ 4.3°）より急に見える
    let angle = TerrainElevationService.maxBlockingAngle(
      originElevation: 0, sampleElevations: [800, nil, nil, nil, 3_000])
    #expect(abs(angle - 38.66) < 0.1)
  }

  @Test func lowerTerrainDoesNotProduceNegativeAngle() {
    // 周囲が地点より低い（＝遮蔽が無い）ときに負の角度を返さない
    let angle = TerrainElevationService.maxBlockingAngle(
      originElevation: 500, sampleElevations: [100, 200])
    #expect(angle == 0)
  }

  @Test func missingElevationSamplesAreSkipped() {
    // SRTM の非対応域（極域など）で nil が混じっても、他のサンプルから計算を続ける。
    // 距離は元のインデックス（= sampleDistancesMeters[index % count]）で決まるので、
    // 1000m 先（index 0）に標高差 1000m を置いて 45° を期待する
    let angle = TerrainElevationService.maxBlockingAngle(
      originElevation: 0, sampleElevations: [1_000, nil, nil])
    #expect(abs(angle - 45) < 0.001)
  }

  @Test func allMissingElevationSamplesYieldNoOcclusion() {
    let angle = TerrainElevationService.maxBlockingAngle(
      originElevation: 0, sampleElevations: [nil, nil])
    #expect(angle == 0)
  }

  // MARK: - サンプル点の生成

  @Test func samplePointsCoverEveryAzimuthAndDistance() {
    let origin = CLLocationCoordinate2D(latitude: 35, longitude: 139)
    let points = TerrainElevationService.samplePoints(from: origin, azimuths: [80, 100])
    // 2 方位 × 5 距離ぶん生成される
    #expect(points.count == 10)
    // 生成順は方位ごとに距離が並ぶ（maxBlockingAngle の index % distances.count と対応させるため）
    #expect(
      points.allSatisfy { $0.latitude != origin.latitude || $0.longitude != origin.longitude })
  }
}
