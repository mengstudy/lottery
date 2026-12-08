import SwiftUI
import LotteryCore

/// 主题配色（对应 Android `ui/theme/Color.kt`）。十六进制值逐个照搬，固定使用浅色方案。
enum AppColor {
    static let redPrimary = Color(hex: 0xE53935)
    static let redDark = Color(hex: 0xC62828)
    static let redLight = Color(hex: 0xFFEBEE)

    static let bluePrimary = Color(hex: 0x1E88E5)
    static let blueDark = Color(hex: 0x1565C0)
    static let blueLight = Color(hex: 0xE3F2FD)

    static let orangePrimary = Color(hex: 0xFB8C00)
    static let orangeLight = Color(hex: 0xFFF3E0)

    static let greenPrimary = Color(hex: 0x43A047)
    static let greenLight = Color(hex: 0xE8F5E9)

    static let purplePrimary = Color(hex: 0x8E24AA)
    static let purpleLight = Color(hex: 0xF3E5F5)

    static let background = Color(hex: 0xF8FAFC)
    static let surface = Color(hex: 0xFFFFFF)
    static let textPrimary = Color(hex: 0x1E293B)
    static let textSecondary = Color(hex: 0x64748B)
    static let border = Color(hex: 0xE2E8F0)

    static let coldBlue = Color(hex: 0x0284C7)
    static let warmOrange = Color(hex: 0xEA580C)
    static let hotRed = Color(hex: 0xDC2626)

    /// 彩种主题色（对应 `LotteryTypeSelectorBar` 与主容器顶栏的映射）。
    static func accent(for type: LotteryType) -> Color {
        switch type {
        case .SSQ: return redPrimary
        case .DLT: return bluePrimary
        case .KL8: return orangePrimary
        case .FC3D: return greenPrimary
        case .PL3: return Color(hex: 0x00897B)
        case .PL5: return purplePrimary
        }
    }
}

extension Color {
    /// `Color(0xFFRRGGBB)` 的等价写法。
    init(hex: UInt32, opacity: Double = 1) {
        let red = Double((hex >> 16) & 0xFF) / 255
        let green = Double((hex >> 8) & 0xFF) / 255
        let blue = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

/// 字体排版（对应 Android `ui/theme/Type.kt`）。sp 与 iOS point 按 1:1 换算。
enum AppFont {
    static let titleLarge = Font.system(size: 20, weight: .bold)
    static let titleMedium = Font.system(size: 16, weight: .semibold)
    static let bodyMedium = Font.system(size: 14)
    static let labelSmall = Font.system(size: 11, weight: .medium)
}

/// Material3 `Card` 的等价容器：白底、12 圆角、轻量阴影。
struct AppCard<Content: View>: View {
    var padding: CGFloat = 12
    var background: Color = AppColor.surface
    var cornerRadius: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .shadow(color: Color.black.opacity(0.06), radius: 2, x: 0, y: 1)
    }
}

/// 卡片标题行：`title` 加粗，右侧可放副标题或操作。
struct CardTitleRow<Accessory: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(title)
                .font(AppFont.titleMedium)
                .foregroundColor(AppColor.textPrimary)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(AppColor.textSecondary)
            }
            Spacer(minLength: 0)
            accessory
        }
    }
}

extension CardTitleRow where Accessory == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// 主题装配：固定浅色方案，状态栏用深红（对应 `LotteryMasterTheme`）。
struct LotteryMasterTheme: ViewModifier {
    func body(content: Content) -> some View {
        content
            .tint(AppColor.redPrimary)
            .background(AppColor.background.ignoresSafeArea())
            .toolbarBackground(AppColor.redDark, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

extension View {
    func lotteryMasterTheme() -> some View {
        modifier(LotteryMasterTheme())
    }
}
