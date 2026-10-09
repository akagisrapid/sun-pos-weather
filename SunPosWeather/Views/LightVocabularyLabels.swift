import SwiftUI

/// 一覧・比較の行に「光がどちら側から当たるか」と「どんな質の光か」を言葉で出すラベル。
///
/// 俯瞰図のサムネイルは 40pt では光の向きの気配しか伝わらず、雲量は数字でしか出ていなかったため、
/// 一覧行・比較行は「仰角と天気が並んでいるだけ」という他アプリと同じ見た目になっていた。
/// アプリ固有の語彙（`LightGeometry`）を行の中に持ち込むのがここの役割。
///
/// **文言そのものは `LightGeometry` に集約されている。ここで別の言い回しを作らないこと。**
/// 行と詳細画面で呼び方が違うと、同じ状態を指しているのかどうかが読み手に分からなくなる。

extension LightGeometry.IncidenceGroup {
  /// 時間帯の帯を塗り分ける色。**どれかを「良い色」にしないこと**（順光を暖色で
  /// 目立たせると、逆光を待っている人には avoid すべき時間帯に見える）。
  /// 帯と、その時間帯を読み上げる文字は必ず同じ色を使う — 凡例を置かずに対応が付く
  var color: Color {
    switch self {
    case .front: return .orange
    case .side: return .teal
    case .back: return .purple
    }
  }
}

/// 入射区分（順光・サイド光・逆光の8区分）を 1 行で示す。
/// 太陽が地平線下のときは「直射光なし」になる
struct IncidenceLabel: View {
  let illumination: LightGeometry.Illumination
  var font: Font = .caption

  init(illumination: LightGeometry.Illumination, font: Font = .caption) {
    self.illumination = illumination
    self.font = font
  }

  init(cameraAzimuth: Double?, sunAzimuth: Double, sunElevation: Double, font: Font = .caption) {
    self.illumination = LightGeometry.illumination(
      cameraAzimuth: cameraAzimuth, sunAzimuth: sunAzimuth, sunElevation: sunElevation)
    self.font = font
  }

  var body: some View {
    Text(illumination.label)
      .font(font)
      // 直射光が無い時間帯は光の向きを語れないので、前に出さず控えめに置く
      .foregroundStyle(illumination.incidence == nil ? Color.secondary : Color.primary)
      .lineLimit(1)
  }
}

/// 影の出方（＝光の質）を 1 行で示す。
///
/// **太陽が地平線下のときは何も描かない。** 直射光が無いのに「くっきりした影」と言うのは嘘になる。
/// 雲量が nil（予報なし）では「影の出方は不明」と言う。予報が無いことを黙って快晴として
/// 扱わない方針（docs/design-notes.md「予報の『無い』を 0 と混同しない」）を、言葉の側でも守るため
struct ShadowSharpnessLabel: View {
  let illumination: LightGeometry.Illumination
  let cloudCover: Int?
  var font: Font = .caption2

  var body: some View {
    // 影の出方は雲量だけで決まるので、カメラ向きが未設定でも太陽さえ出ていれば言える
    if illumination.hasDirectSun {
      Text(LightGeometry.shadowSharpness(cloudCover: cloudCover).label)
        .font(font)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
  }
}

/// 雲量や時刻によって語彙がどう変わるかは実機では確かめにくい（その日の予報に
/// 曇天の時刻が無ければ晴れの言い回ししか出ない）ため、代表的な組み合わせを並べておく
private struct LightVocabularyPreview: View {
  private struct Sample: Identifiable {
    let id = UUID()
    let name: String
    let sunAzimuth: Double
    let sunElevation: Double
    let cloudCover: Int?
  }

  private let samples = [
    Sample(name: "快晴の順光", sunAzimuth: 180, sunElevation: 30, cloudCover: 0),
    Sample(name: "曇天の順光", sunAzimuth: 180, sunElevation: 30, cloudCover: 90),
    Sample(name: "予報なしの逆光", sunAzimuth: 0, sunElevation: 20, cloudCover: nil),
    Sample(name: "薄曇りのサイド光", sunAzimuth: 90, sunElevation: 40, cloudCover: 60),
    Sample(name: "日没後", sunAzimuth: 180, sunElevation: -4, cloudCover: 10),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      ForEach(samples) { sample in
        let illumination = LightGeometry.illumination(
          cameraAzimuth: 0, sunAzimuth: sample.sunAzimuth, sunElevation: sample.sunElevation)
        HStack {
          Text(sample.name)
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .frame(width: 110, alignment: .leading)
          VStack(alignment: .leading, spacing: 1) {
            IncidenceLabel(illumination: illumination)
            ShadowSharpnessLabel(illumination: illumination, cloudCover: sample.cloudCover)
          }
          Spacer()
        }
      }
    }
    .padding()
  }
}

#Preview("光の語彙") {
  LightVocabularyPreview()
}
