import CoreLocation
import SwiftData
import SwiftUI

struct SpotRegistrationView: View {
  let coordinate: CLLocationCoordinate2D

  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss

  @State private var name = ""
  @Binding var genre: SpotGenre
  @Binding var subjectAzimuth: Double
  @Binding var cameraAzimuth: Double

  private var canSave: Bool {
    !name.trimmingCharacters(in: .whitespaces).isEmpty
  }

  var body: some View {
    VStack(spacing: 0) {
      // Header
      HStack(spacing: 12) {
        Image(systemName: "mappin.circle.fill")
          .font(.system(size: 22))
          .foregroundStyle(.orange)

        TextField("地点名（例: ○○踏切）", text: $name)
          .font(.headline)
          .submitLabel(.done)

        Spacer()

        Button {
          dismiss()
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(.system(size: 20))
            .foregroundStyle(.secondary)
        }
      }
      .padding(.horizontal)
      .padding(.top, 16)
      .padding(.bottom, 4)

      Text(String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude))
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.bottom, 12)

      Picker("ジャンル", selection: $genre) {
        ForEach(SpotGenre.allCases) { g in
          Label(g.label, systemImage: g.icon).tag(g)
        }
      }
      .pickerStyle(.segmented)
      .padding(.horizontal)
      .padding(.bottom, 12)

      Divider()

      // Direction sliders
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
        Button {
          save()
        } label: {
          Text("保存")
            .fontWeight(.semibold)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(canSave ? Color.orange : Color.gray, in: Capsule())
            .foregroundStyle(.white)
        }
        .disabled(!canSave)
      }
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

  private func save() {
    let spot = ShootingSpot(
      name: name.trimmingCharacters(in: .whitespaces),
      latitude: coordinate.latitude,
      longitude: coordinate.longitude,
      subjectAzimuth: subjectAzimuth,
      cameraAzimuth: cameraAzimuth,
      genre: genre
    )
    modelContext.insert(spot)
    dismiss()
  }
}

struct AzimuthPicker: View {
  let label: String
  @Binding var azimuth: Double

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(compassLabel(for: azimuth))
          .font(.system(.body, design: .monospaced))
          .foregroundStyle(.orange)
        Spacer()
        Text(String(format: "%.0f°", azimuth))
          .foregroundStyle(.secondary)
      }
      Slider(value: $azimuth, in: 0...359, step: 1)
        .tint(.orange)
    }
  }

  private func compassLabel(for degrees: Double) -> String {
    let directions = [
      "N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
      "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW",
    ]
    let index = Int((degrees + 11.25) / 22.5) % 16
    return directions[index]
  }
}
