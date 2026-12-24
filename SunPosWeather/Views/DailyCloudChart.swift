import Charts
import SwiftUI

struct DailyCloudChart: View {
  let conditions: [SunCondition]
  @Binding var selectedHour: Double
  let sunTimes: SunTimes
  let goldenHourWindows: [DateInterval]
  /// 光の入射区分が続く時間帯。チャートの下端に帯として敷く。
  /// **雲量の推移と同じ時間軸に重ねること自体が目的**で、「順光で雲が少ないのはいつか」を
  /// 二つのグラフを見比べずに読めるようにする。カメラ向き未設定なら空（帯を出さない）
  let incidenceWindows: [IncidenceWindow]
  /// 横軸の「何時」を数えるカレンダー。地点の現地タイムゾーンのもの
  let calendar: Calendar
  /// チャートを直接つまんで時刻を変えたときに呼ばれる。自動再生を止めるために使う
  /// （再生中にドラッグすると、送られる値とドラッグした値が奪い合いになる）
  var onScrub: (() -> Void)?

  var body: some View {
    Chart {
      ForEach(goldenHourWindows, id: \.start) { window in
        RectangleMark(
          xStart: .value("開始", hourValue(window.start)),
          xEnd: .value("終了", hourValue(window.end))
        )
        .foregroundStyle(.orange.opacity(0.12))
      }

      // 入射区分の帯は下端に低く敷く。雲量のカーブと同じ絵の中にありながら、
      // カーブそのものを隠さない高さ（y スケール 0...100 に対して 7）
      ForEach(incidenceWindows) { window in
        RectangleMark(
          xStart: .value("開始", hourValue(window.interval.start)),
          xEnd: .value("終了", hourValue(window.interval.end)),
          yStart: .value("下", 0),
          yEnd: .value("上", 7)
        )
        .foregroundStyle(window.group.color.opacity(0.55))
      }

      // 予報のない時刻（cloudCover == nil）は描画しない。0% として線を引くと快晴と誤読される。
      // 階段状に描くのは、曲線や斜めの線でつなぐと元の予報に無い途中の値を示してしまうため
      ForEach(forecastedConditions, id: \.time) { entry in
        AreaMark(
          x: .value("時刻", hourValue(entry.time)),
          y: .value("雲量", Double(entry.cloudCover))
        )
        .foregroundStyle(
          .linearGradient(
            colors: [.blue.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom)
        )
        .interpolationMethod(.stepCenter)
        LineMark(
          x: .value("時刻", hourValue(entry.time)),
          y: .value("雲量", Double(entry.cloudCover))
        )
        .foregroundStyle(.blue)
        .interpolationMethod(.stepCenter)
      }

      if let sunrise = sunTimes.sunrise {
        RuleMark(x: .value("日の出", hourValue(sunrise)))
          .foregroundStyle(.yellow.opacity(0.6))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
      }
      if let sunset = sunTimes.sunset {
        RuleMark(x: .value("日の入り", hourValue(sunset)))
          .foregroundStyle(.indigo.opacity(0.5))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
      }

      RuleMark(x: .value("選択時刻", selectedHour))
        .foregroundStyle(.orange.opacity(0.7))
        .lineStyle(StrokeStyle(lineWidth: 1.5))
    }
    .chartXScale(domain: 0...24)
    .chartYScale(domain: 0...100)
    .chartXAxis {
      AxisMarks(values: [0, 6, 12, 18, 24]) { value in
        AxisGridLine()
        AxisValueLabel {
          if let hour = value.as(Int.self) {
            Text(calendar.hourAxisLabel(hour))
          }
        }
      }
    }
    .chartYAxis(.hidden)
    .frame(height: 90)
    .chartOverlay { proxy in
      GeometryReader { geo in
        Rectangle()
          .fill(.clear)
          .contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0)
              .onChanged { value in
                let frame = geo[proxy.plotAreaFrame]
                let x = value.location.x - frame.origin.x
                guard x >= 0, x <= frame.width, let hour: Double = proxy.value(atX: x) else {
                  return
                }
                onScrub?()
                selectedHour = min(23.75, max(0, (hour * 4).rounded() / 4))
              }
          )
      }
    }
  }

  /// 雲量の予報がある時刻だけを取り出す
  private var forecastedConditions: [(time: Date, cloudCover: Int)] {
    conditions.compactMap { condition in
      condition.cloudCover.map { (time: condition.time, cloudCover: $0) }
    }
  }

  private func hourValue(_ date: Date) -> Double {
    calendar.hourValue(of: date)
  }
}
