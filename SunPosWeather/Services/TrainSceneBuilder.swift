import RealityKit
import UIKit

/// アセットファイルを使わず、プリミティブ形状のみで列車シーンを組み立てる。
enum TrainSceneBuilder {
  /// ルートエンティティ名。RealityView の update クロージャがこの名前でシーンを再取得する。
  static let rootName = "sceneRoot"
  /// 列車本体エンティティ名。SunLightTransform.subjectRotation の適用対象。
  static let trainName = "train"

  static func buildScene() -> Entity {
    let root = Entity()
    root.name = rootName
    root.addChild(buildGround())
    root.addChild(buildRails())
    root.addChild(buildTrain())
    return root
  }

  private static func buildGround() -> ModelEntity {
    let mesh = MeshResource.generatePlane(width: 3, depth: 3)
    let material = SimpleMaterial(
      color: UIColor(white: 0.35, alpha: 1), roughness: 0.9, isMetallic: false)
    let entity = ModelEntity(mesh: mesh, materials: [material])
    entity.name = "ground"
    return entity
  }

  private static func buildRails() -> Entity {
    let container = Entity()
    container.name = "rails"
    let material = SimpleMaterial(
      color: UIColor(white: 0.6, alpha: 1), roughness: 0.4, isMetallic: true)
    for xOffset: Float in [-0.18, 0.18] {
      let rail = ModelEntity(
        mesh: .generateBox(width: 0.03, height: 0.02, depth: 2.6),
        materials: [material])
      rail.position = [xOffset, 0.01, 0]
      container.addChild(rail)
    }
    return container
  }

  /// 車体 + 屋根 + 前面窓 + 進行方向を示す矢印を、すべて車体の子として一体化する。
  /// こうすることで trainName の回転だけで矢印・窓も一緒に向きを変える。
  private static func buildTrain() -> ModelEntity {
    let bodyMaterial = SimpleMaterial(
      color: UIColor(red: 0.85, green: 0.85, blue: 0.9, alpha: 1), roughness: 0.3, isMetallic: false
    )
    let body = ModelEntity(
      mesh: .generateBox(width: 0.32, height: 0.28, depth: 1.0, cornerRadius: 0.03),
      materials: [bodyMaterial])
    body.name = trainName
    body.position = [0, 0.16, 0]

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
}
