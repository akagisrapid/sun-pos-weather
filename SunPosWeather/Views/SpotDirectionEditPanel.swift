import SwiftData
import SwiftUI

struct SpotDirectionEditPanel: View {
  let spot: ShootingSpot
  @Binding var subjectAzimuth: Double
  /// nil は未設定。スライダーを触った時点で値が入る（触るまでは「未設定」と表示する）
  @Binding var cameraAzimuth: Double?

  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss

  /// 現地で構えた向きをそのまま取り込むためのコンパス。パネルを開いている間だけ回す
  @State private var compass = CompassHeading()
  @State private var showDeleteConfirm = false
  @State private var genre: SpotGenre
  @State private var name: String
  @State private var sunriseRidge: Double
  @State private var sunsetRidge: Double

  init(spot: ShootingSpot, subjectAzimuth: Binding<Double>, cameraAzimuth: Binding<Double?>) {
    self.spot = spot
    self._subjectAzimuth = subjectAzimuth
    self._cameraAzimuth = cameraAzimuth
    self._genre = State(initialValue: spot.genre)
    self._name = State(initialValue: spot.name)
    self._sunriseRidge = State(initialValue: spot.sunriseRidgeElevation)
    self._sunsetRidge = State(initialValue: spot.sunsetRidgeElevation)
  }

  private var trimmedName: String {
    name.trimmingCharacters(in: .whitespaces)
  }

  private var hasChanges: Bool {
    subjectAzimuth != spot.subjectAzimuth || cameraAzimuth != spot.cameraAzimuth
      || genre != spot.genre || (!trimmedName.isEmpty && trimmedName != spot.name)
      || sunriseRidge != spot.sunriseRidgeElevation || sunsetRidge != spot.sunsetRidgeElevation
  }

