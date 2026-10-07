import Charts
import SwiftUI

/// 1 年ぶんの「光の向きの巡り」を 月 × 時刻 のグリッドで見る画面。
///
/// 統合画面（`InteractiveSimulatorView`）が扱うのは 1 日の中の時刻だけで、**同じ地点に
/// いつ行くべきか**（順光がどの季節のどの時間帯に来るか）はどこにも出ていなかった。
/// 日をまたぐ比較に意味が出るのは月・季節の単位なので、軸は日ではなく月にしてある
/// （7 日 × 時刻のグリッドは太陽の方位がほとんど動かず、撤回済み）。
///
/// **雲量は載せない。** 予報は 7 日先までしか無いので、年間の枠には入らない。
/// ここで見えるのは天気と無関係に決まる光の向きだけ。
struct YearlyLightView: View {
  let spot: ShootingSpot
  let year: Int
  /// 統合画面で 3D を回して見ている向き。nil（未設定）では入射区分そのものが決まらない
  let cameraAzimuth: Double?

  @State private var rows: [MonthlyIncidence] = []

  var body: some View {
    Group {
      if cameraAzimuth == nil {
        ContentUnavailableView(
          "カメラ向きが未設定",
          systemImage: "camera.metering.unknown",
          description: Text("3D を回してカメラの向きを決めると、その向きで年間の光の巡りが出ます"))
      } else {
        chart
      }
    }
    .navigationTitle("年間の光の巡り")
    .navigationBarTitleDisplayMode(.inline)
    .task(id: "\(year)-\(cameraAzimuth ?? -1)-\(spot.timeZone.identifier)") {
      rows = SunConditionCalculator.monthlyIncidenceWindows(
        latitude: spot.latitude, longitude: spot.longitude,
        cameraAzimuth: cameraAzimuth, year: year, calendar: spot.calendar)
    }
  }

  private var chart: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Chart {
          ForEach(rows) { row in
            ForEach(row.windows) { window in
              let start = hourValue(window.interval.start)
              let end = hourValue(window.interval.end)
              RectangleMark(
                xStart: .value("開始", start),
                // 24 時ちょうどで終わる時間帯は翌 0 時のサンプルで閉じるため 0 に落ちる
                xEnd: .value("終了", end <= start ? 24 : end),
                y: .value("月", monthLabel(row.month))
              )
              .foregroundStyle(window.group.color.opacity(0.55))
            }
          }
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: (1...12).map(monthLabel))
        .chartXAxis {
          AxisMarks(values: [0, 6, 12, 18, 24]) { value in
            AxisGridLine()
            AxisValueLabel {
              if let hour = value.as(Int.self) { Text(spot.calendar.hourAxisLabel(hour)).font(.caption) }
            }
          }
        }
        .chartYAxis {
          // preset: .aligned でないと、月のラベルが帯の中心からずれて読めなくなる
          AxisMarks(preset: .aligned, position: .leading) { value in
            AxisValueLabel {
              if let label = value.as(String.self) { Text(label).font(.caption) }
            }
          }
        }
        .frame(height: 340)

        // 帯と同じ色で凡例を出す。どれかを目立たせない配色にしてあるので
        // （逆光を待つ人には逆光の帯が同じだけ重要）、並び順にも意味を持たせない
        HStack(spacing: 14) {
          ForEach([LightGeometry.IncidenceGroup.front, .side, .back], id: \.rawValue) { group in
            HStack(spacing: 4) {
              RoundedRectangle(cornerRadius: 2)
                .fill(group.color.opacity(0.55))
                .frame(width: 14, height: 10)
              Text(group.label).font(.caption)
            }
          }
        }

        VStack(alignment: .leading, spacing: 3) {
          Text("各月15日・\(String(year))年、カメラ向き \(Int(cameraAzimuth ?? 0))°")
          Text("帯が無い時間は太陽が地平線下")
          Text("雲量は載せていない（予報は7日先まで）")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
      }
      .padding()
      // iPad で横いっぱいに伸ばすと、1 時間の幅が間延びして帯の切れ目が読みにくい
      .frame(maxWidth: Layout.contentMaxWidth)
      .frame(maxWidth: .infinity)
    }
  }

  private func monthLabel(_ month: Int) -> String { spot.calendar.shortMonthSymbols[month - 1] }

  private func hourValue(_ date: Date) -> Double {
    spot.calendar.hourValue(of: date)
  }
}

#Preview("年間の光の巡り") {
  NavigationStack {
    YearlyLightView(
      spot: ShootingSpot(
        name: "プレビュー", latitude: 35.6812, longitude: 139.7671,
        subjectAzimuth: 0, cameraAzimuth: 0),
      year: 2026, cameraAzimuth: 0)
  }
}
