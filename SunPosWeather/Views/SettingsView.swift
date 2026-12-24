import SwiftUI

struct SettingsView: View {
  @Environment(\.dismiss) private var dismiss
  @AppStorage(ForecastSource.storageKey) private var forecastSource = ForecastSource.weatherKit

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("予報の提供元", selection: $forecastSource) {
            ForEach(ForecastSource.allCases) { source in
              Text(source.label).tag(source)
            }
          }
          .pickerStyle(.inline)
          .labelsHidden()
        } header: {
          Text("予報の提供元")
        } footer: {
          switch forecastSource {
          case .weatherKit:
            Text("地点ごとの1時間ごとの予報です。雲量が影の濃さと空の色に反映されます。")
          case .jma:
            Text("気象庁が区域ごとに発表した天気と降水確率を転載します。日本国内の地点だけで使えます。雲量は発表されていないため、影の濃さと空の色には天気を反映しません。")
          }
        }
      }
      .navigationTitle("設定")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("完了") { dismiss() }
        }
      }
    }
  }
}

#Preview {
  SettingsView()
}