  var body: some View {
    VStack(spacing: 0) {
      // Header
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          TextField("地点名", text: $name)
            .font(.headline)
            .submitLabel(.done)
          Text(String(format: "%.5f, %.5f", spot.latitude, spot.longitude))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Spacer()
        NavigationLink {
          SpotDetailView(spot: spot)
        } label: {
          Label("詳細", systemImage: "list.bullet.clipboard")
            .font(.subheadline)
        }
        .padding(.trailing, 4)

        NavigationLink {
          InteractiveSimulatorView(spot: spot)
        } label: {
          Label("シミュレーター", systemImage: "sun.and.horizon")
            .font(.subheadline)
            .labelStyle(.iconOnly)
            .padding(8)
            .background(.thinMaterial, in: Circle())
        }

        Button(role: .destructive) {
          showDeleteConfirm = true
        } label: {
          Image(systemName: "trash")
            .font(.system(size: 15))
            .padding(8)
            .background(.thinMaterial, in: Circle())
        }
      }
      .padding(.horizontal)
      .padding(.top, 16)
      .padding(.bottom, 12)
      .confirmationDialog(
        "「\(spot.name)」を削除しますか？", isPresented: $showDeleteConfirm, titleVisibility: .visible
      ) {
        Button("削除", role: .destructive) {
          modelContext.delete(spot)
          dismiss()
        }
      }

      Divider()

      Picker("ジャンル", selection: $genre) {
        ForEach(SpotGenre.allCases) { g in
          Label(g.label, systemImage: g.icon).tag(g)
        }
      }
      .pickerStyle(.segmented)
      .padding(.horizontal)
      .padding(.vertical, 12)

      Divider()

      // Sliders
      VStack(spacing: 0) {
        if let axisLabel = genre.subjectAxisLabel {
          directionRow(
            label: axisLabel,
            systemImage: genre.subjectAxisIcon,
            color: genre.axisColor,
            azimuth: $subjectAzimuth
          )
          Divider().padding(.leading, 52)
        }
        directionRow(
          label: "カメラ向き",
          systemImage: "camera",
          color: .teal,
          // スライダーは値を必要とするので 0 から始めるが、触るまでは「未設定」と表示する。
          // 触った時点で設定済みになる（0° を掴まされたのか決めた 0° なのかを区別する）
          azimuth: Binding(get: { cameraAzimuth ?? 0 }, set: { cameraAzimuth = $0 }),
          isUnset: cameraAzimuth == nil
        )
        Divider().padding(.leading, 52)
        ridgeRow(label: "日の出側の稜線", systemImage: "sunrise", elevation: $sunriseRidge)
        Divider().padding(.leading, 52)
        ridgeRow(label: "日の入り側の稜線", systemImage: "sunset", elevation: $sunsetRidge)
      }

      Divider()

      // Legend + Save
      HStack(spacing: 16) {
        if let axisLabel = genre.subjectAxisLabel {
          legendItem(color: genre.axisColor, label: axisLabel)
        }
        legendItem(color: .teal, label: "カメラ")
        Spacer()
        if hasChanges {
          Button {
            saveAndDismiss()
          } label: {
            Text("保存")
              .fontWeight(.semibold)
              .padding(.horizontal, 20)
              .padding(.vertical, 8)
              .background(Color.orange, in: Capsule())
              .foregroundStyle(.white)
          }
          .transition(.scale.combined(with: .opacity))
        }
      }
      .animation(.spring(duration: 0.2), value: hasChanges)
      .padding(.horizontal)
      .padding(.vertical, 12)
    }
    .onAppear { compass.start() }
    .onDisappear { compass.stop() }
  }

  private func directionRow(
    label: String, systemImage: String, color: Color, azimuth: Binding<Double>,
    isUnset: Bool = false
  ) -> some View {
    HStack(spacing: 12) {
      Image(systemName: systemImage)
        .font(.system(size: 15))
        .foregroundStyle(color)
        .frame(width: 28)

      VStack(alignment: .leading, spacing: 4) {
        HStack {
          Text(label)
            .font(.subheadline)
          Spacer()
          // 現地では度数を当てるより、その方向へ端末を向ける方が速くて正確。
          // 真方位が取れているときだけ出す（磁気方位で代用すると偏角のぶん時刻がずれる）
          if let heading = compass.trueHeading {
            Button {
              azimuth.wrappedValue = heading
            } label: {
              Image(systemName: "location.north.line.fill")
                .font(.system(size: 13))
                .foregroundStyle(color)
                .padding(6)
                .background(color.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(label)をいま端末が向いている方向にする")
          }
          Text(isUnset ? "未設定" : compassLabel(azimuth.wrappedValue))
            .font(.system(.subheadline, design: .monospaced))
            .foregroundStyle(isUnset ? .secondary : color)
          Text(isUnset ? "—" : String(format: "%.0f°", azimuth.wrappedValue))
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(.secondary)
            .frame(width: 36, alignment: .trailing)
        }
        Slider(value: azimuth, in: 0...359, step: 1)
          .tint(color)
      }
    }
    .padding(.horizontal)
    .padding(.vertical, 10)
  }

  /// 稜線の仰角。0 は「遮蔽なし」＝ 従来どおりの幾何学的地平線
  private func ridgeRow(label: String, systemImage: String, elevation: Binding<Double>) -> some View
  {
    HStack(spacing: 12) {
      Image(systemName: systemImage)
        .font(.system(size: 15))
        .foregroundStyle(.orange)
        .frame(width: 28)

      VStack(alignment: .leading, spacing: 4) {
        HStack {
          Text(label)
            .font(.subheadline)
          Spacer()
          Text(
            elevation.wrappedValue > 0 ? String(format: "%.0f°", elevation.wrappedValue) : "遮蔽なし"
          )
          .font(.system(.subheadline, design: .monospaced))
          .foregroundStyle(elevation.wrappedValue > 0 ? .orange : .secondary)
        }
        Slider(value: elevation, in: 0...30, step: 1)
          .tint(.orange)
      }
    }
    .padding(.horizontal)
    .padding(.vertical, 10)
  }

  private func legendItem(color: Color, label: String) -> some View {
    HStack(spacing: 4) {
      RoundedRectangle(cornerRadius: 2)
        .fill(color)
        .frame(width: 16, height: 3)
      Text(label)
        .font(.caption)
        .foregroundStyle(.secondary)
    }
  }

  private func compassLabel(_ degrees: Double) -> String {
    let dirs = [
      "N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
      "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW",
    ]
    return dirs[Int((degrees + 11.25) / 22.5) % 16]
  }

  private func saveAndDismiss() {
    spot.subjectAzimuth = subjectAzimuth
    spot.cameraAzimuth = cameraAzimuth
    spot.genre = genre
    spot.sunriseRidgeElevation = sunriseRidge
    spot.sunsetRidgeElevation = sunsetRidge
    if !trimmedName.isEmpty {
      spot.name = trimmedName
    }
    try? modelContext.save()
    dismiss()
  }
}
