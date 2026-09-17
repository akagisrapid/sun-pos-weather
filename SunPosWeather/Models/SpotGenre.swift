import SwiftUI

enum SpotGenre: String, Codable, CaseIterable, Identifiable {
  case railway
  case landscape
  case aircraft
  case other

  var id: String { rawValue }

  var label: String {
    switch self {
    case .railway: return String(localized: "鉄道")
    case .landscape: return String(localized: "風景")
    case .aircraft: return String(localized: "飛行機")
    case .other: return String(localized: "その他")
    }
  }

  var icon: String {
    switch self {
    case .railway: return "tram.fill"
    case .landscape: return "mountain.2.fill"
    case .aircraft: return "airplane"
    case .other: return "camera.fill"
    }
  }

  /// 被写体の軸方向スライダー・補助線のラベル。nil の場合はその UI 自体を非表示にする
  var subjectAxisLabel: String? {
    switch self {
    case .railway: return String(localized: "列車進行方向")
    case .landscape: return nil
    case .aircraft: return String(localized: "滑走路方位")
    case .other: return String(localized: "被写体方位")
    }
  }

  var subjectAxisIcon: String {
    switch self {
    case .railway: return "tram"
    case .landscape: return "mountain.2"
    case .aircraft: return "airplane"
    case .other: return "scope"
    }
  }

  var axisColor: Color {
    switch self {
    case .railway: return .brown
    case .landscape: return .brown
    case .aircraft: return .indigo
    case .other: return .brown
    }
  }

  /// 被写体のおおよその実高（メートル）。影の長さを実寸で示すために使う。
  ///
  /// **3D シーンの見た目とは切り離してある。** シーンは無次元で、被写体の高さは
  /// ジャンルによらず揃えてある（影の伸び方を一貫させるため）。ここは数値表示専用。
  ///
  /// nil は「既定値を置けない」＝**実寸の表示自体を出さない**契約。風景の被写体は
  /// 山にも建物にもなり、高さは地点ごとに違うので、代表値を決めると必ず外れる
  /// （`subjectAxisLabel` の nil と同じ考え方）
  var subjectHeightMeters: Double? {
    switch self {
    case .railway: return 4.1
    case .landscape: return nil
    case .aircraft: return 12
    case .other: return 1.7
    }
  }

  /// true の場合、軸方向は「進行方向」を持つ片矢印として描画する（鉄道など）。
  /// false の場合は両方向に伸びる直線として描画する（滑走路など）
  var showsDirectionArrow: Bool {
    switch self {
    case .railway: return true
    case .landscape: return false
    case .aircraft: return false
    case .other: return true
    }
  }
}
