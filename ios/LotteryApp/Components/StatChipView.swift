import SwiftUI

/// 统计指标小卡片（对应 Android `StatChip`）。
struct StatChipView: View {
    let title: String
    let value: String
    var subText: String? = nil
    var backgroundColor: Color = Color(hex: 0xF1F5F9)
    var valueColor: Color = AppColor.textPrimary

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(AppColor.textSecondary)
            Text(value)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(valueColor)
                .padding(.top, 2)
            if let subText, !subText.isEmpty {
                Text(subText)
                    .font(.system(size: 10))
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.top, 1)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
