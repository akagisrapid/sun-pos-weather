import Foundation
import WeatherKit

/// WeatherKit の `WeatherCondition`（rawValue で保存してある）を表示用に戻す窓口。
///
/// 文言は Apple のローカライズをそのまま使う。約 40 ケースを自前で和訳し直すと、
/// WeatherKit 側の追加に追従できないうえ、同じ天気を別の言葉で呼ぶことになる。
///
/// **ここでも良し悪しは言わない。** 「曇り」「霧」は事実の呼び名であって、
/// 撮影に向く/向かないの判定ではない（docs/design-notes.md「設計方針: スコアを持たない」）
enum ForecastCondition {
  /// 保存された rawValue から、その場のロケールに合わせた天気の呼び名を返す。
  /// 未取得（nil）や WeatherKit 側で廃止された値では nil
  static func label(for code: String?) -> String? {
    guard let code, let condition = WeatherCondition(rawValue: code) else { return nil }
    return condition.description
  }

  /// 視程が雲量と別に効いてくる天気か（霧・煙霧・砂塵）。
  /// 雲量が少なくても遠景が抜けない状況を、雲量の数字だけからは読み取れないため
  static func obscuresDistance(_ code: String?) -> Bool {
    guard let code, let condition = WeatherCondition(rawValue: code) else { return false }
    switch condition {
    case .foggy, .haze, .smoky, .blowingDust: return true
    default: return false
    }
  }
}
