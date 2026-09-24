import RealityKit
import SwiftUI

/// シーンのルートに付けて、どのジャンルで組んだシーンかをエンティティ自身に持たせる。
/// SwiftUI の `@State` に持たせると RealityView の `update` クロージャ内で書いた直後の
/// 読み出しが古い値を返すことがあり（1サイクル遅れる）、ジャンルを行き来すると
/// 特定の切り替えだけモデルが更新されない不具合になった。RealityKit 側の状態を
/// そのまま真実の源にすることでその遅延を避ける
private struct SceneGenreTag: Component {
  var genre: SpotGenre
}

/// 被写体への光の当たり方を見る 3D シーン。
///
/// `InteractiveSimulatorView`（統合画面にインライン表示）から使うため、画面ではなく
/// シーンとして切り出してある。
///
/// **カメラは自前で持つ。** `.realityViewCameraControls(.orbit)` に任せると視点の方位を
/// 読み取れず、「いまどの向きから見ているか」がアプリ側で分からなくなる。俯瞰図のカメラ位置や
/// 順光・逆光の判定は `cameraAzimuth` に基づくので、3D の視点がそれと無関係に動くと、
/// 同じ画面の中で二つの違うカメラを見せることになってしまう。ここでは視点の方位を
/// `viewAzimuth` として外に出し、それが地点のカメラ向きそのものになる。
///
/// 直射光と天空光を分けてあるのが要点で、崩さないこと:
/// - 天空光は真上から当てる。方向を持たせると太陽が作る影と競合し、時刻を変えても陰影が変わらなくなる
/// - 直射光は天空光より一桁強く、影を必ず付ける。地面に落ちる影が「どちらから光が当たっているか」の主要な手がかり
/// - 曇天では直射を大きく落とし、その分を天空光が拾う（＝影が出ない）
struct Train3DScene: View {
  /// 被写体の形を決める。風景に列車を出さないためのもので、シーン構築時にだけ使う
  let genre: SpotGenre
  /// 被写体の向き。風景（`subjectAxisLabel == nil`）では回転対象そのものが無いので使われない
  let subjectAzimuth: Double
  let sunAzimuth: Double
  let sunElevation: Double
  /// nil は予報なし。快晴と同じ光量で描かれるが、それを「快晴の予報がある」と
  /// 読ませないための手がかりは、併置される俯瞰図とインフォバーが担う
  let cloudCover: Int?
  /// 稜線（山・ビルなどの遮蔽物）に隠れて直射光が届かないか。true では雲量に関わらず直射光ゼロ
  var isOccludedByRidge: Bool = false
  /// レンズの水平画角（度）。焦点距離を選ぶと変わり、**その時刻・その天気で
  /// ファインダーにどう入るか**がここに出る。俯瞰図の画角の扇と同じ値を受け取ること
  let fovDegrees: Double

  /// カメラが被写体を見ている方位（真北0°・時計回り）。**これが地点のカメラ向きの定義**。
  /// 横ドラッグで変わり、俯瞰図のカメラ位置と光の入射判定に同じ値が渡る
  @Binding var viewAzimuth: Double
  /// 見下ろし角（度）。0 が水平、90 が真上。光の当たり方を見る画面なので既定は低めに取る
  @Binding var viewPitch: Double

  /// ドラッグ開始時点の視点。DragGesture の translation は開始点からの累積なので、
  /// 開始時の値を覚えておかないと回転が加速していく
  @State private var dragOrigin: (azimuth: Double, pitch: Double)?

