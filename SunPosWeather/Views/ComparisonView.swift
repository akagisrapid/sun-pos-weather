import SwiftData
import SwiftUI

struct ComparisonView: View {
  @Environment(\.modelContext) private var modelContext
  @Query(sort: \ShootingSpot.createdAt, order: .reverse) private var spots: [ShootingSpot]

  @State private var selectedDate = Date()
  @State private var isSyncing = false
  @State private var sortOrder: SortOrder = .registeredOrder
  @State private var selectedRow: SelectedRow?

  private enum SortOrder {
    case registeredOrder
    case scoreOrder
  }

  private struct SelectedRow: Identifiable {
    let id = UUID()
    let spot: ShootingSpot
    let score: TimeSlotScore
  }

  private var rows: [(spot: ShootingSpot, score: TimeSlotScore)] {
    let base = spots.map { (spot: $0, score: score(for: $0)) }
    switch sortOrder {
    case .registeredOrder:
      return base
    case .scoreOrder:
      return base.sorted { $0.score.totalScore > $1.score.totalScore }
    }
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          DatePicker("日付", selection: $selectedDate, displayedComponents: .date)
        } footer: {
          Text("地点ごとに時刻を指定すると、その時間帯の光線・雲量スコアを確認できます")
        }

        Section {
          ForEach(rows, id: \.spot.id) { row in
            ComparisonRow(
              spot: row.spot,
              score: row.score,
              time: timeBinding(for: row.spot)
            ) {
              selectedRow = SelectedRow(spot: row.spot, score: row.score)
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
        ToolbarItem(placement: .navigationBarTrailing) {
          Menu {
            Picker("並び替え", selection: $sortOrder) {
              Text("登録順").tag(SortOrder.registeredOrder)
              Text("スコア順").tag(SortOrder.scoreOrder)
            }
          } label: {
            Label("並び替え", systemImage: "arrow.up.arrow.down")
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
        LightSimulatorView(spot: row.spot, score: row.score)
          .presentationDetents([.medium, .large])
      }
    }
  }

  // MARK: - Score / Time helpers

  private func score(for spot: ShootingSpot) -> TimeSlotScore {
    ScoreCalculator.score(for: spot, at: dateAt(hour: targetHour(for: spot), on: selectedDate))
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
  let score: TimeSlotScore
  @Binding var time: Date
  let onShowDetail: () -> Void

  private var totalScoreColor: Color {
    switch score.totalScore {
    case 0.7...: return .orange
    case 0.4...: return .yellow
    default: return .gray
    }
  }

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

      HStack(spacing: 0) {
        scoreCell(label: "総合", value: score.totalScore, color: totalScoreColor)
        Divider().frame(height: 30)
        scoreCell(label: "光線", value: score.lightScore, color: .yellow)
        Divider().frame(height: 30)
        scoreCell(label: "雲量", value: score.cloudScore, color: .blue)

        Spacer()

        VStack(alignment: .trailing, spacing: 2) {
          HStack(spacing: 4) {
            Image(systemName: "cloud").font(.caption2)
            if spot.forecasts.isEmpty {
              Text("未取得").font(.caption2)
            } else {
              Text("\(score.cloudCover)%").font(.caption2)
            }
          }
          HStack(spacing: 4) {
            Image(systemName: "sun.min").font(.caption2)
            Text(String(format: "%.0f°", score.sunElevation)).font(.caption2)
          }
        }
        .foregroundStyle(.secondary)

        Button(action: onShowDetail) {
          Image(systemName: "chevron.right.circle")
            .foregroundStyle(.secondary)
            .padding(.leading, 10)
        }
        .buttonStyle(.plain)
      }
    }
    .padding(.vertical, 4)
  }

  private func scoreCell(label: String, value: Double, color: Color) -> some View {
    VStack(spacing: 1) {
      Text(label).font(.caption2).foregroundStyle(.secondary)
      Text(String(format: "%.0f", value * 100))
        .font(.system(.callout, design: .monospaced).bold())
        .foregroundStyle(color)
    }
    .frame(width: 44)
  }
}

#Preview {
  ComparisonView()
    .modelContainer(for: [ShootingSpot.self, HourlyForecast.self], inMemory: true)
}
