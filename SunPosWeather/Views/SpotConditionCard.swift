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
  /// 地点の現地タイムゾーン。`day` と `hour` はこのタイムゾーンでの日付・時刻
  let timeZone: TimeZone
  /// 画面が低いとき（iPhone の横向きなど）に余白を詰める
  let isCompact: Bool
  /// 未登録座標のプレビューをそのまま地点として登録する。previewSpot をそのまま渡すため、
  /// シミュレーターで探索した進行方向（`subjectAzimuth`）や取得済みの予報もそのまま引き継がれる
  let onSave: (ShootingSpot) -> Void
  let onDelete: (ShootingSpot) -> Void
  let onClose: () -> Void

  @Environment(\.modelContext) private var modelContext
  @AppStorage(ForecastSource.storageKey) private var forecastSource = ForecastSource.weatherKit
  /// 予報の欄は高さがあり、開いたままだと地図の太陽の線が見えにくい。閉じて始める
  @AppStorage("mapCardShowsForecast") private var showsForecast = false
  @State private var isLoading = false
  /// 未登録座標のプレビュー用に取得した予報。地点として保存されるまで SwiftData には入れない
  @State private var previewForecasts: [ForecastSample] = []
  /// プレビュー予報を取得した時刻。`ShootingSpot.lastFetchedAt` に相当するものが座標側には無いため持つ
  @State private var previewFetchedAt: Date?
  /// 未登録座標でも光線シミュレーターを見せるための仮の地点。`modelContext.insert` していないので
  /// SwiftData には存在しない（`spot.modelContext == nil` で判別できる）。ユーザーが「保存」を押すまでは
  /// この場限りのオブジェクトで、探索中の向き変更が登録値を壊すことはない
  @State private var previewSpot: ShootingSpot?
  @State private var conditionsHeight: CGFloat = 200
  /// 下にまだ続きがあるか
  @State private var hasMoreBelow = false
  @State private var showDatePicker = false
  @State private var showDeleteConfirm = false
  @State private var showRenameAlert = false
  @State private var editName = ""

  private var calendar: Calendar { .current(in: timeZone) }

  private var dateTime: Date {
    let cal = calendar
    var comps = cal.dateComponents([.year, .month, .day], from: day)
    let totalMinutes = Int((hour * 60).rounded())
    comps.hour = totalMinutes / 60
    comps.minute = totalMinutes % 60
    comps.second = 0
    return cal.date(from: comps) ?? day
  }

  /// 気象庁を選んでいる間は、手元に残っている WeatherKit の予報を使わない（提供元を混ぜない）
  private func weatherKitForecasts(of spot: ShootingSpot) -> [HourlyForecast] {
    forecastSource == .weatherKit ? spot.forecasts : []
  }

  private var condition: SunCondition {
    switch preview {
    case .spot(let spot):
      return SunConditionCalculator.condition(
        latitude: spot.latitude, longitude: spot.longitude, date: dateTime,
        forecast: SunConditionCalculator.nearestForecast(
          in: weatherKitForecasts(of: spot), at: dateTime)
      )
    case .coordinate(let coord):
      // 未登録の座標でもその場で取得した予報を使う。取得前・失敗時・予報範囲外は
      // nil のまま（0% ＝快晴ではない）
      return SunConditionCalculator.condition(
        latitude: coord.latitude, longitude: coord.longitude, date: dateTime,
        forecast: SunConditionCalculator.nearestForecast(in: previewForecasts, at: dateTime)
      )
    }
  }

  /// 年を含めない「7月23日(木)」形式の日付ラベル（並びは言語に従う）。
  /// 撮影地点の天気予報は当日から7日先までしか扱わないため、年をまたぐ選択自体が発生しない前提
  private var dayLabel: String {
    day.formatted(
      Date.FormatStyle(timeZone: timeZone).month(.abbreviated).day().weekday(.abbreviated))
  }

  /// 週間予報の日別要約。地点を探している段階では「今週どの日に行けるか」が先に来る。
  /// 登録済み地点は保存済みの forecasts、未登録座標はその場で取得したプレビューから畳む
  private var weeklySummaries: [DailyForecastSummary] {
    switch preview {
    case .spot(let spot):
      return WeeklyForecastDigest.summaries(
        from: weatherKitForecasts(of: spot), latitude: spot.latitude, longitude: spot.longitude,
        calendar: calendar)
    case .coordinate(let coord):
      return WeeklyForecastDigest.summaries(
        from: previewForecasts, latitude: coord.latitude, longitude: coord.longitude,
        calendar: calendar)
    }
  }

  /// 選んでいる日の日の出・日の入り。詳細画面の初期表示（稜線を考慮）と同じ値にそろえる
  private var sunTimes: SunTimes {
    switch preview {
    case .spot(let spot):
      return SolarCalculator.sunTimes(
        latitude: spot.latitude, longitude: spot.longitude, date: dateTime, timeZone: timeZone,
        sunriseRidge: spot.sunriseRidgeElevation, sunsetRidge: spot.sunsetRidgeElevation)
    case .coordinate(let coord):
      return SolarCalculator.sunTimes(
        latitude: coord.latitude, longitude: coord.longitude, date: dateTime, timeZone: timeZone)
    }
  }

  /// 予報の取得時刻。未登録座標は取得できた時点で「たった今」に相当する
  private var lastFetchedAt: Date? {
    if forecastSource == .jma { return simulatorSpot?.jmaForecast?.fetchedAt }
    switch preview {
    case .spot(let spot): return spot.lastFetchedAt
    case .coordinate: return previewForecasts.isEmpty ? nil : previewFetchedAt
    }
  }

  private var simulatorSpot: ShootingSpot? {
    switch preview {
    case .spot(let spot): return spot
    case .coordinate: return previewSpot
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: isCompact ? 4 : 8) {
      header

      // 画面が低いときは、地点名・閉じる・詳細のボタンを残して、間だけをスクロールさせる。
      // 予報の出典も、予報と一緒に必ず見えるようスクロールの外に置く
      ScrollView {
        conditions
          .onGeometryChange(for: CGFloat.self) {
            $0.size.height
          } action: {
            conditionsHeight = $0
          }
      }
      .scrollBounceBehavior(.basedOnSize)
      .onScrollGeometryChange(for: Bool.self) {
        $0.contentSize.height - $0.visibleRect.maxY > 4
      } action: {
        hasMoreBelow = $1
      }
      // 切れ目が行の間に当たると続きに気付けないので、下端をぼかす
      .mask {
        VStack(spacing: 0) {
          Color.black
          LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
            .frame(height: hasMoreBelow ? 16 : 0)
        }
      }
      .frame(maxHeight: conditionsHeight)

      switch forecastSource {
      case .weatherKit:
        WeatherAttributionView()
      case .jma:
        if let simulatorSpot {
          JMACredit(spot: simulatorSpot, day: day, calendar: calendar)
        }
      }

      // 登録済み地点はその実体を、未登録座標は仮の previewSpot をそのまま使う。
      // どちらも ShootingSpot なので、光線シミュレーター側は保存済みかどうかを気にしなくてよい
      if let simSpot = simulatorSpot {
        NavigationLink(destination: InteractiveSimulatorView(spot: simSpot, onSave: onSave)) {
          Label("詳細を見る（1日の推移）", systemImage: "sun.and.horizon")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.orange)
      }
    }
    .padding(isCompact ? 8 : 12)
    // `.background(.regularMaterial, in:)` だと、スクロール領域の中の `.secondary` の文字
    // （日の出入り・気象庁の発表元）が描かれないことがある（iOS 27.2 のシミュレータで確認）
    .background {
      RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.regularMaterial)
    }
    .shadow(radius: 8)
    .task(id: "\(preview.id)-\(forecastSource.rawValue)") {
      switch preview {
      case .spot(let spot):
        previewForecasts = []
        guard forecastSource == .weatherKit, isStale(spot) else { return }
        isLoading = true
        try? await WeatherService.refresh(spot: spot, context: modelContext)
        isLoading = false
      case .coordinate(let coord):
        // 別の座標の予報を残さないよう、取得前に必ず捨てる
        previewForecasts = []
        previewFetchedAt = nil
        // 既に previewSpot があれば使い回す。ここで毎回作り直すと、InteractiveSimulatorView で
        // 決めた進行方向（subjectAzimuth）が「詳細を見る→戻る→もう一度詳細を見る」のたびに
        // 消えてしまう（.task(id:) はビューの再表示のたびに再実行されうる）
        let spot =
          previewSpot
          ?? ShootingSpot(
            name: String(localized: "地点プレビュー"), latitude: coord.latitude, longitude: coord.longitude
          )
        previewSpot = spot
        guard forecastSource == .weatherKit else {
          // 切り替え前に取った WeatherKit の予報を、保存する地点へ持ち越さない
          spot.forecasts = []
          spot.lastFetchedAt = nil
          return
        }
        isLoading = true
        let result = try? await WeatherService.previewForecast(
          latitude: coord.latitude, longitude: coord.longitude)
        previewForecasts = result?.samples ?? []
        previewFetchedAt = previewForecasts.isEmpty ? nil : result?.fetchedAt
        spot.forecasts = previewForecasts.map { sample in
          HourlyForecast(
            time: sample.time, cloudCover: sample.cloudCover,
            precipitationProbability: sample.precipitationProbability,
            visibilityMeters: sample.visibilityMeters, conditionCode: sample.conditionCode)
        }
        spot.lastFetchedAt = previewFetchedAt
        isLoading = false
      }
    }
  }

  private var conditions: some View {
    VStack(alignment: .leading, spacing: isCompact ? 2 : 8) {
      if showsForecast, !weeklySummaries.isEmpty {
        WeeklyForecastStrip(summaries: weeklySummaries, selectedDay: $day, calendar: calendar)
      }

      HStack {
        Button {
          showDatePicker = true
        } label: {
          Label(dayLabel, systemImage: "calendar")
            .font(.subheadline)
            .lineLimit(1)
        }
        .layoutPriority(1)
        .popover(isPresented: $showDatePicker) {
          DatePicker("日付", selection: $day, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .environment(\.timeZone, timeZone)
            .frame(minWidth: 320, minHeight: 360)
            .padding()
            .presentationCompactAdaptation(.popover)
        }
        Spacer()
        // 予報がいつ時点のものかは、雲量の数字と同じ場所で見えないと意味がない
        ForecastFreshnessLabel(lastFetchedAt: lastFetchedAt)
        // 時差の表示は時刻の補足なので、横に並べず時刻の下に置く（英語では 1 行に収まらない）
        VStack(alignment: .trailing, spacing: 0) {
          Text(dateTime.shortTime(in: timeZone))
            .font(.system(.body, design: .monospaced))
            .foregroundStyle(.orange)
          if let note = timeZone.localTimeNote(at: dateTime) {
            Text(note)
              .font(.caption2)
              .foregroundStyle(.secondary)
          }
        }
        .lineLimit(1)
        .layoutPriority(1)
      }
      Slider(value: $hour, in: 0.0...23.75, step: 0.25)
        .tint(.orange)

      SunConditionSummaryBar(
        condition: condition,
        jmaDay: forecastSource == .jma
          ? simulatorSpot?.jmaForecast?.day(on: dateTime, calendar: calendar) : nil,
        isCompact: isCompact)
      HStack {
        if let sunrise = sunTimes.sunrise, let sunset = sunTimes.sunset {
          Label(
            "\(sunrise.shortTime(in: timeZone)) / \(sunset.shortTime(in: timeZone))",
            systemImage: "sunrise"
          )
          .foregroundStyle(.secondary)
        } else {
          Label("日の出入りなし", systemImage: "sunrise")
            .foregroundStyle(.secondary)
        }
        Spacer()
        Button {
          withAnimation { showsForecast.toggle() }
        } label: {
          HStack(spacing: 4) {
            Text(showsForecast ? "週間予報を閉じる" : "週間予報を開く")
            Image(systemName: showsForecast ? "chevron.down" : "chevron.up")
          }
        }
        // 予報が無いときは開いても何も出ない
        .disabled(forecastSource == .weatherKit && weeklySummaries.isEmpty)
      }
      .font(.caption)
      // 閉じていても外さない。予報の取得と、取得できないときの説明を受け持っている
      if forecastSource == .jma, let simulatorSpot {
        JMAForecastSection(
          spot: simulatorSpot, selectedDay: $day, calendar: calendar, isExpanded: showsForecast,
          showsCredit: false
        )
        // 取得中・区域選択の状態を、切り替えた先の地点に持ち越さない
        .id(simulatorSpot.id)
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
      case .coordinate:
        Image(systemName: "mappin.circle")
          .foregroundStyle(.secondary)
      }
      // 名前をタップして変える。未登録の座標でも previewSpot に付けておけば保存時に引き継がれる
      Button {
        editName = simulatorSpot?.name ?? ""
        showRenameAlert = true
      } label: {
        HStack(spacing: 4) {
          Text(simulatorSpot?.name ?? String(localized: "地点プレビュー"))
            .font(.headline)
            .lineLimit(1)
          Image(systemName: "pencil")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      .tint(.primary)
      .disabled(simulatorSpot == nil)
      .alert("地点名を編集", isPresented: $showRenameAlert) {
        TextField("地点名", text: $editName)
        Button("キャンセル", role: .cancel) {}
        Button("保存") { rename() }
      }

      Spacer()

      if isLoading {
        ProgressView()
      }

      switch preview {
      case .spot(let spot):
        Button {
          showDeleteConfirm = true
        } label: {
          Image(systemName: "trash.circle.fill")
            .font(.title2)
            .foregroundStyle(.red)
        }
        .confirmationDialog(
          "「\(spot.name)」を削除しますか？", isPresented: $showDeleteConfirm, titleVisibility: .visible
        ) {
          Button("削除", role: .destructive) {
            onDelete(spot)
          }
        }
      case .coordinate:
        if let previewSpot {
          Button {
            onSave(previewSpot)
          } label: {
            Label("保存", systemImage: "square.and.arrow.down.fill")
              .font(.subheadline.weight(.semibold))
          }
          .buttonStyle(.borderedProminent)
          .tint(.orange)
          .controlSize(.small)
        }
      }

      Button(action: onClose) {
        Image(systemName: "xmark.circle.fill")
          .font(.title2)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func rename() {
    let trimmed = editName.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty, let spot = simulatorSpot else { return }
    spot.name = trimmed
    // 未登録の previewSpot は SwiftData に無いので保存しない（保存ボタンで名前ごと登録される）
    if spot.modelContext != nil { try? modelContext.save() }
  }

  private func isStale(_ spot: ShootingSpot) -> Bool {
    guard let lastFetchedAt = spot.lastFetchedAt else { return true }
    return Date().timeIntervalSince(lastFetchedAt) > WeatherService.cacheInterval
  }
}
