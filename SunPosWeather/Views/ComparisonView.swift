import SwiftData
import SwiftUI

struct ComparisonView: View {
  @Environment(\.modelContext) private var modelContext
  @Query(sort: \ShootingSpot.createdAt, order: .reverse) private var spots: [ShootingSpot]

  @State private var selectedDate = Date()
  @State private var isSyncing = false
  @State private var selectedRow: SelectedRow?

  /// 比べる軸。地点を横に並べるだけでは、予報が7日あっても「いつ行くか」が決められない
  @State private var axis: ComparisonAxis = .spots
  /// 日で比べるときの対象地点。nil のときは先頭の地点を使う
  @State private var gridSpotID: UUID?
  @State private var gridSelection: GridSelection?

  private enum ComparisonAxis: String, CaseIterable {
    case spots
    case days

    var label: String {
      switch self {
      case .spots: return "地点で比べる"
      case .days: return "日で比べる"
      }
    }
  }

  private struct SelectedRow: Identifiable {
    let id = UUID()
    let spot: ShootingSpot
    let condition: SunCondition
  }

  /// グリッドのマスから開く遷移先。地点と日時の組
  private struct GridSelection: Hashable {
    let spotID: UUID
    let date: Date
  }

  private var rows: [(spot: ShootingSpot, condition: SunCondition)] {
    spots.map { (spot: $0, condition: condition(for: $0)) }
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          Picker("比べる軸", selection: $axis) {
            ForEach(ComparisonAxis.allCases, id: \.self) { axis in
              Text(axis.label).tag(axis)
            }
          }
          .pickerStyle(.segmented)
          .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        }

        switch axis {
        case .spots:
          spotSections
        case .days:
          daySections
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
        TrainLight3DSimulatorView(spot: row.spot, condition: row.condition)
          .presentationDetents([.large])
      }
      .navigationDestination(item: $gridSelection) { selection in
        if let spot = spots.first(where: { $0.id == selection.spotID }) {
          // マスをタップしたら、その日時のまま統合画面へ。グリッドで見当を付けてから
          // 光の当たり方を確かめる、という流れをそのまま繋ぐ
          InteractiveSimulatorView(spot: spot, startingAt: selection.date)
        }
      }
    }
  }

  // MARK: - 地点で比べる

  @ViewBuilder
  private var spotSections: some View {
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

  // MARK: - 日で比べる

  private var gridSpot: ShootingSpot? {
    spots.first { $0.id == gridSpotID } ?? spots.first
  }

  @ViewBuilder
  private var daySections: some View {
    if let spot = gridSpot {
      Section {
        Picker("地点", selection: Binding(get: { spot.id }, set: { gridSpotID = $0 })) {
          ForEach(spots) { candidate in
            Text(candidate.name).tag(candidate.id)
          }
        }

        WeekLightGrid(days: gridDays(for: spot)) { cell in
          gridSelection = GridSelection(spotID: spot.id, date: cell.date)
        }
        .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
      } footer: {
        Text("マスをタップすると、その日時の光の当たり方を開きます。色は「\(spot.name)」に登録したカメラ向きが基準です")
      }
    }
  }

  /// グリッドの中身。7日 × 十数時刻の太陽位置は毎回計算しても軽いが、
  /// 表示のたびに走らせる必要も無いので算出は一箇所にまとめる
  private func gridDays(for spot: ShootingSpot) -> [WeekLightDay] {
    let start = Date()
    let hours = WeekLightGridBuilder.daylightHours(
      latitude: spot.latitude, longitude: spot.longitude, from: start)
    return WeekLightGridBuilder.days(
      latitude: spot.latitude, longitude: spot.longitude, cameraAzimuth: spot.cameraAzimuth,
      forecasts: spot.forecasts, from: start, hours: hours)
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

  private var illumination: LightGeometry.Illumination {
    LightGeometry.illumination(
      cameraAzimuth: spot.cameraAzimuth,
      sunAzimuth: condition.sunAzimuth,
      sunElevation: condition.sunElevation)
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

      HStack(spacing: 12) {
        SimulatorCanvas(
          genre: spot.genre,
          subjectAzimuth: spot.subjectAzimuth,
          cameraAzimuth: spot.cameraAzimuth,
          sunAzimuth: condition.sunAzimuth,
          sunElevation: condition.sunElevation,
          cloudCover: condition.cloudCover,
          style: .compact
        )
        .frame(width: 40, height: 40)

        VStack(alignment: .leading, spacing: 1) {
          // 地点を横並びで比べる画面なので、比べる対象は仰角ではなく光の向きであるべき
          IncidenceLabel(illumination: illumination)
          Text(
            "\(condition.elevationPhaseLabel) \(String(format: "%.0f°", condition.sunElevation))"
          )
          .font(.caption2)
          .foregroundStyle(.secondary)
          .lineLimit(1)
        }

        Spacer()

        VStack(alignment: .trailing, spacing: 2) {
          HStack(spacing: 4) {
            Image(systemName: SunConditionCalculator.cloudIcon(condition.cloudCover))
              .font(.caption2)
            Text(condition.cloudCover.map { "\($0)%" } ?? "予報なし").font(.caption2)
          }
          .foregroundStyle(.secondary)
          ShadowSharpnessLabel(illumination: illumination, cloudCover: condition.cloudCover)
        }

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
