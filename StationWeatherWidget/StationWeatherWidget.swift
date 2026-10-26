import SwiftUI
import WidgetKit

// MARK: - Widget

struct StationWeatherWidget: Widget {
    let kind = "StationWeatherWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: StationWeatherIntent.self,
                               provider: StationWeatherProvider()) { entry in
            StationWeatherView(entry: entry)
        }
        .configurationDisplayName("駅の天気予報")
        .description("気圧の変化で10時間後の天気を予測します")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

// 既存のWidgetBundleがある場合はそちらに StationWeatherWidget() を追加してこれは削除
@main
struct StationWeatherBundle: WidgetBundle {
    var body: some Widget { StationWeatherWidget() }
}

// MARK: - Palette

enum Palette {
    static let frame    = Color(red: 0.17, green: 0.14, blue: 0.11)
    static let panel    = Color(red: 0.07, green: 0.065, blue: 0.06)
    static let gold     = LinearGradient(colors: [Color(red: 1.0, green: 0.88, blue: 0.56),
                                                  Color(red: 0.84, green: 0.62, blue: 0.26)],
                                         startPoint: .top, endPoint: .bottom)
    static let cream    = Color(red: 0.92, green: 0.90, blue: 0.84)
    static let card     = Color(white: 0.96)
    static let sunRed   = Color(red: 0.94, green: 0.47, blue: 0.40)
    static let cloud    = Color(white: 0.33)
    static let umbrella = Color(red: 0.12, green: 0.42, blue: 0.82)
    static let rain     = Color(red: 0.38, green: 0.62, blue: 0.92)
    static let arrowUp  = Color(red: 0.90, green: 0.20, blue: 0.15)
    static let arrowDown = Color(red: 0.15, green: 0.40, blue: 0.85)

    static let bezelLit   = [Color(red: 1.0, green: 0.80, blue: 0.38), Color(red: 0.93, green: 0.50, blue: 0.12)]
    static let bezelUnlit = [Color(red: 0.62, green: 0.56, blue: 0.30), Color(red: 0.36, green: 0.32, blue: 0.16)]
}

// MARK: - Main View

struct StationWeatherView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StationWeatherEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall:  small
            case .systemMedium: medium
            default:            large
            }
        }
        .containerBackground(for: .widget) { PanelBackground() }
    }

    // 小:タイトル+ランプのみ
    private var small: some View {
        VStack(spacing: 4) {
            GoldTitle(size: 13)
            LampGrid(lit: entry.forecast, spacing: 5, labelSize: 5.5)
            Attribution(size: 5)
        }
        .padding(11)
    }

    // 中:左に看板文字、右にランプ
    private var medium: some View {
        HStack(spacing: 10) {
            VStack(spacing: 6) {
                Header(titleSize: 18, captionSize: 7.5)
                Spacer(minLength: 0)
                VStack(spacing: 1) {
                    ForEach(footerLines, id: \.self) { Text($0) }
                }
                .font(SignFont.condensed(SignFont.footer, size: 11, width: SignFont.footerWidth))
                .foregroundStyle(footerColor)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                Attribution(size: 6)
            }
            .frame(maxWidth: .infinity)
            LampGrid(lit: entry.forecast, spacing: 5, labelSize: 6)
        }
        .padding(12)
    }

    // 大:実機の中央パネルをそのまま
    private var large: some View {
        VStack(spacing: 8) {
            Header(titleSize: 24, captionSize: 10)
            LampGrid(lit: entry.forecast, spacing: 10, labelSize: 10)
                .frame(maxHeight: .infinity)
            Text(footerLines.joined(separator: "-"))
                .font(SignFont.condensed(SignFont.footer, size: 15, width: SignFont.footerWidth))
                .foregroundStyle(footerColor)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            HStack {
                if let r = entry.reading {
                    Text(r.method == .trend
                         ? String(format: "%.1fhPa  過去3h %+.1fhPa", r.current, r.delta)
                         : String(format: "%.1fhPa  10h後 %+.1fhPa", r.current, r.delta))
                }
                Spacer()
                Attribution(size: 7)
            }
            .font(.system(size: 7, design: .monospaced))
            .foregroundStyle(Palette.cream.opacity(0.35))
        }
        .padding(14)
    }

    private var footerLines: [String] {
        switch entry.status {
        case .ok:         ["\(entry.stationName)中心20Km圏内", "10時間後の予報です"]
        case .noLocation: ["位置情報を", "取得できません"]
        case .failed:     ["気圧データを", "取得できません"]
        }
    }

    private var footerColor: Color {
        entry.status == .ok ? Palette.cream : Color(red: 1, green: 0.45, blue: 0.35)
    }
}

// MARK: - Parts

struct Header: View {
    let titleSize: CGFloat
    let captionSize: CGFloat

    var body: some View {
        VStack(spacing: titleSize * 0.2) {
            GoldTitle(size: titleSize)
            CaptionPlate(size: captionSize)
        }
    }
}

