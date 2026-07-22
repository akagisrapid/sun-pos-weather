import CoreLocation
import SwiftData
import SwiftUI

/// マップで地点をタップした際に下部に表示するインラインカード。
/// 太陽の方位はマップ上に直接描画するため、ここでは日付・時刻の選択と
/// 仰角・雲量・天気のテキスト表示のみを担当する。
struct SpotConditionCard: View {
  let preview: MapPreview
  @Binding var day: Date
  @Binding var hour: Double
  let onEdit: (ShootingSpot) -> Void
  let onSave: (CLLocationCoordinate2D) -> Void
  let onClose: () -> Void

  @Environment(\.modelContext) private var modelContext
  @State private var isLoading = false

  private var dateTime: Date {
    let cal = Calendar.current
    var comps = cal.dateComponents([.year, .month, .day], from: day)
    let totalMinutes = Int((hour * 60).rounded())
    comps.hour = totalMinutes / 60
    comps.minute = totalMinutes % 60
    comps.second = 0
    return cal.date(from: comps) ?? day
  }

  private var condition: SunCondition {
    switch preview {
    case .spot(let spot):
      let nearest = SunConditionCalculator.nearestForecast(in: spot.forecasts, at: dateTime)
      return SunConditionCalculator.condition(
        latitude: spot.latitude, longitude: spot.longitude, date: dateTime,
        cloudCover: nearest.cloudCover, precipitationProbability: nearest.precipitationProbability
      )
    case .coordinate(let coord):
      return SunConditionCalculator.condition(
        latitude: coord.latitude, longitude: coord.longitude, date: dateTime, cloudCover: 0
      )
    }
  }

  private var forecastsAvailable: Bool {
    if case .spot(let spot) = preview { return !spot.forecasts.isEmpty }
    return false
  }

  private var timeString: String {
    let h = Int(hour)
    let m = Int((hour - Double(h)) * 60)
    return String(format: "%02d:%02d", h, m)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      header

      HStack {
        DatePicker("日付", selection: $day, displayedComponents: .date)
          .labelsHidden()
          .datePickerStyle(.compact)
        Spacer()
        Text(timeString)
          .font(.system(.body, design: .monospaced))
          .foregroundStyle(.orange)
      }
      Slider(value: $hour, in: 0.0...23.75, step: 0.25)
        .tint(.orange)

      SunConditionSummaryBar(condition: condition, forecastsAvailable: forecastsAvailable)

      if case .spot(let spot) = preview {
        NavigationLink(destination: InteractiveSimulatorView(spot: spot)) {
          Label("詳細を見る（1日の推移）", systemImage: "sun.and.horizon")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.orange)
      }
    }
    .padding(16)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    .shadow(radius: 8)
    .task(id: preview.id) {
      guard case .spot(let spot) = preview, isStale(spot) else { return }
      isLoading = true
      try? await WeatherService.refresh(spot: spot, context: modelContext)
      isLoading = false
    }
  }

  @ViewBuilder
  private var header: some View {
    HStack {
      switch preview {
      case .spot(let spot):
        Image(systemName: spot.genre.icon)
          .foregroundStyle(.secondary)
        Text(spot.name)
          .font(.headline)
      case .coordinate:
        Image(systemName: "mappin.circle")
          .foregroundStyle(.secondary)
        Text("地点プレビュー")
          .font(.headline)
      }

      Spacer()

      if isLoading {
        ProgressView()
      }

      switch preview {
      case .spot(let spot):
        Button {
          onEdit(spot)
        } label: {
          Image(systemName: "pencil.circle.fill")
            .font(.title3)
            .foregroundStyle(.secondary)
        }
      case .coordinate(let coord):
        Button {
          onSave(coord)
        } label: {
          Image(systemName: "square.and.arrow.down.fill")
            .font(.title3)
            .foregroundStyle(.orange)
        }
      }

      Button(action: onClose) {
        Image(systemName: "xmark.circle.fill")
          .font(.title3)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func isStale(_ spot: ShootingSpot) -> Bool {
    guard let lastFetchedAt = spot.lastFetchedAt else { return true }
    return Date().timeIntervalSince(lastFetchedAt) > WeatherService.cacheInterval
  }
}
