import CoreLocation
import MapKit
import SwiftData
import SwiftUI

/// 選択した時刻の太陽条件下で、列車にどう光が当たるかを3Dで確認する画面。
/// まず地図上で列車の進行方向を指定し、「シミュレート」を押すと3D画面に進む2段階構成。
/// 3D画面内でも時刻を変更しながら光の当たり方を確認できる。
///
/// ここで指定した進行方向は **地点には自動保存しない**。「上りだったらどう光るか」を試す操作で
/// 現地で実測した登録値が壊れないよう、保存は3D画面の明示ボタン（「この向きを地点に保存」）に分離してある。
struct TrainLight3DSimulatorView: View {
  let spot: ShootingSpot
  let condition: SunCondition

  @State private var simulatedSubjectAzimuth: Double
  @State private var selectedHour: Double
  @State private var isSimulating: Bool
  /// 3D で見ている向き＝カメラ向き。ここでも登録値には自動保存せず、明示ボタンに分ける
  @State private var viewAzimuth: Double
  @State private var viewPitch: Double = 24
  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss

  init(spot: ShootingSpot, condition: SunCondition) {
    self.spot = spot
    self.condition = condition
    _simulatedSubjectAzimuth = State(initialValue: spot.subjectAzimuth)
    _viewAzimuth = State(initialValue: spot.cameraAzimuth)
    // 軸の概念が無いジャンル（風景）には指定する方位が無いので、Step 1 を飛ばして 3D へ直行する。
    // `subjectAxisLabel == nil` は「その UI 自体を出さない」契約なので、
    // 既定のラベルで代用して意味のない方位スライダーを見せない
    _isSimulating = State(initialValue: spot.genre.subjectAxisLabel == nil)
    let cal = Calendar.current
    let h = cal.component(.hour, from: condition.time)
    let m = cal.component(.minute, from: condition.time)
    _selectedHour = State(initialValue: Double(h) + Double(m) / 60.0)
  }

