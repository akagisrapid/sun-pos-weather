import SwiftData
import SwiftUI

struct SpotDirectionEditPanel: View {
  let spot: ShootingSpot
  @Binding var subjectAzimuth: Double
  /// nil は未設定。スライダーを触った時点で値が入る（触るまでは「未設定」と表示する）
  @Binding var cameraAzimuth: Double?

  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss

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
          label: String(localized: "カメラ向き"),
          systemImage: "camera",
          color: .teal,
          // スライダーは値を必要とするので 0 から始めるが、触るまでは「未設定」と表示する。
          // 触った時点で設定済みになる（0° を掴まされたのか決めた 0° なのかを区別する）
          azimuth: Binding(get: { cameraAzimuth ?? 0 }, set: { cameraAzimuth = $0 }),
          isUnset: cameraAzimuth == nil
        )
        Divider().padding(.leading, 52)
        ridgeEstimateRow
        Divider().padding(.leading, 52)
        ridgeRow(label: String(localized: "日の出側の稜線"), systemImage: "sunrise", elevation: $sunriseRidge)
        Divider().padding(.leading, 52)
        ridgeRow(label: String(localized: "日の入り側の稜線"), systemImage: "sunset", elevation: $sunsetRidge)
      }

      Divider()

      // Legend + Save
      HStack(spacing: 16) {
        if let axisLabel = genre.subjectAxisLabel {
          legendItem(color: genre.axisColor, label: axisLabel)
        }
        legendItem(color: .teal, label: String(localized: "カメラ"))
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
          Text(isUnset ? String(localized: "未設定") : compassLabel(azimuth.wrappedValue))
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

  private var ridgeEstimateRow: some View {
    HStack(spacing: 12) {
      Image(systemName: "mountain.2")
        .font(.system(size: 15))
        .foregroundStyle(.orange)
        .frame(width: 28)

      RidgeEstimateButton(latitude: spot.latitude, longitude: spot.longitude) { estimate in
        sunriseRidge = clampedToSliderRange(estimate.sunriseRidgeElevation)
        sunsetRidge = clampedToSliderRange(estimate.sunsetRidgeElevation)
      }
    }
    .padding(.horizontal)
    .padding(.vertical, 10)
  }

  /// スライダーの刻み（0...30、1°刻み）に合わせて丸める
  private func clampedToSliderRange(_ value: Double) -> Double {
    min(30, max(0, value.rounded()))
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
            elevation.wrappedValue > 0 ? String(format: "%.0f°", elevation.wrappedValue) : String(localized: "遮蔽なし")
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
