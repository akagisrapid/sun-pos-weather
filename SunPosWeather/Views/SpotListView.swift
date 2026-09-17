import SwiftData
import SwiftUI

struct SpotListView: View {
  @Environment(\.modelContext) private var modelContext
  @Query(sort: \ShootingSpot.createdAt, order: .reverse) private var spots: [ShootingSpot]

  @State private var isSyncing = false
  /// 一覧を読む基準の日時。**全地点に同じ日時を当てるので、一覧がそのまま地点の比較になる。**
  /// かつては比較タブが別にあったが、行の中身は一覧とほぼ同じで、違いは日時を指定できることだけだった
  @State private var referenceDate = Date()

  private var rows: [(spot: ShootingSpot, condition: SunCondition)] {
    spots.map {
      (spot: $0, condition: SunConditionCalculator.condition(for: $0, at: localDate(for: $0)))
    }
  }

  /// 基準日時の「〇月〇日 16:00」を、各地点の**現地の** 16:00 として読む。
  /// 同じ瞬間で並べると、時差のある地点では夕方の地点と深夜の地点を比べることになる
  private func localDate(for spot: ShootingSpot) -> Date {
    let components = Calendar.current.dateComponents(
      [.year, .month, .day, .hour, .minute], from: referenceDate)
    return spot.calendar.date(from: components) ?? referenceDate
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
          Text("すべての地点を、それぞれの現地時刻でこの日時にそろえて並べます。7日先までは雲量も反映されます")
        }

        Section {
          ForEach(rows, id: \.spot.id) { row in
            NavigationLink(destination: InteractiveSimulatorView(spot: row.spot)) {
              SpotRow(spot: row.spot, condition: row.condition)
            }
          }
          .onDelete(perform: deleteSpots)
        } footer: {
          if !spots.isEmpty { WeatherAttributionView() }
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
    for spot in spots {
      await spot.resolveTimeZoneIfNeeded()
    }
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
  let condition: SunCondition

  private var isOccludedByRidge: Bool {
    LightGeometry.isOccludedByRidge(
      sunAzimuth: condition.sunAzimuth, sunElevation: condition.sunElevation,
      sunriseRidge: spot.sunriseRidgeElevation, sunsetRidge: spot.sunsetRidgeElevation)
  }

  private var illumination: LightGeometry.Illumination {
    LightGeometry.illumination(
      cameraAzimuth: spot.cameraAzimuth,
      sunAzimuth: condition.sunAzimuth,
      sunElevation: condition.sunElevation,
      isOccludedByRidge: isOccludedByRidge)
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
        isOccludedByRidge: isOccludedByRidge,
        style: .compact
      )
      .frame(width: 36, height: 36)

      VStack(alignment: .trailing, spacing: 2) {
        // 一覧の主目的は「いまこの地点はどんな光か」。仰角や雲量の数字だけでは
        // 他の Sun position 系アプリと同じ見え方になるため、光の向きと質を言葉で出す
        IncidenceLabel(illumination: illumination, font: .caption2)
        // フェーズと雲量を 1 行に詰めると「ゴールデンタイム ☁ 100%」が列に収まらず、フェーズの方が
        // 「ゴールデ…」と切れる。行を分ければ地点名の列を削らずに済む
        Group {
          Text(condition.elevationPhaseLabel)
          HStack(spacing: 4) {
            Image(systemName: SunConditionCalculator.cloudIcon(condition.cloudCover))
            Text(condition.cloudCover.map { "\($0)%" } ?? String(localized: "予報なし"))
          }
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