struct Attribution: View {
    let size: CGFloat
    var body: some View {
        // WeatherKit の帰属表示( Weather)
        Text("\u{F8FF}Weather")
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(Palette.cream.opacity(0.45))
    }
}

struct PanelBackground: View {
    var body: some View {
        ZStack {
            Palette.frame
            ContainerRelativeShape()
                .inset(by: 4)
                .fill(LinearGradient(colors: [Color(white: 0.11), Palette.panel],
                                     startPoint: .top, endPoint: .bottom))
        }
    }
}

struct LampGrid: View {
    let lit: StationForecast?
    var spacing: CGFloat = 8
    var labelSize: CGFloat = 7

    var body: some View {
        // 実機と同じ並び:左上 よくなる / 右上 下り坂 / 左下 上り坂 / 右下 わるくなる
        Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
            GridRow { lamp(.better); lamp(.downhill) }
            GridRow { lamp(.uphill); lamp(.worse) }
        }
        .aspectRatio(1.25, contentMode: .fit)
    }

    private func lamp(_ k: StationForecast) -> some View {
        LampView(kind: k, isLit: k == lit, labelSize: labelSize)
    }
}

struct LampView: View {
    let kind: StationForecast
    let isLit: Bool
    let labelSize: CGFloat

    var body: some View {
        ZStack {
            // アクリルの縁
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(LinearGradient(colors: isLit ? Palette.bezelLit : Palette.bezelUnlit,
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: isLit ? .orange.opacity(0.85) : .clear, radius: 6)

            // 黒い枠
            RoundedRectangle(cornerRadius: 1.5).fill(.black).padding(4)

            // 絵柄カード
            VStack(spacing: 0) {
                LampIcon(kind: kind)
                Text(kind.label)
                    .font(SignFont.font(SignFont.label, labelSize))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(.black)
                    .padding(.bottom, labelSize * 0.3)
            }
            .padding(.horizontal, 2)
            .background(Palette.card)
            .padding(6)
            .overlay {
                if !isLit { Color.black.opacity(0.38).padding(6) }
            }

            if isLit { BulbRing() }
        }
        .aspectRatio(1.25, contentMode: .fit)
        .widgetAccentable(isLit)
    }
}

/// 点灯中のランプ周囲の豆電球
struct BulbRing: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height, i: CGFloat = 2.5
            let points = [
                CGPoint(x: i, y: i), CGPoint(x: w / 2, y: i), CGPoint(x: w - i, y: i),
                CGPoint(x: w - i, y: h / 2), CGPoint(x: w - i, y: h - i),
                CGPoint(x: w / 2, y: h - i), CGPoint(x: i, y: h - i), CGPoint(x: i, y: h / 2),
            ]
            let d = max(3.5, min(w, h) * 0.06)
            ForEach(points.indices, id: \.self) { idx in
                Circle()
                    .fill(RadialGradient(colors: [.white, Color(red: 1, green: 0.86, blue: 0.45), .orange],
                                         center: .center, startRadius: 0, endRadius: d / 2))
                    .frame(width: d, height: d)
                    .shadow(color: .yellow, radius: 2)
                    .position(points[idx])
            }
        }
    }
}

// MARK: - 絵柄(Canvasで描画)