  private var spotCoord: CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)
  }

  /// selectedHour スライダーで動かした「その日のうちの時刻」を反映した日時
  private var currentDate: Date {
    let cal = Calendar.current
    var comps = cal.dateComponents([.year, .month, .day], from: condition.time)
    let totalMinutes = Int((selectedHour * 60).rounded())
    comps.hour = totalMinutes / 60
    comps.minute = totalMinutes % 60
    comps.second = 0
    return cal.date(from: comps) ?? condition.time
  }

  /// 時刻スライダーの現在値に基づいて再計算した太陽・雲の状況
  private var currentCondition: SunCondition {
    SunConditionCalculator.condition(
      latitude: spot.latitude, longitude: spot.longitude, date: currentDate,
      forecast: SunConditionCalculator.interpolatedForecast(in: spot.forecasts, at: currentDate)
    )
  }

  private var timeString: String {
    let h = Int(selectedHour)
    let m = Int((selectedHour - Double(h)) * 60)
    return String(format: "%02d:%02d", h, m)
  }

  /// 3D で見ている向きを基準にした、現在時刻の光の入射区分。
  /// 視点を回すと順光・逆光の文言もそれに追従する
  private var illumination: LightGeometry.Illumination {
    LightGeometry.illumination(
      cameraAzimuth: viewAzimuth,
      sunAzimuth: currentCondition.sunAzimuth,
      sunElevation: currentCondition.sunElevation)
  }

  /// シミュレーション中の向きが、地点に登録された向きと違うか
  private var hasUnsavedDirection: Bool {
    LightGeometry.angularDifference(simulatedSubjectAzimuth, spot.subjectAzimuth) >= 0.5
  }

  /// 3D で回した視点が、地点に登録されたカメラ向きと違うか
  private var hasUnsavedCameraAzimuth: Bool {
    LightGeometry.angularDifference(viewAzimuth, spot.cameraAzimuth) >= 0.5
  }

  var body: some View {
    NavigationStack {
      Group {
        if isSimulating {
          simulationScreen
        } else {
          directionPickerScreen
        }
      }
      .navigationTitle(currentCondition.time.formatted(date: .omitted, time: .shortened))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("閉じる") { dismiss() }
        }
      }
    }
  }

  // MARK: - Step 1: 進行方向の指定

  private var directionPickerScreen: some View {
    VStack(spacing: 16) {
      HStack {
        // この画面に来るのは軸を持つジャンルだけ（nil のジャンルは Step 1 を飛ばす）
        if let axisLabel = spot.genre.subjectAxisLabel {
          Label(axisLabel, systemImage: spot.genre.subjectAxisIcon)
            .font(.subheadline)
        }
        Spacer()
        Text(String(format: "%.0f°", simulatedSubjectAzimuth))
          .font(.system(.subheadline, design: .monospaced))
          .foregroundStyle(.secondary)
      }
      .padding(.horizontal)
      .padding(.top)

      directionMap
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal)

      Slider(value: $simulatedSubjectAzimuth, in: 0...359, step: 1)
        .tint(spot.genre.axisColor)
        .padding(.horizontal)

      Button {
        isSimulating = true
      } label: {
        Label("この向きでシミュレート", systemImage: "cube.transparent")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .tint(spot.genre.axisColor)
      .padding(.horizontal)
      .padding(.bottom)
    }
  }

  // MARK: - Step 2: 光線シミュレーション（3D）

  private var simulationScreen: some View {
    VStack(spacing: 0) {
      Train3DScene(
        genre: spot.genre,
        subjectAzimuth: simulatedSubjectAzimuth,
        sunAzimuth: currentCondition.sunAzimuth,
        sunElevation: currentCondition.sunElevation,
        cloudCover: currentCondition.cloudCover,
        viewAzimuth: $viewAzimuth,
        viewPitch: $viewPitch
      )
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        SkyPalette.backgroundGradient(
          for: currentCondition.sunElevation, cloudCover: currentCondition.cloudCover)
      )
      .overlay(alignment: .topLeading) {
        CameraHeadingBadge(azimuth: viewAzimuth)
          .padding(10)
      }

      VStack(spacing: 10) {
        HStack(spacing: 14) {
          // 軸を持たないジャンルは Step 1 自体が無いので、戻り先も出さない
          if spot.genre.subjectAxisLabel != nil {
            Button {
              isSimulating = false
            } label: {
              Label("向きを変更", systemImage: "chevron.left")
            }
          }

          Spacer()

          // 登録値と違う向きで試している間だけ、明示的な保存手段を出す
          if hasUnsavedDirection {
            Button {
              spot.subjectAzimuth = simulatedSubjectAzimuth
              try? modelContext.save()
            } label: {
              Label("進行方向を保存", systemImage: "square.and.arrow.down")
            }
          }

          if hasUnsavedCameraAzimuth {
            Button {
              spot.cameraAzimuth = LightGeometry.normalizedAzimuth(viewAzimuth)
              try? modelContext.save()
            } label: {
              Label("カメラ向きを保存", systemImage: "camera.badge.ellipsis")
            }
          }
        }
        .font(.caption)

        HStack {
          // カメラから見て光がどちら側から来ているかを言葉でも示す（3D はカメラを自由に
          // 回せるぶん、見えている陰影だけでは方角を取り違えやすい）。
          // 影が出ない曇天では 3D にも影が描かれないので、その理由を言葉の側で補う
          Label(
            LightGeometry.description(
              illumination: illumination, cloudCover: currentCondition.cloudCover,
              visibilityMeters: currentCondition.visibilityMeters),
            systemImage: currentCondition.isBelowHorizon ? "moon.stars" : "sun.max.fill"
          )
          .font(.caption.bold())
          .foregroundStyle(currentCondition.isBelowHorizon ? .indigo : .orange)
          Spacer()
          Text(timeString)
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(.orange)
        }
        Slider(value: $selectedHour, in: 0.0...23.75, step: 0.25)
          .tint(.orange)

        SimulatorCanvas(
          genre: spot.genre,
          subjectAzimuth: simulatedSubjectAzimuth,
          // 3D で見ている向きをそのまま渡し、俯瞰図のカメラを視点に追従させる
          cameraAzimuth: viewAzimuth,
          sunAzimuth: currentCondition.sunAzimuth,
          sunElevation: currentCondition.sunElevation,
          cloudCover: currentCondition.cloudCover,
          style: .compact
        )
        .frame(height: 90)
      }
      .padding()
      .background(.regularMaterial)
    }
  }

  // MARK: - Direction Map

  /// 進行方向を指定する地図。地図自体は地点を中心に固定表示し、方向操作は画面座標ベースの
  /// Canvas オーバーレイで行う（MapKit の地理座標変換を介さないことで、ドラッグへの追従を即時にする）。
  private var directionMap: some View {
    ZStack {
      Map(
        initialPosition: .region(
          MKCoordinateRegion(center: spotCoord, latitudinalMeters: 400, longitudinalMeters: 400))
      ) {
        Annotation("", coordinate: spotCoord) {
          Circle().fill(Color.orange).frame(width: 14, height: 14).shadow(radius: 2)
        }
      }
      .mapStyle(.standard(elevation: .realistic))
      .mapControls {}
      .allowsHitTesting(false)

      GeometryReader { geo in
        let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
        let radius = min(geo.size.width, geo.size.height) * 0.32

        Canvas { ctx, _ in
          let angle = (simulatedSubjectAzimuth - 90) * .pi / 180
          let handlePoint = CGPoint(
            x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))

          var line = Path()
          line.move(to: center)
          line.addLine(to: handlePoint)
          ctx.stroke(
            line, with: .color(spot.genre.axisColor),
            style: StrokeStyle(lineWidth: 4, lineCap: .round))

          drawHandle(ctx: ctx, at: handlePoint, angle: angle, color: spot.genre.axisColor)
        }
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              let dx = value.location.x - center.x
              let dy = value.location.y - center.y
              let degrees = atan2(dy, dx) * 180 / .pi + 90
              simulatedSubjectAzimuth = (degrees + 360).truncatingRemainder(dividingBy: 360)
            }
        )
      }
    }
  }

  /// 進行方向ハンドル。円形ベース + 向きを示すキャレット（山形）で表現する。
  private func drawHandle(ctx: GraphicsContext, at point: CGPoint, angle: Double, color: Color) {
    let circleRect = CGRect(x: point.x - 14, y: point.y - 14, width: 28, height: 28)
    ctx.fill(Path(ellipseIn: circleRect), with: .color(color))
    ctx.stroke(Path(ellipseIn: circleRect), with: .color(.white), lineWidth: 2)

    let tip = CGPoint(x: point.x + 7 * cos(angle), y: point.y + 7 * sin(angle))
    let left = CGPoint(
      x: point.x + 7 * cos(angle + .pi * 0.75), y: point.y + 7 * sin(angle + .pi * 0.75))
    let right = CGPoint(
      x: point.x + 7 * cos(angle - .pi * 0.75), y: point.y + 7 * sin(angle - .pi * 0.75))
    var caret = Path()
    caret.move(to: left)
    caret.addLine(to: tip)
    caret.addLine(to: right)
    ctx.stroke(
      caret, with: .color(.white),
      style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
  }
}
