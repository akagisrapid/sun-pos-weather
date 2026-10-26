import SwiftUI
import UIKit

// Widget Extension(アプリ内でもパネルを表示するならアプリ側も)に含める
//
// 同梱フォント(すべて SIL Open Font License 1.1)
//   Fonts/ZenAntiqueSoft-Regular-Sign.ttf  … タイトル用(「駅の天気予報」の6文字だけにサブセット化)
//   Fonts/ZenMaruGothic-Medium-Sign.ttf    … 注意書き用(注意書き2行の文字だけにサブセット化)
//   Fonts/MPLUSRounded1c-Bold.ttf          … ラベル・フッター用(駅名を自由入力するのでフルセット)
// Info.plist の UIAppFonts に3つとも登録すること

enum SignFont {
    /// タイトル:柔らかい明朝(看板の金文字に近い)
    static let title   = "ZenAntiqueSoft-Regular"
    /// 注意書き:丸ゴシック中太
    static let caption = "ZenMaruGothic-Medium"
    /// ランプのラベル:丸ゴシック太字
    static let label   = "RoundedMplus1c-Bold"
    /// フッター:丸ゴシック太字を長体に
    static let footer  = "RoundedMplus1c-Bold"

    /// 長体の比率(写真と見比べて決めた値)
    static let titleWidth: CGFloat  = 1.0
    static let footerWidth: CGFloat = 0.85

    static func font(_ name: String, _ size: CGFloat) -> Font {
        .custom(name, size: size)
    }

    /// 長体(横方向だけ縮めた書体)。scaleEffect と違ってレイアウト幅も縮む
    static func condensed(_ name: String, size: CGFloat, width: CGFloat) -> Font {
        guard width != 1 else { return .custom(name, size: size) }
        let desc = UIFontDescriptor(name: name, size: size)
            .withMatrix(CGAffineTransform(scaleX: width, y: 1))
        return Font(UIFont(descriptor: desc, size: size))
    }
}

// MARK: - 金文字タイトル

/// 「駅の天気予報」:実物はグラデーションの弱い、ややくすんだ金+細い影
struct GoldTitle: View {
    let size: CGFloat

    var body: some View {
        let text = Text("駅の天気予報")
            .font(SignFont.condensed(SignFont.title, size: size, width: SignFont.titleWidth))
            .tracking(size * 0.04)

        let w = max(0.5, size * 0.03)
        let outline = Color(red: 0.24, green: 0.16, blue: 0.05)

        text
            .foregroundStyle(
                LinearGradient(colors: [Color(red: 0.96, green: 0.84, blue: 0.52),
                                        Color(red: 0.86, green: 0.68, blue: 0.34)],
                               startPoint: .top, endPoint: .bottom)
            )
            .background {
                ZStack {
                    text.foregroundStyle(outline).offset(x: -w)
                    text.foregroundStyle(outline).offset(x: w)
                    text.foregroundStyle(outline).offset(y: -w)
                    text.foregroundStyle(outline).offset(y: w)
                }
            }
            .shadow(color: .black.opacity(0.85), radius: 0, x: w * 2, y: w * 2)
    }
}

// MARK: - 注意書きの枠

/// 実物の枠:1行目の左右に横線、両端から縦線が2行目まで下りる(下辺なし)
///  ─── 気圧の変化で予測します ───
/// │ 気象庁の予報とは関係ありません │
struct CaptionPlate: View {
    let size: CGFloat

    var body: some View {
        let line = Palette.cream.opacity(0.8)
        let lw: CGFloat = max(0.6, size * 0.08)

        VStack(spacing: size * 0.15) {
            HStack(spacing: size * 0.4) {
                Rectangle().fill(line).frame(height: lw)
                Text("気圧の変化で予測します")
                Rectangle().fill(line).frame(height: lw)
            }
            Text("気象庁の予報とは関係ありません")
                .padding(.horizontal, size * 0.9)
        }
        .font(SignFont.font(SignFont.caption, size))
        .tracking(size * 0.05)
        .foregroundStyle(Palette.cream)
        .lineLimit(1)
        .overlay {
            Canvas { ctx, sz in
                let top = size * 0.65   // 1行目の中心あたり
                var p = Path()
                p.move(to: CGPoint(x: lw / 2, y: top))
                p.addLine(to: CGPoint(x: lw / 2, y: sz.height))
                p.move(to: CGPoint(x: sz.width - lw / 2, y: top))
                p.addLine(to: CGPoint(x: sz.width - lw / 2, y: sz.height))
                ctx.stroke(p, with: .color(line), lineWidth: lw)
            }
        }
        .fixedSize()   // 2行目の幅に1行目の横線を揃える
    }
}

// MARK: - 擬似ボールド(ウェイトが1つしかない書体用。現在は未使用)

extension View {
    func fauxBold(_ color: Color, amount: CGFloat = 0.35) -> some View {
        self
            .shadow(color: color, radius: 0, x: amount, y: 0)
            .shadow(color: color, radius: 0, x: -amount, y: 0)
    }
}
