import SwiftUI

struct LightSimulatorView: View {
  let spot: ShootingSpot
  let score: TimeSlotScore

  var body: some View {
    NavigationStack {
      VStack(spacing: 16) {
        // Header scores
        ScoreSummaryRow(score: score)
          .padding(.horizontal)

        // Simulator diagram
        SimulatorCanvas(
          genre: spot.genre,
          subjectAzimuth: spot.subjectAzimuth,
          cameraAzimuth: spot.cameraAzimuth,
          sunAzimuth: score.sunAzimuth,
          sunElevation: score.sunElevation,
          totalScore: score.totalScore
        )
        .aspectRatio(1, contentMode: .fit)
        .padding(.horizontal)

        // Legend
        LegendView(genre: spot.genre)
          .padding(.horizontal)

        Spacer()
      }
      .padding(.top)
      .navigationTitle(score.time.formatted(date: .omitted, time: .shortened))
      .navigationBarTitleDisplayMode(.inline)
    }
  }
}

// MARK: - Score Summary

private struct ScoreSummaryRow: View {
  let score: TimeSlotScore

  var body: some View {
    HStack(spacing: 0) {
      ScoreCell(label: "総合", value: score.totalScore, color: .orange)
      Divider().frame(height: 40)
      ScoreCell(label: "光線", value: score.lightScore, color: .yellow)
      Divider().frame(height: 40)
      ScoreCell(label: "雲量", value: score.cloudScore, color: .blue)
    }
    .padding(12)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
  }
}

private struct ScoreCell: View {
  let label: String
  let value: Double
  let color: Color

  var body: some View {
    VStack(spacing: 2) {
      Text(label).font(.caption).foregroundStyle(.secondary)
      Text(String(format: "%.0f", value * 100))
        .font(.system(.title2, design: .monospaced).bold())
        .foregroundStyle(color)
    }
    .frame(maxWidth: .infinity)
  }
}

// MARK: - Simulator Canvas

struct SimulatorCanvas: View {
  let genre: SpotGenre
  let subjectAzimuth: Double?
  let cameraAzimuth: Double
  let sunAzimuth: Double
  let sunElevation: Double
  let totalScore: Double

  init(
    genre: SpotGenre, subjectAzimuth: Double?, cameraAzimuth: Double,
    sunAzimuth: Double, sunElevation: Double, totalScore: Double
  ) {
    self.genre = genre
    self.subjectAzimuth = subjectAzimuth
    self.cameraAzimuth = cameraAzimuth
    self.sunAzimuth = sunAzimuth
    self.sunElevation = sunElevation
    self.totalScore = totalScore
  }

  var body: some View {
    Canvas { ctx, size in
      let center = CGPoint(x: size.width / 2, y: size.height / 2)
      let radius = min(size.width, size.height) / 2 - 20

      drawCompassRose(ctx: ctx, center: center, radius: radius)
      if let subjectAzimuth {
        drawSubjectAxisLine(ctx: ctx, center: center, radius: radius, azimuth: subjectAzimuth)
      }
      drawSunRay(ctx: ctx, center: center, radius: radius)
      drawSunIcon(ctx: ctx, center: center, radius: radius)
      drawCameraIcon(ctx: ctx, center: center)
      drawElevationArc(ctx: ctx, size: size, elevation: sunElevation)
    }
  }

