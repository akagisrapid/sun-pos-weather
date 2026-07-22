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
      Tab("比較", systemImage: "tablecells") {
        ComparisonView()
      }
    }
  }
}

#Preview {
  ContentView()
    .modelContainer(for: [ShootingSpot.self, HourlyForecast.self], inMemory: true)
}
