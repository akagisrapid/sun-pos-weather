import CoreLocation
import MapKit
import SwiftData
import SwiftUI

/// 地点の光を「同時に」読むための統合画面。
///
/// **3D・俯瞰図・雲量チャートを一つの時間軸で束ねてあるのが要点。** 以前は 3D が別 sheet で
/// 独自の時刻スライダーを持っていたため、光の当たり方と雲量の推移を突き合わせられなかった。
/// ここでは時刻スライダー（と自動再生）がすべてを同時に動かす。
///
/// 操作系（日付・雲量チャート・時刻スライダー・再生）は下部に固定してある。時刻を動かしながら
/// 上の 3D と俯瞰図を見る画面なので、操作するたびにスクロールが必要では意味を成さない。
struct InteractiveSimulatorView: View {
  let spot: ShootingSpot
  /// 保存前のプレビュー地点をこの画面から保存するための委譲（`SpotConditionCard.onSave` と同じ関数）。
  /// 命名・forecasts の紐付けなど実際の保存手順は呼び出し元の `SpotMapView.quickSave` 1箇所に
  /// 集約したままにする（ここで作り直すと「地点N」の採番がもう1箇所に増える）。
  /// 既に保存済みの地点（`SpotListView` から開く場合）は渡さなくてよい
  var onSave: ((ShootingSpot) -> Void)? = nil

  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext
  @AppStorage(ForecastSource.storageKey) private var forecastSource = ForecastSource.weatherKit

  /// 年も持つ。月日だけだと年末に翌年1月を選んだとき、今年の1月（＝過去）を指してしまう
  @State private var selectedYear: Int
  @State private var selectedMonth: Int
  @State private var selectedDay: Int
  @State private var selectedHour: Double
  @State private var mapPosition: MapCameraPosition
  @State private var isPlaying = false
  @State private var showRenameAlert = false
  @State private var editName = ""
  @State private var showDeleteConfirm = false
  /// 画面を開いたあとにこの画面自体から保存した場合、`spot.modelContext` の更新を
  /// SwiftUI が追跡しない可能性があるため、保存済みかどうかはこのフラグで明示的に持つ
  @State private var isSaved: Bool
  @State private var isFetchingWeather = false

  /// 3D で見ている方向。**これがそのままカメラ向きの定義**で、俯瞰図のカメラ位置と
  /// 順光・逆光の判定にも同じ値が渡る。3D を回すと図と文言が一斉に追従する。
  /// 地点への保存は明示ボタンに分けてある（覗き回しただけで登録値が変わると困るため）
  @State private var viewAzimuth: Double
  /// 見下ろし角の既定はアイレベル寄り。線路脇に立って構えたときの見え方に近づけ、
  /// 空と地平線も画面に入れる（下限は `Train3DScene` の 5°）。影を真上から読みたいときはドラッグで上げる
  @State private var viewPitch: Double = 8
  /// レンズの焦点距離（35mm 判換算）。3D の画角と俯瞰図の扇に同じ値が効くので、
  /// 「200mm ならこの柱は画角の外」といった判断がその場でできる。
  /// **地点には保存しない** — レンズは現地で持ち替えるもので、地点の属性ではない
  @State private var focalLength: Double = 50
  /// カメラ向き未設定の地点は `viewAzimuth` が便宜上 0°（真北）から始まる。回す前にその値を
  /// 「順光・逆光」の根拠にすると、地点一覧の「カメラ向き未設定」表示と食い違う
  /// （同じ地点・同じ時刻なのに片方は「わからない」、もう片方は「順光」と言うことになる）。
  /// 実際に回して向きを探し始めた時点でだけ、その向きを根拠にした表示に切り替える
  @State private var hasRotatedView = false

  /// 被写体の進行方向。1日の光の推移を見ながらこの画面で決められるようにしてある
  /// （順光になる時刻・向きを見比べるには、時刻を動かしながら向きも動かせる必要がある）。
  /// スライダー・地図タップとも動かすたびに即 `spot` へ保存する（ロックは無い）
  @State private var subjectAzimuth: Double

  /// この画面のシミュレーションに稜線遮蔽（`spot.sunriseRidgeElevation` / `sunsetRidgeElevation`）
  /// を反映するか。地点には保存しない — 「稜線ありなし」を見比べるための、この画面だけの
  /// 探索用スイッチ（`focalLength` と同じ扱い）
  @State private var considersRidge = true

  /// 進行方向（スライダー＋地図）のアコーディオン。向きは開いて最初に決めれば済むので、
  /// まだ決めていない保存前のプレビュー地点では開いて始め、保存済みの地点では閉じて始める
  /// （閉じればすぐ 3D と俯瞰図で光の回り方を見られる）
  @State private var isDirectionExpanded: Bool

  /// 下部の雲量チャート（と入射区分の文言）を出すか。畳むと日付と時刻スライダーだけになり、
  /// 上の 3D と俯瞰図を広く見られる。時刻は畳んでもスライダーで同じように動かせる
  @State private var isChartExpanded = true

