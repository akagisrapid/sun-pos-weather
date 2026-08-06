import RealityKit
import UIKit

/// アセットファイルを使わず、プリミティブ形状のみでジャンル別の被写体シーンを組み立てる。
///
/// 地面・方位マーカー・太陽マーカーは全ジャンル共通で、変わるのは被写体だけ。
enum TrainSceneBuilder {
  /// ルートエンティティ名。RealityView の update クロージャがこの名前でシーンを再取得する。
  static let rootName = "sceneRoot"
  /// **`SunLightTransform.subjectRotation` の適用対象**となる被写体の入れ物の名前。
  ///
  /// 鉄道なら軌道（道床・枕木・レール・列車）、飛行機なら滑走路と機体をまとめて指す。
  /// 列車だけ・機体だけを回すとレールや滑走路が南北に固定されたままになり、指定した
  /// 方位に線路や滑走路が敷かれているようには見えない。
  ///
  /// **風景ではこの名前のエンティティを作らない。** 軸の概念が無い（`subjectAxisLabel == nil`）
  /// ジャンルには向ける方位が存在しないので、回せる入れ物を置かないことで表現する。
  ///
  /// NOTE: 値が `"track"` なのは鉄道から始めた名残（リネームは保留）。
  static let trackName = "track"
  /// 列車本体エンティティ名。軌道の子として一緒に回る。
  static let trainName = "train"

  /// 被写体の全高（シーン単位）。**全ジャンルでこれに揃える。**
  ///
  /// シーンは実寸ではない（列車の長さ 1.0 単位、地面 6 単位）。ジャンル別に実寸で作ると
  /// 山（数百 m）が地面に載らないので、シーンは無次元のまま高さだけを揃える。
  ///
  /// 揃える理由は影。`LightGeometry.shadowLengthRatio` は被写体高さの倍数（最大 6 倍）を
  /// 返すため、高さがジャンルごとに違うと同じ仰角でも影の伸び方が変わり、「低い太陽ほど
  /// 影が長い」という読みが壊れる。0.4 × 6 = 2.4 は地面の半径 3 に収まる。
  ///
  /// 実寸（メートル）は `SpotGenre.subjectHeightMeters` が別に持つ。
  static let subjectHeight: Float = 0.4

  /// 地面の一辺。低い太陽では影が長く伸びるため、影が地面から外れない広さを取る
  private static let groundSize: Float = 6
  /// 軌道・滑走路の長さ。斜め（45°）に回しても地面からはみ出さない範囲に収める
  private static let trackLength: Float = 5.4

  /// ジャンルに対応した被写体でシーンを組む。
  ///
  /// **デフォルト値は付けない。** 新しい呼び出し側が渡し忘れて、風景の地点に列車を
  /// 描いてしまうのを防ぐ（`SimulatorCanvas` の `cloudCover` と同じ理由）。
  static func buildScene(genre: SpotGenre) -> Entity {
    let root = Entity()
    root.name = rootName
    root.addChild(buildGround())
    root.addChild(buildCompassMarkers())
    root.addChild(buildSubject(genre: genre))
    return root
  }

  /// ジャンル別の被写体。鉄道・飛行機・その他は `trackName` の入れ物に入って回転するが、
  /// 風景だけは入れ物を持たない（向ける方位が無い）。
  private static func buildSubject(genre: SpotGenre) -> Entity {
    switch genre {
    case .railway: return buildTrack()
    case .aircraft: return buildRunway()
    case .landscape: return buildMountains()
    case .other: return buildFigure()
    }
  }

  /// 軌道一式。これ自体を回すことで、レール・枕木・列車が揃って進行方向を向く。
  /// 各パーツはローカル +Z を進行方向として、Y は下から道床 → 枕木 → レール → 列車の順に積む。
  private static func buildTrack() -> Entity {
    let track = Entity()
    track.name = trackName
    track.addChild(buildBallast())
    track.addChild(buildSleepers())
    track.addChild(buildRails())
    track.addChild(buildTrain())
    return track
  }

