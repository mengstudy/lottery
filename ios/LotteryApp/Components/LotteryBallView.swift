import SwiftUI
import LotteryCore

/// 号码球样式（对应 Android `BallStyle`）。
enum BallStyle {
    case red
    case blue
    case orange
    case neutral
}

/// 号码球（对应 Android `LotteryBall`）：径向渐变 + 频次角标 / 遗漏角标 + 心水金色描边。
struct LotteryBallView: View {
    let number: Int
    var style: BallStyle = .red
    var size: CGFloat = 38
    var badgeText: String? = nil
    var badgeBackgroundColor: Color = AppColor.textPrimary
    var isHighlighted: Bool = true
    /// 是否为自选心水球
    var isHeartSelected: Bool = false
    /// 他人购买频次
    var freqCount: Int = 0
    var fontSize: CGFloat = 16

    private var gradient: RadialGradient {
        let colors: [Color]
        if isHeartSelected {
            colors = [Color(hex: 0xFF5252), Color(hex: 0xE53935), Color(hex: 0xB71C1C)]
        } else {
            switch style {
            case .red:
                colors = [Color(hex: 0xFF7875), AppColor.redPrimary, AppColor.redDark]
            case .blue:
                colors = [Color(hex: 0x69C0FF), AppColor.bluePrimary, AppColor.blueDark]
            case .orange:
                colors = [Color(hex: 0xFFC069), AppColor.orangePrimary, Color(hex: 0xD46B08)]
            case .neutral:
                colors = [Color(hex: 0xF1F5F9), Color(hex: 0xE2E8F0), Color(hex: 0xCBD5E1)]
            }
        }
        return RadialGradient(colors: colors, center: .center, startRadius: 0, endRadius: 30)
    }

    private var textColor: Color {
        (style == .neutral && !isHeartSelected) ? Color(hex: 0x334155) : .white
    }

    private var strokeColor: Color? {
        if isHeartSelected { return Color(hex: 0xFFD700) }
        if !isHighlighted { return Color(hex: 0xE2E8F0) }
        return nil
    }

    private var strokeWidth: CGFloat {
        isHeartSelected ? 2 : 1
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Circle()
                .fill(gradient)
                .frame(width: size, height: size)
                .overlay(
                    Circle()
                        .strokeBorder(strokeColor ?? .clear, lineWidth: strokeColor == nil ? 0 : strokeWidth)
                )
                .overlay(
                    Text(number < 0 ? "*" : NumberFormat.two(number))
                        .font(.system(size: fontSize, weight: .bold))
                        .foregroundColor(textColor)
                )
                .shadow(
                    color: Color.black.opacity(isHighlighted || isHeartSelected ? 0.18 : 0.06),
                    radius: isHighlighted || isHeartSelected ? 4 : 1,
                    x: 0,
                    y: 1
                )

            if freqCount > 0 {
                // 他人购买频次角标 (右上角，如 x3)
                Text("x\(freqCount)")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color(hex: 0x7C3AED))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .offset(x: 5, y: -4)
            } else if let badgeText, !badgeText.isEmpty {
                // 普通角标 (如遗漏期数)
                Text(badgeText)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 16, height: 16)
                    .background(badgeBackgroundColor)
                    .clipShape(Circle())
                    .offset(x: 4, y: -3)
            }
        }
        .frame(width: size, height: size)
    }
}
