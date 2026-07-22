import SwiftData
import SwiftUI

struct SpotDirectionEditPanel: View {
  let spot: ShootingSpot
  @Binding var subjectAzimuth: Double
  @Binding var cameraAzimuth: Double

  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss

  @State private var showDeleteConfirm = false
  @State private var genre: SpotGenre
  @State private var name: String

  init(spot: ShootingSpot, subjectAzimuth: Binding<Double>, cameraAzimuth: Binding<Double>) {
    self.spot = spot
    self._subjectAzimuth = subjectAzimuth
    self._cameraAzimuth = cameraAzimuth
    self._genre = State(initialValue: spot.genre)
    self._name = State(initialValue: spot.name)
  }

  private var trimmedName: String {
    name.trimmingCharacters(in: .whitespaces)
  }

  private var hasChanges: Bool {
    subjectAzimuth != spot.subjectAzimuth || cameraAzimuth != spot.cameraAzimuth
      || genre != spot.genre || (!trimmedName.isEmpty && trimmedName != spot.name)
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
          azimuth: $cameraAzimuth
        )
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
  }

  private func directionRow(
    label: String, systemImage: String, color: Color, azimuth: Binding<Double>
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
          Text(compassLabel(azimuth.wrappedValue))
            .font(.system(.subheadline, design: .monospaced))
            .foregroundStyle(color)
          Text(String(format: "%.0f°", azimuth.wrappedValue))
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
    if !trimmedName.isEmpty {
      spot.name = trimmedName
    }
    try? modelContext.save()
    dismiss()
  }
}
