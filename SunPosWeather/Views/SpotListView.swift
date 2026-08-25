import SwiftData
import SwiftUI

struct SpotListView: View {
  @Environment(\.modelContext) private var modelContext
  @Query(sort: \ShootingSpot.createdAt, order: .reverse) private var spots: [ShootingSpot]

  @State private var isSyncing = false
  /// 直近の同期で取得できなかった地点数。圏外や WeatherKit の失敗を黙って捨てると、
  /// 一覧は古い雲量を何食わぬ顔で並べ続ける（気づけるのは詳細を開いたときだけになる）
  @State private var syncFailureCount = 0
  /// 一覧を読む基準の日時。**全地点に同じ日時を当てるので、一覧がそのまま地点の比較になる。**
  /// かつては比較タブが別にあったが、行の中身は一覧とほぼ同じで、違いは日時を指定できることだけだった
  @State private var referenceDate = Date()

  /// 地点が増えると `createdAt` 降順固定では探せない。名前で絞る・名前順に並べる、の 2 つだけ持つ
  @State private var searchText = ""
  @State private var sortOrder = SpotSort.createdAt
  /// 改名中の地点。名前は登録時に「地点N」で機械的に付くので、一覧から直せないと検索も効かない
  @State private var renaming: ShootingSpot?
  @State private var renameText = ""

  enum SpotSort: String, CaseIterable, Identifiable {
    case createdAt = "登録順"
    case name = "名前順"
    var id: Self { self }
  }

  private var rows: [(spot: ShootingSpot, condition: SunCondition)] {
    var matched =
      searchText.isEmpty
      ? spots : spots.filter { $0.name.localizedStandardContains(searchText) }
    if sortOrder == .name {
      matched.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    return matched.map {
      (spot: $0, condition: SunConditionCalculator.condition(for: $0, at: referenceDate))
    }
  }

  /// 一覧全体の予報の鮮度。1 地点でも未取得があれば nil（＝「未取得」と言う方が正確）
  private var oldestFetchedAt: Date? {
    guard !spots.contains(where: { $0.lastFetchedAt == nil }) else { return nil }
    return spots.compactMap(\.lastFetchedAt).min()
  }

  /// 基準日時が現在からずれているか。ずれているときだけ「現在」に戻す導線を出す
  private var isShiftedFromNow: Bool {
    abs(referenceDate.timeIntervalSinceNow) > 60
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          DatePicker(
            "日時", selection: $referenceDate, displayedComponents: [.date, .hourAndMinute]
          )

          if isShiftedFromNow {
            Button {
              referenceDate = Date()
            } label: {
              Label("現在の日時に戻す", systemImage: "clock.arrow.circlepath")
                .font(.subheadline)
            }
          }
        } footer: {
          VStack(alignment: .leading, spacing: 4) {
            Text("すべての地点をこの日時で並べます。7日先までは雲量も反映されます")
            HStack(spacing: 8) {
              // 鮮度は最も古い地点に合わせる。取得できなかった地点だけ取り残されるのが見える
              ForecastFreshnessLabel(lastFetchedAt: oldestFetchedAt)
              if syncFailureCount > 0 {
                Label(
                  "\(syncFailureCount)地点は取得できず（下に引いて再取得）", systemImage: "exclamationmark.triangle"
                )
                .font(.caption2)
                .foregroundStyle(.orange)
              }
            }
          }
        }

        Section {
          ForEach(rows, id: \.spot.id) { row in
            NavigationLink(destination: SpotDetailView(spot: row.spot)) {
              SpotRow(spot: row.spot, condition: row.condition)
            }
            .swipeActions(edge: .leading) {
              Button {
                renameText = row.spot.name
                renaming = row.spot
              } label: {
                Label("名前を変更", systemImage: "pencil")
              }
              .tint(.blue)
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
          Picker("並べ替え", selection: $sortOrder) {
            ForEach(SpotSort.allCases) { Text($0.rawValue).tag($0) }
          }
          .pickerStyle(.menu)
        }
        ToolbarItem(placement: .navigationBarTrailing) {
          EditButton()
        }
      }
      .searchable(text: $searchText, prompt: "地点名で検索")
      .alert(
        "名前を変更", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
        presenting: renaming
      ) { spot in
        TextField("地点名", text: $renameText)
        Button("キャンセル", role: .cancel) {}
        Button("保存") {
          let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
          guard !trimmed.isEmpty else { return }
          spot.name = trimmed
          try? modelContext.save()
        }
      }
      .overlay {
        if spots.isEmpty {
          ContentUnavailableView(
            "撮影地点がありません", systemImage: "mappin.slash",
            description: Text("地図タブから地点を登録してください"))
        } else if rows.isEmpty {
          ContentUnavailableView.search(text: searchText)
        }
      }
      .task { await sync(force: false) }
      .refreshable { await sync(force: true) }
    }
  }

  private func sync(force: Bool) async {
    guard !spots.isEmpty else { return }
    isSyncing = true
    let errors = await WeatherService.syncAll(spots: spots, context: modelContext, force: force)
    syncFailureCount = errors.count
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
  let condition: SunCondition

  private var illumination: LightGeometry.Illumination {
    LightGeometry.illumination(
      cameraAzimuth: spot.cameraAzimuth,
      sunAzimuth: condition.sunAzimuth,
      sunElevation: condition.sunElevation)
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

      SimulatorCanvas(
        genre: spot.genre,
        subjectAzimuth: spot.subjectAzimuth,
        cameraAzimuth: spot.cameraAzimuth,
        sunAzimuth: condition.sunAzimuth,
        sunElevation: condition.sunElevation,
        cloudCover: condition.cloudCover,
        style: .compact
      )
      .frame(width: 36, height: 36)

      VStack(alignment: .trailing, spacing: 2) {
        // 一覧の主目的は「いまこの地点はどんな光か」。仰角や雲量の数字だけでは
        // 他の Sun position 系アプリと同じ見え方になるため、光の向きと質を言葉で出す
        IncidenceLabel(illumination: illumination, font: .caption2)
        HStack(spacing: 4) {
          Text(condition.elevationPhaseLabel)
          Image(systemName: SunConditionCalculator.cloudIcon(condition.cloudCover))
          Text(condition.cloudCover.map { "\($0)%" } ?? "予報なし")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        ShadowSharpnessLabel(illumination: illumination, cloudCover: condition.cloudCover)
      }
    }
    .padding(.vertical, 2)
  }
}

#Preview {
  SpotListView()
    .modelContainer(for: [ShootingSpot.self, HourlyForecast.self], inMemory: true)
}
