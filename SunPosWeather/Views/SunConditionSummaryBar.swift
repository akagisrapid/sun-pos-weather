import SwiftUI

/// 太陽仰角・光線フェーズ・雲量を数値スコア化せずに並べる共有インフォバー
/// InteractiveSimulatorView / SpotConditionCard から利用
struct SunConditionSummaryBar: View {
  let condition: SunCondition
  /// 気象庁モードで雲量の代わりに出す、選んでいる**日**の発表予報。発表が無い日は nil。
  /// 出典・区域名・発表時刻は、同じ画面に置く `JMAForecastSection` が出す
  let jmaDay: JMAForecast.Day?
  /// 画面が低いときに上下の余白を詰める
  var isCompact = false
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
      if forecastSource == .jma {
        // 発表は1日単位なので、選んでいる時刻の天気に見えないよう「この日の」と付ける。
        // 天気のアイコンは付けない（「晴後雨」を1つの絵にすると、発表の意味を変えてしまう）
        cell(
          icon: "calendar",
          iconColor: .secondary,
          label: String(localized: "この日の天気"),
          value: jmaDay?.weatherLabel ?? "—",
          valueFont: .headline,
          valueLineLimit: 2
        )
      } else {
        cell(
          icon: SunConditionCalculator.cloudIcon(condition.cloudCover),
          iconColor: condition.cloudCover == nil ? .secondary : .blue,
          // WeatherKit の天気が取れていればそちらを優先する。雨・霧は雲量からは導けないため、
          // 「曇り 85%」より「にわか雨 85%」の方が起きることを正しく言える
          label: ForecastCondition.label(for: condition.conditionCode)
            ?? SunConditionCalculator.cloudLabel(condition.cloudCover),
          value: condition.cloudCover.map { "\($0)%" } ?? "—"
        )
      }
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
    .padding(.horizontal, 12)
    .padding(.vertical, isCompact ? 4 : 12)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
  }

  private func cell(
    icon: String, iconColor: Color, label: String, value: String,
    valueFont: Font = .system(.title2, design: .monospaced).bold(), valueLineLimit: Int = 1
  ) -> some View {
    VStack(spacing: 2) {
      HStack(spacing: 3) {
        Image(systemName: icon).foregroundStyle(iconColor)
        Text(label).foregroundStyle(.secondary)
      }
      .font(.caption)
      Text(value)
        .font(valueFont)
        .foregroundStyle(.primary)
        .multilineTextAlignment(.center)
        .lineLimit(valueLineLimit)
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
