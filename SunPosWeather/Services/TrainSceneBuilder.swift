import RealityKit
import UIKit

/// アセットファイルを使わず、プリミティブ形状のみで列車シーンを組み立てる。
enum TrainSceneBuilder {
  /// ルートエンティティ名。RealityView の update クロージャがこの名前でシーンを再取得する。
  static let rootName = "sceneRoot"
  /// 軌道（道床・枕木・レール・列車）をまとめたエンティティ名。
  /// **`SunLightTransform.subjectRotation` の適用対象はこれ**。列車だけを回すと
  /// レールが南北に固定されたまま列車が向きを変えてしまい、指定した進行方向に
  /// 線路が敷かれているようには見えない。
  static let trackName = "track"
  /// 列車本体エンティティ名。軌道の子として一緒に回る。
  static let trainName = "train"

  /// 地面の一辺。低い太陽では影が長く伸びるため、影が地面から外れない広さを取る
  private static let groundSize: Float = 6
  /// 軌道の長さ。斜め（45°）に回しても地面からはみ出さない範囲に収める
  private static let trackLength: Float = 5.4

  static func buildScene() -> Entity {
    let root = Entity()
    root.name = rootName
    root.addChild(buildGround())
    root.addChild(buildCompassMarkers())
    root.addChild(buildTrack())
    return root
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
