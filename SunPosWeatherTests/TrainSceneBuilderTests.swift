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
    let scene = TrainSceneBuilder.buildScene(genre: .railway)
    let track = try #require(scene.findEntity(named: TrainSceneBuilder.trackName))
    // レール・枕木・列車はすべて軌道の子孫でなければ、軌道を回しても一緒に向きが変わらない
    #expect(track.findEntity(named: "rails") != nil)
    #expect(track.findEntity(named: "sleepers") != nil)
    #expect(track.findEntity(named: TrainSceneBuilder.trainName) != nil)
  }

  @Test func rotatingTrackTurnsRailsAndTrainTogether() throws {
    let scene = TrainSceneBuilder.buildScene(genre: .railway)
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
    let scene = TrainSceneBuilder.buildScene(genre: .railway)
    let track = try #require(scene.findEntity(named: TrainSceneBuilder.trackName))

    for azimuth in [0.0, 45.0, 180.0, 270.0] {
      track.orientation = SunLightTransform.subjectRotation(azimuth: azimuth)
      let forward = worldForward(of: track)
      let expected = SunLightTransform.worldDirection(azimuth: azimuth, elevation: 0)
      #expect(simd_distance(forward, expected) < 0.001)
      // 水平回転のみ（軌道が傾かない）
      #expect(abs(forward.y) < 0.001)
    }
  }

  /// **座標系の向きそのものを固定するテスト。**
  ///
  /// RealityKit は右手系なので、観察者の右手方向は「前方 × 上」で決まる。北を Z+ に置くと
  /// 北を向いたときの右手が西になり、シーン全体が東西の鏡像になる。方位マーカーも列車も
  /// 同じ定義を共有するため内部的には一貫して見え、「N の方を向く」ことだけは合っているので、
  /// このテストが無いと鏡像に気付けない
  @Test func northIsNegativeZSoThatEastIsOnTheRight() {
    let north = SunLightTransform.worldDirection(azimuth: 0, elevation: 0)
    let east = SunLightTransform.worldDirection(azimuth: 90, elevation: 0)
    let up = SIMD3<Float>(0, 1, 0)

    #expect(north.z < 0, "北は Z− でなければ東西が鏡像になる")
    #expect(east.x > 0)

    // 北を向いた観察者の右手（前方 × 上）が東を指すこと
    let rightHand = simd_cross(north, up)
    #expect(simd_distance(rightHand, east) < 0.001, "北を向いたとき右手が東を指していない")
  }

  @Test func sunRisesInTheEastAndClimbsUpward() {
    // 東の空 30° にある太陽は、東かつ上の方向に見えるはず
    let morningSun = SunLightTransform.worldDirection(azimuth: 90, elevation: 30)
    #expect(morningSun.x > 0.8)
    #expect(morningSun.y > 0.4)
    #expect(abs(morningSun.z) < 0.001)
  }

  /// 進行方向が合っていても、上下や左右が反転していれば列車は裏返って見える。
  /// `simd_quatf(from:to:)` は始点と終点が正反対（真南 180°）のとき回転軸が定まらず、
  /// 水平回転ではなく X 軸まわりの反転を返すことがある
  @Test func trackStaysUprightAtEveryAzimuth() throws {
    let scene = TrainSceneBuilder.buildScene(genre: .railway)
    let track = try #require(scene.findEntity(named: TrainSceneBuilder.trackName))

    for azimuth in stride(from: 0.0, to: 360.0, by: 15.0) {
      track.orientation = SunLightTransform.subjectRotation(azimuth: azimuth)
      let up = track.convert(direction: SIMD3<Float>(0, 1, 0), to: nil)
      #expect(up.y > 0.999, "方位 \(azimuth)° で上下が反転した (up.y = \(up.y))")
    }
  }

  /// 列車の前面（進行方向の矢印）がワールドで進行方向側に来ること。
  /// モデルを組み替えたときに前後が入れ替わるのを防ぐ
  @Test func trainFrontFacesTheDirectionOfTravel() throws {
    let scene = TrainSceneBuilder.buildScene(genre: .railway)
    let track = try #require(scene.findEntity(named: TrainSceneBuilder.trackName))
    let train = try #require(track.findEntity(named: TrainSceneBuilder.trainName))
    let arrow = try #require(train.findEntity(named: "directionArrow"))

    for azimuth in stride(from: 0.0, to: 360.0, by: 30.0) {
      track.orientation = SunLightTransform.subjectRotation(azimuth: azimuth)
      let forward = SunLightTransform.worldDirection(azimuth: azimuth, elevation: 0)
      let offset = arrow.position(relativeTo: nil) - train.position(relativeTo: nil)
      #expect(
        simd_dot(offset, forward) > 0,
        "方位 \(azimuth)° で進行方向の矢印が後ろ側に付いている")
    }
  }

  // MARK: - ジャンル連動

  /// 影の長さは被写体高さの倍数（`LightGeometry.shadowLengthRatio`）で決まるため、
  /// ジャンルごとに高さが違うと同じ仰角でも影の伸び方が変わり、
  /// 「低い太陽ほど影が長い」という読みが壊れる
  @Test func everyGenreKeepsTheSameSubjectHeight() throws {
    // 被写体で最も高い構造体（進行方向の矢印のような指標は含めない）
    let tallest: [(SpotGenre, String)] = [
      (.railway, "roof"), (.aircraft, "verticalFin"), (.landscape, "mainPeak"), (.other, "head"),
    ]

    for (genre, name) in tallest {
      let scene = TrainSceneBuilder.buildScene(genre: genre)
      let entity = try #require(scene.findEntity(named: name), "\(genre) に \(name) が無い")
      let top = entity.visualBounds(relativeTo: nil).max.y
      #expect(
        abs(top - TrainSceneBuilder.subjectHeight) < 0.05,
        "\(genre) の全高 \(top) が subjectHeight (\(TrainSceneBuilder.subjectHeight)) から離れている")
    }
  }

  /// 風景は軸の概念を持たない（`subjectAxisLabel == nil`）。回せる入れ物を作らないことで
  /// 「向ける方位が存在しない」を構造で表す
  @Test func landscapeHasNoRotatableSubject() {
    let scene = TrainSceneBuilder.buildScene(genre: .landscape)
    #expect(scene.findEntity(named: TrainSceneBuilder.trackName) == nil)
    // 単一の円錐だと時刻変化が明暗の回転しか出ないため、影をやり取りする副峰を置いてある
    #expect(scene.findEntity(named: "mainPeak") != nil)
    #expect(scene.findEntity(named: "subPeak") != nil)
  }

  @Test func genresWithAnAxisAreRotatable() {
    for genre in SpotGenre.allCases where genre.subjectAxisLabel != nil {
      let scene = TrainSceneBuilder.buildScene(genre: genre)
      #expect(
        scene.findEntity(named: TrainSceneBuilder.trackName) != nil,
        "\(genre) は軸を持つのに回転対象が無い")
    }
  }

  /// 機体だけを回すと滑走路が南北に固定されたままになる（列車と軌道の関係と同じ）
  @Test func rotatingRunwayTurnsTheAircraftTogether() throws {
    let scene = TrainSceneBuilder.buildScene(genre: .aircraft)
    let runway = try #require(scene.findEntity(named: TrainSceneBuilder.trackName))
    let aircraft = try #require(runway.findEntity(named: "aircraft"))

    runway.orientation = SunLightTransform.subjectRotation(azimuth: 90)

    let forward = worldForward(of: runway)
    #expect(abs(forward.x - 1) < 0.001)
    #expect(simd_distance(worldForward(of: aircraft), forward) < 0.001)
  }

  /// 滑走路は風向で運用方向が反転するので、機首の向きを 1 つに固定すると半分の日で嘘になる。
  /// 軸の伸びる向きはセンターラインの破線が担う
  @Test func aircraftHasNoDirectionArrowButHasACenterline() throws {
    let scene = TrainSceneBuilder.buildScene(genre: .aircraft)
    let aircraft = try #require(scene.findEntity(named: "aircraft"))
    #expect(aircraft.findEntity(named: "directionArrow") == nil)
    #expect(scene.findEntity(named: "centerline") != nil)
  }

  @Test func genresWithDirectionArrowHaveOneInTheScene() {
    for genre in SpotGenre.allCases where genre.showsDirectionArrow {
      let scene = TrainSceneBuilder.buildScene(genre: genre)
      #expect(scene.findEntity(named: "directionArrow") != nil, "\(genre) に進行方向の矢印が無い")
    }
  }

  /// 地面と方位マーカーはジャンルによらず要る。3D は視点を自由に回せるため、
  /// 方位マーカーが無いと光がどちらから来ているか読めなくなる
  @Test func everyGenreHasGroundAndCompass() {
    for genre in SpotGenre.allCases {
      let scene = TrainSceneBuilder.buildScene(genre: genre)
      #expect(scene.findEntity(named: "ground") != nil, "\(genre) に地面が無い")
      #expect(scene.findEntity(named: "compassMarkers") != nil, "\(genre) に方位マーカーが無い")
    }
  }

  @Test func trainSitsOnTopOfRails() throws {
    let scene = TrainSceneBuilder.buildScene(genre: .railway)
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
