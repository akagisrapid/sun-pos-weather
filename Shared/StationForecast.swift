import Foundation

/// 駅の天気予報の4つのランプ
enum StationForecast: Int, CaseIterable, Sendable {
    case better     // よくなるでしょう(左上)
    case downhill   // 下り坂(右上)
    case uphill     // 上り坂(左下)
    case worse      // わるくなるでしょう(右下)

    var label: String {
        switch self {
        case .better:   "よくなるでしょう"
        case .downhill: "下 り 坂"
        case .uphill:   "上 り 坂"
        case .worse:    "わるくなるでしょう"
        }
    }
}

/// 判定方法
enum JudgeMethod: String, Codable, CaseIterable, Sendable {
    /// 過去3時間の気圧変化量(実機と同じ方式)
    case trend
    /// WeatherKit の10時間後の予報気圧
    case forecast

    var title: String {
        switch self {
        case .trend:    "気圧の変化量"
        case .forecast: "予報気圧"
        }
    }

    /// 比較する時間幅(時間)
    var hours: Int {
        switch self {
        case .trend:    3
        case .forecast: 10
        }
    }
}

/// 気圧の観測値
struct PressureReading: Sendable {
    /// 現在の気圧 (hPa)
    let current: Double
    /// 比較した時間幅での変化量 (hPa)
    /// trend: 現在 − 3時間前 / forecast: 10時間後 − 現在
    let delta: Double
    let method: JudgeMethod
}

/// 気圧変化 → ランプ判定。実機同様、必ずどれか1つが点灯する。
struct ForecastJudge: Sendable {
    struct Thresholds: Sendable {
        /// これ以上の変化で「よくなる / わるくなる」
        var strong: Double
        /// これ以上の変化で「上り坂 / 下り坂」
        var weak: Double
    }

    /// 3時間変化量用(気象の「気圧傾向」の目安)
    var trend = Thresholds(strong: 1.0, weak: 0.3)
    /// 10時間変化量用(前線・低気圧の接近で数hPa下がるのが目安)
    var forecast = Thresholds(strong: 3.0, weak: 1.0)
    /// 横ばい時の振り分け基準
    var neutralPressure: Double = 1013.0

    func judge(_ r: PressureReading) -> StationForecast {
        let t = r.method == .trend ? trend : forecast
        let d = r.delta
        if d >= t.strong  { return .better }
        if d >= t.weak    { return .uphill }
        if d <= -t.strong { return .worse }
        if d <= -t.weak   { return .downhill }
        // ほぼ横ばい:気圧の高低で上り坂/下り坂に振り分け
        return r.current >= neutralPressure ? .uphill : .downhill
    }
}
