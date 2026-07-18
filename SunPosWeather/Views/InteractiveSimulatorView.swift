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

  private var cloudCover: Int { cloudCover(at: currentDate) }

  private func cloudCover(at date: Date) -> Int {
    guard !spot.forecasts.isEmpty else { return 0 }
    let nearest = spot.forecasts.min(by: {
      abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date))
    })
    guard let f = nearest, abs(f.time.timeIntervalSince(date)) < 3600 else { return 0 }
    return f.cloudCover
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

  private var dailyScores: [TimeSlotScore] {
    (0..<96).compactMap { i in
      guard let t = Calendar.current.date(byAdding: .minute, value: i * 15, to: dayStart) else {
        return nil
      }
      return ScoreCalculator.score(
        latitude: spot.latitude, longitude: spot.longitude,
        date: t, cameraAzimuth: spot.cameraAzimuth, cloudCover: cloudCover(at: t)
      )
    }
  }

  private var sunTimes: SunTimes {
    SolarCalculator.sunTimes(latitude: spot.latitude, longitude: spot.longitude, date: dayStart)
  }

  private var score: TimeSlotScore {
    ScoreCalculator.score(
      latitude: spot.latitude, longitude: spot.longitude,
      date: currentDate, cameraAzimuth: spot.cameraAzimuth, cloudCover: cloudCover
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
      ScoreSummaryBar(score: score)
        .padding(.horizontal)
        .padding(.top, 14)

      SimulatorCanvas(
        genre: spot.genre,
        subjectAzimuth: spot.subjectAzimuth,
        cameraAzimuth: spot.cameraAzimuth,
        sunAzimuth: score.sunAzimuth,
        sunElevation: score.sunElevation,
        totalScore: score.totalScore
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

        // Daily score chart
        DailyScoreChart(scores: dailyScores, selectedHour: $selectedHour, sunTimes: sunTimes)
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

        Divider().padding(.leading)

        // Cloud cover info
        HStack {
          Label("雲量", systemImage: "cloud")
            .foregroundStyle(.secondary)
          Spacer()
          if spot.forecasts.isEmpty {
            Text("未取得")
              .foregroundStyle(.secondary)
              .font(.caption)
          } else {
            Text("\(cloudCover)%")
              .foregroundStyle(.secondary)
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

// MARK: - Score Summary Bar

private struct ScoreSummaryBar: View {
  let score: TimeSlotScore

  private var scoreColor: Color {
    switch score.totalScore {
    case 0.7...: return .orange
    case 0.4...: return .yellow
    default: return .gray
    }
  }

  var body: some View {
    HStack(spacing: 0) {
      scoreCell(label: "総合", value: score.totalScore, color: scoreColor)
      Divider().frame(height: 36)
      scoreCell(label: "光線", value: score.lightScore, color: .yellow)
      Divider().frame(height: 36)
      scoreCell(label: "雲量", value: score.cloudScore, color: .blue)
      Divider().frame(height: 36)
      VStack(spacing: 1) {
        Text("仰角").font(.caption2).foregroundStyle(.secondary)
        Text(String(format: "%.0f°", score.sunElevation))
          .font(.system(.callout, design: .monospaced).bold())
          .foregroundStyle(score.sunElevation < 0 ? .gray : .orange)
      }
      .frame(maxWidth: .infinity)
    }
    .padding(.vertical, 8)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
  }

  private func scoreCell(label: String, value: Double, color: Color) -> some View {
    VStack(spacing: 1) {
      Text(label).font(.caption2).foregroundStyle(.secondary)
      Text(String(format: "%.0f", value * 100))
        .font(.system(.callout, design: .monospaced).bold())
        .foregroundStyle(color)
    }
    .frame(maxWidth: .infinity)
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
