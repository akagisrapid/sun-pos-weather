import SwiftData
import SwiftUI

struct ContentView: View {
  var body: some View {
    TabView {
      Tab("地図", systemImage: "map") {
        SpotMapView()
      }
      // 一覧が「同一日時での地点比較」を兼ねる。かつて比較タブを別に持っていたが、
      // 行の中身が一覧とほぼ同じで、違いは日時を指定できることだけだった
      Tab("撮影地点", systemImage: "list.bullet") {
        SpotListView()
      }
    }
  }
}

#Preview {
  ContentView()
    .modelContainer(for: [ShootingSpot.self, HourlyForecast.self], inMemory: true)
}
