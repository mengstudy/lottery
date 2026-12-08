import SwiftUI
import LotteryCore

/// 彩种切换栏（对应 Android `LotteryTypeSelectorBar`）。
struct LotteryTypeSelectorBar: View {
    let currentType: LotteryType
    let onSelectType: (LotteryType) -> Void

    private func subtitle(for type: LotteryType) -> String {
        switch type {
        case .SSQ: return "6+1"
        case .DLT: return "5+2"
        case .KL8: return "80选20"
        case .FC3D: return "3位"
        case .PL3: return "3位"
        case .PL5: return "5位"
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(LotteryType.allCases, id: \.rawValue) { type in
                let isSelected = type == currentType
                let activeColor = AppColor.accent(for: type)
                VStack(spacing: 1) {
                    HStack(spacing: 2) {
                        Circle()
                            .fill(isSelected ? Color.white : activeColor)
                            .frame(width: 4, height: 4)
                        Text(type.title)
                            .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                            .foregroundColor(isSelected ? .white : AppColor.textPrimary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    Text(subtitle(for: type))
                        .font(.system(size: 9))
                        .foregroundColor(isSelected ? Color.white.opacity(0.85) : AppColor.textSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 2)
                .padding(.vertical, 6)
                .background(isSelected ? activeColor : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .shadow(color: isSelected ? Color.black.opacity(0.15) : .clear, radius: 3, x: 0, y: 1)
                .animation(.easeInOut(duration: 0.2), value: isSelected)
                .contentShape(Rectangle())
                .onTapGesture { onSelectType(type) }
            }
        }
        .padding(3)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
