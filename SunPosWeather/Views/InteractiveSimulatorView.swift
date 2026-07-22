import CoreLocation
import MapKit
import SwiftData
import SwiftUI

struct InteractiveSimulatorView: View {
  let spot: ShootingSpot

  @Environment(\.dismiss) private var dismiss

  @State private var selectedMonth: Int
  @State private var selectedDay: Int
  @State private var selectedHour: Double
  @State private var mapPosition: MapCameraPosition

  init(spot: ShootingSpot) {
    self.spot = spot
    let now = Date()
    let cal = Calendar.current
    let h = cal.component(.hour, from: now)
    let m = cal.component(.minute, from: now)
    _selectedHour = State(initialValue: Double(h) + Double(m) / 60.0)
    _selectedMonth = State(initialValue: cal.component(.month, from: now))
    _selectedDay = State(initialValue: cal.component(.day, from: now))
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
    let year = Calendar.current.component(.year, from: Date())
    var c = DateComponents()
    c.year = year
    c.month = selectedMonth
    if let d = Calendar.current.date(from: c) {
      return Calendar.current.range(of: .day, in: .month, for: d)?.count ?? 31
    }
    return 31
  }

  private var currentDate: Date {
    let year = Calendar.current.component(.year, from: Date())
    var c = DateComponents()
    c.year = year
    c.month = selectedMonth
    c.day = min(selectedDay, maxDayForMonth)
    let totalMin = Int(selectedHour * 60)
    c.hour = totalMin / 60
    c.minute = totalMin % 60
    c.second = 0
    return Calendar.current.date(from: c) ?? Date()
  }

  private var dayStart: Date {
    let year = Calendar.current.component(.year, from: Date())
    var c = DateComponents()
    c.year = year
    c.month = selectedMonth
    c.day = min(selectedDay, maxDayForMonth)
    c.hour = 0
    c.minute = 0
    c.second = 0
    return Calendar.current.date(from: c) ?? Date()
  }

  private var dailyConditions: [SunCondition] {
    (0..<96).compactMap { i in
      guard let t = Calendar.current.date(byAdding: .minute, value: i * 15, to: dayStart) else {
        return nil
      }
      let nearest = SunConditionCalculator.nearestForecast(in: spot.forecasts, at: t)
      return SunConditionCalculator.condition(
        latitude: spot.latitude, longitude: spot.longitude,
        date: t, cloudCover: nearest.cloudCover,
        precipitationProbability: nearest.precipitationProbability
      )
    }
  }

  private var sunTimes: SunTimes {
    SolarCalculator.sunTimes(latitude: spot.latitude, longitude: spot.longitude, date: dayStart)
  }

  private var goldenHourWindows: [DateInterval] {
    SolarCalculator.goldenHourWindows(
      latitude: spot.latitude, longitude: spot.longitude, date: dayStart)
  }

  private var condition: SunCondition {
    let nearest = SunConditionCalculator.nearestForecast(in: spot.forecasts, at: currentDate)
    return SunConditionCalculator.condition(
      latitude: spot.latitude, longitude: spot.longitude,
      date: currentDate, cloudCover: nearest.cloudCover,
      precipitationProbability: nearest.precipitationProbability
    )
  }

  private var subjectEndCoord: CLLocationCoordinate2D {
    spotCoord.offset(bearing: spot.subjectAzimuth, meters: 280)
  }
  private var cameraEndCoord: CLLocationCoordinate2D {
    spotCoord.offset(bearing: spot.cameraAzimuth, meters: 220)
  }

  // MARK: - Body

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 0) {
          mapSection
          simulatorSection
          controlsSection
        }
      }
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
    }
  }

  // MARK: - Map Section

  private var mapSection: some View {
    Map(position: $mapPosition) {
      Annotation("", coordinate: spotCoord) {
        ZStack {
          Circle().fill(Color.orange).frame(width: 22, height: 22)
          Image(systemName: "camera.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(
            .white)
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
      MapPolyline(coordinates: [spotCoord, cameraEndCoord])
        .stroke(.teal, lineWidth: 3)
      Annotation("", coordinate: cameraEndCoord) {
        DirectionLabel(text: "カメラ", color: .teal)
      }
    }
    .mapStyle(.standard(elevation: .realistic))
    .mapControls {
      MapCompass()
      MapScaleView()
    }
    .frame(height: 230)
  }

  // MARK: - Simulator Section

  private var simulatorSection: some View {
    VStack(spacing: 12) {
      SunConditionSummaryBar(condition: condition, forecastsAvailable: !spot.forecasts.isEmpty)
        .padding(.horizontal)
        .padding(.top, 14)

      SimulatorCanvas(
        genre: spot.genre,
        subjectAzimuth: spot.subjectAzimuth,
        cameraAzimuth: spot.cameraAzimuth,
        sunAzimuth: condition.sunAzimuth,
        sunElevation: condition.sunElevation
      )
      .aspectRatio(1, contentMode: .fit)
      .padding(.horizontal, 24)
    }
    .padding(.bottom, 8)
  }

  // MARK: - Controls Section

  private var controlsSection: some View {
    VStack(spacing: 0) {
      Divider()
      Group {
        // Date (month + day only)
        HStack {
          Label("日付", systemImage: "calendar")
            .foregroundStyle(.primary)
            .frame(width: 90, alignment: .leading)
          Spacer()
          HStack(spacing: 2) {
            Picker("月", selection: $selectedMonth) {
              ForEach(1...12, id: \.self) { m in
                Text("\(m)月").tag(m)
              }
            }
            .pickerStyle(.menu)
            Picker("日", selection: $selectedDay) {
              ForEach(1...maxDayForMonth, id: \.self) { d in
                Text("\(d)日").tag(d)
              }
            }
            .pickerStyle(.menu)
          }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)

        Divider().padding(.leading)

        // Daily cloud chart
        DailyCloudChart(
          conditions: dailyConditions, selectedHour: $selectedHour, sunTimes: sunTimes,
          goldenHourWindows: goldenHourWindows
        )
        .padding(.horizontal)
        .padding(.vertical, 10)

        Divider().padding(.leading)

        // Hour slider
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Label("時刻", systemImage: "clock")
            Spacer()
            Text(timeString)
              .font(.system(.body, design: .monospaced))
              .foregroundStyle(.orange)
            Text(currentDate.formatted(date: .omitted, time: .shortened))
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          Slider(value: $selectedHour, in: 0.0...23.75, step: 0.25)
            .tint(.orange)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)

        Divider().padding(.leading)

        // Sunrise / sunset info
        HStack {
          Label("日の出・日の入り", systemImage: "sunrise")
            .foregroundStyle(.secondary)
          Spacer()
          if let sunrise = sunTimes.sunrise, let sunset = sunTimes.sunset {
            Text(
              "\(sunrise.formatted(date: .omitted, time: .shortened)) / \(sunset.formatted(date: .omitted, time: .shortened))"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
          } else {
            Text("なし")
              .foregroundStyle(.secondary)
              .font(.caption)
          }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
      }
      .font(.subheadline)
    }
    .background(.regularMaterial)
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    .padding(.horizontal)
    .padding(.bottom, 16)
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
