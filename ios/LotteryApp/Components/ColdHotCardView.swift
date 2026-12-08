import SwiftUI
import LotteryCore

/// 全盘冷热温号分布卡片（对应 Android `ColdHotCard`）。
struct ColdHotCardView: View {
    let hotNumbers: [Int]
    let warmNumbers: [Int]
    let coldNumbers: [Int]

    var body: some View {
        AppCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(AppColor.hotRed)
                        .frame(width: 8, height: 16)
                    Text("全盘冷热温号分布")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(AppColor.textPrimary)
                }
                Text("热号 (遗漏≤4期) / 温号 (遗漏5-9期) / 冷号 (遗漏≥10期)")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.leading, 14)
                    .padding(.top, 2)
                    .padding(.bottom, 12)

                ColdHotSection(
                    label: "热号 (\(hotNumbers.count)个)",
                    numbers: hotNumbers,
                    themeColor: AppColor.hotRed,
                    backgroundColor: Color(hex: 0xFEF2F2)
                )
                Spacer().frame(height: 8)

                ColdHotSection(
                    label: "温号 (\(warmNumbers.count)个)",
                    numbers: warmNumbers,
                    themeColor: AppColor.warmOrange,
                    backgroundColor: Color(hex: 0xFFF7ED)
                )
                Spacer().frame(height: 8)

                ColdHotSection(
                    label: "冷号 (\(coldNumbers.count)个)",
                    numbers: coldNumbers,
                    themeColor: AppColor.coldBlue,
                    backgroundColor: Color(hex: 0xF0F9FF)
                )
            }
        }
    }
}

private struct ColdHotSection: View {
    let label: String
    let numbers: [Int]
    let themeColor: Color
    let backgroundColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(themeColor)

            Spacer().frame(height: 6)

            if numbers.isEmpty {
                Text("无")
                    .font(.system(size: 12))
                    .foregroundColor(AppColor.textSecondary)
            } else {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(numbers, id: \.self) { num in
                        Text(NumberFormat.two(num))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(themeColor)
                            .frame(width: 26, height: 26)
                            .background(Color.white)
                            .clipShape(Circle())
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
