import SwiftData
import SwiftUI

struct SpotDetailView: View {
  let spot: ShootingSpot

  @Environment(\.modelContext) private var modelContext
  @State private var selectedDate = Date()
  @State private var isLoading = false
  @State private var errorMessage: String?
  @State private var scores: [TimeSlotScore] = []
  @State private var selectedScore: TimeSlotScore?

  private var filteredScores: [TimeSlotScore] {
    let cal = Calendar.current
    return scores.filter { cal.isDate($0.time, inSameDayAs: selectedDate) }
  }

  var body: some View {
    List {
      Section {
        LabeledContent("座標", value: String(format: "%.5f, %.5f", spot.latitude, spot.longitude))
        LabeledContent(
          "列車方向",
          value: String(format: "%.0f° %@", spot.trainAzimuth, compassLabel(spot.trainAzimuth)))
        LabeledContent(
          "カメラ向き",
          value: String(format: "%.0f° %@", spot.cameraAzimuth, compassLabel(spot.cameraAzimuth)))
      } header: {
        Text("地点情報")
      }

      Section {
        DatePicker("日付", selection: $selectedDate, displayedComponents: .date)
          .onChange(of: selectedDate) { _, _ in refreshScores() }

        Button {
          Task { await fetchWeather() }
        } label: {
          HStack {
            Label("天気データを取得", systemImage: "cloud.sun")
            Spacer()
            if isLoading {
              ProgressView()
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
        Text("天気・スコア")
      }

      if !filteredScores.isEmpty {
        Section {
          ForEach(filteredScores) { score in
            ScoreRowView(score: score)
              .contentShape(Rectangle())
              .onTapGesture { selectedScore = score }
          }
        } header: {
          Text(selectedDate.formatted(date: .long, time: .omitted))
        }
      } else if !scores.isEmpty {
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
    .onAppear { refreshScores() }
    .sheet(item: $selectedScore) { score in
      LightSimulatorView(spot: spot, score: score)
        .presentationDetents([.medium, .large])
    }
  }

  private func refreshScores() {
    scores = ScoreCalculator.scores(for: spot, forecasts: spot.forecasts)
  }

  private func fetchWeather() async {
    isLoading = true
    errorMessage = nil
    do {
      let data = try await WeatherService.fetch(latitude: spot.latitude, longitude: spot.longitude)
      // Remove existing forecasts and insert new ones
      for forecast in spot.forecasts { modelContext.delete(forecast) }
      for entry in data {
        let forecast = HourlyForecast(
          time: entry.time,
          cloudCover: entry.cloudCover,
          precipitationProbability: entry.precipitationProbability
        )
        forecast.spot = spot
        modelContext.insert(forecast)
      }
      try? modelContext.save()
      refreshScores()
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
