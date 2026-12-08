import SwiftUI
import LotteryCore

/// AI 记忆与本地候选策略选项（对应 Android `AiMemoryOptionsCard`）。
struct AiMemoryOptionsCardView: View {
    let options: AiMemoryOptions
    let onChange: (AiMemoryOptions) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            toggleRow(
                title: "本地候选 → AI选择编号",
                isOn: options.twoStage
            ) { value in
                onChange(options.setting(twoStage: value))
            }

            toggleRow(
                title: "使用逐期记忆摘要",
                isOn: options.enabled
            ) { value in
                onChange(options.setting(enabled: value))
            }

            toggleRow(
                title: "受控策略配额调整",
                isOn: options.adaptive,
                enabled: options.enabled
            ) { value in
                onChange(options.setting(adaptive: value))
            }

            Text("只有具备开奖前证据、匹配玩法与规则的正式数据才用于调权。少于30期维持均衡；历史命中不代表下期概率。")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)

            if options.enabled {
                FlowLayout(spacing: 5, lineSpacing: 5) {
                    ForEach([30, 60, 100], id: \.self) { count in
                        chip(title: "记忆\(count)期", selected: options.historyPeriods == count) {
                            onChange(options.setting(historyPeriods: count))
                        }
                    }
                }
            }

            if options.twoStage {
                FlowLayout(spacing: 5, lineSpacing: 5) {
                    ForEach([12, 16, 20], id: \.self) { count in
                        chip(title: "候选\(count)组", selected: options.candidateCount == count) {
                            onChange(options.setting(candidateCount: count))
                        }
                    }
                }
            }
        }
    }

    private func toggleRow(
        title: String,
        isOn: Bool,
        enabled: Bool = true,
        onChange: @escaping (Bool) -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Toggle(
                "",
                isOn: Binding(get: { isOn }, set: { onChange($0) })
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .disabled(!enabled)

            Text(title)
                .font(.system(size: 13))
                .foregroundColor(AppColor.textPrimary)
        }
    }

    private func chip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(.system(size: 12, weight: selected ? .semibold : .regular))
            .foregroundColor(selected ? AppColor.redPrimary : AppColor.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(selected ? Color(hex: 0xFEF2F2) : Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? AppColor.redPrimary : AppColor.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }
}

extension AiMemoryOptions {
    /// 等价于 Kotlin 的 `copy(...)`：仅替换指定字段。
    func setting(
        enabled: Bool? = nil,
        twoStage: Bool? = nil,
        adaptive: Bool? = nil,
        historyPeriods: Int? = nil,
        candidateCount: Int? = nil
    ) -> AiMemoryOptions {
        AiMemoryOptions(
            enabled: enabled ?? self.enabled,
            twoStage: twoStage ?? self.twoStage,
            adaptive: adaptive ?? self.adaptive,
            historyPeriods: historyPeriods ?? self.historyPeriods,
            candidateCount: candidateCount ?? self.candidateCount
        )
    }
}

/// 记忆策略状态文案（对应 Android `memoryPolicyTitle`）。
func memoryPolicyTitle(_ status: String) -> String {
    switch status {
    case "INSUFFICIENT_DATA": return "正式数据不足，维持均衡"
    case "NO_ADVANTAGE_EVIDENCE": return "未发现足够优势证据"
    case "CONTROLLED": return "受控调整，每期最多5个百分点"
    case "CORRECTION_FROZEN": return "历史数据修订，冻结至下一正式期"
    case "DISABLED": return "自动调整已关闭"
    case "HISTORICAL_SCOPED": return "历史截止期隔离"
    default: return "固定配额"
    }
}