  // Compass background circle + N/S/E/W labels
  private func drawCompassRose(ctx: GraphicsContext, center: CGPoint, radius: CGFloat) {
    // Background circle
    let circle = Path(
      ellipseIn: CGRect(
        x: center.x - radius, y: center.y - radius,
        width: radius * 2, height: radius * 2))
    ctx.fill(circle, with: .color(.gray.opacity(0.08)))
    ctx.stroke(circle, with: .color(.gray.opacity(0.3)), lineWidth: 1)

    // Cardinal direction ticks and labels
    let cardinals: [(String, Double)] = [("N", 0), ("E", 90), ("S", 180), ("W", 270)]
    for (label, deg) in cardinals {
      let angle = (deg - 90).toRadians
      let outerPt = CGPoint(
        x: center.x + (radius + 16) * cos(angle),
        y: center.y + (radius + 16) * sin(angle))
      ctx.draw(
        Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.secondary),
        at: outerPt)
    }
  }

  // Subject axis line (train track / runway / other)
  private func drawSubjectAxisLine(
    ctx: GraphicsContext, center: CGPoint, radius: CGFloat, azimuth: Double
  ) {
    let color = genre.axisColor
    let a1 = (azimuth - 90).toRadians
    let a2 = (azimuth + 90).toRadians
    let p1 = CGPoint(x: center.x + radius * cos(a1), y: center.y + radius * sin(a1))
    let p2 = CGPoint(x: center.x + radius * cos(a2), y: center.y + radius * sin(a2))

    var path = Path()
    path.move(to: p1)
    path.addLine(to: p2)
    ctx.stroke(
      path, with: .color(color.opacity(0.8)),
      style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [8, 4]))

    guard genre.showsDirectionArrow else { return }
    // Arrow indicating subject direction
    let arrowAngle = (azimuth - 90).toRadians
    let arrowTip = CGPoint(
      x: center.x + (radius - 10) * cos(arrowAngle),
      y: center.y + (radius - 10) * sin(arrowAngle))
    drawArrowhead(ctx: ctx, at: arrowTip, angle: arrowAngle, size: 10, color: color)
  }

  // Sun ray from circle edge to center
  private func drawSunRay(ctx: GraphicsContext, center: CGPoint, radius: CGFloat) {
    guard sunElevation > 0 else { return }

    let angle = (sunAzimuth - 90).toRadians
    let sunPt = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))

    // Opacity based on elevation (low sun = strong golden ray)
    let opacity = sunElevation < 20 ? 0.9 : max(0.3, 0.9 - (sunElevation - 20) / 70)

    var path = Path()
    path.move(to: sunPt)
    path.addLine(to: center)
    ctx.stroke(
      path, with: .color(.yellow.opacity(opacity)),
      style: StrokeStyle(lineWidth: 3, lineCap: .round))
  }

  // Sun icon on circle perimeter
  private func drawSunIcon(ctx: GraphicsContext, center: CGPoint, radius: CGFloat) {
    let angle = (sunAzimuth - 90).toRadians
    let sunPt = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    let iconName = sunElevation <= 0 ? "moon" : "sun.max.fill"
    let iconColor: Color = sunElevation <= 0 ? .gray : (sunElevation < 20 ? .orange : .yellow)
    ctx.draw(
      Text(Image(systemName: iconName)).font(.system(size: 20)).foregroundColor(iconColor),
      at: sunPt
    )
  }

  // Camera icon at center
  private func drawCameraIcon(ctx: GraphicsContext, center: CGPoint) {
    // Camera direction indicator
    let camAngle = (cameraAzimuth - 90).toRadians
    let viewPt = CGPoint(x: center.x + 30 * cos(camAngle), y: center.y + 30 * sin(camAngle))
    var viewPath = Path()
    viewPath.move(to: center)
    viewPath.addLine(to: viewPt)
    ctx.stroke(
      viewPath, with: .color(.teal.opacity(0.6)), style: StrokeStyle(lineWidth: 2, lineCap: .round))

    // Camera circle
    let cameraCircle = Path(
      ellipseIn: CGRect(x: center.x - 10, y: center.y - 10, width: 20, height: 20))
    ctx.fill(cameraCircle, with: .color(.teal))
    ctx.draw(
      Text(Image(systemName: "camera.fill")).font(.system(size: 10)).foregroundColor(.white),
      at: center
    )
  }

  // Elevation arc gauge on the right side
  private func drawElevationArc(ctx: GraphicsContext, size: CGSize, elevation: Double) {
    let arcCenter = CGPoint(x: size.width - 20, y: size.height / 2)
    let arcRadius: CGFloat = 30
    let startAngle = Angle(degrees: -90)
    let endAngle = Angle(degrees: 90)

    // Background arc
    var bgArc = Path()
    bgArc.addArc(
      center: arcCenter, radius: arcRadius,
      startAngle: startAngle, endAngle: endAngle, clockwise: false)
    ctx.stroke(bgArc, with: .color(.gray.opacity(0.3)), lineWidth: 4)

    // Filled arc based on elevation (0-90° maps to arc)
    let clampedEl = max(0, min(90, elevation))
    let filledEnd = Angle(degrees: -90 + clampedEl)
    if clampedEl > 0 {
      var filledArc = Path()
      filledArc.addArc(
        center: arcCenter, radius: arcRadius,
        startAngle: startAngle, endAngle: filledEnd, clockwise: false)
      let color: Color = elevation < 20 ? .orange : (elevation < 50 ? .yellow : .gray)
      ctx.stroke(filledArc, with: .color(color), lineWidth: 4)
    }

    // Elevation label
    ctx.draw(
      Text(String(format: "%.0f°", elevation)).font(.system(size: 9)).foregroundStyle(
        Color.secondary),
      at: CGPoint(x: arcCenter.x, y: arcCenter.y + arcRadius + 10)
    )
  }

  private func drawArrowhead(
    ctx: GraphicsContext, at point: CGPoint, angle: Double, size: CGFloat, color: Color
  ) {
    let left = CGPoint(
      x: point.x + size * cos(angle + .pi * 0.8),
      y: point.y + size * sin(angle + .pi * 0.8))
    let right = CGPoint(
      x: point.x + size * cos(angle - .pi * 0.8),
      y: point.y + size * sin(angle - .pi * 0.8))
    var path = Path()
    path.move(to: point)
    path.addLine(to: left)
    path.move(to: point)
    path.addLine(to: right)
    ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round))
  }
}

// MARK: - Legend

private struct LegendView: View {
  let genre: SpotGenre

  var body: some View {
    HStack(spacing: 16) {
      if let axisLabel = genre.subjectAxisLabel {
        LegendItem(color: genre.axisColor, label: axisLabel)
      }
      LegendItem(color: .teal, label: "カメラ")
      LegendItem(color: .yellow, label: "太陽・光線")
    }
    .font(.caption)
    .padding(8)
    .frame(maxWidth: .infinity)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
  }
}

private struct LegendItem: View {
  let color: Color
  let label: String
  var body: some View {
    HStack(spacing: 4) {
      Circle().fill(color).frame(width: 8, height: 8)
      Text(label).foregroundStyle(.secondary)
    }
  }
}

extension Double {
  fileprivate var toRadians: Double { self * .pi / 180 }
}
