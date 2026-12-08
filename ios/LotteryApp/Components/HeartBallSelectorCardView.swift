import SwiftUI
import LotteryCore

/// 心水红球自选面板（对应 Android `HeartBallSelectorCard`）。
struct HeartBallSelectorCardView: View {
    let lotteryType: LotteryType
    let selectedBalls: Set<Int>
    let onToggleBall: (Int) -> Void
    let onSetBalls: (Set<Int>) -> Void
    let onClear: () -> Void
    var onSaveAsPrediction: (() -> Void)? = nil
    var onAiFusion: (() -> Void)? = nil
    var onAiDiagnose: (() -> Void)? = nil

    @State private var manualInput = ""

    private var allNumbers: [Int] {
        Array(lotteryType.minRedNumber...lotteryType.maxRedNumber)
    }

    var body: some View {
        AppCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                headerRow

                Text("点击下方号码点选心水球，选中的号码将在下方预测分组中自动高亮标红并统计层级分布")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.leading, 14)
                    .padding(.top, 2)
                    .padding(.bottom, 10)

                // 号码球网格
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(allNumbers, id: \.self) { num in
                        ballItem(num)
                    }
                }

                Spacer().frame(height: 10)

                // 手动文本输入
                TextField(
                    "支持手动输入或粘贴号码，以空格/逗号分隔...",
                    text: Binding(
                        get: { manualInput },
                        set: { newValue in
                            manualInput = newValue
                            let numbers = parseNumbers(newValue)
                            if !numbers.isEmpty || newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                onSetBalls(numbers)
                            }
                        }
                    )
                )
                .font(.system(size: 13))
                .foregroundColor(AppColor.textPrimary)
                .autocorrectionDisabled()
                .padding(.horizontal, 10)
                .frame(height: 46)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(AppColor.border, lineWidth: 1)
                )

                Spacer().frame(height: 8)

                // 操作按钮行
                HStack(alignment: .center, spacing: 8) {
                    Button {
                        manualInput = ""
                        onClear()
                    } label: {
                        Text("清空自选")
                            .font(.system(size: 12))
                            .foregroundColor(AppColor.redPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(AppColor.redPrimary, lineWidth: 1)
                            )
                    }

                    Button {
                        let pool = lotteryType.redRange.shuffled()
                        let pick = Set(pool.prefix(lotteryType.redCount))
                        onSetBalls(pick)
                        manualInput = pick.sorted().map { NumberFormat.two($0) }.joined(separator: " ")
                    } label: {
                        Text("机选一组")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(AppColor.redPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }

                // 心水专属 AI 操作按钮
                if !selectedBalls.isEmpty {
                    Spacer().frame(height: 8)
                    HStack(alignment: .center, spacing: 8) {
                        if let onAiFusion {
                            Button {
                                onAiFusion()
                            } label: {
                                HStack(alignment: .center, spacing: 4) {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 13, weight: .semibold))
                                    Text("AI融合推演")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(AppColor.purplePrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }

                        if let onAiDiagnose {
                            Button {
                                onAiDiagnose()
                            } label: {
                                HStack(alignment: .center, spacing: 4) {
                                    Image(systemName: "cross.case.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                    Text("AI方案诊断")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(Color(hex: 0x0284C7))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }
                    }
                }

                if !selectedBalls.isEmpty, let onSaveAsPrediction {
                    Spacer().frame(height: 8)
                    Button {
                        onSaveAsPrediction()
                    } label: {
                        Text("💾 记录这组心水为下期预测 (含策略记录)")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color(hex: 0x059669))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(AppColor.redPrimary)
                    .frame(width: 8, height: 16)
                Text("❤️ 心水红球自选面板")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)
            }

            Spacer(minLength: 0)

            Text("已选 \(selectedBalls.count) 码")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(AppColor.redPrimary)
        }
    }

    private func ballItem(_ num: Int) -> some View {
        let isSelected = selectedBalls.contains(num)
        return Text(NumberFormat.two(num))
            .font(.system(size: 11, weight: isSelected ? .bold : .medium))
            .foregroundColor(isSelected ? Color.white : AppColor.textPrimary)
            .frame(width: 30, height: 30)
            .background(isSelected ? AppColor.redPrimary : Color(hex: 0xF8FAFC))
            .clipShape(Circle())
            .overlay(
                Circle().strokeBorder(isSelected ? Color(hex: 0xFFD700) : Color(hex: 0xCBD5E1), lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture { onToggleBall(num) }
    }

    /// 解析文本中的数字（等价于 Android `Regex("\\d+")` + 合法区间过滤）。
    private func parseNumbers(_ text: String) -> Set<Int> {
        var result = Set<Int>()
        var digits = ""
        for character in text + " " {
            if character.isASCII, character.isNumber {
                digits.append(character)
            } else if !digits.isEmpty {
                if let value = Int(digits), lotteryType.redRange.contains(value) {
                    result.insert(value)
                }
                digits = ""
            }
        }
        return result
    }
}
