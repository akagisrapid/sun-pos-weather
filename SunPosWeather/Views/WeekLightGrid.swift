import SwiftUI

/// 同一地点の「7日 × 時刻」を面で見るグリッド。
///
/// 比較画面は地点を横に並べるだけで、**同じ地点の日をまたぐ比較ができなかった**。
/// 予報は7日分あるのに、いつ行くかを決めるには日付を1日ずつ切り替えるしかない状態だった。
///
/// 1マスは 2 チャンネルで符号化する:
/// - **色相** = 入射区分（順光→逆光）。太陽とカメラのなす角が 180°→0° と単調に変わる順序なので、
///   暖色→寒色のグラデーションに対応させられる。**良し悪しの順位ではない**
/// - **濃さ** = 直射光の残存割合（`LightGeometry.directSunFraction`）。雲が多いほど淡くなる
///
/// 予報の無いマスは**破線**にする。快晴と同じ濃さで塗ると「7日先の快晴」に見えてしまう
/// （CLAUDE.md「予報の『無い』を 0 と混同しない」）。
struct WeekLightGrid: View {
  let days: [WeekLightDay]
  /// マスをタップしたときの遷移先を決めるのは呼び出し側
  var onSelect: ((WeekLightCell) -> Void)?

  private let cellSize: CGFloat = 26
  private let cellSpacing: CGFloat = 2
  private let dayLabelWidth: CGFloat = 52

  private var hours: [Int] { days.first?.cells.map(\.hour) ?? [] }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 4) {
        // 日付の列はスクロールの外に置く。横に流したときに何日の行かを見失わないため
        VStack(alignment: .leading, spacing: cellSpacing) {
          Text("")
            .font(.system(size: 9))
            .frame(height: 11)
          ForEach(days) { day in
            Text(dayLabel(for: day.day))
              .font(.system(size: 10))
              .foregroundStyle(.secondary)
              .lineLimit(1)
              .frame(width: dayLabelWidth, height: cellSize, alignment: .leading)
          }
        }

        ScrollView(.horizontal, showsIndicators: false) {
          VStack(alignment: .leading, spacing: cellSpacing) {
            HStack(spacing: cellSpacing) {
              ForEach(hours, id: \.self) { hour in
                Text("\(hour)")
                  .font(.system(size: 9, design: .monospaced))
                  .foregroundStyle(.secondary)
                  .frame(width: cellSize, height: 11)
              }
            }

            ForEach(days) { day in
              HStack(spacing: cellSpacing) {
                ForEach(day.cells) { cell in
                  cellView(cell)
                }
              }
            }
          }
        }
      }

      legend
    }
  }

  // MARK: - マス

  private func cellView(_ cell: WeekLightCell) -> some View {
    Button {
      onSelect?(cell)
    } label: {
      RoundedRectangle(cornerRadius: 4)
        .fill(fill(for: cell))
        .overlay {
          if cell.cloudCover == nil, cell.illumination.incidence != nil {
            // 予報が無いことは色では言えない（薄い色は「曇り」を意味してしまう）ので線種で言う
            RoundedRectangle(cornerRadius: 4)
              .strokeBorder(
                style: StrokeStyle(lineWidth: 1, dash: [2, 2])
              )
              .foregroundStyle(color(for: cell).opacity(0.9))
          }
        }
        .frame(width: cellSize, height: cellSize)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(accessibilityLabel(for: cell))
  }

  /// 太陽が地平線下のマスは光の向きを持たないので、色相を与えず沈ませる
  private func fill(for cell: WeekLightCell) -> Color {
    guard cell.illumination.incidence != nil else {
      return Color.secondary.opacity(0.12)
    }
    guard cell.cloudCover != nil else {
      return color(for: cell).opacity(0.16)
    }
    let directness = LightGeometry.directSunFraction(cloudCover: cell.cloudCover)
    return color(for: cell).opacity(0.28 + 0.72 * directness)
  }

  private func color(for cell: WeekLightCell) -> Color {
    guard let incidence = cell.illumination.incidence else { return .secondary }
    return Self.color(for: incidence.family)
  }

  /// 順光（暖色）から逆光（寒色）へのグラデーション。
  /// 緑と赤を避けているのは、その 2 色が「良い/悪い」と読まれるため
  static func color(for family: LightGeometry.IncidenceFamily) -> Color {
    switch family {
    case .front: return Color(red: 0.95, green: 0.60, blue: 0.20)
    case .semiFront: return Color(red: 0.83, green: 0.71, blue: 0.36)
    case .side: return Color(red: 0.36, green: 0.70, blue: 0.67)
    case .semiBack: return Color(red: 0.35, green: 0.53, blue: 0.82)
    case .back: return Color(red: 0.58, green: 0.42, blue: 0.82)
    }
  }

  private func accessibilityLabel(for cell: WeekLightCell) -> String {
    let time = "\(dayLabel(for: cell.date)) \(cell.hour)時"
    let light = LightGeometry.description(
      illumination: cell.illumination, cloudCover: cell.cloudCover)
    return "\(time)、\(light)"
  }

  // MARK: - 凡例

  private var legend: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        ForEach(LightGeometry.IncidenceFamily.allCases, id: \.self) { family in
          HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 2)
              .fill(Self.color(for: family))
              .frame(width: 10, height: 10)
            Text(family.label)
          }
        }
      }
      .font(.system(size: 9))

      Text("濃いほど直射が強い（雲が少ない） ・ 破線は予報なし ・ 灰色は太陽が地平線の下")
        .font(.system(size: 9))
        .foregroundStyle(.secondary)
    }
  }

  private func dayLabel(for day: Date) -> String {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: Date())
    let diff = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: day)).day
    switch diff {
    case 0: return "今日"
    case 1: return "明日"
    default:
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "ja_JP")
      formatter.dateFormat = "M/d(E)"
      return formatter.string(from: day)
    }
  }
}

#Preview("7日×時刻グリッド") {
  // 予報を持たない地点（＝全マスが「予報なし」）と、雲量を持つ地点を並べて破線の見え方を確かめる
  let start = Calendar.current.startOfDay(for: Date())
  let forecasts = (0..<(24 * 7)).map { index -> ForecastSample in
    ForecastSample(
      time: start.addingTimeInterval(Double(index) * 3600),
      cloudCover: [0, 15, 45, 70, 95][index % 5],
      precipitationProbability: 0)
  }
  let hours = WeekLightGridBuilder.daylightHours(
    latitude: 35.68, longitude: 139.77, from: start)

  return ScrollView {
    VStack(alignment: .leading, spacing: 24) {
      WeekLightGrid(
        days: WeekLightGridBuilder.days(
          latitude: 35.68, longitude: 139.77, cameraAzimuth: 90, forecasts: forecasts,
          from: start, hours: hours))
      WeekLightGrid(
        days: WeekLightGridBuilder.days(
          latitude: 35.68, longitude: 139.77, cameraAzimuth: 90,
          forecasts: [ForecastSample](), from: start, hours: hours))
    }
    .padding()
  }
}
