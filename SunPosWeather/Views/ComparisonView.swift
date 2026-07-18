import Charts
import SwiftData
import SwiftUI

struct ComparisonView: View {
  @Environment(\.modelContext) private var modelContext
  @Query(sort: \ShootingSpot.createdAt, order: .reverse) private var spots: [ShootingSpot]

  @State private var selectedDate = Date()
  @State private var isSyncing = false
  @State private var selectedCell: SelectedCell?
  @State private var showChart = false

  private let hourRange = Array(4...20)
  private let cellWidth: CGFloat = 34

  private struct SelectedCell: Identifiable {
    let id = UUID()
    let spot: ShootingSpot
    let score: TimeSlotScore
  }

  /// 地点 × 時刻 のスコア一覧。body 内で一度だけ計算して各セルへ渡す
  private var scoreLookup: [PersistentIdentifier: [Int: TimeSlotScore]] {
    let cal = Calendar.current
    var result: [PersistentIdentifier: [Int: TimeSlotScore]] = [:]
    for spot in spots {
      var byHour: [Int: TimeSlotScore] = [:]
      for score in ScoreCalculator.scores(for: spot, on: selectedDate) {
        byHour[cal.component(.hour, from: score.time)] = score
      }
      result[spot.persistentModelID] = byHour
    }
    return result
  }

  var body: some View {
    let lookup = scoreLookup
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          DatePicker("日付", selection: $selectedDate, displayedComponents: .date)
            .datePickerStyle(.compact)
            .padding(.horizontal)

          if spots.isEmpty {
            ContentUnavailableView(
              "撮影地点がありません", systemImage: "mappin.slash",
              description: Text("地図タブから地点を登録してください"))
          } else {
            matrixSection(lookup: lookup)

            let top = topSpots(lookup: lookup)
            if !top.isEmpty {
              DisclosureGroup("折れ線で比較（上位\(top.count)地点）", isExpanded: $showChart) {
                chartSection(top: top, lookup: lookup)
              }
              .padding(.horizontal)
            }
          }
        }
        .padding(.vertical)
      }
      .navigationTitle("比較")
      .toolbar {
        ToolbarItem(placement: .navigationBarTrailing) {
          if isSyncing {
            ProgressView()
          }
        }
      }
      .task { await sync(force: false) }
      .refreshable { await sync(force: true) }
      .sheet(item: $selectedCell) { cell in
        LightSimulatorView(spot: cell.spot, score: cell.score)
          .presentationDetents([.medium, .large])
      }
    }
  }

  // MARK: - Matrix

  private func matrixSection(lookup: [PersistentIdentifier: [Int: TimeSlotScore]]) -> some View {
    HStack(alignment: .top, spacing: 0) {
      // Fixed spot name column
      VStack(alignment: .leading, spacing: 2) {
        Color.clear.frame(height: 22)
        ForEach(spots) { spot in
          HStack(spacing: 4) {
            Image(systemName: spot.genre.icon)
              .font(.caption2)
              .foregroundStyle(.secondary)
            Text(spot.name)
              .font(.caption)
              .lineLimit(1)
          }
          .frame(height: 32, alignment: .leading)
        }
      }
      .frame(width: 110, alignment: .leading)

      ScrollView(.horizontal, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 2) {
            ForEach(hourRange, id: \.self) { hour in
              Text("\(hour)")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: cellWidth, height: 22)
            }
          }
          ForEach(spots) { spot in
            HStack(spacing: 2) {
              ForEach(hourRange, id: \.self) { hour in
                cellView(spot: spot, hour: hour, lookup: lookup)
              }
            }
          }
        }
      }
    }
    .padding(.horizontal)
  }

  private func cellView(
    spot: ShootingSpot, hour: Int, lookup: [PersistentIdentifier: [Int: TimeSlotScore]]
  ) -> some View {
    let score = lookup[spot.persistentModelID]?[hour]
    return RoundedRectangle(cornerRadius: 4)
      .fill(cellColor(for: score))
      .frame(width: cellWidth, height: 32)
      .overlay {
        if let score {
          Text(String(format: "%.0f", score.totalScore * 100))
            .font(.system(size: 9, design: .monospaced))
            .foregroundStyle(.primary)
        }
      }
      .contentShape(Rectangle())
      .onTapGesture {
        if let score { selectedCell = SelectedCell(spot: spot, score: score) }
      }
  }

  private func cellColor(for score: TimeSlotScore?) -> Color {
    guard let score else { return Color(.systemFill) }
    return Color.orange.opacity(0.12 + score.totalScore * 0.78)
  }

  // MARK: - Chart

  private func topSpots(lookup: [PersistentIdentifier: [Int: TimeSlotScore]]) -> [ShootingSpot] {
    spots.compactMap { spot -> (ShootingSpot, Double)? in
      guard
        let best = lookup[spot.persistentModelID]?.values.max(by: { $0.totalScore < $1.totalScore })
      else { return nil }
      return (spot, best.totalScore)
    }
    .sorted { $0.1 > $1.1 }
    .prefix(5)
    .map { $0.0 }
  }

  private func chartSection(
    top: [ShootingSpot], lookup: [PersistentIdentifier: [Int: TimeSlotScore]]
  ) -> some View {
    Chart {
      ForEach(top) { spot in
        ForEach(hourRange, id: \.self) { hour in
          if let score = lookup[spot.persistentModelID]?[hour] {
            LineMark(
              x: .value("時刻", hour),
              y: .value("スコア", score.totalScore * 100)
            )
            .foregroundStyle(by: .value("地点", spot.name))
          }
        }
      }
    }
    .chartXAxisLabel("時刻")
    .chartYAxisLabel("スコア")
    .frame(height: 180)
    .padding(.top, 8)
  }

  // MARK: - Sync

  private func sync(force: Bool) async {
    guard !spots.isEmpty else { return }
    isSyncing = true
    _ = await WeatherService.syncAll(spots: spots, context: modelContext, force: force)
    isSyncing = false
  }
}

#Preview {
  ComparisonView()
    .modelContainer(for: [ShootingSpot.self, HourlyForecast.self], inMemory: true)
}
