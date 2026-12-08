import SwiftUI
import LotteryCore

/// 收集他人号码频次比对面板（对应 Android `FrequencyCompareCard`）。
struct FrequencyCompareCardView: View {
    let inputText: String
    let onInputChange: (String) -> Void
    let analysisResult: FrequencyAnalysisResult
    let onClear: () -> Void
    var isParsing: Bool = false

    private var inputError: String? {
        CollectionInputPolicy.error(inputText, analysisResult)
    }

    private var topReds: [Pair<Int, Int>] {
        Array(analysisResult.sortedByFreq.prefix(10))
    }

    private var topBlues: [Pair<Int, Int>] {
        Array(analysisResult.sortedBluesByFreq.prefix(6))
    }

    var body: some View {
        AppCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                headerRow

                Text("支持两位数连写或空格分隔；有蓝球彩种可用'+'。快乐8请整行用空格分隔，异常行会提示并阻止推荐。")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.leading, 14)
                    .padding(.top, 2)
                    .padding(.bottom, 10)

                inputEditor

                Text(inputError ?? "\(inputText.utf16.count) / \(CollectionInputPolicy.MAX_CHARS) 字符")
                    .font(.system(size: 11))
                    .foregroundColor(inputError == nil ? AppColor.textSecondary : AppColor.redPrimary)
                    .padding(.top, 4)

                if !topReds.isEmpty {
                    Spacer().frame(height: 10)
                    Text("他人最高频次红球 TOP 10：")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AppColor.textPrimary)
                    Spacer().frame(height: 6)

                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Array(topReds.enumerated()), id: \.offset) { _, item in
                            freqChip(
                                number: item.first,
                                freq: item.second,
                                backgroundColor: Color(hex: 0xF3E8FF),
                                numberColor: Color(hex: 0x6B21A8),
                                freqColor: Color(hex: 0x9333EA)
                            )
                        }
                    }
                }

                if !topBlues.isEmpty {
                    Spacer().frame(height: 10)
                    Text("他人最高频次蓝球：")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(hex: 0x1D4ED8))
                    Spacer().frame(height: 6)

                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Array(topBlues.enumerated()), id: \.offset) { _, item in
                            freqChip(
                                number: item.first,
                                freq: item.second,
                                backgroundColor: Color(hex: 0xDBEAFE),
                                numberColor: Color(hex: 0x1E40AF),
                                freqColor: Color(hex: 0x2563EB)
                            )
                        }
                    }
                }

                Spacer().frame(height: 10)

                Button {
                    onClear()
                } label: {
                    Text("清空收集号码")
                        .font(.system(size: 12))
                        .foregroundColor(AppColor.redPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(AppColor.redPrimary, lineWidth: 1)
                        )
                }
            }
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(hex: 0x7C3AED))
                    .frame(width: 8, height: 16)
                Text("📋 收集他人号码 (红/蓝球频次比对)")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)
            }

            Spacer(minLength: 0)

            if isParsing {
                Text("⚡ 解析中...")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(hex: 0xF59E0B))
            } else if analysisResult.validGroupsCount > 0 {
                Text("已解析 \(analysisResult.validGroupsCount) 组")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(Color(hex: 0x7C3AED))
            }
        }
    }

    private var inputEditor: some View {
        ZStack(alignment: .topLeading) {
            if inputText.isEmpty {
                Text("粘贴或输入多行号码，如:\n010203041213+05\n01020305060708+05101216\n01 05 12 18 25 30 + 06")
                    .font(.system(size: 12))
                    .foregroundColor(Color(hex: 0x94A3B8))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 8)
                    .allowsHitTesting(false)
            }

            TextEditor(
                text: Binding(get: { inputText }, set: { onInputChange($0) })
            )
            .font(.system(size: 13))
            .foregroundColor(AppColor.textPrimary)
            .autocorrectionDisabled()
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
        }
        .frame(height: 90)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(inputError == nil ? AppColor.border : AppColor.redPrimary, lineWidth: 1)
        )
    }

    private func freqChip(
        number: Int,
        freq: Int,
        backgroundColor: Color,
        numberColor: Color,
        freqColor: Color
    ) -> some View {
        HStack(alignment: .center, spacing: 3) {
            Text(NumberFormat.two(number))
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(numberColor)
            Text("x\(freq)")
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(freqColor)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
