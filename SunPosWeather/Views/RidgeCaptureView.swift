import ARKit
import CoreLocation
import RealityKit
import SwiftUI

/// カメラ映像に**太陽の軌道**を重ね、稜線と交わる点をタップして
/// 「太陽が稜線に隠れる時刻」を出す画面。
///
/// **地点の登録を前提にしない。** 現在地とその日の軌道さえあれば答えは出るので、
/// トップのタブから直接カメラを起動して、いま立っている場所で完結する。
///
/// 稜線の**自動抽出はしない**（逆光でつぶれ、雲や霞で切れ、市街地では建物と混ざる）。
/// 撮影者は現地で稜線を目で見ているので、軌道と稜線の交点をタップさせるのが最短で確実。
/// 稜線をなぞらせるのではなく交点だけを取るのは、欲しい値が**その 1 点の仰角**だからで、
/// 稜線全体の形は日の出側・日の入り側それぞれ 1 つの時刻を出すには要らない。
///
/// タップは方位と仰角の両方を返すが、**使うのは軌道側の仰角**にしてある。
/// 交点は定義上かならず軌道の上に乗るので、タップは横方向だけ合っていればよい。
struct RidgeCaptureView: View {
  @State private var relay = ARFrameRelay()
  @State private var coordinate: CLLocationCoordinate2D?
  @State private var track: [SunTrackPoint] = []
  /// 磁気コンパスの誤差を吸収する方位のオフセット（度）。画面上の太陽に合わせて決める
  @State private var headingOffset: Double = 0
  @State private var calibrating = false
  @State private var markedIndex: Int?
  @State private var locationFailed = false

  var body: some View {
    ZStack(alignment: .bottom) {
      if !ARWorldTrackingConfiguration.isSupported {
        ContentUnavailableView(
          "この端末では使えません", systemImage: "arkit",
          description: Text("カメラで稜線を取るには AR に対応した実機が必要です")
        )
      } else {
        ARSkyView(relay: relay, onTap: handleTap)
          .ignoresSafeArea()
        Canvas { context, size in
          draw(in: &context, size: size)
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()

        controls
      }
    }
    .task { await locate() }
  }

  /// 稜線を見上げている間は動かないので、最初の測位だけ取れれば足りる
  private func locate() async {
    guard coordinate == nil else { return }
    do {
      for try await update in CLLocationUpdate.liveUpdates() {
        guard let location = update.location else { continue }
        coordinate = location.coordinate
        track = SolarCalculator.dayTrack(
          latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
          // 現在地で使う画面なので、端末のタイムゾーンがそのまま現地
          date: Date(), timeZone: .current)
        return
      }
    } catch {}
    locationFailed = true
  }

  // MARK: - 操作

  private var controls: some View {
    VStack(spacing: 10) {
      Text(statusText)
        .font(.subheadline)
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)

      HStack(spacing: 12) {
        Button {
          calibrating.toggle()
        } label: {
          Label(calibrating ? String(localized: "補正中") : String(localized: "太陽で補正"), systemImage: "sun.max")
            .font(.subheadline)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(calibrating ? Color.yellow : Color.white.opacity(0.2), in: Capsule())
            .foregroundStyle(calibrating ? .black : .white)
        }

        Spacer()
      }
    }
    .padding()
    .background(.black.opacity(0.55))
  }

  /// 時刻は軌道上にプロットするので、ここでは繰り返さない。
  /// 度数だけ出すのは、地点に残したいときに編集パネルのスライダーへ手で写せるようにするため
  private var statusText: String {
    if locationFailed { return String(localized: "現在地を取得できませんでした") }
    guard coordinate != nil else { return String(localized: "現在地を取得しています…") }
    if calibrating {
      return String(localized: "画面の中の太陽をタップしてください（コンパスの誤差を吸収します）")
    }
    guard let marked = markedIndex else {
      return String(localized: "軌道が稜線と交わるところをタップしてください")
    }
    let degrees = Int(max(0, track[marked].elevation).rounded())
    return isSunriseSide(marked)
      ? String(localized: "稜線 \(degrees)° ・ 日の出側")
      : String(localized: "稜線 \(degrees)° ・ 日の入り側")
  }

  private func handleTap(azimuth: Double, elevation: Double) {
    guard let coordinate else { return }
    if calibrating {
      let sun = SolarCalculator.position(
        latitude: coordinate.latitude, longitude: coordinate.longitude, date: Date())
      headingOffset = azimuth - sun.azimuth
      calibrating = false
      return
    }
    // 補正後の座標系へ戻してから軌道と突き合わせる
    let corrected = azimuth - headingOffset
    markedIndex =
      track.indices.min {
        angularDistance(track[$0], corrected, elevation)
          < angularDistance(track[$1], corrected, elevation)
      }
  }

  private func angularDistance(_ point: SunTrackPoint, _ azimuth: Double, _ elevation: Double)
    -> Double
  {
    let dAz = LightGeometry.angularDifference(point.azimuth, azimuth)
    let dEl = point.elevation - elevation
    return dAz * dAz + dEl * dEl
  }

  /// 南中（軌道の最高点）より前なら日の出側
  private func isSunriseSide(_ index: Int) -> Bool {
    guard let peak = track.indices.max(by: { track[$0].elevation < track[$1].elevation }) else {
      return true
    }
    return index < peak
  }

