import SwiftData
import SwiftUI

@main
struct SunPosWeatherApp: App {
  var sharedModelContainer: ModelContainer = {
    let schema = Schema([ShootingSpot.self, HourlyForecast.self])
    let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
    do {
      return try ModelContainer(for: schema, configurations: [config])
    } catch {
      // スキーマ不一致などで失敗した場合は既存ストアを削除して再作成
      let storeDir = URL.applicationSupportDirectory
      for filename in ["default.store", "default.store-wal", "default.store-shm"] {
        try? FileManager.default.removeItem(at: storeDir.appending(path: filename))
      }
      do {
        return try ModelContainer(for: schema, configurations: [config])
      } catch {
        fatalError("Could not create ModelContainer even after store reset: \(error)")
      }
    }
  }()

  var body: some Scene {
    WindowGroup {
      ContentView()
        // 日付・時刻の表示様式をアプリ全体で yyyy/MM/dd に揃える（UI は日本語前提）
        .environment(\.locale, Locale(identifier: "ja_JP"))
    }
    .modelContainer(sharedModelContainer)
  }
}
