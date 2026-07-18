import Charts
import SwiftUI

struct DailyScoreChart: View {
  let scores: [TimeSlotScore]
  @Binding var selectedHour: Double
  let sunTimes: SunTimes

  var body: some View {
    Chart {
      ForEach(scores) { score in
        AreaMark(
          x: .value("時刻", hourValue(score.time)),
          y: .value("スコア", score.totalScore)
        )
        .foregroundStyle(
          .linearGradient(
            colors: [.orange.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom)
        )
        LineMark(
          x: .value("時刻", hourValue(score.time)),
          y: .value("スコア", score.totalScore)
        )
        .foregroundStyle(.orange)
        .interpolationMethod(.catmullRom)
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
    .chartYScale(domain: 0...1)
    .chartXAxis {
      AxisMarks(values: [0, 6, 12, 18, 24]) { value in
        AxisGridLine()
        AxisValueLabel {
          if let hour = value.as(Int.self) {
            Text("\(hour)")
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
                selectedHour = min(23.75, max(0, (hour * 4).rounded() / 4))
              }
          )
      }
    }
  }

  private func hourValue(_ date: Date) -> Double {
    let cal = Calendar.current
    let h = cal.component(.hour, from: date)
    let m = cal.component(.minute, from: date)
    return Double(h) + Double(m) / 60.0
  }
}
