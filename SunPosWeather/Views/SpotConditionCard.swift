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
  let onDelete: (ShootingSpot) -> Void
  let onClose: () -> Void
  let onSimulate: (ShootingSpot, SunCondition) -> Void

  @Environment(\.modelContext) private var modelContext
  @State private var isLoading = false
  /// 未登録座標のプレビュー用に取得した予報。地点として保存されるまで SwiftData には入れない
  @State private var previewForecasts: [ForecastSample] = []
  @State private var showDatePicker = false
  @State private var showDeleteConfirm = false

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
      let forecast = SunConditionCalculator.interpolatedForecast(in: spot.forecasts, at: dateTime)
      return SunConditionCalculator.condition(
        latitude: spot.latitude, longitude: spot.longitude, date: dateTime,
        cloudCover: forecast?.cloudCover,
        precipitationProbability: forecast?.precipitationProbability
      )
    case .coordinate(let coord):
      // 未登録の座標でもその場で取得した予報を使う。取得前・失敗時・予報範囲外は
      // nil のまま（0% ＝快晴ではない）
      let forecast = SunConditionCalculator.interpolatedForecast(in: previewForecasts, at: dateTime)
      return SunConditionCalculator.condition(
        latitude: coord.latitude, longitude: coord.longitude, date: dateTime,
        cloudCover: forecast?.cloudCover,
        precipitationProbability: forecast?.precipitationProbability
      )
    }
  }

  private var timeString: String {
    let h = Int(hour)
    let m = Int((hour - Double(h)) * 60)
    return String(format: "%02d:%02d", h, m)
  }

  /// 年を含めない「7月23日(木)」形式の日付ラベル。
  /// 撮影地点の天気予報は当日から7日先までしか扱わないため、年をまたぐ選択自体が発生しない前提
  private var dayLabel: String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ja_JP")
    formatter.dateFormat = "M月d日(E)"
    return formatter.string(from: day)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      header

      HStack {
        Button {
          showDatePicker = true
        } label: {
          Label(dayLabel, systemImage: "calendar")
            .font(.subheadline)
        }
        .popover(isPresented: $showDatePicker) {
          DatePicker("日付", selection: $day, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .environment(\.locale, Locale(identifier: "ja_JP"))
            .frame(minWidth: 320, minHeight: 360)
            .padding()
            .presentationCompactAdaptation(.popover)
        }
        Spacer()
        Text(timeString)
          .font(.system(.body, design: .monospaced))
          .foregroundStyle(.orange)
      }
      Slider(value: $hour, in: 0.0...23.75, step: 0.25)
        .tint(.orange)

      SunConditionSummaryBar(condition: condition)

      if case .spot(let spot) = preview {
        NavigationLink(destination: InteractiveSimulatorView(spot: spot)) {
          Label("詳細を見る（1日の推移）", systemImage: "sun.and.horizon")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.orange)

        Button {
          onSimulate(spot, condition)
        } label: {
          Label("シミュレート", systemImage: "cube.transparent")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .tint(.orange)
      }
    }
    .padding(16)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    .shadow(radius: 8)
    .task(id: preview.id) {
      switch preview {
      case .spot(let spot):
        previewForecasts = []
        guard isStale(spot) else { return }
        isLoading = true
        try? await WeatherService.refresh(spot: spot, context: modelContext)
        isLoading = false
      case .coordinate(let coord):
        // 別の座標の予報を残さないよう、取得前に必ず捨てる
        previewForecasts = []
        isLoading = true
        previewForecasts =
          (try? await WeatherService.previewForecast(
            latitude: coord.latitude, longitude: coord.longitude)) ?? []
        isLoading = false
      }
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

        Button {
          showDeleteConfirm = true
        } label: {
          Image(systemName: "trash.circle.fill")
            .font(.title3)
            .foregroundStyle(.red)
        }
        .confirmationDialog(
          "「\(spot.name)」を削除しますか？", isPresented: $showDeleteConfirm, titleVisibility: .visible
        ) {
          Button("削除", role: .destructive) {
            onDelete(spot)
          }
        }
      case .coordinate(let coord):
        Button {
          onSave(coord)
        } label: {
          Label("保存", systemImage: "square.and.arrow.down.fill")
            .font(.subheadline.weight(.semibold))
        }
        .buttonStyle(.borderedProminent)
        .tint(.orange)
        .controlSize(.small)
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
