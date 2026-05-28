import SwiftData
import SwiftUI

struct ContentView: View {
  var body: some View {
    TabView {
      Tab("地図", systemImage: "map") {
        SpotMapView()
      }
      Tab("撮影地点", systemImage: "list.bullet") {
        SpotListView()
      }
    }
  }
}

private struct SpotListView: View {
  @Environment(\.modelContext) private var modelContext
  @Query(sort: \ShootingSpot.createdAt, order: .reverse) private var spots: [ShootingSpot]

  var body: some View {
    NavigationStack {
      List {
        ForEach(spots) { spot in
          NavigationLink(destination: SpotDetailView(spot: spot)) {
            VStack(alignment: .leading, spacing: 4) {
              Text(spot.name)
                .font(.headline)
              Text(String(format: "%.4f, %.4f", spot.latitude, spot.longitude))
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
          }
        }
        .onDelete(perform: deleteSpots)
      }
      .navigationTitle("撮影地点")
      .toolbar {
        EditButton()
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

#Preview {
  ContentView()
    .modelContainer(for: [ShootingSpot.self, HourlyForecast.self], inMemory: true)
}
