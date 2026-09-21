import SwiftUI

/// 周辺の地形から稜線の仰角を自動推定するボタン。現地で見た目測するしかなかった
/// 「稜線の高さ」を、行ったことのない地点でも下調べできるようにする。
///
/// 結果をどこへ反映するか（編集パネルのスライダー／地点そのもの）は呼び出し側に委ねる
/// （`onEstimate`）。推定はあくまで目安なので、別枠の「確定値」にはせず、
/// 呼び出し側がそのまま既存の編集可能な値へ流し込む。
///
/// パディングは持たせず素の内容だけを返す（呼び出し側ごとにレイアウトが違うため、
/// `IncidenceLabel` などの語彙ラベルと同じ扱いにしてある）
struct RidgeEstimateButton: View {
  let latitude: Double
  let longitude: Double
  let onEstimate: (TerrainElevationService.RidgeEstimate) -> Void

  @State private var isEstimating = false
  @State private var errorMessage: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Button {
        Task { await estimate() }
      } label: {
        HStack(spacing: 6) {
          if isEstimating {
            ProgressView().controlSize(.mini)
          } else {
            Image(systemName: "wand.and.stars")
          }
          Text("周辺の地形から自動推定")
        }
        .font(.subheadline)
      }
      .disabled(isEstimating)

      if let errorMessage {
        Text(errorMessage)
          .font(.caption2)
          .foregroundStyle(.red)
      } else {
        Text("推定値なので、現地の印象と違えば手で調整できる")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func estimate() async {
    isEstimating = true
    errorMessage = nil
    defer { isEstimating = false }
    do {
      let estimate = try await TerrainElevationService.estimateRidge(
        latitude: latitude, longitude: longitude)
      onEstimate(estimate)
    } catch {
      errorMessage = String(localized: "地形データを取得できませんでした（電波状況を確認して再試行してください）")
    }
  }
}