  /// 表示する時刻は `SolarCalculator.sunTimes` から取る。タップした軌道点の時刻をそのまま
  /// 出すと、同じ稜線の日の入りをこの画面と地点詳細で別の値で呼ぶことになる
  private func hiddenTimeText(for index: Int, at coordinate: CLLocationCoordinate2D) -> String? {
    let point = track[index]
    let ridge = max(0, point.elevation)
    let sunrise = isSunriseSide(index)
    let times = SolarCalculator.sunTimes(
      latitude: coordinate.latitude, longitude: coordinate.longitude, date: point.time,
      timeZone: .current, sunriseRidge: sunrise ? ridge : 0, sunsetRidge: sunrise ? 0 : ridge)
    guard let time = sunrise ? times.sunrise : times.sunset else { return nil }
    return time.formatted(date: .omitted, time: .shortened)
  }

  // MARK: - 描画

  private func draw(in context: inout GraphicsContext, size: CGSize) {
    guard let camera = relay.camera, !track.isEmpty else { return }

    /// 方位・仰角を画面座標へ落とす。太陽は実質無限遠なので、カメラ位置から 1km 先に置いて投影する
    func project(_ point: SunTrackPoint) -> CGPoint? {
      let direction = SunLightTransform.worldDirection(
        azimuth: point.azimuth + headingOffset, elevation: point.elevation)
      // カメラの後方（ローカル -Z が前方）にある点は projectPoint が意味のある値を返さない
      let forward = -SIMD3<Float>(
        camera.transform.columns.2.x, camera.transform.columns.2.y, camera.transform.columns.2.z)
      guard simd_dot(direction, forward) > 0 else { return nil }

      let origin = SIMD3<Float>(
        camera.transform.columns.3.x, camera.transform.columns.3.y, camera.transform.columns.3.z)
      let screen = camera.projectPoint(
        origin + direction * 1000, orientation: relay.orientation, viewportSize: size)
      return screen.x.isFinite && screen.y.isFinite ? screen : nil
    }

    // 軌道の線（カメラの後ろへ回った区間は途切れさせる）
    var path = Path()
    var pendingMove = true
    for point in track {
      guard let screen = project(point) else {
        pendingMove = true
        continue
      }
      if pendingMove {
        path.move(to: screen)
        pendingMove = false
      } else {
        path.addLine(to: screen)
      }
    }
    context.stroke(path, with: .color(.orange.opacity(0.9)), lineWidth: 3)

    // 毎正時の目盛り
    let calendar = Calendar.current
    for point in track where calendar.component(.minute, from: point.time) == 0 {
      guard let screen = project(point) else { continue }
      context.fill(
        Path(ellipseIn: CGRect(x: screen.x - 3, y: screen.y - 3, width: 6, height: 6)),
        with: .color(.white))
      context.draw(
        Text(point.time.formatted(.dateTime.hour().minute()))
          .font(.caption2).foregroundStyle(.white),
        at: CGPoint(x: screen.x, y: screen.y - 14))
    }

    // 交点
    if let index = markedIndex, let screen = project(track[index]) {
      context.stroke(
        Path(ellipseIn: CGRect(x: screen.x - 12, y: screen.y - 12, width: 24, height: 24)),
        with: .color(.orange), lineWidth: 3)
      if let coordinate, let text = hiddenTimeText(for: index, at: coordinate) {
        context.draw(
          Text(text).font(.headline).bold().foregroundStyle(.orange),
          at: CGPoint(x: screen.x, y: screen.y + 28))
      }
    }
  }
}

// MARK: - AR

/// ARSession のカメラを SwiftUI 側へ流すだけの中継。ARFrame は保持しない（保持すると
/// セッションがフレームを再利用できなくなり、キャプチャが止まる）
@Observable
final class ARFrameRelay: NSObject, ARSessionDelegate {
  var camera: ARCamera?
  var orientation: UIInterfaceOrientation = .portrait

  func session(_ session: ARSession, didUpdate frame: ARFrame) {
    camera = frame.camera
  }
}

/// カメラ映像＋姿勢だけを担う ARView。**`.gravityAndHeading` で真北基準に揃える**ので、
/// ワールド座標は `SunLightTransform` と同じ X+=東 / Y+=上 / Z+=南 になる
private struct ARSkyView: UIViewRepresentable {
  let relay: ARFrameRelay
  let onTap: (_ azimuth: Double, _ elevation: Double) -> Void

  func makeUIView(context: Context) -> ARView {
    let view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    let configuration = ARWorldTrackingConfiguration()
    configuration.worldAlignment = .gravityAndHeading
    view.session.delegate = relay
    view.session.run(configuration)

    context.coordinator.view = view
    view.addGestureRecognizer(
      UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap)))
    return view
  }

  func updateUIView(_ uiView: ARView, context: Context) {
    context.coordinator.onTap = onTap
    if let orientation = uiView.window?.windowScene?.interfaceOrientation {
      relay.orientation = orientation
    }
  }

  static func dismantleUIView(_ uiView: ARView, coordinator: Coordinator) {
    uiView.session.pause()
  }

  func makeCoordinator() -> Coordinator { Coordinator(onTap: onTap) }

  final class Coordinator: NSObject {
    weak var view: ARView?
    var onTap: (_ azimuth: Double, _ elevation: Double) -> Void

    init(onTap: @escaping (_ azimuth: Double, _ elevation: Double) -> Void) {
      self.onTap = onTap
    }

    @objc func handleTap(_ gesture: UITapGestureRecognizer) {
      guard let view, let ray = view.ray(through: gesture.location(in: view)) else { return }
      let sky = SunLightTransform.azimuthElevation(from: ray.direction)
      onTap(sky.azimuth, sky.elevation)
    }
  }
}
