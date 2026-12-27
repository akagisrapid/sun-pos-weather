import CoreLocation
import MapKit
import SwiftData
import SwiftUI

/// マップ上でプレビュー中の対象。登録済み地点、または未登録のタップ座標のどちらか
enum MapPreview: Identifiable {
  case spot(ShootingSpot)
  case coordinate(CLLocationCoordinate2D)

  var id: String {
    switch self {
    case .spot(let spot): return spot.id.uuidString
    case .coordinate(let coord): return "\(coord.latitude),\(coord.longitude)"
    }
  }

  var coordinate: CLLocationCoordinate2D {
    switch self {
    case .spot(let spot):
      return CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)
    case .coordinate(let coord): return coord
    }
  }
}

struct SpotMapView: View {
  /// 地点一覧でタップされた地点。受け取ったら選択して nil に戻す
  @Binding var spotToShow: ShootingSpot?

  @Environment(\.modelContext) private var modelContext
  @Query private var spots: [ShootingSpot]

  @State private var cameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)
  @State private var preview: MapPreview?
  @State private var previewDay = Date()
  @State private var previewHour: Double = Calendar.current.hourValue(of: Date())
  /// プレビュー中の地点の現地タイムゾーン。**日付・時刻はこれで数える。** nil はまだ引けていない
  /// （端末のタイムゾーンで代用する）
  @State private var previewTimeZone: TimeZone?
  @State private var showSettings = false
  @State private var mapCamera: MapCamera?
  /// 画面上の 1pt が何メートルか。カメラが止まるたびに測り直す
  @State private var metersPerPoint: Double = 2
  /// カードやバーに隠れていない地図の大きさ
  @State private var visibleMapSize = CGSize(width: 400, height: 600)
  @State private var cardSize = CGSize.zero
  /// カードを下に置くとき、地図に必ず残す高さ。地点と太陽の線が読める最小限
  private static let minimumMapHeight: CGFloat = 170
  /// 太陽の線の長さ。地図の縮尺によらず画面上で 130pt にし、カードが高くて収まらないときは縮める。
  /// 地点は見えている範囲の中央にあるので、使えるのは短い辺の半分から太陽のアイコンと地図の帰属表示を引いた分
  private var sunRayMeters: Double {
    metersPerPoint * min(130, max(24, min(visibleMapSize.width, visibleMapSize.height) / 2 - 32))
  }

  private var previewCalendar: Calendar { .current(in: previewTimeZone ?? .current) }

  private var previewDateTime: Date {
    let cal = previewCalendar
    var comps = cal.dateComponents([.year, .month, .day], from: previewDay)
    let totalMinutes = Int((previewHour * 60).rounded())
    comps.hour = totalMinutes / 60
    comps.minute = totalMinutes % 60
    comps.second = 0
    return cal.date(from: comps) ?? previewDay
  }

  var body: some View {
    NavigationStack {
      GeometryReader { geometry in
        // 横長で高さの足りない画面（iPhone の横向きなど）では、下に置くと地図が残らないので右に置く
        let isCardBeside =
          geometry.size.width > geometry.size.height && geometry.size.height < 560
        map
          .onGeometryChange(for: CGSize.self) {
            $0.size
          } action: {
            visibleMapSize = $0
          }
          // 重ねるだけだと地点と太陽の線がカードの裏に入る。カードの大きさを地図の余白として渡し、
          // 中心を見えている範囲に合わせる
          .safeAreaPadding(.bottom, preview == nil || isCardBeside ? 0 : cardSize.height)
          .safeAreaPadding(.trailing, preview == nil || !isCardBeside ? 0 : cardSize.width)
          // 置く場所を変えてもカードは作り直さない。分岐で 2 つ書くと、回転したときに
          // 探索中の進行方向など、カードが持つ状態が消える
          .overlay(alignment: isCardBeside ? .bottomTrailing : .bottom) {
            if let preview {
              CappedHeight(
                maxHeight: geometry.size.height - (isCardBeside ? 8 : Self.minimumMapHeight)
              ) {
                SpotConditionCard(
                  preview: preview,
                  day: $previewDay,
                  hour: $previewHour,
                  timeZone: previewTimeZone ?? .current,
                  isCompact: isCardBeside,
                  onSave: { spot in quickSave(spot) },
                  onDelete: { spot in deleteSpot(spot) },
                  onClose: { self.preview = nil }
                )
              }
              .padding(.horizontal)
              .padding(.bottom, 8)
              // iPad で地図の全幅に広がると、日時と天気が両端に離れて 1 枚のカードに見えなくなる
              // 右に置くときも 340pt は取る。これより狭いと、4 項目並んだときに視程の値が切れる
              .frame(
                maxWidth: isCardBeside
                  ? min(400, max(340, geometry.size.width / 2)) : Layout.contentMaxWidth
              )
              .onGeometryChange(for: CGSize.self) {
                $0.size
              } action: {
                cardSize = $0
              }
              .transition(.move(edge: .bottom).combined(with: .opacity))
            }
          }
      }
      .animation(.spring(duration: 0.25), value: preview?.id)
      .task(id: preview?.id) { await resolvePreviewTimeZone() }
      .onChange(of: spotToShow, initial: true) {
        guard let spotToShow else { return }
        selectSpot(spotToShow)
        self.spotToShow = nil
      }
      .navigationTitle("地図")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .navigationBarLeading) {
          Button {
            showSettings = true
          } label: {
            Label("設定", systemImage: "gearshape")
          }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
          Menu {
            ForEach(spots) { spot in
              Button(spot.name) { selectSpot(spot) }
            }
          } label: {
            Label("地点一覧", systemImage: "mappin.and.ellipse")
          }
          .disabled(spots.isEmpty)
        }
      }
      .sheet(isPresented: $showSettings) { SettingsView() }
    }
  }

  private var map: some View {
    MapReader { proxy in
      Map(position: $cameraPosition) {
        UserAnnotation()

        ForEach(spots) { spot in
          let isHighlighted: Bool = {
            if case .spot(let s) = preview { return s.id == spot.id }
            return false
          }()
          let genre = spot.genre
          let subjectAz = spot.subjectAzimuth
          let coord = CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)

          if genre.subjectAxisLabel != nil {
            MapPolyline(coordinates: [coord, coord.offset(bearing: subjectAz, meters: 300)])
              .stroke(
                genre.axisColor.opacity(isHighlighted ? 1.0 : 0.65),
                lineWidth: isHighlighted ? 3 : 2)
            Annotation("", coordinate: coord.offset(bearing: subjectAz, meters: 300)) {
              Image(
                systemName: genre.showsDirectionArrow
                  ? "arrowtriangle.up.fill" : genre.subjectAxisIcon
              )
              .font(.system(size: 11, weight: .bold))
              .foregroundStyle(.white)
              .padding(5)
              .background(genre.axisColor.opacity(isHighlighted ? 1.0 : 0.65), in: Circle())
              .rotationEffect(.degrees(genre.showsDirectionArrow ? subjectAz : 0))
              .shadow(radius: 1)
            }
          }

          Annotation(spot.name, coordinate: coord) {
            Button {
              selectSpot(spot)
            } label: {
              SpotPin(isSelected: isHighlighted, icon: genre.icon)
            }
          }
        }

        if let preview {
          let coord = preview.coordinate
          // ここは太陽の方位を線で示すだけなので雲量は使わない（0 を渡すと快晴と誤解される）
          let condition = SunConditionCalculator.condition(
            latitude: coord.latitude, longitude: coord.longitude,
            date: previewDateTime, cloudCover: nil
          )
          let isBelowHorizon = condition.isBelowHorizon
          let sunCoord = coord.offset(bearing: condition.sunAzimuth, meters: sunRayMeters)

          if case .coordinate = preview {
            Annotation("", coordinate: coord) {
              Image(systemName: "mappin.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(.orange)
                .shadow(radius: 2)
            }
          }

          MapPolyline(coordinates: [coord, sunCoord])
            .stroke(
              isBelowHorizon ? Color.indigo.opacity(0.6) : Color.yellow,
              style: StrokeStyle(lineWidth: 3, dash: isBelowHorizon ? [6, 4] : []))
          // 地平線下でも「太陽の方位」であることを保つ。月は計算していないため月アイコンは使わない
          Annotation("", coordinate: sunCoord) {
            Image(systemName: isBelowHorizon ? "sun.horizon.fill" : "sun.max.fill")
              .font(.system(size: 12, weight: .bold))
              .foregroundStyle(.white)
              .padding(6)
              .background(isBelowHorizon ? Color.indigo : Color.yellow, in: Circle())
              .shadow(radius: 1)
          }
        }
      }
      .mapStyle(.standard(elevation: .realistic))
      .mapControls {
        MapUserLocationButton()
        MapCompass()
        MapScaleView()
      }
      .onMapCameraChange(frequency: .onEnd) { context in
        mapCamera = context.camera
        if let from = proxy.convert(.zero, from: .local),
          let to = proxy.convert(CGPoint(x: 100, y: 0), from: .local)
        {
          let meters = MKMapPoint(from).distance(to: MKMapPoint(to))
          if meters > 0 { metersPerPoint = meters / 100 }
        }
      }
      .onTapGesture { point in
        if preview != nil {
          preview = nil
          return
        }
        if let coord = proxy.convert(point, from: .local) {
          preview = .coordinate(coord)
          previewTimeZone = nil
          resetPreviewTime()
          // 縮尺は変えず、カードに隠れない範囲の中央へ寄せる
          if let mapCamera {
            withAnimation {
              cameraPosition = .camera(
                MapCamera(
                  centerCoordinate: coord, distance: mapCamera.distance,
                  heading: mapCamera.heading, pitch: mapCamera.pitch))
            }
          }
        }
      }
    }
  }

  private func selectSpot(_ spot: ShootingSpot) {
    preview = .spot(spot)
    previewTimeZone = spot.timeZoneIdentifier == nil ? nil : spot.timeZone
    resetPreviewTime()
    let coord = CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)
    cameraPosition = .region(
      MKCoordinateRegion(center: coord, latitudinalMeters: 700, longitudinalMeters: 700)
    )
  }

  private func deleteSpot(_ spot: ShootingSpot) {
    modelContext.delete(spot)
    try? modelContext.save()
    preview = nil
  }

  /// プレビュー用の仮 spot（`SpotConditionCard.previewSpot`）をそのまま地点として登録する。
  /// 探索中にシミュレーターで決めた進行方向（`subjectAzimuth`）や、取得済みの予報がそのまま
  /// 引き継がれる（作り直すと両方とも既定値・空に戻ってしまう）
  private func quickSave(_ spot: ShootingSpot) {
    // プレビュー中に名前を付けていればそれを使い、付けていなければ採番する
    if spot.name == String(localized: "地点プレビュー") {
      spot.name = String(localized: "地点\(spots.count + 1)")
    }
    spot.timeZoneIdentifier = spot.timeZoneIdentifier ?? previewTimeZone?.identifier
    modelContext.insert(spot)
    for forecast in spot.forecasts {
      forecast.spot = spot
      modelContext.insert(forecast)
    }
    try? modelContext.save()
    preview = .spot(spot)
  }

  private func resetPreviewTime() {
    previewDay = Date()
    previewHour = previewCalendar.hourValue(of: Date())
  }

  /// プレビュー中の地点の現地タイムゾーンを引く。引けたら「いま」を現地時刻で選び直す
  /// （端末の時刻のままだと、時差のある地点で時差ぶん違う時刻の光を見せてしまう）
  private func resolvePreviewTimeZone() async {
    guard let target = preview, previewTimeZone == nil else { return }
    let timeZone: TimeZone?
    switch target {
    case .spot(let spot):
      await spot.resolveTimeZoneIfNeeded()
      timeZone = spot.timeZoneIdentifier == nil ? nil : spot.timeZone
    case .coordinate(let coord):
      timeZone = await TimeZoneLookup.timeZone(latitude: coord.latitude, longitude: coord.longitude)
    }
    // 引いている間に別の地点へ移っていたら捨てる
    guard let timeZone, preview?.id == target.id else { return }
    previewTimeZone = timeZone
    resetPreviewTime()
  }
}

/// 中身の高さのまま置き、`maxHeight` を超えるときだけ縮める。
/// `.frame(maxHeight:)` は中身が低くても上限まで広がり、地図の余白を余計に取ってしまう
private struct CappedHeight: SwiftUI.Layout {
  let maxHeight: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    subviews.first?.sizeThatFits(.init(width: proposal.width, height: max(0, maxHeight))) ?? .zero
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size))
  }
}

private struct SpotPin: View {
  let isSelected: Bool
  let icon: String

  var body: some View {
    VStack(spacing: 2) {
      Image(systemName: icon)
        .font(.system(size: 14, weight: .bold))
        .foregroundStyle(.white)
        .padding(8)
        .background(isSelected ? Color.orange : Color.gray.opacity(0.85), in: Circle())
        .shadow(radius: isSelected ? 5 : 2)
        .scaleEffect(isSelected ? 1.2 : 1.0)
        .animation(.spring(duration: 0.2), value: isSelected)
      Image(systemName: "arrowtriangle.down.fill")
        .font(.system(size: 8))
        .foregroundStyle(isSelected ? Color.orange : Color.gray.opacity(0.85))
        .offset(y: -4)
    }
  }
}
