import SwiftUI

enum SpotGenre: String, Codable, CaseIterable, Identifiable {
  case railway
  case landscape
  case aircraft
  case other

  var id: String { rawValue }

  var label: String {
    switch self {
    case .railway: return "鉄道"
    case .landscape: return "風景"
    case .aircraft: return "飛行機"
    case .other: return "その他"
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
    case .railway: return "列車進行方向"
    case .landscape: return nil
    case .aircraft: return "滑走路方位"
    case .other: return "被写体方位"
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
