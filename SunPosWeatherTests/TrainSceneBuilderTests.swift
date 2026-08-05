import RealityKit
import Testing
import simd

@testable import SunPosWeather

/// RealityKit の `Entity` は MainActor 分離のため、テストにも `@MainActor` が必要
/// （付け忘れるとテストホストごとクラッシュして「server died」になる）
@MainActor
struct TrainSceneBuilderTests {

  /// ワールド座標は Z+=北、X+=東
  private func worldForward(of entity: Entity) -> SIMD3<Float> {
    entity.convert(direction: SIMD3<Float>(0, 0, 1), to: nil)
  }

  @Test func sceneContainsTrackWithRailsAndTrain() throws {
    let scene = TrainSceneBuilder.buildScene()
    let track = try #require(scene.findEntity(named: TrainSceneBuilder.trackName))
    // レール・枕木・列車はすべて軌道の子孫でなければ、軌道を回しても一緒に向きが変わらない
    #expect(track.findEntity(named: "rails") != nil)
    #expect(track.findEntity(named: "sleepers") != nil)
    #expect(track.findEntity(named: TrainSceneBuilder.trainName) != nil)
  }

  @Test func rotatingTrackTurnsRailsAndTrainTogether() throws {
    let scene = TrainSceneBuilder.buildScene()
    let track = try #require(scene.findEntity(named: TrainSceneBuilder.trackName))
    let rails = try #require(track.findEntity(named: "rails"))
    let train = try #require(track.findEntity(named: TrainSceneBuilder.trainName))

    // 進行方向を東（90°）に設定
    track.orientation = SunLightTransform.subjectRotation(azimuth: 90)

    let trackForward = worldForward(of: track)
    #expect(abs(trackForward.x - 1) < 0.001)
    #expect(abs(trackForward.z) < 0.001)

    // レールと列車が軌道と同じ向きを向いていること（列車だけが回る状態への退行を防ぐ）
    #expect(simd_distance(worldForward(of: rails), trackForward) < 0.001)
    #expect(simd_distance(worldForward(of: train), trackForward) < 0.001)
  }

  @Test func trackFollowsArbitraryAzimuth() throws {
    let scene = TrainSceneBuilder.buildScene()
    let track = try #require(scene.findEntity(named: TrainSceneBuilder.trackName))

    for azimuth in [0.0, 45.0, 180.0, 270.0] {
      track.orientation = SunLightTransform.subjectRotation(azimuth: azimuth)
      let forward = worldForward(of: track)
      let radians = Float(azimuth * .pi / 180)
      #expect(abs(forward.x - sin(radians)) < 0.001)
      #expect(abs(forward.z - cos(radians)) < 0.001)
      // 水平回転のみ（軌道が傾かない）
      #expect(abs(forward.y) < 0.001)
    }
  }

  @Test func trainSitsOnTopOfRails() throws {
    let scene = TrainSceneBuilder.buildScene()
    let track = try #require(scene.findEntity(named: TrainSceneBuilder.trackName))
    let rails = try #require(track.findEntity(named: "rails"))
    let rail = try #require(rails.children.first as? ModelEntity)
    let train = try #require(track.findEntity(named: TrainSceneBuilder.trainName) as? ModelEntity)

    // 車体が宙に浮いたりレールに埋まったりしていないこと
    let railTop = rail.position.y + 0.025 / 2
    let trainBottom = train.position.y - 0.28 / 2
    #expect(abs(trainBottom - railTop) < 0.005)
  }
}
