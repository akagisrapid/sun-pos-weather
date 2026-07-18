import SwiftData
import SwiftUI

struct SpotListView: View {
  @Environment(\.modelContext) private var modelContext
  @Query(sort: \ShootingSpot.createdAt, order: .reverse) private var spots: [ShootingSpot]

  @State private var selectedDate = Date()
  @State private var sortOrder: SortOrder = .registeredOrder
  @State private var isSyncing = false

  private enum SortOrder {
    case registeredOrder
    case scoreOrder
  }

  private var rows: [(spot: ShootingSpot, best: TimeSlotScore?)] {
    let base = spots.map { (spot: $0, best: ScoreCalculator.bestScore(for: $0, on: selectedDate)) }
    switch sortOrder {
    case .registeredOrder:
      return base
    case .scoreOrder:
      return base.sorted { lhs, rhs in
        (lhs.best?.totalScore ?? -1) > (rhs.best?.totalScore ?? -1)
      }
    }
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          DatePicker("日付", selection: $selectedDate, displayedComponents: .date)
            .datePickerStyle(.compact)
        }

        Section {
          ForEach(rows, id: \.spot.id) { row in
            NavigationLink(destination: SpotDetailView(spot: row.spot)) {
              SpotRow(spot: row.spot, best: row.best)
            }
          }
          .onDelete(perform: deleteSpots)
        }
      }
      .navigationTitle("撮影地点")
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
        ToolbarItem(placement: .navigationBarTrailing) {
          EditButton()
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
    }
  }

  private func sync(force: Bool) async {
    guard !spots.isEmpty else { return }
    isSyncing = true
    _ = await WeatherService.syncAll(spots: spots, context: modelContext, force: force)
    isSyncing = false
  }

  private func deleteSpots(at offsets: IndexSet) {
    for index in offsets {
      modelContext.delete(rows[index].spot)
    }
  }
}

private struct SpotRow: View {
  let spot: ShootingSpot
  let best: TimeSlotScore?

  private var scoreColor: Color {
    guard let best else { return .secondary }
    switch best.totalScore {
    case 0.7...: return .orange
    case 0.4...: return .yellow
    default: return .gray
    }
  }

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: spot.genre.icon)
        .font(.system(size: 16))
        .foregroundStyle(.secondary)
        .frame(width: 20)

      VStack(alignment: .leading, spacing: 4) {
        Text(spot.name)
          .font(.headline)
        Text(String(format: "%.4f, %.4f", spot.latitude, spot.longitude))
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      Spacer()

      if let best {
        VStack(alignment: .trailing, spacing: 2) {
          Text("ベスト \(best.time.formatted(date: .omitted, time: .shortened))")
            .font(.caption2)
            .foregroundStyle(.secondary)
          HStack(spacing: 4) {
            Text(String(format: "%.0f", best.totalScore * 100))
              .font(.system(.callout, design: .monospaced).bold())
              .foregroundStyle(scoreColor)
            Image(systemName: "cloud")
              .font(.caption2)
              .foregroundStyle(.secondary)
            Text("\(best.cloudCover)%")
              .font(.caption2)
              .foregroundStyle(.secondary)
          }
        }
      } else {
        Text("予報なし")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .padding(.vertical, 2)
  }
}

#Preview {
  SpotListView()
    .modelContainer(for: [ShootingSpot.self, HourlyForecast.self], inMemory: true)
}