  /// 被写体を見込む距離。ピンチで変えられるので `@State`。既定値は「地面と軌道が収まる」
  /// 4.6 よりも詰めてあり、光の当たり方を見る画面としては被写体そのものが主役なので大きく見せる
  @State private var orbitRadius: Double = 3.2
  /// ピンチ開始時点の距離。MagnificationGesture の value は開始点からの倍率が累積するので、
  /// 開始時の値を覚えておかないとズームが加速していく
  @State private var zoomOrigin: Double?
  /// 被写体に極端に近寄って地面を突き抜けたり、逆に豆粒になったりしない範囲
  private let orbitRadiusRange: ClosedRange<Double> = 1.6...7.0
  /// 注視点。被写体の高さの中心（全高はジャンルによらず `subjectHeight` に揃えてある）
  private let targetHeight: Float = TrainSceneBuilder.subjectHeight / 2

  private static let cameraName = "orbitCamera"
  private static let skyLightName = "skyLight"
  private static let sunLightName = "sunLight"

  var body: some View {
    RealityView { content in
      let scene = TrainSceneBuilder.buildScene(genre: genre)
      scene.components.set(SceneGenreTag(genre: genre))
      content.add(scene)

      // 天空光。真上から当てることで、太陽が作る影の向きを打ち消さないようにする。
      // 夜間・曇天でも被写体が完全に沈まない最低限の明るさを担う。
      let sky = Entity()
      sky.name = Self.skyLightName
      sky.components.set(DirectionalLightComponent())
      sky.orientation = SunLightTransform.skylightRotation()
      content.add(sky)

      // 直射光。影を有効にしないと「どちらから光が当たっているか」が地面に出ない
      let sun = Entity()
      sun.name = Self.sunLightName
      sun.components.set(DirectionalLightComponent())
      sun.components.set(DirectionalLightComponent.Shadow())
      sun.addChild(TrainSceneBuilder.buildSunMarker())
      content.add(sun)

      let camera = PerspectiveCamera()
      camera.name = Self.cameraName
      // 焦点距離は横位置の画角として渡ってくる（35mm 判の横幅 36mm 基準）ので、
      // 画角の向きを横に固定する。既定の縦基準のままだと、同じ「50mm」でも
      // 俯瞰図の扇より 3D の方が狭く写る
      camera.camera.fieldOfViewOrientation = .horizontal
      camera.camera.fieldOfViewInDegrees = Float(fovDegrees)
      content.add(camera)
    } update: { content in
      // ジャンルが変わっていたら（編集画面での切り替え）シーンを丸ごと作り直す。
      // 光・カメラは同じエンティティを使い回すので影響しない。「作り直したか」は
      // ルート自身に付けた SceneGenreTag で判定する（SwiftUI の @State ではなく）
      if let oldRoot = content.entities.first(where: { $0.name == TrainSceneBuilder.rootName }),
        oldRoot.components[SceneGenreTag.self]?.genre != genre
      {
        content.remove(oldRoot)
        let newRoot = TrainSceneBuilder.buildScene(genre: genre)
        newRoot.components.set(SceneGenreTag(genre: genre))
        content.add(newRoot)
      }

      // 被写体の有無でライトの更新まで止めないこと。風景には回転対象が無いため、
      // ここを 1 つの guard にまとめると太陽も空も動かないシーンになる
      if let root = content.entities.first(where: { $0.name == TrainSceneBuilder.rootName }),
        let subject = root.findEntity(named: TrainSceneBuilder.trackName)
      {
        // 列車・機体だけでなく軌道・滑走路ごと回す。レールが指定した進行方向に敷かれて見えるようにする
        subject.orientation = SunLightTransform.subjectRotation(azimuth: subjectAzimuth)
      }

      if let sky = content.entities.first(where: { $0.name == Self.skyLightName }) {
        sky.components.set(
          SunLightTransform.skylightComponent(sunElevation: sunElevation, cloudCover: cloudCover))
      }

      if let sun = content.entities.first(where: { $0.name == Self.sunLightName }) {
        sun.orientation = SunLightTransform.lightRotation(
          sunAzimuth: sunAzimuth, sunElevation: sunElevation)
        sun.components.set(
          SunLightTransform.sunlightComponent(
            sunElevation: sunElevation, cloudCover: cloudCover,
            isOccludedByRidge: isOccludedByRidge))
        // 地平線下の太陽は見せない（地面より下に沈んだ球が透けて見えるのを防ぐ）
        sun.findEntity(named: "sunMarker")?.isEnabled = sunElevation > 0
      }

      if let camera = content.entities.first(where: { $0.name == Self.cameraName }) {
        let target = SIMD3<Float>(0, targetHeight, 0)
        camera.look(at: target, from: cameraPosition, upVector: [0, 1, 0], relativeTo: nil)
        if let perspective = camera as? PerspectiveCamera {
          perspective.camera.fieldOfViewInDegrees = Float(fovDegrees)
        }
      }
    }
    .gesture(orbitGesture.simultaneously(with: zoomGesture))
  }

