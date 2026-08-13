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
      // 地点の登録を挟まない。現在地とその日の軌道だけで「太陽が稜線に隠れる時刻」は
      // 出せるので、いま立っている場所でカメラを向ければ完結する
      Tab("稜線", systemImage: "mountain.2") {
        RidgeCaptureView()
      }
    }
  }
}

#Preview {
  ContentView()
    .modelContainer(for: [ShootingSpot.self, HourlyForecast.self], inMemory: true)
}