struct LampIcon: View {
    let kind: StationForecast

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, s = min(w, h)
            switch kind {
            case .better:
                drawSun(ctx, c: CGPoint(x: w / 2, y: h / 2), r: s * 0.26)
            case .downhill:
                drawCloud(ctx, c: CGPoint(x: w * 0.45, y: h * 0.52), r: s * 0.38)
                drawArrow(ctx, at: CGPoint(x: w * 0.85, y: h * 0.24), len: s * 0.3, up: false)
            case .uphill:
                drawSun(ctx, c: CGPoint(x: w * 0.45, y: h * 0.38), r: s * 0.2)
                drawCloud(ctx, c: CGPoint(x: w * 0.45, y: h * 0.68), r: s * 0.3)
                drawArrow(ctx, at: CGPoint(x: w * 0.85, y: h * 0.24), len: s * 0.3, up: true)
            case .worse:
                drawRain(ctx, size: size)
                drawUmbrella(ctx, c: CGPoint(x: w / 2, y: h * 0.48), r: s * 0.34)
            }
        }
    }

    private func drawSun(_ ctx: GraphicsContext, c: CGPoint, r: CGFloat) {
        for k in 0..<16 {
            let a = Double(k) / 16 * 2 * .pi
            var p = Path()
            p.move(to: CGPoint(x: c.x + cos(a) * r * 1.25, y: c.y + sin(a) * r * 1.25))
            p.addLine(to: CGPoint(x: c.x + cos(a) * r * 1.55, y: c.y + sin(a) * r * 1.55))
            ctx.stroke(p, with: .color(Palette.sunRed),
                       style: StrokeStyle(lineWidth: max(1, r * 0.12), lineCap: .round))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                 with: .color(Palette.sunRed))
    }

    private func drawCloud(_ ctx: GraphicsContext, c: CGPoint, r: CGFloat) {
        let blobs: [(CGFloat, CGFloat, CGFloat)] = [
            (-0.62, 0.12, 0.42), (-0.2, -0.24, 0.52), (0.32, -0.08, 0.5), (0.7, 0.2, 0.36),
        ]
        for (dx, dy, rr) in blobs {
            ctx.fill(Path(ellipseIn: CGRect(x: c.x + dx * r - rr * r, y: c.y + dy * r - rr * r,
                                            width: rr * r * 2, height: rr * r * 2)),
                     with: .color(Palette.cloud))
        }
        ctx.fill(Path(roundedRect: CGRect(x: c.x - r, y: c.y, width: r * 2, height: r * 0.56),
                      cornerRadius: r * 0.28),
                 with: .color(Palette.cloud))
    }

    private func drawArrow(_ ctx: GraphicsContext, at c: CGPoint, len: CGFloat, up: Bool) {
        let color = up ? Palette.arrowUp : Palette.arrowDown
        let dir: CGFloat = up ? -1 : 1
        let tip = CGPoint(x: c.x, y: c.y + dir * len / 2)
        let tail = CGPoint(x: c.x, y: c.y - dir * len / 2)

        var shaft = Path()
        shaft.move(to: tail)
        shaft.addLine(to: tip)
        var head = Path()
        head.move(to: CGPoint(x: tip.x - len * 0.25, y: tip.y - dir * len * 0.3))
        head.addLine(to: tip)
        head.addLine(to: CGPoint(x: tip.x + len * 0.25, y: tip.y - dir * len * 0.3))

        let style = StrokeStyle(lineWidth: max(1.2, len * 0.11), lineCap: .round, lineJoin: .round)
        ctx.stroke(shaft, with: .color(color), style: style)
        ctx.stroke(head, with: .color(color), style: style)
    }

    private func drawUmbrella(_ ctx: GraphicsContext, c: CGPoint, r: CGFloat) {
        // 傘布(下端は波形)
        var canopy = Path()
        canopy.move(to: CGPoint(x: c.x - r, y: c.y))
        canopy.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y),
                            control: CGPoint(x: c.x, y: c.y - r * 1.35))
        let seg = r * 2 / 4
        for i in 0..<4 {
            let x0 = c.x + r - seg * CGFloat(i)
            canopy.addQuadCurve(to: CGPoint(x: x0 - seg, y: c.y),
                                control: CGPoint(x: x0 - seg / 2, y: c.y - r * 0.18))
        }
        canopy.closeSubpath()
        ctx.fill(canopy, with: .color(Palette.umbrella))

        // 石突き
        var tip = Path()
        tip.move(to: CGPoint(x: c.x, y: c.y - r * 0.66))
        tip.addLine(to: CGPoint(x: c.x, y: c.y - r * 0.86))
        ctx.stroke(tip, with: .color(Palette.umbrella), lineWidth: max(1, r * 0.08))

        // 柄
        var handle = Path()
        handle.move(to: CGPoint(x: c.x, y: c.y))
        handle.addLine(to: CGPoint(x: c.x, y: c.y + r * 0.85))
        handle.addQuadCurve(to: CGPoint(x: c.x - r * 0.32, y: c.y + r * 0.85),
                            control: CGPoint(x: c.x - r * 0.16, y: c.y + r * 1.12))
        ctx.stroke(handle, with: .color(Palette.umbrella),
                   style: StrokeStyle(lineWidth: max(1, r * 0.1), lineCap: .round))
    }

    private func drawRain(_ ctx: GraphicsContext, size: CGSize) {
        let cols = 7, rows = 4
        for row in 0..<rows {
            for col in 0..<cols {
                let offset: CGFloat = row.isMultiple(of: 2) ? 0.3 : 0.8
                let x = size.width * (CGFloat(col) + offset) / CGFloat(cols)
                let y = size.height * (0.1 + CGFloat(row) * 0.23)
                var p = Path()
                p.move(to: CGPoint(x: x, y: y))
                p.addLine(to: CGPoint(x: x - size.width * 0.025, y: y + size.height * 0.08))
                ctx.stroke(p, with: .color(Palette.rain),
                           style: StrokeStyle(lineWidth: 1, lineCap: .round))
            }
        }
    }
}

// MARK: - Preview

#Preview("Large", as: .systemLarge) {
    StationWeatherWidget()
} timeline: {
    StationWeatherEntry.sample(.better)
    StationWeatherEntry.sample(.downhill)
    StationWeatherEntry.sample(.uphill)
    StationWeatherEntry.sample(.worse)
}

#Preview("Medium", as: .systemMedium) {
    StationWeatherWidget()
} timeline: {
    StationWeatherEntry.sample(.worse)
}

#Preview("Small", as: .systemSmall) {
    StationWeatherWidget()
} timeline: {
    StationWeatherEntry.sample(.uphill)
}