  /// 道床（バラスト）。地面と軌道を見分けさせ、線路が「敷かれている」ことを示す
  private static func buildBallast() -> ModelEntity {
    let material = SimpleMaterial(
      color: UIColor(white: 0.42, alpha: 1), roughness: 1.0, isMetallic: false)
    let entity = ModelEntity(
      mesh: .generateBox(width: 0.72, height: 0.02, depth: trackLength),
      materials: [material])
    entity.name = "ballast"
    entity.position = [0, 0.01, 0]
    return entity
  }

  /// 枕木。等間隔に並ぶことで、真上や斜めから見たときに軌道の伸びる向きが読み取れる
  private static func buildSleepers() -> Entity {
    let container = Entity()
    container.name = "sleepers"
    let material = SimpleMaterial(
      color: UIColor(red: 0.28, green: 0.22, blue: 0.18, alpha: 1), roughness: 0.9,
      isMetallic: false)
    let spacing: Float = 0.36
    let count = Int(trackLength / spacing)

    for index in 0..<count {
      let sleeper = ModelEntity(
        mesh: .generateBox(width: 0.52, height: 0.03, depth: 0.1),
        materials: [material])
      // 軌道の中心を挟んで前後に等間隔で並べる
      sleeper.position = [0, 0.035, -trackLength / 2 + spacing * (Float(index) + 0.5)]
      container.addChild(sleeper)
    }
    return container
  }

  private static func buildGround() -> ModelEntity {
    let mesh = MeshResource.generatePlane(width: groundSize, depth: groundSize)
    // 影の濃淡が読み取れるよう、地面はやや明るめの無彩色にする
    let material = SimpleMaterial(
      color: UIColor(white: 0.55, alpha: 1), roughness: 0.95, isMetallic: false)
    let entity = ModelEntity(mesh: mesh, materials: [material])
    entity.name = "ground"
    return entity
  }

