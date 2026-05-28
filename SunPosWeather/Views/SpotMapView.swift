import CoreLocation
import MapKit
import SwiftData
import SwiftUI

struct SpotMapView: View {
  @Environment(\.modelContext) private var modelContext
  @Query private var spots: [ShootingSpot]

  @State private var cameraPosition: MapCameraPosition = .userLocation(fallback: .automatic)
  @State private var selectedCoordinate: CLLocationCoordinate2D?
  @State private var showRegistration = false
  @State private var editingSpot: ShootingSpot?
  @State private var editTrainAzimuth: Double = 0
  @State private var editCameraAzimuth: Double = 0
  @State private var newTrainAzimuth: Double = 0
  @State private var newCameraAzimuth: Double = 0

  var body: some View {
    NavigationStack {
      MapReader { proxy in
        Map(position: $cameraPosition) {
          UserAnnotation()
          if showRegistration, let coord = selectedCoordinate {
            MapPolyline(coordinates: [coord, coord.offset(bearing: newTrainAzimuth, meters: 300)])
              .stroke(Color.brown, lineWidth: 3)
            MapPolyline(coordinates: [coord, coord.offset(bearing: newCameraAzimuth, meters: 240)])
              .stroke(Color.teal, lineWidth: 3)
            Annotation("", coordinate: coord.offset(bearing: newTrainAzimuth, meters: 300)) {
              Image(systemName: "arrowtriangle.up.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(5)
                .background(Color.brown, in: Circle())
                .rotationEffect(.degrees(newTrainAzimuth))
                .shadow(radius: 1)
            }
            Annotation("", coordinate: coord.offset(bearing: newCameraAzimuth, meters: 240)) {
              Image(systemName: "camera.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(5)
                .background(Color.teal, in: Circle())
                .shadow(radius: 1)
            }
            Annotation("新規地点", coordinate: coord) {
              SpotPin(isSelected: true)
            }
          }
          ForEach(spots) { spot in
            let isEditing = editingSpot?.id == spot.id
            let trainAz = isEditing ? editTrainAzimuth : spot.trainAzimuth
            let cameraAz = isEditing ? editCameraAzimuth : spot.cameraAzimuth
            let coord = CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)

            MapPolyline(coordinates: [coord, coord.offset(bearing: trainAz, meters: 300)])
              .stroke(Color.brown.opacity(isEditing ? 1.0 : 0.65), lineWidth: isEditing ? 3 : 2)
            MapPolyline(coordinates: [coord, coord.offset(bearing: cameraAz, meters: 240)])
              .stroke(Color.teal.opacity(isEditing ? 1.0 : 0.65), lineWidth: isEditing ? 3 : 2)

            Annotation("", coordinate: coord.offset(bearing: trainAz, meters: 300)) {
              Image(systemName: "arrowtriangle.up.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(5)
                .background(Color.brown.opacity(isEditing ? 1.0 : 0.65), in: Circle())
                .rotationEffect(.degrees(trainAz))
                .shadow(radius: 1)
            }

            Annotation("", coordinate: coord.offset(bearing: cameraAz, meters: 240)) {
              Image(systemName: "camera.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(5)
                .background(Color.teal.opacity(isEditing ? 1.0 : 0.65), in: Circle())
                .shadow(radius: 1)
            }

            Annotation(spot.name, coordinate: coord) {
              Button {
                editTrainAzimuth = spot.trainAzimuth
                editCameraAzimuth = spot.cameraAzimuth
                editingSpot = spot
                cameraPosition = .region(
                  MKCoordinateRegion(center: coord, latitudinalMeters: 700, longitudinalMeters: 700)
                )
              } label: {
                SpotPin(isSelected: isEditing)
              }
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
          if let coord = proxy.convert(point, from: .local) {
            newTrainAzimuth = 0
            newCameraAzimuth = 0
            selectedCoordinate = coord
            showRegistration = true
          }
        }
      }
      .navigationTitle("地図")
      .navigationBarTitleDisplayMode(.inline)
      .sheet(isPresented: $showRegistration) {
        if let coord = selectedCoordinate {
          SpotRegistrationView(
            coordinate: coord,
            trainAzimuth: $newTrainAzimuth,
            cameraAzimuth: $newCameraAzimuth
          )
          .presentationDetents([.height(340), .large])
          .presentationBackgroundInteraction(.enabled(upThrough: .height(340)))
          .presentationDragIndicator(.visible)
          .presentationBackground(.regularMaterial)
        }
      }
      .sheet(item: $editingSpot) { spot in
        NavigationStack {
          SpotDirectionEditPanel(
            spot: spot,
            trainAzimuth: $editTrainAzimuth,
            cameraAzimuth: $editCameraAzimuth
          )
        }
        .presentationDetents([.height(340), .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .height(340)))
        .presentationDragIndicator(.visible)
        .presentationBackground(.regularMaterial)
      }
    }
  }
}

private struct SpotPin: View {
  let isSelected: Bool

  var body: some View {
    VStack(spacing: 2) {
      Image(systemName: "camera.fill")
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
