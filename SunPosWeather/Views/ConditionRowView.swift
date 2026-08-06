import SwiftUI

struct ConditionRowView: View {
  let spot: ShootingSpot
  let condition: SunCondition
  var onSimulate: () -> Void

  var body: some View {
    HStack(spacing: 12) {
      Text(condition.time.formatted(date: .omitted, time: .shortened))
        .font(.system(.body, design: .monospaced))
        .frame(width: 56, alignment: .leading)

      SimulatorCanvas(
        genre: spot.genre,
        subjectAzimuth: spot.subjectAzimuth,
        cameraAzimuth: spot.cameraAzimuth,
        sunAzimuth: condition.sunAzimuth,
        sunElevation: condition.sunElevation,
        cloudCover: condition.cloudCover,
        style: .compact
      )
      .frame(width: 40, height: 40)

      VStack(alignment: .leading, spacing: 1) {
        // 光の向きを行の主役に置く。仰角とフェーズは、それがいつの光かを添えるだけ
        IncidenceLabel(
          cameraAzimuth: spot.cameraAzimuth,
          sunAzimuth: condition.sunAzimuth,
          sunElevation: condition.sunElevation)
        Text(
          "\(condition.elevationPhaseLabel) \(String(format: "%.0f°", condition.sunElevation))"
        )
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
      }

      Spacer()

      VStack(alignment: .trailing, spacing: 2) {
        HStack(spacing: 4) {
          Image(systemName: SunConditionCalculator.cloudIcon(condition.cloudCover))
            .font(.caption2)
          Text(condition.cloudCover.map { "\($0)%" } ?? "予報なし")
            .font(.caption2)
        }
        .foregroundStyle(.secondary)
        // 影の出方は雲量から導かれるので、雲量の真下に置いて因果を見せる
        ShadowSharpnessLabel(
          illumination: LightGeometry.illumination(
            cameraAzimuth: spot.cameraAzimuth,
            sunAzimuth: condition.sunAzimuth,
            sunElevation: condition.sunElevation),
          cloudCover: condition.cloudCover)
        if let precipitation = condition.precipitationProbability, precipitation >= 30 {
          HStack(spacing: 4) {
            Image(systemName: "umbrella").font(.caption2)
            Text("\(precipitation)%").font(.caption2)
          }
          .foregroundStyle(.indigo)
        }
      }

      Button(action: onSimulate) {
        Image(systemName: "cube.transparent")
          .font(.body)
          .foregroundStyle(.orange)
          .padding(.leading, 4)
      }
      .buttonStyle(.plain)
    }
    .padding(.vertical, 2)
  }
}