  /// 地面に置く方位マーカー。3D はカメラを自由に回せるため、これが無いと
  /// 「光が北寄りから来ている」といった方角の読み取りができない。
  private static func buildCompassMarkers() -> Entity {
    let container = Entity()
    container.name = "compassMarkers"
    // ワールド座標は X+=東、Z+=南（北が Z− である理由は SunLightTransform を参照）。
    // 方位からの変換は一箇所に集約する
    let cardinals: [(String, Double, UIColor)] = [
      ("N", 0, .systemRed),
      ("E", 90, .white),
      ("S", 180, .white),
      ("W", 270, .white),
    ]
    let distance = groundSize / 2 - 0.35

    for (label, azimuth, color) in cardinals {
      let direction = SunLightTransform.worldDirection(azimuth: azimuth, elevation: 0)
      let mesh = MeshResource.generateText(
        label,
        extrusionDepth: 0.01,
        font: .systemFont(ofSize: 0.34, weight: .bold),
        containerFrame: CGRect(x: -0.25, y: -0.25, width: 0.5, height: 0.5),
        alignment: .center)
      // 照明に左右されず常に読めるよう自発光マテリアルを使う
      let entity = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: color)])
      entity.position = direction * distance + [0, 0.012, 0]
      // 文字面を上（+Y）に向けて地面に寝かせる
      entity.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
      container.addChild(entity)
    }
    return container
  }

  private static func buildRails() -> Entity {
    let container = Entity()
    container.name = "rails"
    let material = SimpleMaterial(
      color: UIColor(white: 0.72, alpha: 1), roughness: 0.25, isMetallic: true)
    for xOffset: Float in [-0.18, 0.18] {
      let rail = ModelEntity(
        mesh: .generateBox(width: 0.03, height: 0.025, depth: trackLength),
        materials: [material])
      // 枕木（上端 0.05）の上に載せる
      rail.position = [xOffset, 0.0625, 0]
      container.addChild(rail)
    }
    return container
  }

  /// 車体 + 屋根 + 前面窓 + 進行方向を示す矢印を、すべて車体の子として一体化する。
  /// 車体自体は軌道（trackName）の子なので、軌道を回せば列車も一緒に向きを変える。
  ///
  /// NOTE: このシーンはローカル +Z を進行方向としている（RealityKit の標準は −Z 前方）。
  /// そのため**ローカル +X は進行方向の左側**になる（右手 = 前方 × 上 = −X）。
  /// 左右非対称なものを足すときは向きを取り違えないこと。
  private static func buildTrain() -> ModelEntity {
    let bodyMaterial = SimpleMaterial(
      color: UIColor(red: 0.85, green: 0.85, blue: 0.9, alpha: 1), roughness: 0.3, isMetallic: false
    )
    let body = ModelEntity(
      mesh: .generateBox(width: 0.32, height: 0.28, depth: 1.0, cornerRadius: 0.03),
      materials: [bodyMaterial])
    body.name = trainName
    // 車体下端（中心 - 高さの半分）をレール上面 0.075 に合わせる
    body.position = [0, 0.215, 0]

    let roofMaterial = SimpleMaterial(
      color: UIColor(white: 0.7, alpha: 1), roughness: 0.4, isMetallic: false)
    let roof = ModelEntity(
      mesh: .generateBox(width: 0.28, height: 0.05, depth: 0.9, cornerRadius: 0.02),
      materials: [roofMaterial])
    // 列車で最も高い部分。ジャンル間で被写体の高さが揃っているかの基準として参照される
    roof.name = "roof"
    roof.position = [0, 0.155, 0]
    body.addChild(roof)

    // 前面窓（進行方向 = ローカル +Z の先端）
    let windowMaterial = SimpleMaterial(
      color: UIColor(red: 0.1, green: 0.15, blue: 0.2, alpha: 1), roughness: 0.1, isMetallic: false)
    let frontWindow = ModelEntity(
      mesh: .generateBox(width: 0.26, height: 0.12, depth: 0.02), materials: [windowMaterial])
    frontWindow.position = [0, 0.04, 0.49]
    body.addChild(frontWindow)

    // 進行方向インジケータ（コーンの軸をローカル +Z へ倒す）
    let arrowMaterial = SimpleMaterial(color: .orange, roughness: 0.5, isMetallic: false)
    let arrow = ModelEntity(
      mesh: .generateCone(height: 0.15, radius: 0.06), materials: [arrowMaterial])
    arrow.name = "directionArrow"
    arrow.position = [0, 0.32, 0.6]
    arrow.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
    body.addChild(arrow)

    return body
  }

  // MARK: - 飛行機

  /// 滑走路一式（舗装・センターライン・機体）。これ自体を回すことで滑走路方位を表す。
  private static func buildRunway() -> Entity {
    let runway = Entity()
    runway.name = trackName
    runway.addChild(buildPavement())
    runway.addChild(buildCenterline())
    runway.addChild(buildAircraft())
    return runway
  }

  private static func buildPavement() -> ModelEntity {
    let material = SimpleMaterial(
      color: UIColor(white: 0.28, alpha: 1), roughness: 0.95, isMetallic: false)
    // 幅は翼幅（1.1）より広く取る。実機も滑走路幅 45〜60m に対し翼幅 36m 程度で、
    // 翼が舗装からはみ出すことはない
    let entity = ModelEntity(
      mesh: .generateBox(width: 1.4, height: 0.02, depth: trackLength),
      materials: [material])
    entity.name = "pavement"
    entity.position = [0, 0.01, 0]
    return entity
  }

  /// センターラインの破線。**枕木と同じく「軸の伸びる向き」を読ませる役**を担う。
  /// 機体には進行方向の矢印を付けないため、滑走路がどちらへ伸びているかはこれが唯一の手がかり。
  private static func buildCenterline() -> Entity {
    let container = Entity()
    container.name = "centerline"
    let material = SimpleMaterial(color: .white, roughness: 0.9, isMetallic: false)
    let spacing: Float = 0.5
    let count = Int(trackLength / spacing)

    for index in 0..<count {
      let dash = ModelEntity(
        mesh: .generateBox(width: 0.06, height: 0.005, depth: 0.28),
        materials: [material])
      dash.position = [0, 0.023, -trackLength / 2 + spacing * (Float(index) + 0.5)]
      container.addChild(dash)
    }
    return container
  }

  /// 機体。ローカル +Z が機首。
  ///
  /// **進行方向の矢印は付けない**（`SpotGenre.showsDirectionArrow` が false）。滑走路は
  /// 風向で運用方向が反転するため、機首の向きを 1 つに固定すると半分の日で嘘になる。
  ///
  /// 垂直尾翼を必ず入れること。機体で最も高く影の主発生源になり、主翼が胴体側面に落とす
  /// 影の変化が「側面に光が回るか」という飛行機撮影の判断そのものになる。
  private static func buildAircraft() -> Entity {
    let aircraft = Entity()
    aircraft.name = "aircraft"

    let bodyMaterial = SimpleMaterial(
      color: UIColor(white: 0.92, alpha: 1), roughness: 0.35, isMetallic: false)

    // 円柱の軸（ローカル +Y）を機軸（+Z）へ倒す
    let fuselage = ModelEntity(
      mesh: .generateCylinder(height: 1.2, radius: 0.07), materials: [bodyMaterial])
    fuselage.name = "fuselage"
    fuselage.position = [0, 0.13, 0]
    fuselage.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
    aircraft.addChild(fuselage)

    // 翼幅が胴体長とほぼ同じなのは実機の比率どおり（B737-800 は全長 39.5m / 翼幅 35.8m）
    let wing = ModelEntity(
      mesh: .generateBox(width: 1.1, height: 0.015, depth: 0.28), materials: [bodyMaterial])
    wing.name = "wing"
    wing.position = [0, 0.11, -0.05]
    aircraft.addChild(wing)

    let finMaterial = SimpleMaterial(
      color: UIColor(red: 0.2, green: 0.35, blue: 0.6, alpha: 1), roughness: 0.4, isMetallic: false)
    // 上端が subjectHeight（0.4）付近に来る高さ。機体で最も高い部分
    let fin = ModelEntity(
      mesh: .generateBox(width: 0.015, height: 0.22, depth: 0.3), materials: [finMaterial])
    fin.name = "verticalFin"
    fin.position = [0, 0.28, -0.5]
    aircraft.addChild(fin)

    // 主翼（1.1）と見間違えない大きさに留める
    let stabilizer = ModelEntity(
      mesh: .generateBox(width: 0.42, height: 0.012, depth: 0.16), materials: [bodyMaterial])
    stabilizer.name = "stabilizer"
    stabilizer.position = [0, 0.18, -0.52]
    aircraft.addChild(stabilizer)

    // 脚。上端を胴体の下端（0.13 - 0.07 = 0.06）に合わせ、機体が宙に浮いて見えないようにする
    let gearMaterial = SimpleMaterial(
      color: UIColor(white: 0.25, alpha: 1), roughness: 0.6, isMetallic: false)
    for offset in [
      SIMD3<Float>(0, 0, 0.45), SIMD3<Float>(-0.16, 0, -0.1), SIMD3<Float>(0.16, 0, -0.1),
    ] {
      let gear = ModelEntity(
        mesh: .generateCylinder(height: 0.06, radius: 0.012), materials: [gearMaterial])
      gear.position = offset + [0, 0.03, 0]
      aircraft.addChild(gear)
    }

    return aircraft
  }

  // MARK: - 風景

  /// 山塊（主峰＋副峰）。**`trackName` を付けないので回転の対象にならない。**
  /// 風景は軸の概念を持たない（`SpotGenre.subjectAxisLabel == nil`）ため、向ける方位が存在しない。
  ///
  /// 峰を 2 つ置くのは、単一の円錐だと時刻変化が「明るい斜面の回転」しか出ないため。
  /// 主峰の影が副峰へ伸びることで、稜線が影に沈む/浮く変化が読める。
  /// **副峰は東側**（西の太陽なら影は東へ伸びる。南西に置くと年間を通してほとんど掛からない）。
  private static func buildMountains() -> Entity {
    let container = Entity()
    container.name = "mountains"
    let material = SimpleMaterial(
      color: UIColor(red: 0.36, green: 0.40, blue: 0.34, alpha: 1), roughness: 0.95,
      isMetallic: false)

    let mainPeak = ModelEntity(
      mesh: .generateCone(height: subjectHeight, radius: 0.55), materials: [material])
    mainPeak.name = "mainPeak"
    // コーンはバウンディングボックスの中心が原点なので、半分持ち上げると底面が地面に着く
    mainPeak.position = [0, subjectHeight / 2, 0]
    container.addChild(mainPeak)

    let subHeight: Float = 0.2
    let subPeak = ModelEntity(
      mesh: .generateCone(height: subHeight, radius: 0.3), materials: [material])
    subPeak.name = "subPeak"
    // 距離 0.7 は主峰の半径 0.55 + 副峰の半径 0.3 より小さいので、裾が重なって稜線がつながる
    subPeak.position =
      SunLightTransform.worldDirection(azimuth: 90, elevation: 0) * 0.7 + [0, subHeight / 2, 0]
    container.addChild(subPeak)

    return container
  }

  // MARK: - その他

  /// 汎用の被写体。頭を球にするのは、軸対称で光の向きが最も滑らかに読める形だから
  /// （俯瞰図の被写体マーカーが円の半円塗り分けなのと同じ発想を 3D でそのまま見せられる）。
  private static func buildFigure() -> Entity {
    let container = Entity()
    container.name = trackName

    let bodyMaterial = SimpleMaterial(
      color: UIColor(red: 0.78, green: 0.76, blue: 0.72, alpha: 1), roughness: 0.6,
      isMetallic: false)

    let torso = ModelEntity(
      mesh: .generateCylinder(height: 0.26, radius: 0.07), materials: [bodyMaterial])
    torso.name = "torso"
    torso.position = [0, 0.13, 0]
    container.addChild(torso)

    // 胴の上端（0.26）に球の下端を合わせる
    let head = ModelEntity(mesh: .generateSphere(radius: 0.06), materials: [bodyMaterial])
    head.name = "head"
    head.position = [0, 0.32, 0]
    container.addChild(head)

    // 正面（ローカル +Z）を示す矢印。列車の進行方向インジケータと同じ約束
    let arrowMaterial = SimpleMaterial(color: .orange, roughness: 0.5, isMetallic: false)
    let arrow = ModelEntity(
      mesh: .generateCone(height: 0.15, radius: 0.06), materials: [arrowMaterial])
    arrow.name = "directionArrow"
    arrow.position = [0, 0.42, 0.25]
    arrow.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
    container.addChild(arrow)

    return container
  }

  /// 空に浮かぶ太陽の見た目。太陽光エンティティの子として +Z 側（＝太陽の方向）に置くことで、
  /// ライトの回転にそのまま追従させる。
  static func buildSunMarker() -> Entity {
    let container = Entity()
    container.name = "sunMarker"

    let sphere = ModelEntity(
      mesh: .generateSphere(radius: 0.32),
      materials: [UnlitMaterial(color: .init(white: 1, alpha: 1))])
    sphere.name = "sunSphere"
    // ライトのローカル +Z が太陽の方向を指すため、その先に置けば太陽の位置になる
    sphere.position = [0, 0, 5]
    container.addChild(sphere)

    return container
  }
}
