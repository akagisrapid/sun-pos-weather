import SwiftData
import SwiftUI

struct SpotDetailView: View {
  let spot: ShootingSpot

  @Environment(\.modelContext) private var modelContext
  @State private var selectedDate = Date()
  @State private var isLoading = false
  @State private var errorMessage: String?

  /// 「何時ごろ順光か」の逆引き。日付とカメラ向きが変わったときだけ計算し直す
  /// （body から毎回走らせると DatePicker のドラッグ中に数百点の太陽位置を計算し続ける）
  @State private var incidenceWindows: [IncidenceWindow] = []
  @State private var sunTimes = SunTimes(sunrise: nil, sunset: nil)

  private var lightWindowKey: String {
    "\(Calendar.current.startOfDay(for: selectedDate).timeIntervalSince1970)-\(spot.cameraAzimuth ?? -1)"
  }

  private var dayConditions: [SunCondition] {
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
          value: spot.cameraAzimuth.map {
            String(format: "%.0f° %@", $0, compassLabel($0))
          } ?? "未設定")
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

      // 「この地点は何時ごろ順光か」は 1 時間ごとの行を目で追って探すものではないので、
      // 区分が切り替わる時刻だけを並べる。順位は付けない（順光を待つ人も逆光を待つ人もいる）
      if sunTimes.sunrise != nil {
        Section {
          // カメラ向きが決まっていない地点で既定の 0°（真北）を使うと、決めてもいない向きを
          // 根拠に順光・逆光の時間帯が並ぶ。何が足りないかを言って、決める場所へ送る
          if spot.cameraAzimuth == nil {
            Text("カメラ向きが未設定です。シミュレーターで向きを合わせて保存すると、順光・逆光の時間帯が出ます")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          ForEach(incidenceWindows) { window in
            HStack(spacing: 12) {
              Text(
                "\(window.interval.start.formatted(date: .omitted, time: .shortened))–\(window.interval.end.formatted(date: .omitted, time: .shortened))"
              )
              .font(.system(.caption, design: .monospaced))
              .foregroundStyle(.secondary)
              Text(window.incidence.label)
                .font(.subheadline)
            }
          }
        } header: {
          Text("光の向きの推移")
        } footer: {
          if let sunrise = sunTimes.sunrise, let sunset = sunTimes.sunset {
            Text(
              "日の出 \(sunrise.formatted(date: .omitted, time: .shortened)) / 日の入り \(sunset.formatted(date: .omitted, time: .shortened))"
            )
          }
        }
      }

      // 予報の範囲外（8 日目以降）でも行は出る。太陽位置は任意の日付で計算でき、
      // 雲量だけが「予報なし」になる
      Section {
        ForEach(dayConditions) { condition in
          ConditionRowView(spot: spot, condition: condition)
        }
      } header: {
        Text(selectedDate.fullDayLabel)
      }
    }
    .navigationTitle(spot.name)
    .navigationBarTitleDisplayMode(.large)
    .task(id: lightWindowKey) { recomputeLightWindows() }
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        NavigationLink(destination: InteractiveSimulatorView(spot: spot)) {
          Label("シミュレーター", systemImage: "sun.and.horizon")
        }
      }
    }
  }

  private func recomputeLightWindows() {
    incidenceWindows =
      spot.cameraAzimuth.map { camera in
        SolarCalculator.incidenceWindows(
          latitude: spot.latitude, longitude: spot.longitude, date: selectedDate,
          cameraAzimuth: camera,
          sunriseRidge: spot.sunriseRidgeElevation, sunsetRidge: spot.sunsetRidgeElevation)
      } ?? []
    sunTimes = SolarCalculator.sunTimes(
      latitude: spot.latitude, longitude: spot.longitude, date: selectedDate,
      sunriseRidge: spot.sunriseRidgeElevation, sunsetRidge: spot.sunsetRidgeElevation)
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
