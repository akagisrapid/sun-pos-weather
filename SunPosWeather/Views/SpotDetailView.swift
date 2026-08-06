import SwiftData
import SwiftUI

struct SpotDetailView: View {
  let spot: ShootingSpot

  @Environment(\.modelContext) private var modelContext
  @State private var selectedDate = Date()
  @State private var isLoading = false
  @State private var errorMessage: String?
  @State private var selectedCondition: SunCondition?

  private var filteredConditions: [SunCondition] {
    SunConditionCalculator.conditions(for: spot, on: selectedDate)
  }

  private var weeklySummaries: [DailyForecastSummary] {
    WeeklyForecastDigest.summaries(
      from: spot.forecasts, latitude: spot.latitude, longitude: spot.longitude)
  }

  var body: some View {
    List {
      Section {
        LabeledContent("ジャンル") {
          Label(spot.genre.label, systemImage: spot.genre.icon)
        }
        LabeledContent("座標", value: String(format: "%.5f, %.5f", spot.latitude, spot.longitude))
        if let axisLabel = spot.genre.subjectAxisLabel {
          LabeledContent(
            axisLabel,
            value: String(
              format: "%.0f° %@", spot.subjectAzimuth, compassLabel(spot.subjectAzimuth)))
        }
        LabeledContent(
          "カメラ向き",
          value: String(format: "%.0f° %@", spot.cameraAzimuth, compassLabel(spot.cameraAzimuth)))
      } header: {
        Text("地点情報")
      }

      Section {
        DatePicker("日付", selection: $selectedDate, displayedComponents: .date)

        // 日付ピッカーだけだと「どの日が晴れるか」を1日ずつ開いて確かめることになる
        if !weeklySummaries.isEmpty {
          WeeklyForecastStrip(summaries: weeklySummaries, selectedDay: $selectedDate)
            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        }

        Button {
          Task { await fetchWeather() }
        } label: {
          HStack {
            Label("天気データを取得", systemImage: "cloud.sun")
            Spacer()
            if isLoading {
              ProgressView()
            } else {
              ForecastFreshnessLabel(lastFetchedAt: spot.lastFetchedAt)
            }
          }
        }
        .disabled(isLoading)

        if let error = errorMessage {
          Label(error, systemImage: "exclamationmark.triangle")
            .foregroundStyle(.red)
            .font(.caption)
        }
      } header: {
        // かつてスコアを出していた名残の見出し。スコアは廃止済みなので天気だけを名乗る
        Text("天気")
      }

      if !filteredConditions.isEmpty {
        Section {
          ForEach(filteredConditions) { condition in
            ConditionRowView(
              spot: spot, condition: condition, onSimulate: { selectedCondition = condition })
          }
        } header: {
          Text(selectedDate.formatted(date: .long, time: .omitted))
        }
      } else if !spot.forecasts.isEmpty {
        Section {
          Text("選択した日付のデータがありません")
            .foregroundStyle(.secondary)
        }
      }
    }
    .navigationTitle(spot.name)
    .navigationBarTitleDisplayMode(.large)
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        NavigationLink(destination: InteractiveSimulatorView(spot: spot)) {
          Label("シミュレーター", systemImage: "sun.and.horizon")
        }
      }
    }
    .sheet(item: $selectedCondition) { condition in
      TrainLight3DSimulatorView(spot: spot, condition: condition)
        .presentationDetents([.large])
    }
  }

  private func fetchWeather() async {
    isLoading = true
    errorMessage = nil
    do {
      try await WeatherService.refresh(spot: spot, context: modelContext)
    } catch {
      errorMessage = "取得失敗: \(error.localizedDescription)"
    }
    isLoading = false
  }

  private func compassLabel(_ degrees: Double) -> String {
    let directions = [
      "N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
      "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW",
    ]
    return directions[Int((degrees + 11.25) / 22.5) % 16]
  }
}
