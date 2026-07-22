import SwiftUI

/// 太陽仰角・光線フェーズ・雲量を数値スコア化せずに並べる共有インフォバー
/// LightSimulatorView / InteractiveSimulatorView から利用
struct SunConditionSummaryBar: View {
  let condition: SunCondition
  let forecastsAvailable: Bool

  var body: some View {
    HStack(spacing: 0) {
      cell(
        icon: condition.sunElevation < 0 ? "moon.stars" : "sun.max",
        iconColor: condition.sunElevation < 0 ? .gray : .orange,
        label: condition.elevationPhaseLabel,
        value: String(format: "%.0f°", condition.sunElevation)
      )
      Divider().frame(height: 40)
      cell(
        icon: SunConditionCalculator.cloudIcon(condition.cloudCover),
        iconColor: .blue,
        label: forecastsAvailable ? SunConditionCalculator.cloudLabel(condition.cloudCover) : "未取得",
        value: forecastsAvailable ? "\(condition.cloudCover)%" : "-"
      )
      if forecastsAvailable, condition.precipitationProbability >= 30 {
        Divider().frame(height: 40)
        cell(
          icon: "umbrella",
          iconColor: .indigo,
          label: "降水確率",
          value: "\(condition.precipitationProbability)%"
        )
      }
    }
    .padding(12)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
  }

  private func cell(icon: String, iconColor: Color, label: String, value: String) -> some View {
    VStack(spacing: 2) {
      HStack(spacing: 3) {
        Image(systemName: icon).foregroundStyle(iconColor)
        Text(label).foregroundStyle(.secondary)
      }
      .font(.caption)
      Text(value)
        .font(.system(.title2, design: .monospaced).bold())
        .foregroundStyle(.primary)
    }
    .frame(maxWidth: .infinity)
  }
}
