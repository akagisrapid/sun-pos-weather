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
  @Environment(\.modelContext) private var modelContext
  @Query private var spots: [ShootingSpot]

  @State private var cameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)
  @State private var preview: MapPreview?
  @State private var previewDay = Date()
  @State private var previewHour: Double = Self.currentHour()
  @State private var editingSpot: ShootingSpot?
  @State private var editSubjectAzimuth: Double = 0
  @State private var editCameraAzimuth: Double = 0
  @State private var simulate3DTarget: Simulate3DTarget?

  private struct Simulate3DTarget: Identifiable {
    let id = UUID()
    let spot: ShootingSpot
    let condition: SunCondition
  }

  private var previewDateTime: Date {
    let cal = Calendar.current
    var comps = cal.dateComponents([.year, .month, .day], from: previewDay)
    let totalMinutes = Int((previewHour * 60).rounded())
    comps.hour = totalMinutes / 60
    comps.minute = totalMinutes % 60
    comps.second = 0
    return cal.date(from: comps) ?? previewDay
  }

  var body: some View {
    NavigationStack {
      ZStack(alignment: .bottom) {
        MapReader { proxy in
          Map(position: $cameraPosition) {
            UserAnnotation()

            ForEach(spots) { spot in
              let isHighlighted: Bool = {
                if case .spot(let s) = preview { return s.id == spot.id }
                return false
              }()
              let isEditing = editingSpot?.id == spot.id
              let genre = spot.genre
              let subjectAz = isEditing ? editSubjectAzimuth : spot.subjectAzimuth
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
                  guard editingSpot == nil else { return }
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
              let sunCoord = coord.offset(bearing: condition.sunAzimuth, meters: 260)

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
          .onTapGesture { point in
            guard editingSpot == nil else { return }
            if preview != nil {
              preview = nil
              return
            }
            if let coord = proxy.convert(point, from: .local) {
              preview = .coordinate(coord)
              resetPreviewTime()
            }
          }
        }

        if let preview {
          SpotConditionCard(
            preview: preview,
            day: $previewDay,
            hour: $previewHour,
            onEdit: { spot in
              editSubjectAzimuth = spot.subjectAzimuth
              editCameraAzimuth = spot.cameraAzimuth
              editingSpot = spot
            },
            onSave: { coordinate in quickSave(at: coordinate) },
            onDelete: { spot in deleteSpot(spot) },
            onClose: { self.preview = nil },
            onSimulate: { spot, condition in
              simulate3DTarget = Simulate3DTarget(spot: spot, condition: condition)
            }
          )
          .padding(.horizontal)
          .padding(.bottom, 8)
          .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
      .animation(.spring(duration: 0.25), value: preview?.id)
      .navigationTitle("地図")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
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
      .sheet(
        item: $editingSpot,
        onDismiss: {
          // 編集パネルで削除された場合、プレビュー中の地点が消えているのでカードを閉じる
          if case .spot(let previewSpot) = preview,
            !spots.contains(where: { $0.id == previewSpot.id })
          {
            preview = nil
          }
        }
      ) { spot in
        NavigationStack {
          SpotDirectionEditPanel(
            spot: spot,
            subjectAzimuth: $editSubjectAzimuth,
            cameraAzimuth: $editCameraAzimuth
          )
        }
        .presentationDetents([.height(340), .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .height(340)))
        .presentationDragIndicator(.visible)
        .presentationBackground(.regularMaterial)
      }
      .sheet(item: $simulate3DTarget) { target in
        TrainLight3DSimulatorView(spot: target.spot, condition: target.condition)
          .presentationDetents([.large])
      }
    }
  }

  private func selectSpot(_ spot: ShootingSpot) {
    preview = .spot(spot)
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

  private func quickSave(at coordinate: CLLocationCoordinate2D) {
    let spot = ShootingSpot(
      name: "地点\(spots.count + 1)", latitude: coordinate.latitude, longitude: coordinate.longitude
    )
    modelContext.insert(spot)
    try? modelContext.save()
    preview = .spot(spot)
  }

  private func resetPreviewTime() {
    previewDay = Date()
    previewHour = Self.currentHour()
  }

  private static func currentHour() -> Double {
    let cal = Calendar.current
    let now = Date()
    return Double(cal.component(.hour, from: now)) + Double(cal.component(.minute, from: now))
      / 60.0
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
