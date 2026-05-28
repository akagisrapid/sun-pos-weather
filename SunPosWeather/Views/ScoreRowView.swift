import SwiftUI

struct ScoreRowView: View {
  let score: TimeSlotScore

  private var scoreColor: Color {
    switch score.totalScore {
    case 0.7...: return .orange
    case 0.4...: return .yellow
    default: return .gray
    }
  }

  var body: some View {
    HStack(spacing: 12) {
      // Time
      Text(score.time.formatted(date: .omitted, time: .shortened))
        .font(.system(.body, design: .monospaced))
        .frame(width: 56, alignment: .leading)

      // Score bar
      GeometryReader { geo in
        ZStack(alignment: .leading) {
          RoundedRectangle(cornerRadius: 4)
            .fill(Color(.systemFill))
          RoundedRectangle(cornerRadius: 4)
            .fill(scoreColor)
            .frame(width: geo.size.width * score.totalScore)
        }
      }
      .frame(height: 10)

      // Score value
      Text(String(format: "%.0f", score.totalScore * 100))
        .font(.system(.caption, design: .monospaced).bold())
        .foregroundStyle(scoreColor)
        .frame(width: 28, alignment: .trailing)

      // Cloud & sun info
      VStack(alignment: .trailing, spacing: 2) {
        HStack(spacing: 4) {
          Image(systemName: cloudIcon(score.cloudCover))
            .font(.caption2)
          Text("\(score.cloudCover)%")
            .font(.caption2)
        }
        .foregroundStyle(.secondary)
        HStack(spacing: 4) {
          Image(systemName: "sun.min")
            .font(.caption2)
          Text(String(format: "%.0f°", score.sunElevation))
            .font(.caption2)
        }
        .foregroundStyle(score.sunElevation < 0 ? Color.gray : Color.orange)
      }
    }
    .padding(.vertical, 2)
  }

  private func cloudIcon(_ cover: Int) -> String {
    switch cover {
    case ..<20: return "sun.max"
    case ..<50: return "cloud.sun"
    case ..<80: return "cloud"
    default: return "cloud.fill"
    }
  }
}
