import SwiftData
import SwiftUI

/// 地点の一覧。行をタップすると地図タブでその地点を開く（`onSelect`）。
/// 光と天気は地図のカードと詳細画面で見るので、ここでは出さない
struct SpotListView: View {
  let onSelect: (ShootingSpot) -> Void

  @Environment(\.modelContext) private var modelContext
  @Query(sort: \ShootingSpot.createdAt, order: .reverse) private var spots: [ShootingSpot]

  var body: some View {
    NavigationStack {
      List {
        ForEach(spots) { spot in
          Button {
            onSelect(spot)
          } label: {
            SpotRow(spot: spot)
          }
          .tint(.primary)
        }
        .onDelete(perform: deleteSpots)
      }
      .navigationTitle("撮影地点")
      .toolbar {
        ToolbarItem(placement: .navigationBarLeading) {
          NavigationLink {
            ForecastSettingsView()
          } label: {
            Label("駅の天気予報", systemImage: "barometer")
          }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
          EditButton()
        }
      }
      .overlay {
        if spots.isEmpty {
          ContentUnavailableView(
            "撮影地点がありません", systemImage: "mappin.slash",
            description: Text("地図タブから地点を登録してください"))
        }
      }
    }
  }

  private func deleteSpots(at offsets: IndexSet) {
    for index in offsets {
      modelContext.delete(spots[index])
    }
  }
}

private struct SpotRow: View {
  let spot: ShootingSpot

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: spot.genre.icon)
        .font(.system(size: 16))
        .foregroundStyle(.secondary)
        .frame(width: 20)

      VStack(alignment: .leading, spacing: 4) {
        Text(spot.name)
          .font(.headline)
        Text(String(format: "%.4f, %.4f", spot.latitude, spot.longitude))
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      Spacer()

      Image(systemName: "map")
        .foregroundStyle(.secondary)
    }
    .padding(.vertical, 2)
  }
}

#Preview {
  SpotListView(onSelect: { _ in })
    .modelContainer(for: [ShootingSpot.self, HourlyForecast.self], inMemory: true)
}
