import CoreLocation
import SwiftData
import SwiftUI

struct SpotRegistrationView: View {
  let coordinate: CLLocationCoordinate2D

  @Environment(\.modelContext) private var modelContext
  @Environment(\.dismiss) private var dismiss

  @State private var name = ""
  @State private var trainAzimuth: Double = 0
  @State private var cameraAzimuth: Double = 0

  var body: some View {
    NavigationStack {
      Form {
        Section("地点情報") {
          TextField("地点名（例: ○○踏切）", text: $name)
          LabeledContent("座標") {
            Text(String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude))
              .foregroundStyle(.secondary)
          }
        }

        Section {
          AzimuthPicker(label: "列車進行方向", azimuth: $trainAzimuth)
        } header: {
          Text("列車進行方向")
        } footer: {
          Text("列車が走ってくる方向（北=0°, 東=90°）")
        }

        Section {
          AzimuthPicker(label: "カメラ向き", azimuth: $cameraAzimuth)
        } header: {
          Text("カメラ向き")
        } footer: {
          Text("カメラを向ける方向（線路に向かって撮る方向）")
        }
      }
      .navigationTitle("撮影地点を追加")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("キャンセル") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("保存") { save() }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
      }
    }
  }

  private func save() {
    let spot = ShootingSpot(
      name: name.trimmingCharacters(in: .whitespaces),
      latitude: coordinate.latitude,
      longitude: coordinate.longitude,
      trainAzimuth: trainAzimuth,
      cameraAzimuth: cameraAzimuth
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
