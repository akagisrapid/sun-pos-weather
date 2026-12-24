import SwiftUI

/// 太陽仰角・光線フェーズ・雲量を数値スコア化せずに並べる共有インフォバー
/// InteractiveSimulatorView / SpotConditionCard から利用
struct SunConditionSummaryBar: View {
  let condition: SunCondition
  @AppStorage(ForecastSource.storageKey) private var forecastSource = ForecastSource.weatherKit

  var body: some View {
    HStack(spacing: 0) {
      cell(
        icon: condition.isBelowHorizon ? "sun.horizon" : "sun.max",
        iconColor: condition.isBelowHorizon ? .indigo : .orange,
        label: condition.elevationPhaseLabel,
        value: String(format: "%.0f°", condition.sunElevation)
      )
      Divider().frame(height: 40)
      cell(
        icon: SunConditionCalculator.cloudIcon(condition.cloudCover),
        iconColor: condition.cloudCover == nil ? .secondary : .blue,
        // WeatherKit の天気が取れていればそちらを優先する。雨・霧は雲量からは導けないため、
        // 「曇り 85%」より「にわか雨 85%」の方が起きることを正しく言える
        // 気象庁の発表予報には雲量が無い。「予報なし」と出すと、並べて出している発表予報と食い違う
        label: forecastSource == .jma
          ? String(localized: "雲量")
          : ForecastCondition.label(for: condition.conditionCode)
            ?? SunConditionCalculator.cloudLabel(condition.cloudCover),
        value: condition.cloudCover.map { "\($0)%" } ?? "—"
      )
      if let visibility = condition.visibilityMeters {
        Divider().frame(height: 40)
        cell(
          icon: LightGeometry.clarity(visibilityMeters: visibility) == .fog ? "eye.slash" : "eye",
          iconColor: .teal,
          label: LightGeometry.clarity(visibilityMeters: visibility).label,
          value: Self.visibilityText(visibility)
        )
      }
      if let precipitation = condition.precipitationProbability, precipitation >= 30 {
        Divider().frame(height: 40)
        cell(
          icon: "umbrella",
          iconColor: .indigo,
          label: String(localized: "降水確率"),
          value: "\(precipitation)%"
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
    // セルは最大4つ（仰角・雲量・視程・降水）まで増えるので、狭い端末では縮めて収める
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .frame(maxWidth: .infinity)
  }

  /// 視程の表示。単位は地域に従う（米国はマイル）。20km 以上は WeatherKit 側も頭打ちの値を
  /// 返すため「20 km+」と書く
  static func visibilityText(_ meters: Double) -> String {
    meters < 20000 ? meters.distanceText() : "\(20000.0.distanceText())+"
  }
}
