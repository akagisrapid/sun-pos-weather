import SwiftUI

/// 予報をいつ取得したかを示す小さなラベル。
///
/// 雲量は「予報」であって観測ではないので、いつ時点のものかで意味が変わる。3日前に取った
/// 予報と 5 分前に取った予報が同じ見た目で並んでいると、画面の数字をどこまで信じてよいかが
/// 判断できない。`lastFetchedAt` はモデルには前からあったが、どの画面にも出ていなかった。
///
/// **古いことを警告はしない。** 圏外で更新できない場所でも手元の予報は使えるし、
/// 「古い＝悪い」と決めるのは使う人の判断（docs/design-notes.md「設計方針: スコアを持たない」）。
/// ここは事実を述べるだけで、キャッシュ期限を過ぎたものは色を落として目立たせる程度に留める
struct ForecastFreshnessLabel: View {
  let lastFetchedAt: Date?
  var font: Font = .caption2

  private var isStale: Bool {
    guard let lastFetchedAt else { return true }
    return Date().timeIntervalSince(lastFetchedAt) > WeatherService.cacheInterval
  }

  var body: some View {
    HStack(spacing: 3) {
      Image(systemName: "arrow.clockwise")
      Text(text)
    }
    .font(font)
    .foregroundStyle(isStale ? Color.secondary : Color.secondary.opacity(0.85))
    .lineLimit(1)
  }

  private var text: String {
    guard let lastFetchedAt else { return String(localized: "予報 未取得") }
    let elapsed = Date().timeIntervalSince(lastFetchedAt)
    // 1分未満を「0分前」と出さない。取得直後は「たった今」の方が短く正確
    if elapsed < 60 { return String(localized: "予報 たった今") }
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .short
    return String(localized: "予報 \(formatter.localizedString(for: lastFetchedAt, relativeTo: Date()))")
  }
}

#Preview("取得時刻の表示") {
  VStack(alignment: .leading, spacing: 8) {
    ForecastFreshnessLabel(lastFetchedAt: Date())
    ForecastFreshnessLabel(lastFetchedAt: Date().addingTimeInterval(-20 * 60))
    ForecastFreshnessLabel(lastFetchedAt: Date().addingTimeInterval(-5 * 3600))
    ForecastFreshnessLabel(lastFetchedAt: Date().addingTimeInterval(-3 * 86400))
    ForecastFreshnessLabel(lastFetchedAt: nil)
  }
  .padding()
}
