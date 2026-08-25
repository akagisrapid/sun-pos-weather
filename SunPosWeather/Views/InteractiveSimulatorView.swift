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

  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var modelContext

  /// 年も持つ。月日だけだと年末に翌年1月を選んだとき、今年の1月（＝過去）を指してしまう
  @State private var selectedYear: Int
  @State private var selectedMonth: Int
  @State private var selectedDay: Int
  @State private var selectedHour: Double
  @State private var mapPosition: MapCameraPosition
  @State private var isPlaying = false

  /// 3D で見ている方向。**これがそのままカメラ向きの定義**で、俯瞰図のカメラ位置と
  /// 順光・逆光の判定にも同じ値が渡る。3D を回すと図と文言が一斉に追従する。
  /// 地点への保存は明示ボタンに分けてある（覗き回しただけで登録値が変わると困るため）
  @State private var viewAzimuth: Double
  @State private var viewPitch: Double = 24

  /// 被写体の進行方向。1日の光の推移を見ながらこの画面で決められるようにしてある
  /// （順光になる時刻・向きを見比べるには、時刻を動かしながら向きも動かせる必要がある）
  @State private var subjectAzimuth: Double
  /// スライダーや地図タップで誤って進行方向を動かさないためのロック。
  /// 登録済み地点は既に決まった値を持っているので既定でロック、保存前のプレビューは
  /// これから決める段階なので既定で解除しておく
  @State private var isDirectionLocked: Bool

  /// 日付が変わったときだけ計算し直す。時刻を動かすたびに 96 点分の太陽位置を
  /// 計算し直していると、自動再生が目に見えて重くなる
  @State private var dailyConditions: [SunCondition] = []
  @State private var sunTimes = SunTimes(sunrise: nil, sunset: nil)
  @State private var goldenHourWindows: [DateInterval] = []

  /// 自動再生の 1 ステップ。0.25 時間 × 96 ステップで 1 日をおよそ 9 秒で回る
  private let playbackStep: Double = 0.25
  private let playbackInterval: Duration = .milliseconds(90)

  init(spot: ShootingSpot) {
    self.spot = spot
    let now = Date()
    let cal = Calendar.current
    let h = cal.component(.hour, from: now)
    let m = cal.component(.minute, from: now)
    _selectedHour = State(initialValue: Double(h) + Double(m) / 60.0)
    _selectedYear = State(initialValue: cal.component(.year, from: now))
    _selectedMonth = State(initialValue: cal.component(.month, from: now))
    _selectedDay = State(initialValue: cal.component(.day, from: now))
    // 3D は必ずどこかから見るので視点自体は値を持つ。未設定の地点は北から見て始め、
    // 「この向きをカメラ向きに」で決めさせる（未設定のまま回している間は保存ボタンが出続ける）
    _viewAzimuth = State(initialValue: spot.cameraAzimuth ?? 0)
    _subjectAzimuth = State(initialValue: spot.subjectAzimuth)
    _isDirectionLocked = State(initialValue: spot.modelContext != nil)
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
    if let d = Calendar.current.date(from: c) {
      return Calendar.current.range(of: .day, in: .month, for: d)?.count ?? 31
    }
    return 31
  }

  private var currentDate: Date {
    let totalMin = Int(selectedHour * 60)
    return Calendar.current.date(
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
    return Calendar.current.date(from: c) ?? Date()
  }

  /// 日別の再計算をやり直す条件。予報の取得が後から完了した場合も拾えるよう件数を含める
  private var dayKey: String {
    "\(selectedYear)-\(selectedMonth)-\(min(selectedDay, maxDayForMonth))-\(spot.forecasts.count)"
  }

  private var condition: SunCondition {
    SunConditionCalculator.condition(
      latitude: spot.latitude, longitude: spot.longitude, date: currentDate,
      forecast: SunConditionCalculator.interpolatedForecast(in: spot.forecasts, at: currentDate)
    )
  }

  /// 光の入射区分は 3D で見ている向きを基準に取る。3D を回すと順光・逆光の文言も追従し、
  /// 「いまこの向きから撮ったらどうなるか」がそのまま読める
  private var illumination: LightGeometry.Illumination {
    LightGeometry.illumination(
      cameraAzimuth: viewAzimuth,
      sunAzimuth: condition.sunAzimuth,
      sunElevation: condition.sunElevation)
  }

  /// 3D で回した向きが、地点に登録されたカメラ向きと違うか。
  /// 未設定の地点は常に「未保存」＝保存ボタンを出し続ける（決めさせるのがこの画面の役目）
  private var hasUnsavedCameraAzimuth: Bool {
    guard let saved = spot.cameraAzimuth else { return true }
    return LightGeometry.angularDifference(viewAzimuth, saved) >= 0.5
  }

  /// スライダーで動かした進行方向が、地点に登録された向きと違うか
  private var hasUnsavedSubjectAzimuth: Bool {
    LightGeometry.angularDifference(subjectAzimuth, spot.subjectAzimuth) >= 0.5
  }

  /// 保存前のプレビュー（地図タップ直後）から来た spot は modelContext に未登録。
  /// その場合はまだ「壊すべき登録値」が無いので、進行方向もカメラ向きもこの画面で動かした値を
  /// そのまま spot に書き込んでよい（地点として保存すれば一緒に引き継がれる）
  private var canPersistToSpot: Bool { spot.modelContext != nil }

  private var subjectEndCoord: CLLocationCoordinate2D {
    spotCoord.offset(bearing: subjectAzimuth, meters: 280)
  }

  // MARK: - Body

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 14) {
          sceneSection
          summarySection
          subjectDirectionSection
          mapSection
          canvasSection
        }
        .padding(.bottom, 10)
      }
      .safeAreaInset(edge: .bottom) { playbackBar }
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("閉じる") { dismiss() }
        }
        ToolbarItem(placement: .principal) {
          VStack(spacing: 1) {
            Text(spot.name)
              .font(.headline)
            Text(
              String(
                format: "%d月%d日  %@", selectedMonth, min(selectedDay, maxDayForMonth), timeString)
            )
            .font(.caption)
            .foregroundStyle(.orange)
          }
        }
      }
      .task(id: dayKey) { recomputeDay() }
      .task(id: isPlaying) { await runPlayback() }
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
    .overlay(alignment: .bottomTrailing) { saveCameraButton }
    .padding(.horizontal)
  }

  private var headingBadge: some View {
    CameraHeadingBadge(azimuth: viewAzimuth)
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
      SunConditionSummaryBar(condition: condition)

      HStack(alignment: .firstTextBaseline) {
        Label(
          LightGeometry.description(
            illumination: illumination, cloudCover: condition.cloudCover,
            visibilityMeters: condition.visibilityMeters),
          systemImage: condition.isBelowHorizon ? "moon.stars" : "sun.max.fill"
        )
        .font(.caption.bold())
        .foregroundStyle(condition.isBelowHorizon ? .indigo : .orange)
        Spacer()
        // この画面の数字はすべて予報由来なので、いつ時点のものかを同じ視界に置く
        ForecastFreshnessLabel(lastFetchedAt: spot.lastFetchedAt)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.horizontal)
  }

  // MARK: - 進行方向

  /// 軸を持たないジャンル（風景）には向ける方位が存在しないので出さない
  @ViewBuilder
  private var subjectDirectionSection: some View {
    if let axisLabel = spot.genre.subjectAxisLabel {
      VStack(spacing: 4) {
        HStack {
          Label(axisLabel, systemImage: spot.genre.subjectAxisIcon)
            .font(.caption.bold())
            .foregroundStyle(spot.genre.axisColor)
          Text(String(format: "%.0f°", subjectAzimuth))
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(.secondary)
          Spacer()
          if hasUnsavedSubjectAzimuth {
            Button {
              saveSubjectAzimuth()
            } label: {
              Label("進行方向を保存", systemImage: "square.and.arrow.down")
                .font(.caption2.bold())
            }
          }
          // スライダーや地図タップで誤って動かさないためのロック。時刻を動かしながら
          // 見比べているだけのときに一番触ってしまいやすいので、目立つ位置に置く。
          // 「ロックする」＝この向きで確定、と読む人が多いため、再ロック時に未保存分もまとめて保存する
          // （そうしないと、ロックしたのに保存されていないと誤解される）
          Button {
            if !isDirectionLocked { saveSubjectAzimuth() }
            isDirectionLocked.toggle()
          } label: {
            Image(systemName: isDirectionLocked ? "lock.fill" : "lock.open.fill")
              .font(.caption)
              .foregroundStyle(isDirectionLocked ? .secondary : spot.genre.axisColor)
          }
          .buttonStyle(.plain)
        }
        Slider(value: $subjectAzimuth, in: 0...359, step: 1)
          .tint(spot.genre.axisColor)
          .disabled(isDirectionLocked)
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
      cameraAzimuth: viewAzimuth,
      sunAzimuth: condition.sunAzimuth,
      sunElevation: condition.sunElevation,
      cloudCover: condition.cloudCover
    )
    .aspectRatio(1, contentMode: .fit)
    .padding(.horizontal, 40)
  }

  // MARK: - Map

  private var mapSection: some View {
    VStack(alignment: .leading, spacing: 4) {
      // 度数のスライダーだけでは実際の線路・滑走路がどちらを向いているか分からない。
      // 衛星・地図上でタップした方向をそのまま進行方向にできるようにする
      if spot.genre.subjectAxisLabel != nil {
        Text(isDirectionLocked ? "進行方向はロック中（🔒をタップで解除）" : "地図をタップして進行方向を設定")
          .font(.caption2)
          .foregroundStyle(.secondary)
          .padding(.horizontal)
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
          guard !isDirectionLocked, spot.genre.subjectAxisLabel != nil,
            let tapped = proxy.convert(point, from: .local)
          else { return }
          subjectAzimuth = spotCoord.bearing(to: tapped)
        }
      }
      .frame(height: 210)
      .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
      .padding(.horizontal)
    }
  }

  // MARK: - 下部固定の操作系

  private var playbackBar: some View {
    VStack(spacing: 8) {
      HStack(spacing: 2) {
        Picker("月", selection: $selectedMonth) {
          ForEach(1...12, id: \.self) { m in Text("\(m)月").tag(m) }
        }
        .pickerStyle(.menu)
        Picker("日", selection: $selectedDay) {
          ForEach(1...maxDayForMonth, id: \.self) { d in Text("\(d)日").tag(d) }
        }
        .pickerStyle(.menu)

        Spacer()

        if let sunrise = sunTimes.sunrise, let sunset = sunTimes.sunset {
          Label(
            "\(sunrise.formatted(date: .omitted, time: .shortened)) / \(sunset.formatted(date: .omitted, time: .shortened))",
            systemImage: "sunrise"
          )
          .font(.caption)
          .foregroundStyle(.secondary)
        } else {
          Label("日の出入りなし", systemImage: "sunrise")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      .font(.subheadline)

      DailyCloudChart(
        conditions: dailyConditions, selectedHour: $selectedHour, sunTimes: sunTimes,
        goldenHourWindows: goldenHourWindows,
        // チャートを直接つまんだときは、再生が値を奪い返さないよう止める
        onScrub: { isPlaying = false }
      )

      HStack(spacing: 12) {
        Button {
          isPlaying.toggle()
        } label: {
          Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
            .font(.title)
            .foregroundStyle(.orange)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? "自動再生を止める" : "1日の光の変化を再生")

        Slider(value: $selectedHour, in: 0.0...23.75, step: 0.25) { editing in
          if editing { isPlaying = false }
        }
        .tint(.orange)

        Text(timeString)
          .font(.system(.body, design: .monospaced))
          .foregroundStyle(.orange)
          .frame(width: 56, alignment: .trailing)
      }
    }
    .padding(.horizontal)
    .padding(.vertical, 10)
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

  // MARK: - 日別の再計算

  private func recomputeDay() {
    let start = dayStart
    let cal = Calendar.current
    dailyConditions = (0..<96).compactMap { index in
      guard let time = cal.date(byAdding: .minute, value: index * 15, to: start) else { return nil }
      return SunConditionCalculator.condition(
        latitude: spot.latitude, longitude: spot.longitude, date: time,
        forecast: SunConditionCalculator.interpolatedForecast(in: spot.forecasts, at: time)
      )
    }
    sunTimes = SolarCalculator.sunTimes(
      latitude: spot.latitude, longitude: spot.longitude, date: start,
      sunriseRidge: spot.sunriseRidgeElevation, sunsetRidge: spot.sunsetRidgeElevation)
    goldenHourWindows = SolarCalculator.goldenHourWindows(
      latitude: spot.latitude, longitude: spot.longitude, date: start)
  }

  // MARK: - Helpers

  private var timeString: String {
    let h = Int(selectedHour)
    let m = Int((selectedHour - Double(h)) * 60)
    return String(format: "%02d:%02d", h, m)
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