  /// 稜線の手入力（ステッパー）のアコーディオン。ふだんは自動推定で足りるので閉じて始める
  @State private var isRidgeAdjustExpanded = false

  /// 日付が変わったときだけ計算し直す。時刻を動かすたびに 96 点分の太陽位置を
  /// 計算し直していると、自動再生が目に見えて重くなる
  @State private var dailyConditions: [SunCondition] = []
  @State private var sunTimes = SunTimes(sunrise: nil, sunset: nil)
  @State private var goldenHourWindows: [DateInterval] = []

  /// 自動再生の 1 ステップ。0.25 時間 × 96 ステップで 1 日をおよそ 9 秒で回る
  private let playbackStep: Double = 0.25
  private let playbackInterval: Duration = .milliseconds(90)

  /// 選べる焦点距離（35mm 判換算）。広角・標準・中望遠・望遠を 1 本ずつという粒度で、
  /// 刻みを細かくしても画角の扇の違いが読み取れないので増やさない
  private static let focalLengths: [Double] = [24, 35, 50, 85, 200]

  init(spot: ShootingSpot, onSave: ((ShootingSpot) -> Void)? = nil) {
    self.spot = spot
    self.onSave = onSave
    let now = Date()
    // 「いま」は地点の現地時刻で数える（端末が東京でも、ロンドンの地点ならロンドンの現在時刻から始める）
    let cal = spot.calendar
    _selectedHour = State(initialValue: cal.hourValue(of: now))
    _selectedYear = State(initialValue: cal.component(.year, from: now))
    _selectedMonth = State(initialValue: cal.component(.month, from: now))
    _selectedDay = State(initialValue: cal.component(.day, from: now))
    // 3D は必ずどこかから見るので視点自体は値を持つ。未設定の地点は北から見て始め、
    // 「この向きをカメラ向きに」で決めさせる（未設定のまま回している間は保存ボタンが出続ける）
    _viewAzimuth = State(initialValue: spot.cameraAzimuth ?? 0)
    _subjectAzimuth = State(initialValue: spot.subjectAzimuth)
    _isSaved = State(initialValue: spot.modelContext != nil)
    _isDirectionExpanded = State(initialValue: spot.modelContext == nil)
    let coord = CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)
    _mapPosition = State(
      initialValue: .region(
        MKCoordinateRegion(center: coord, latitudinalMeters: 600, longitudinalMeters: 600)
      ))
  }

  // MARK: - Computed

  private var spotCoord: CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)
  }

  private var maxDayForMonth: Int {
    var c = DateComponents()
    c.year = selectedYear
    c.month = selectedMonth
    if let d = spot.calendar.date(from: c) {
      return spot.calendar.range(of: .day, in: .month, for: d)?.count ?? 31
    }
    return 31
  }

  private var currentDate: Date {
    let totalMin = Int(selectedHour * 60)
    return spot.calendar.date(
      byAdding: .minute, value: totalMin, to: dayStart) ?? dayStart
  }

  private var dayStart: Date {
    var c = DateComponents()
    c.year = selectedYear
    c.month = selectedMonth
    c.day = min(selectedDay, maxDayForMonth)
    c.hour = 0
    c.minute = 0
    c.second = 0
    return spot.calendar.date(from: c) ?? Date()
  }

  /// 日別の再計算をやり直す条件。予報の取得が後から完了した場合も拾えるよう件数を含める。
  /// `considersRidge` と稜線の値そのものも含めるのは、`sunTimes`（recomputeDay 内で計算・
  /// キャッシュしている）がトグルの切り替えや自動推定での変更を拾わず、
  /// 古い日の出入り時刻のまま残ってしまうため
  private var dayKey: String {
    "\(selectedYear)-\(selectedMonth)-\(min(selectedDay, maxDayForMonth))"
      + "-\(weatherKitForecasts.count)-\(considersRidge)"
      + "-\(spot.sunriseRidgeElevation)-\(spot.sunsetRidgeElevation)"
      + "-\(spot.timeZone.identifier)"
  }

  /// 気象庁を選んでいる間は、手元に残っている WeatherKit の予報を使わない（提供元を混ぜない）
  private var weatherKitForecasts: [HourlyForecast] {
    forecastSource == .weatherKit ? spot.forecasts : []
  }

  private var condition: SunCondition {
    SunConditionCalculator.condition(
      latitude: spot.latitude, longitude: spot.longitude, date: currentDate,
      forecast: SunConditionCalculator.nearestForecast(in: weatherKitForecasts, at: currentDate)
    )
  }

  /// 光の入射区分は 3D で見ている向きを基準に取る。3D を回すと順光・逆光の文言も追従し、
  /// 「いまこの向きから撮ったらどうなるか」がそのまま読める。ただしカメラ向きが未設定で
  /// まだ一度も回していない間は、始点の 0° を根拠に語らせない（`hasRotatedView` 参照）
  private var displayedCameraAzimuth: Double? {
    guard spot.cameraAzimuth != nil || hasRotatedView else { return nil }
    return viewAzimuth
  }

  /// 地点に稜線の値が入っているか。0（既定値）は「未入力」で、トグルを出しても
  /// 意味のある切り替えにならないため、UI ごと出さない
  private var hasRidgeData: Bool {
    spot.sunriseRidgeElevation > 0 || spot.sunsetRidgeElevation > 0
  }

  /// 現在時刻の太陽が、地点の稜線（山・ビルなどの遮蔽物）に隠れているか。
  /// `spot.sunriseRidgeElevation` / `sunsetRidgeElevation` をそのまま流用する。
  /// `considersRidge` が false の間は常に false（＝稜線なしとして描く）
  private var isOccludedByRidge: Bool {
    guard considersRidge else { return false }
    return LightGeometry.isOccludedByRidge(
      sunAzimuth: condition.sunAzimuth, sunElevation: condition.sunElevation,
      sunriseRidge: spot.sunriseRidgeElevation, sunsetRidge: spot.sunsetRidgeElevation)
  }

  private var illumination: LightGeometry.Illumination {
    LightGeometry.illumination(
      cameraAzimuth: displayedCameraAzimuth,
      sunAzimuth: condition.sunAzimuth,
      sunElevation: condition.sunElevation,
      isOccludedByRidge: isOccludedByRidge)
  }

  /// 焦点距離から求める水平画角。35mm 判の横幅 36mm を基準にする。
  /// 3D のカメラと俯瞰図の扇が同じ値を使うことで、「3D で見えている範囲」と
  /// 「真上から見た画角」が同じレンズの話になる
  private var fovDegrees: Double {
    2 * atan(18 / focalLength) * 180 / .pi
  }

  /// 光の入射区分が続く時間帯。3D を回すとカメラ向きが変わり区分も変わるので、
  /// 日別の再計算（`recomputeDay`）には載せず都度求める（太陽位置の計算は伴わない）
  private var incidenceWindows: [IncidenceWindow] {
    SunConditionCalculator.incidenceWindows(
      in: dailyConditions, cameraAzimuth: displayedCameraAzimuth,
      sunriseRidge: considersRidge ? spot.sunriseRidgeElevation : 0,
      sunsetRidge: considersRidge ? spot.sunsetRidgeElevation : 0)
  }

  /// いま選んでいる時刻を含む時間帯。**「この光がいつまで続くか」がスライダーを
  /// 動かさずに読める**ようにするためのもので、順光だけを抜き出して並べたりはしない
  /// （逆光を待つ人にとっては逆光の時間帯が同じだけ重要）
  private var currentIncidenceWindow: IncidenceWindow? {
    incidenceWindows.first { $0.interval.contains(currentDate) }
  }

  /// 影が実際に何メートル伸びるか。高さの代表値を置けないジャンル（風景）と、
  /// 影そのものが出ない曇天では出さない（俯瞰図が影を描くかどうかと同じ区分で判断する）
  private var shadowLengthText: String? {
    guard
      LightGeometry.shadowSharpness(
        cloudCover: condition.cloudCover, isOccludedByRidge: isOccludedByRidge) != .absent,
      let shadow = LightGeometry.shadowLength(
        sunElevation: condition.sunElevation,
        subjectHeightMeters: spot.genre.subjectHeightMeters)
    else { return nil }
    let value = shadow.meters.lengthText()
    return shadow.isCapped ? String(localized: "\(value) 以上") : value
  }

  /// 3D で回した向きが、地点に登録されたカメラ向きと違うか。
  /// 未設定の地点は常に「未保存」＝保存ボタンを出し続ける（決めさせるのがこの画面の役目）
  private var hasUnsavedCameraAzimuth: Bool {
    guard let saved = spot.cameraAzimuth else { return true }
    return LightGeometry.angularDifference(viewAzimuth, saved) >= 0.5
  }

  /// 保存前のプレビュー（地図タップ直後）から来た spot は modelContext に未登録。
  /// その場合はまだ「壊すべき登録値」が無いので、進行方向もカメラ向きもこの画面で動かした値を
  /// そのまま spot に書き込んでよい（地点として保存すれば一緒に引き継がれる）
  private var canPersistToSpot: Bool { isSaved }

  private var weeklySummaries: [DailyForecastSummary] {
    WeeklyForecastDigest.summaries(
      from: weatherKitForecasts, latitude: spot.latitude, longitude: spot.longitude,
      calendar: spot.calendar)
  }

  /// 週間予報のチップ用。この画面は日付を年・月・日の3つで持つので、Date との間を橋渡しする
  private var selectedDayBinding: Binding<Date> {
    Binding(
      get: { dayStart },
      set: { day in
        let cal = spot.calendar
        selectedYear = cal.component(.year, from: day)
        selectedMonth = cal.component(.month, from: day)
        selectedDay = cal.component(.day, from: day)
      })
  }

  private var subjectEndCoord: CLLocationCoordinate2D {
    spotCoord.offset(bearing: subjectAzimuth, meters: 280)
  }

  // MARK: - Body

  var body: some View {
    ScrollView {
      VStack(spacing: 14) {
        // ジャンルが軸・3Dモデルの有無を決めるので、進行方向より先に選ばせる
        genreSection
        // 進行方向は光の当たり方の前提になるので、画面を開いたらまずここで決めさせる
        subjectDirectionSection
        sceneSection
        // 地図のカードと同じ週間予報。チップで日付を切り替えると画面全体がその日になる
        if !weeklySummaries.isEmpty {
          WeeklyForecastStrip(
            summaries: weeklySummaries, selectedDay: selectedDayBinding, calendar: spot.calendar
          )
          .padding(.horizontal)
        }
        if forecastSource == .jma {
          JMAForecastSection(
            spot: spot, selectedDay: selectedDayBinding, calendar: spot.calendar
          )
          .padding(.horizontal)
        }
        summarySection
        // 軸を持つジャンルでは地図は進行方向のアコーディオンの中にある
        if spot.genre.subjectAxisLabel == nil {
          mapSection.padding(.horizontal)
        }
        canvasSection
        yearlyLightLink
        if forecastSource == .weatherKit { WeatherAttributionView() }
      }
      .padding(.bottom, 10)
      .frame(maxWidth: Layout.contentMaxWidth)
      .frame(maxWidth: .infinity)
    }
    .safeAreaInset(edge: .bottom) { playbackBar }
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .principal) {
        VStack(spacing: 1) {
          Text(spot.name)
            .font(.headline)
          Text(
            verbatim:
              currentDate.formatted(
                Date.FormatStyle(timeZone: spot.timeZone).month(.abbreviated).day().hour()
                  .minute())
          )
          .font(.caption)
          .foregroundStyle(.orange)
        }
      }
      // 保存前のプレビュー地点には出さない（名前は保存時に採番される）
      if canPersistToSpot {
        ToolbarItem(placement: .navigationBarTrailing) {
          Button {
            editName = spot.name
            showRenameAlert = true
          } label: {
            Label("編集", systemImage: "pencil")
          }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
          Button(role: .destructive) {
            showDeleteConfirm = true
          } label: {
            Label("削除", systemImage: "trash")
          }
          .tint(.red)
        }
      } else if let onSave {
        // 地図に戻らなくても、探索した進行方向・稜線・予報をそのまま持ってこの画面から保存できる
        ToolbarItem(placement: .navigationBarTrailing) {
          Button {
            onSave(spot)
            isSaved = true
          } label: {
            Label("保存", systemImage: "square.and.arrow.down")
          }
        }
      }
    }
    .task(id: dayKey) { recomputeDay() }
    .task { await resolveTimeZone() }
    .task { await autoEstimateRidgeIfNeeded() }
    .task(id: isPlaying) { await runPlayback() }
    // 向きとジャンルはこの画面で直接変えられ、稜線は自動推定されるので、編集は名前だけ
    .alert("地点名を編集", isPresented: $showRenameAlert) {
      TextField("地点名", text: $editName)
      Button("キャンセル", role: .cancel) {}
      Button("保存") {
        let trimmed = editName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        spot.name = trimmed
        try? modelContext.save()
      }
    }
    .confirmationDialog(
      "「\(spot.name)」を削除しますか？", isPresented: $showDeleteConfirm, titleVisibility: .visible
    ) {
      Button("削除", role: .destructive) {
        modelContext.delete(spot)
        try? modelContext.save()
        dismiss()
      }
    }
  }

  // MARK: - 3D

  /// 被写体への光の当たり方。俯瞰図が「どちらから」を示すのに対し、こちらは
  /// 「面がどう照らされるか」を示す。両方を同じ時刻で並べることがこの画面の目的
  private var sceneSection: some View {
    Train3DScene(
      genre: spot.genre,
      subjectAzimuth: subjectAzimuth,
      sunAzimuth: condition.sunAzimuth,
      sunElevation: condition.sunElevation,
      cloudCover: condition.cloudCover,
      isOccludedByRidge: isOccludedByRidge,
      fovDegrees: fovDegrees,
      viewAzimuth: $viewAzimuth,
      viewPitch: $viewPitch
    )
    .frame(height: 260)
    .background(
      SkyPalette.backgroundGradient(
        for: condition.sunElevation, cloudCover: condition.cloudCover)
    )
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    .overlay(alignment: .topLeading) { headingBadge }
    .overlay(alignment: .bottomLeading) { focalLengthPicker }
    .overlay(alignment: .bottomTrailing) { saveCameraButton }
    .padding(.horizontal)
    .onChange(of: viewAzimuth) { hasRotatedView = true }
  }

  private var headingBadge: some View {
    CameraHeadingBadge(azimuth: viewAzimuth)
      .padding(10)
  }

  /// レンズを持ち替える。3D の見え方と俯瞰図の扇が同時に変わるので、
  /// 「その時刻・その天気でファインダーにどう入るか」がこの一つの選択で読める
  private var focalLengthPicker: some View {
    Menu {
      Picker("焦点距離", selection: $focalLength) {
        ForEach(Self.focalLengths, id: \.self) { value in
          Text("\(Int(value))mm").tag(value)
        }
      }
    } label: {
      Label("\(Int(focalLength))mm", systemImage: "camera.aperture")
        .font(.caption2.bold())
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
    }
    .buttonStyle(.plain)
    .padding(10)
  }

  /// 覗き回しただけで登録値が変わっては困るので、保存は明示ボタンに分ける
  @ViewBuilder
  private var saveCameraButton: some View {
    if hasUnsavedCameraAzimuth {
      Button {
        saveCameraAzimuth()
      } label: {
        Label("この向きをカメラ向きに", systemImage: "square.and.arrow.down")
          .font(.caption2.bold())
          .padding(.horizontal, 8)
          .padding(.vertical, 5)
          .background(.ultraThinMaterial, in: Capsule())
      }
      .buttonStyle(.plain)
      .padding(10)
    }
  }

  /// 進行方向と同じ扱い。未登録プレビューでも spot に書いておけば「地図タップ → 3D で向きを
  /// 合わせる → 保存」で引き継がれる（context への保存だけが登録済み地点限定）
  private func saveCameraAzimuth() {
    spot.cameraAzimuth = LightGeometry.normalizedAzimuth(viewAzimuth)
    if canPersistToSpot { try? modelContext.save() }
  }

  // MARK: - Summary

  private var summarySection: some View {
    VStack(spacing: 8) {
      SunConditionSummaryBar(
        condition: condition,
        jmaDay: forecastSource == .jma
          ? spot.jmaForecast?.day(on: currentDate, calendar: spot.calendar) : nil)

      HStack(alignment: .firstTextBaseline) {
        Label(
          LightGeometry.description(
            illumination: illumination, cloudCover: condition.cloudCover,
            visibilityMeters: condition.visibilityMeters,
            publishesCloudCover: forecastSource.publishesCloudCover),
          systemImage: condition.isBelowHorizon ? "moon.stars" : "sun.max.fill"
        )
        .font(.caption.bold())
        .foregroundStyle(
          condition.isBelowHorizon ? .indigo : (illumination.hasDirectSun ? .orange : .secondary))
        Spacer()
        // この画面の数字はすべて予報由来なので、いつ時点のものかを同じ視界に置く。
        // 保存前のプレビュー地点は上位の画面が自動取得するので、ここでは触らせない
        // （SwiftData 未登録の spot に対して WeatherService.refresh を呼ぶと context に
        // 書き込んでしまい、「保存するまで SwiftData に存在しない」という前提が崩れる）
        // 気象庁の発表予報の取得時刻は `JMAForecastSection` が出す
        if forecastSource == .jma {
          EmptyView()
        } else if canPersistToSpot {
          Button {
            Task { await fetchWeather() }
          } label: {
            if isFetchingWeather {
              ProgressView().controlSize(.mini)
            } else {
              ForecastFreshnessLabel(lastFetchedAt: spot.lastFetchedAt)
            }
          }
          .disabled(isFetchingWeather)
        } else {
          ForecastFreshnessLabel(lastFetchedAt: spot.lastFetchedAt)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      ridgeSection

      // 図の中の影は「被写体の何倍か」でしか読めない。実寸で言えると、線路脇の柵や
      // ホームの縁まで影が届くかがその場で分かる。高さは仮定値なので基準も併記する
      if let shadowLengthText, let height = spot.genre.subjectHeightMeters {
        Text("影の長さ 約\(shadowLengthText)（高さ \(height.lengthText()) 基準）")
          .font(.caption2)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .padding(.horizontal)
  }

  private func fetchWeather() async {
    isFetchingWeather = true
    try? await WeatherService.refresh(spot: spot, context: modelContext)
    isFetchingWeather = false
  }

  /// 稜線の自動推定と手入力を並べる。推定は目安なので、その場で手で直せる位置に置く。
  /// 稜線の値が無い地点ではトグルを出しても切り替えられるものが無いので出さない
  private var ridgeSection: some View {
    VStack(alignment: .leading, spacing: 6) {
      if hasRidgeData {
        Toggle("稜線を考慮", isOn: $considersRidge)
          .font(.caption2)
          .tint(.orange)
      }
      RidgeEstimateButton(latitude: spot.latitude, longitude: spot.longitude) { estimate in
        applyRidgeEstimate(estimate)
      }
      DisclosureGroup(isExpanded: $isRidgeAdjustExpanded) {
        ridgeStepper(String(localized: "日の出側の稜線"), elevation: \.sunriseRidgeElevation)
        ridgeStepper(String(localized: "日の入り側の稜線"), elevation: \.sunsetRidgeElevation)
      } label: {
        Text("稜線の微調整")
          .font(.caption2)
      }
      .tint(.orange)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// 稜線の仰角の手入力。0 は「遮蔽なし」。範囲は自動推定の丸め（0...30）に合わせる
  private func ridgeStepper(
    _ label: String, elevation: ReferenceWritableKeyPath<ShootingSpot, Double>
  ) -> some View {
    Stepper(
      value: Binding(
        get: { spot[keyPath: elevation] },
        set: {
          spot[keyPath: elevation] = $0
          considersRidge = true
          if canPersistToSpot { try? modelContext.save() }
        }),
      in: 0...30
    ) {
      HStack {
        Text(label)
        Spacer()
        Text(
          spot[keyPath: elevation] > 0
            ? String(format: "%.0f°", spot[keyPath: elevation]) : String(localized: "遮蔽なし")
        )
        .monospacedDigit()
        .foregroundStyle(spot[keyPath: elevation] > 0 ? .orange : .secondary)
      }
      .font(.caption2)
    }
  }

  /// 自動推定した稜線を地点へ反映する。覗き回すだけでは動かない進行方向・カメラ向きと違い、
  /// 明示的にボタンを押した結果なので `WeatherService.refresh` と同じく直接書き込む
  private func applyRidgeEstimate(_ estimate: TerrainElevationService.RidgeEstimate) {
    spot.sunriseRidgeElevation = min(30, max(0, estimate.sunriseRidgeElevation.rounded()))
    spot.sunsetRidgeElevation = min(30, max(0, estimate.sunsetRidgeElevation.rounded()))
    considersRidge = true
    if canPersistToSpot { try? modelContext.save() }
  }

  /// 画面を開いた時点で稜線がまだ無ければ自動推定して反映する。手動のボタンを
  /// 押さなくても、開いた瞬間から稜線を考慮した光の当たり方が見られるようにする。
  /// 取得に失敗しても（電波状況など）ボタンは残るので、ここでは黙って諦める
  private func autoEstimateRidgeIfNeeded() async {
    guard !hasRidgeData else { return }
    guard
      let estimate = try? await TerrainElevationService.estimateRidge(
        latitude: spot.latitude, longitude: spot.longitude)
    else { return }
    applyRidgeEstimate(estimate)
  }

  // MARK: - ジャンル

  /// 3Dモデル・軸の有無を決めるジャンル。編集シートを開かなくてもこの画面から
  /// 切り替えられるようにし、3D と俯瞰図に即反映させる（進行方向の自動保存と同じ扱い）
  private var genreSection: some View {
    HStack {
      Picker("ジャンル", selection: genreBinding) {
        ForEach(SpotGenre.allCases) { g in
          Label(g.label, systemImage: g.icon).tag(g)
        }
      }
      .pickerStyle(.menu)
      Spacer()
    }
    .padding(.horizontal)
  }

  private var genreBinding: Binding<SpotGenre> {
    Binding(
      get: { spot.genre },
      set: { newGenre in
        spot.genre = newGenre
        if canPersistToSpot { try? modelContext.save() }
      }
    )
  }

  // MARK: - 進行方向

  /// 軸を持たないジャンル（風景）には向ける方位が存在しないので出さない
  @ViewBuilder
  private var subjectDirectionSection: some View {
    if let axisLabel = spot.genre.subjectAxisLabel {
      DisclosureGroup(isExpanded: $isDirectionExpanded) {
        VStack(spacing: 8) {
          // ロックは無い。動かすたびに（ドラッグ終了時に）即 spot へ保存する
          Slider(value: $subjectAzimuth, in: 0...359, step: 1) { editing in
            if !editing { saveSubjectAzimuth() }
          }
          .tint(spot.genre.axisColor)
          mapSection
        }
      } label: {
        HStack {
          Label(axisLabel, systemImage: spot.genre.subjectAxisIcon)
            .font(.caption.bold())
            .foregroundStyle(spot.genre.axisColor)
          Text(String(format: "%.0f°", subjectAzimuth))
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(.secondary)
          Spacer()
        }
      }
      .padding(.horizontal)
    }
  }

  private func saveSubjectAzimuth() {
    spot.subjectAzimuth = LightGeometry.normalizedAzimuth(subjectAzimuth)
    if canPersistToSpot { try? modelContext.save() }
  }

  // MARK: - 俯瞰図

  private var canvasSection: some View {
    SimulatorCanvas(
      genre: spot.genre,
      subjectAzimuth: subjectAzimuth,
      // 3D で見ている向きをそのまま渡す。俯瞰図のカメラと画角の扇が 3D の視点に追従し、
      // 「上の 3D で見ている絵を、真上から見るとこうなる」という関係になる
      // （未回転の未設定地点は nil のままにして、俯瞰図にもカメラと扇を描かせない）
      cameraAzimuth: displayedCameraAzimuth,
      sunAzimuth: condition.sunAzimuth,
      sunElevation: condition.sunElevation,
      cloudCover: condition.cloudCover,
      isOccludedByRidge: isOccludedByRidge,
      // 3D と同じレンズで扇を描く。上の 3D に写っている範囲がそのまま扇の中身になる
      fovDegrees: fovDegrees,
      // 実寸の影は円盤の下に敷いた地図の上で読む
      mapCenter: spotCoord,
      publishesCloudCover: forecastSource.publishesCloudCover
    )
    .aspectRatio(1, contentMode: .fit)
    .padding(.horizontal, 40)
  }

  /// 年間の光の巡り（月 × 時刻）へ。**この画面の 1 本の時間軸には混ぜない** — 軸が
  /// 日の中の時刻ではなく月になるので、同じ絵に重ねると連動しているように読めてしまう
  private var yearlyLightLink: some View {
    NavigationLink {
      YearlyLightView(spot: spot, year: selectedYear, cameraAzimuth: displayedCameraAzimuth)
    } label: {
      Label("年間の光の巡りを見る", systemImage: "calendar")
        .font(.subheadline)
    }
    .buttonStyle(.bordered)
  }

  // MARK: - Map

  private var mapSection: some View {
    VStack(alignment: .leading, spacing: 4) {
      // 度数のスライダーだけでは実際の線路・滑走路がどちらを向いているか分からない。
      // 衛星・地図上でタップした方向をそのまま進行方向にできるようにする
      if spot.genre.subjectAxisLabel != nil {
        Text("地図をタップして進行方向を設定")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
      MapReader { proxy in
        Map(position: $mapPosition) {
          Annotation("", coordinate: spotCoord) {
            ZStack {
              Circle().fill(Color.orange).frame(width: 22, height: 22)
              Image(systemName: "camera.fill").font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
            }
            .shadow(radius: 3)
          }
          if let axisLabel = spot.genre.subjectAxisLabel {
            MapPolyline(coordinates: [spotCoord, subjectEndCoord])
              .stroke(spot.genre.axisColor, lineWidth: 3)
            Annotation("", coordinate: subjectEndCoord) {
              DirectionLabel(text: axisLabel, color: spot.genre.axisColor)
            }
          }
        }
        .mapStyle(.standard(elevation: .realistic))
        .mapControls {
          MapCompass()
          MapScaleView()
        }
        .onTapGesture { point in
          guard spot.genre.subjectAxisLabel != nil,
            let tapped = proxy.convert(point, from: .local)
          else { return }
          subjectAzimuth = spotCoord.bearing(to: tapped)
          saveSubjectAzimuth()
        }
      }
      .frame(height: 210)
      .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
  }

  // MARK: - 下部固定の操作系

  private var playbackBar: some View {
    VStack(spacing: 8) {
      HStack(spacing: 2) {
        Picker("月", selection: $selectedMonth) {
          ForEach(1...12, id: \.self) { m in Text(spot.calendar.shortMonthSymbols[m - 1]).tag(m) }
        }
        .pickerStyle(.menu)
        Picker("日", selection: $selectedDay) {
          ForEach(1...maxDayForMonth, id: \.self) { d in Text("\(d)日").tag(d) }
        }
        .pickerStyle(.menu)

        Spacer()

        if let sunrise = sunTimes.sunrise, let sunset = sunTimes.sunset {
          Label(
            "\(sunrise.shortTime(in: spot.timeZone)) / \(sunset.shortTime(in: spot.timeZone))",
            systemImage: "sunrise"
          )
          .font(.caption)
          .foregroundStyle(.secondary)
        } else {
          Label("日の出入りなし", systemImage: "sunrise")
            .font(.caption)
            .foregroundStyle(.secondary)
        }

        Button {
          withAnimation { isChartExpanded.toggle() }
        } label: {
          Image(systemName: isChartExpanded ? "chevron.down" : "chevron.up")
            .foregroundStyle(.secondary)
            .padding(.leading, 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isChartExpanded ? Text("雲量グラフを畳む") : Text("雲量グラフを開く"))
      }
      .font(.subheadline)

      if isChartExpanded {
        // 「いまの光がいつまで続くか」。時刻を送って境目を探さずに済むよう、
        // 選んでいる時刻を含む時間帯だけを、帯と同じ色で言葉にする
        if let window = currentIncidenceWindow {
          Text(
            "\(window.group.label)  \(window.interval.start.shortTime(in: spot.timeZone)) – \(window.interval.end.shortTime(in: spot.timeZone))"
          )
          .font(.caption.bold())
          .foregroundStyle(window.group.color)
          .frame(maxWidth: .infinity, alignment: .leading)
        }

        DailyCloudChart(
          conditions: dailyConditions, selectedHour: $selectedHour, sunTimes: sunTimes,
          goldenHourWindows: goldenHourWindows, incidenceWindows: incidenceWindows,
          calendar: spot.calendar,
          // チャートを直接つまんだときは、再生が値を奪い返さないよう止める
          onScrub: { isPlaying = false }
        )
      }

      HStack(spacing: 12) {
        Button {
          isPlaying.toggle()
        } label: {
          Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
            .font(.title)
            .foregroundStyle(.orange)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? Text("自動再生を止める") : Text("1日の光の変化を再生"))

        Slider(value: $selectedHour, in: 0.0...23.75, step: 0.25) { editing in
          if editing { isPlaying = false }
        }
        .tint(.orange)

        // 12 時間制では「9:45 AM」と「10:45 PM」で幅が変わり、再生中にスライダーが伸び縮みする。
        // 最も長くなる時刻で幅を確保しておく
        ZStack(alignment: .trailing) {
          Text(widestTimeString).hidden()
          Text(timeString)
        }
        .font(.system(.body, design: .monospaced))
        .foregroundStyle(.orange)
        .lineLimit(1)
      }
      // 端末と時差のある地点では、時刻が現地のものであることを明示する
      if let note = spot.timeZone.localTimeNote(at: currentDate) {
        Text(note)
          .font(.caption2)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
    }
    .padding(.horizontal)
    .padding(.vertical, 10)
    // iPad では中身だけを 1 カラム幅に絞る。背景は画面の端まで伸ばす（途中で切れた帯に見えるため）
    .frame(maxWidth: Layout.contentMaxWidth)
    .frame(maxWidth: .infinity)
    .background(.regularMaterial)
  }

  // MARK: - 再生

  /// 時刻を自動で送る。光の向き・影の長さ・空の色・3D の陰影・チャートのカーソルが
  /// 一斉に動くことで、「時刻が変わると光がどう変わるか」を説明なしに見せる
  private func runPlayback() async {
    guard isPlaying else { return }
    while !Task.isCancelled {
      try? await Task.sleep(for: playbackInterval)
      guard !Task.isCancelled, isPlaying else { return }
      // 一日の終わりまで来たら頭に戻す（繰り返し眺められるようにする）
      selectedHour = selectedHour >= 23.75 ? 0 : selectedHour + playbackStep
    }
  }

  private var widestTimeString: String {
    let widest = spot.calendar.date(bySettingHour: 22, minute: 45, second: 0, of: dayStart)
    return (widest ?? dayStart).shortTime(in: spot.timeZone)
  }

  // MARK: - タイムゾーン

  /// タイムゾーン未取得の地点（旧バージョンで登録した地点など）は、開いた時点で引く。
  /// 引けたら「いま」を現地時刻で選び直す。端末の時刻のまま残すと、時差のぶん違う時刻を見せてしまう
  private func resolveTimeZone() async {
    guard spot.timeZoneIdentifier == nil else { return }
    await spot.resolveTimeZoneIfNeeded()
    guard spot.timeZoneIdentifier != nil else { return }
    let now = Date()
    let cal = spot.calendar
    selectedYear = cal.component(.year, from: now)
    selectedMonth = cal.component(.month, from: now)
    selectedDay = cal.component(.day, from: now)
    selectedHour = cal.hourValue(of: now)
  }

  // MARK: - 日別の再計算

  private func recomputeDay() {
    let start = dayStart
    let cal = spot.calendar
    dailyConditions = (0..<96).compactMap { index in
      guard let time = cal.date(byAdding: .minute, value: index * 15, to: start) else { return nil }
      return SunConditionCalculator.condition(
        latitude: spot.latitude, longitude: spot.longitude, date: time,
        forecast: SunConditionCalculator.nearestForecast(in: weatherKitForecasts, at: time)
      )
    }
    // トグルを切ったのに日の出・日の入り時刻だけ稜線を考慮したままだと、
    // 「その時刻には太陽が出ているはず」なのに直射光の絵だけ無い、という食い違いになる
    sunTimes = SolarCalculator.sunTimes(
      latitude: spot.latitude, longitude: spot.longitude, date: start,
      timeZone: spot.timeZone,
      sunriseRidge: considersRidge ? spot.sunriseRidgeElevation : 0,
      sunsetRidge: considersRidge ? spot.sunsetRidgeElevation : 0)
    goldenHourWindows = SolarCalculator.goldenHourWindows(
      latitude: spot.latitude, longitude: spot.longitude, date: start, timeZone: spot.timeZone)
  }

  // MARK: - Helpers

  /// 時刻は端末の 12/24 時間制に従う。チャートの帯（「4:00 PM – 7:15 PM」）と同じ表記にしないと、
  /// 同じ画面に「16:49」と「4:49 PM」が並ぶ
  private var timeString: String {
    currentDate.shortTime(in: spot.timeZone)
  }
}

// MARK: - Direction Label

private struct DirectionLabel: View {
  let text: String
  let color: Color
  var body: some View {
    Text(text)
      .font(.system(size: 10, weight: .semibold))
      .foregroundStyle(.white)
      .padding(.horizontal, 6)
      .padding(.vertical, 3)
      .background(color, in: Capsule())
      .shadow(radius: 2)
  }
}
