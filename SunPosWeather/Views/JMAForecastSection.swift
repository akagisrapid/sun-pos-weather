import SwiftData
import SwiftUI

/// 気象庁が発表した予報をそのまま載せる欄。設定で「気象庁の発表予報」を選んだときに、
/// WeatherKit の週間予報の帯と出典表示に代わって出す。
///
/// 地点ではなく**区域**の予報なので、区域名・発表した気象台・発表時刻を必ず添える。
/// アイコンは付けない（「晴後雨」を1つの絵にすると、発表の意味を変えてしまう）
struct JMAForecastSection: View {
  let spot: ShootingSpot
  @Binding var selectedDay: Date
  let calendar: Calendar
  /// false のときは、予報の中身を出さず、取得と、取得できないときの説明だけを受け持つ
  var isExpanded = true
  /// 出典・区域名・発表時刻（`JMACredit`）をこの欄に出すか。false にするなら呼び出し側で必ず出す
  var showsCredit = true

  @Environment(\.modelContext) private var modelContext
  @State private var isLoading = false
  @State private var error: JMAForecastService.JMAError?

  private var forecast: JMAForecast? { spot.jmaForecast }

  /// 過ぎた日は並べない（手元に残っている古い発表を開いたとき）
  private var days: [JMAForecast.Day] {
    let today = Calendar.current(in: JMAForecastService.timeZone).startOfDay(for: Date())
    return forecast?.days.filter { $0.date >= today } ?? []
  }

  private var selected: JMAForecast.Day? {
    forecast?.day(on: selectedDay, calendar: calendar)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      // 地図のカード（showsCredit == false）は取得時刻を日付の行に出すので、取り直しが要るときだけ出す
      if showsCredit || forecast == nil || error != nil {
        Button {
          Task { await fetch() }
        } label: {
          if isLoading {
            ProgressView().controlSize(.mini)
          } else {
            ForecastFreshnessLabel(lastFetchedAt: forecast?.fetchedAt)
          }
        }
        .disabled(isLoading)
        .frame(maxWidth: .infinity, alignment: .trailing)
      }

      errorView

      if forecast != nil {
        if isExpanded, !days.isEmpty { strip }
        if let selected {
          if isExpanded { detail(selected) }
        } else {
          Text("この日の予報は発表されていません")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }

      if showsCredit { JMACredit(spot: spot, day: selectedDay, calendar: calendar) }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .task(id: spot.id) {
      let age = forecast.map { Date().timeIntervalSince($0.fetchedAt) } ?? .infinity
      if age > WeatherService.cacheInterval { await fetch() }
    }
  }

  @ViewBuilder
  private var errorView: some View {
    switch error {
    case .outsideCoverage:
      Text("この場所の予報区域が見つかりません（国外・海上など）")
        .font(.caption)
        .foregroundStyle(.secondary)
    case .needsAreaChoice(let cities):
      Text("この市町村は予報区域が分かれています。地点のある方を選んでください")
        .font(.caption)
      VStack(alignment: .leading) {
        ForEach(cities) { city in
          Button(city.name) {
            spot.jmaCityCode = city.id
            Task { await fetch() }
          }
          .buttonStyle(.bordered)
          .controlSize(.small)
        }
      }
    case .invalidResponse:
      Text("気象庁の予報を取得できませんでした")
        .font(.caption)
        .foregroundStyle(.secondary)
    case nil:
      EmptyView()
    }
  }

  private var strip: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(alignment: .top, spacing: 6) {
        ForEach(days) { day in
          chip(day)
        }
      }
      .padding(.horizontal, 2)
    }
    .scrollBounceBehavior(.basedOnSize)
  }

  private func chip(_ day: JMAForecast.Day) -> some View {
    let isSelected = calendar.isDate(day.date, inSameDayAs: selectedDay)
    return Button {
      selectedDay = day.date
    } label: {
      VStack(spacing: 3) {
        Text(calendar.relativeDayLabel(for: day.date))
          .font(.caption2.weight(isSelected ? .bold : .regular))
          .foregroundStyle(isSelected ? Color.orange : .primary)
          .lineLimit(1)
        Text(day.weatherLabel)
          .font(.caption2)
          .multilineTextAlignment(.center)
          .lineLimit(3)
          .minimumScaleFactor(0.7)
          .frame(maxHeight: .infinity)
        // 6時間ごとの値しか無い日は、代表値を作らず「—」にして下の欄で読ませる
        Text(day.dailyRainChance.map { "\($0)%" } ?? "—")
          .font(.system(.caption2, design: .monospaced))
          .foregroundStyle(day.dailyRainChance == nil ? Color.primary : .indigo)
          .accessibilityLabel(
            day.dailyRainChance.map { Text("降水確率 \($0)%") } ?? Text("日ごとの降水確率なし"))
      }
      .frame(width: 66, height: 72)
      .padding(.vertical, 6)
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

  private func detail(_ day: JMAForecast.Day) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(day.weatherText ?? day.weatherLabel)
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
      if !day.rainChances.isEmpty {
        Text("降水確率（6時間ごと）")
          .font(.caption2)
          .foregroundStyle(.secondary)
        HStack(spacing: 12) {
          ForEach(day.rainChances, id: \.start) { chance in
            VStack(spacing: 0) {
              Text("\(chance.start.shortTime(in: JMAForecastService.timeZone))〜")
                .foregroundStyle(.secondary)
              Text("\(chance.percent)%")
                .foregroundStyle(.indigo)
            }
            .font(.caption2.monospacedDigit())
          }
        }
      } else if let rain = day.dailyRainChance {
        Text("降水確率 \(rain)%")
          .font(.caption)
          .foregroundStyle(.indigo)
      }
      if let reliability = day.reliability {
        Text("週間予報の信頼度 \(reliability)")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func fetch() async {
    isLoading = true
    defer { isLoading = false }
    do {
      try await JMAForecastService.refresh(spot: spot)
      error = nil
      // 保存前のプレビュー地点は SwiftData に無い。値は spot に載っているので保存時に引き継がれる
      if spot.modelContext != nil { try? modelContext.save() }
    } catch let failure as JMAForecastService.JMAError {
      error = failure
    } catch {
      if !Task.isCancelled { self.error = .invalidResponse }
    }
  }
}

/// 気象庁の予報に必ず添える、区域名・発表官署・発表時刻と出典。
/// 予報を画面に出すところでは、これも見える位置に置く
struct JMACredit: View {
  let spot: ShootingSpot
  let day: Date
  let calendar: Calendar

  var body: some View {
    if let forecast = spot.jmaForecast {
      VStack(alignment: .leading, spacing: 2) {
        if let day = forecast.day(on: day, calendar: calendar) {
          Text(
            "\(day.areaName)の予報（\(day.publishingOffice) \(reportedText(day.reportedAt)) 発表）"
          )
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        }
        Link("出典：気象庁ホームページ", destination: forecast.sourceURL)
      }
      .font(.caption2)
    }
  }

  private func reportedText(_ date: Date) -> String {
    date.formatted(
      Date.FormatStyle(timeZone: JMAForecastService.timeZone)
        .month(.defaultDigits).day().hour().minute())
  }
}