  // MARK: - カメラ位置

  /// 視点の方位・見下ろし角から、被写体を中心とした球面上のカメラ位置を求める。
  ///
  /// `viewAzimuth` は「カメラが向いている方位」なので、カメラ自体はその反対側に立つ
  /// （北を向いて撮るなら、カメラは被写体の南にいる）。俯瞰図の `drawCamera` が
  /// カメラを `cameraAzimuth + 180` の位置に描くのと同じ約束
  private var cameraPosition: SIMD3<Float> {
    // 方位からワールド方向への変換は SunLightTransform に集約してある。
    // ここで独自に三角関数を書くと、北が Z+ か Z− かの取り違えが再発する
    let direction = SunLightTransform.worldDirection(
      azimuth: viewAzimuth + 180,
      elevation: max(5, min(85, viewPitch)))
    return direction * Float(orbitRadius * lensDistanceScale)
  }

  /// レンズを替えたときに距離も一緒に動かす倍率。
  ///
  /// **望遠に替えたら後ろへ下がる**（＝同じ大きさで撮る）という、実際の撮影と同じ扱いにする。
  /// 画角だけを狭めると 200mm では車体の一部が画面いっぱいになるだけで、光がどの面に
  /// 当たっているのかも影の伸び方も読めなくなる。被写体の入り方を保つことで、レンズの違いは
  /// 「背景がどれだけ写り込むか（圧縮効果）」として出る。ピンチで決める `orbitRadius` は
  /// 「どれだけ寄って見るか」の指定として、レンズとは独立に残る
  private var lensDistanceScale: Double {
    tan(Self.referenceHalfFov * .pi / 180) / tan(max(1, fovDegrees) / 2 * .pi / 180)
  }

  /// 距離の基準にするレンズの半画角（40° ≒ 50mm 相当）。`orbitRadius` の既定値はこの画角で
  /// 決めてあるので、標準レンズのときは倍率 1 になる
  private static let referenceHalfFov: Double = 20

  // MARK: - 操作

  private var orbitGesture: some Gesture {
    DragGesture()
      .onChanged { value in
        let origin = dragOrigin ?? (viewAzimuth, viewPitch)
        if dragOrigin == nil { dragOrigin = origin }
        // 横は回り込み、縦は見下ろし角。画面を右へ払うと視点が左へ回る（地面を掴んで回す感覚）
        viewAzimuth = LightGeometry.normalizedAzimuth(
          origin.azimuth - Double(value.translation.width) * 0.4)
        viewPitch = max(5, min(85, origin.pitch + Double(value.translation.height) * 0.3))
      }
      .onEnded { _ in dragOrigin = nil }
  }

  /// ピンチで被写体との距離を変える。value が 1 より大きい（つまむ指が開く）ほど寄る
  private var zoomGesture: some Gesture {
    MagnificationGesture()
      .onChanged { value in
        let origin = zoomOrigin ?? orbitRadius
        if zoomOrigin == nil { zoomOrigin = origin }
        orbitRadius = min(
          max(origin / value, orbitRadiusRange.lowerBound), orbitRadiusRange.upperBound)
      }
      .onEnded { _ in zoomOrigin = nil }
  }
}
