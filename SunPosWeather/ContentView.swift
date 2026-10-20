import SwiftData
import SwiftUI

struct ContentView: View {
  enum AppTab { case map, spots, ridge }

  @State private var selectedTab = AppTab.map
  /// 一覧でタップした地点。地図がこれを受け取って開き、nil に戻す
  @State private var spotToShow: ShootingSpot?

  var body: some View {
    TabView(selection: $selectedTab) {
      Tab("地図", systemImage: "map", value: .map) {
        SpotMapView(spotToShow: $spotToShow)
      }
      Tab("撮影地点", systemImage: "list.bullet", value: .spots) {
        SpotListView { spot in
          spotToShow = spot
          selectedTab = .map
        }
      }
      // 地点の登録を挟まない。現在地とその日の軌道だけで「太陽が稜線に隠れる時刻」は
      // 出せるので、いま立っている場所でカメラを向ければ完結する
      Tab("稜線", systemImage: "mountain.2", value: .ridge) {
        RidgeCaptureView()
      }
    }
  }
}

#Preview {
  ContentView()
    .modelContainer(for: [ShootingSpot.self, HourlyForecast.self], inMemory: true)
}
