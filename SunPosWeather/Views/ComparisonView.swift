import SwiftData
import SwiftUI

struct ComparisonView: View {
  @Environment(\.modelContext) private var modelContext
  @Query(sort: \ShootingSpot.createdAt, order: .reverse) private var spots: [ShootingSpot]

  @State private var selectedDate = Date()
  @State private var isSyncing = false
  @State private var selectedRow: SelectedRow?

  private struct SelectedRow: Identifiable {
    let id = UUID()
    let spot: ShootingSpot
    let condition: SunCondition
  }

  private var rows: [(spot: ShootingSpot, condition: SunCondition)] {
    spots.map { (spot: $0, condition: condition(for: $0)) }
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          DatePicker("日付", selection: $selectedDate, displayedComponents: .date)
        } footer: {
          Text("地点ごとに時刻を指定すると、その時間帯の光線状況・雲量を確認できます")
        }

        Section {
          ForEach(rows, id: \.spot.id) { row in
            ComparisonRow(
              spot: row.spot,
              condition: row.condition,
              time: timeBinding(for: row.spot)
            ) {
              selectedRow = SelectedRow(spot: row.spot, condition: row.condition)
            }
          }
        }
      }
      .navigationTitle("比較")
      .toolbar {
        ToolbarItem(placement: .navigationBarLeading) {
          if isSyncing {
            ProgressView()
          }
        }
      }
      .overlay {
        if spots.isEmpty {
          ContentUnavailableView(
            "撮影地点がありません", systemImage: "mappin.slash",
            description: Text("地図タブから地点を登録してください"))
        }
      }
      .task { await sync(force: false) }
      .refreshable { await sync(force: true) }
      .sheet(item: $selectedRow) { row in
        LightSimulatorView(spot: row.spot, condition: row.condition)
          .presentationDetents([.medium, .large])
      }
    }
  }

  // MARK: - Condition / Time helpers

  private func condition(for spot: ShootingSpot) -> SunCondition {
    SunConditionCalculator.condition(
      for: spot, at: dateAt(hour: targetHour(for: spot), on: selectedDate))
  }

  private func timeBinding(for spot: ShootingSpot) -> Binding<Date> {
    Binding<Date>(
      get: { dateAt(hour: targetHour(for: spot), on: selectedDate) },
      set: { newValue in
        let cal = Calendar.current
        let hour =
          Double(cal.component(.hour, from: newValue))
          + Double(cal.component(.minute, from: newValue)) / 60.0
        spot.targetHour = hour
        try? modelContext.save()
      }
    )
  }

  private func targetHour(for spot: ShootingSpot) -> Double {
    spot.targetHour ?? defaultHour
  }

  private var defaultHour: Double {
    let cal = Calendar.current
    let now = Date()
    return Double(cal.component(.hour, from: now)) + Double(cal.component(.minute, from: now))
      / 60.0
  }

  private func dateAt(hour: Double, on day: Date) -> Date {
    let cal = Calendar.current
    var comps = cal.dateComponents([.year, .month, .day], from: day)
    let totalMinutes = Int((hour * 60).rounded())
    comps.hour = totalMinutes / 60
    comps.minute = totalMinutes % 60
    comps.second = 0
    return cal.date(from: comps) ?? day
  }

  // MARK: - Sync

  private func sync(force: Bool) async {
    guard !spots.isEmpty else { return }
    isSyncing = true
    _ = await WeatherService.syncAll(spots: spots, context: modelContext, force: force)
    isSyncing = false
  }
}

// MARK: - Row

private struct ComparisonRow: View {
  let spot: ShootingSpot
  let condition: SunCondition
  @Binding var time: Date
  let onShowDetail: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Image(systemName: spot.genre.icon)
          .foregroundStyle(.secondary)
          .frame(width: 18)
        Text(spot.name)
          .font(.headline)
        Spacer()
        DatePicker("時刻", selection: $time, displayedComponents: .hourAndMinute)
          .labelsHidden()
          .datePickerStyle(.compact)
      }

      HStack(spacing: 12) {
        SimulatorCanvas(
          genre: spot.genre,
          subjectAzimuth: spot.subjectAzimuth,
          cameraAzimuth: spot.cameraAzimuth,
          sunAzimuth: condition.sunAzimuth,
          sunElevation: condition.sunElevation,
          style: .compact
        )
        .frame(width: 40, height: 40)

        VStack(alignment: .leading, spacing: 1) {
          Text(condition.elevationPhaseLabel).font(.caption)
          Text(String(format: "仰角 %.0f°", condition.sunElevation))
            .font(.caption2)
            .foregroundStyle(.secondary)
        }

        Spacer()

        VStack(alignment: .trailing, spacing: 2) {
          HStack(spacing: 4) {
            Image(systemName: SunConditionCalculator.cloudIcon(condition.cloudCover))
              .font(.caption2)
            if spot.forecasts.isEmpty {
              Text("未取得").font(.caption2)
            } else {
              Text("\(condition.cloudCover)%").font(.caption2)
            }
          }
        }
        .foregroundStyle(.secondary)

        Button(action: onShowDetail) {
          Image(systemName: "chevron.right.circle")
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
        }
        .buttonStyle(.plain)
      }
    }
    .padding(.vertical, 4)
  }
}

#Preview {
  ComparisonView()
    .modelContainer(for: [ShootingSpot.self, HourlyForecast.self], inMemory: true)
}
