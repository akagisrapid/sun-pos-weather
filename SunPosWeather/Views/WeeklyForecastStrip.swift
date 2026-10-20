import SwiftUI

/// 週間予報を1日1チップで横並びにした帯。**地点を探している段階**で使う。
///
/// 地図をタップした時点では、まだその場所に行くかどうかも決まっていない。時刻ごとの
/// 光の向きより先に「今週どの日なら行けるのか」が要るので、日中の雲量だけを日ごとに畳んで
/// 7日分並べる。チップをタップすると日付が切り替わり、その下のカード（太陽位置・雲量・
/// シミュレーター図）が丸ごとその日のものになる。
///
/// 数字は日中平均の雲量と最大降水確率で、**良し悪しの並べ替えはしない**。
/// 曇りを狙う人も薄曇りを狙う人もいるので、順位を付けた時点で誰かを誤誘導する
/// （docs/design-notes.md「設計方針: スコアを持たない」）
struct WeeklyForecastStrip: View {
  let summaries: [DailyForecastSummary]
  @Binding var selectedDay: Date
  /// チップをタップしたときに呼ばれる。日付変更に伴う付随処理（再取得など）がある画面用
  /// 「今日」「明日」と日の区切りを数えるカレンダー。地点の現地タイムゾーンのもの
  let calendar: Calendar
  var onSelect: ((Date) -> Void)?

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 6) {
        ForEach(summaries) { summary in
          chip(for: summary)
        }
      }
      .padding(.horizontal, 2)
    }
    // チップ自体が押せるので、スクロールビュー側でタップを食わないようにする
    .scrollBounceBehavior(.basedOnSize)
  }

  private func chip(for summary: DailyForecastSummary) -> some View {
    let isSelected = calendar.isDate(summary.day, inSameDayAs: selectedDay)

    return Button {
      selectedDay = summary.day
      onSelect?(summary.day)
    } label: {
      VStack(spacing: 3) {
        Text(dayLabel(for: summary.day))
          .font(.caption2.weight(isSelected ? .bold : .regular))
          .foregroundStyle(isSelected ? Color.orange : .secondary)
          // チップ幅は固定なので、長い言語（「Tomorrow」）は折り返さず縮めて 1 行に収める
          .lineLimit(1)
          .minimumScaleFactor(0.7)

        Image(systemName: SunConditionCalculator.cloudIcon(summary.daytimeCloudCover))
          .font(.system(size: 15))
          .foregroundStyle(summary.daytimeCloudCover == nil ? Color.secondary : .primary)

        Text(summary.daytimeCloudCover.map { "\($0)%" } ?? "—")
          .font(.system(.caption2, design: .monospaced))

        // 降水確率は低い日には出さない。全日に 0% と並ぶと、雨の日の目印にならなくなる
        if let rain = summary.maxPrecipitationChance, rain >= 30 {
          HStack(spacing: 1) {
            Image(systemName: "umbrella.fill")
            Text("\(rain)%")
          }
          .font(.system(size: 9))
          .foregroundStyle(.indigo)
        } else {
          // 傘の有無で高さが変わるとチップが揃わない
          Color.clear.frame(height: 11)
        }
      }
      .frame(width: 50)
      .padding(.vertical, 7)
      .background(
        RoundedRectangle(cornerRadius: 10)
          .fill(isSelected ? Color.orange.opacity(0.16) : Color.secondary.opacity(0.08))
      )
      .overlay(
        RoundedRectangle(cornerRadius: 10)
          .strokeBorder(Color.orange, lineWidth: isSelected ? 1.5 : 0)
      )
    }
    .buttonStyle(.plain)
  }

  /// 「今日」「明日」以外は「8/8(土)」。年は入れない（予報は7日先までなので年をまたいでも読み違えない）
  private func dayLabel(for day: Date) -> String {
    let today = calendar.startOfDay(for: Date())
    let diff = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: day)).day
    switch diff {
    case 0: return String(localized: "今日")
    case 1: return String(localized: "明日")
    default:
      return day.formatted(
        Date.FormatStyle(timeZone: calendar.timeZone).month(.defaultDigits).day()
          .weekday(.abbreviated))
    }
  }
}

#Preview("週間予報の帯") {
  struct Harness: View {
    @State private var day = Date()
    private var summaries: [DailyForecastSummary] {
      let calendar = Calendar.current
      let clouds: [Int?] = [10, 35, 80, 100, nil, 55, 20]
      let rains: [Int?] = [0, 10, 60, 90, nil, 20, 0]
      return (0..<7).compactMap { index in
        guard let day = calendar.date(byAdding: .day, value: index, to: Date()) else { return nil }
        return DailyForecastSummary(
          day: calendar.startOfDay(for: day),
          daytimeCloudCover: clouds[index],
          maxPrecipitationChance: rains[index],
          minVisibilityMeters: nil,
          sampleCount: clouds[index] == nil ? 0 : 12)
      }
    }

    var body: some View {
      WeeklyForecastStrip(summaries: summaries, selectedDay: $day, calendar: .current)
        .padding()
    }
  }
  return Harness()
}
