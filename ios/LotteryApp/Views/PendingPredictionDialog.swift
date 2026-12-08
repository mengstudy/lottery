import SwiftUI
import LotteryCore
import LotteryState

/// 待保存预测方案确认弹窗（对应 Android `PendingPredictionDialog`）。
/// 由 `MainContainerView` 以 `.sheet` 呈现，是否显示取决于 `state.pendingPredictions` 是否为空。
struct PendingPredictionDialog: View {
    @ObservedObject var adapter: LotteryViewModelAdapter

    @State private var issue = ""
    @State private var acknowledged = false
    @State private var blues = ""
    @State private var inputError: String?

    private var state: LotteryUiState { adapter.state }
    private var drafts: [PredictionDraft] { state.pendingPredictions }

    private var editableBlues: Bool {
        guard drafts.count == 1 else { return false }
        let draft = drafts[0]
        return draft.lotteryType.maxBlueNumber > 0 && draft.kind != .REFERENCE
    }

    private var blueFieldLabel: String {
        guard let draft = drafts.first else { return "蓝球，可修改；多个号码用空格分隔" }
        return draft.blueDanBalls.isEmpty
            ? "蓝球，可修改；多个号码用空格分隔"
            : "蓝球拖码，可修改；多个号码用空格分隔"
    }

    private var errorText: String? {
        inputError ?? state.predictionSaveError
    }

    private var canConfirm: Bool {
        acknowledged
            && !issue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !state.isSavingPrediction
    }

    var body: some View {
        Group {
            if drafts.isEmpty {
                EmptyView()
            } else {
                panel
            }
        }
        .onAppear { syncFromState() }
        .onChange(of: state.pendingTargetIssue) { _ in syncFromState() }
        .interactiveDismissDisabled(state.isSavingPrediction)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("确认保存 \(drafts.count) 条方案")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(AppColor.textPrimary)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    labeledField(
                        label: "官方目标期号",
                        placeholder: "请核对并填写期号",
                        text: issueBinding
                    )
                    .disabled(state.isSavingPrediction)

                    Text("期号仅为本地递增建议；跨年、休市或数据较旧时请按官方公告填写。")
                        .font(.system(size: 14))
                        .foregroundColor(AppColor.textSecondary)

                    ForEach(Array(drafts.enumerated()), id: \.offset) { index, draft in
                        draftSummary(index: index, draft: draft)
                    }

                    if editableBlues {
                        labeledField(label: blueFieldLabel, text: bluesBinding)
                            .disabled(state.isSavingPrediction)
                    }

                    acknowledgeRow

                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 13))
                            .foregroundColor(Color(hex: 0xB3261E))
                    }
                }
            }
            .frame(maxHeight: 430)

            HStack(alignment: .center, spacing: 12) {
                Spacer(minLength: 0)

                Button {
                    adapter.send { await $0.dismissPendingPredictions() }
                } label: {
                    Text("取消")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(AppColor.redPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
                .disabled(state.isSavingPrediction)

                Button {
                    confirm()
                } label: {
                    Text(state.isSavingPrediction ? "正在保存…" : "确认保存")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(canConfirm ? AppColor.redPrimary : AppColor.textSecondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
                .disabled(!canConfirm)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AppColor.background.ignoresSafeArea())
    }

    private var issueBinding: Binding<String> {
        Binding(
            get: { issue },
            set: { newValue in
                issue = newValue
                acknowledged = false
                adapter.send { await $0.markPendingPredictionEdited() }
            }
        )
    }

    private var bluesBinding: Binding<String> {
        Binding(
            get: { blues },
            set: { newValue in
                blues = newValue
                acknowledged = false
                adapter.send { await $0.markPendingPredictionEdited() }
            }
        )
    }

    private func labeledField(
        label: String,
        placeholder: String = "",
        text: Binding<String>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)
            TextField(placeholder, text: text)
                .font(.system(size: 14))
                .foregroundColor(AppColor.textPrimary)
                .autocorrectionDisabled()
                .padding(.horizontal, 10)
                .frame(height: 44)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(AppColor.border, lineWidth: 1)
                )
        }
    }

    private var acknowledgeRow: some View {
        HStack(alignment: .top, spacing: 6) {
            Button {
                acknowledged.toggle()
            } label: {
                Image(systemName: acknowledged ? "checkmark.square.fill" : "square")
                    .font(.system(size: 20))
                    .foregroundColor(acknowledged ? AppColor.redPrimary : AppColor.textSecondary)
                    .frame(width: 24, height: 24)
            }
            .disabled(state.isSavingPrediction)

            Text("已核对官方期号和完整号码，包括机选补全的蓝球")
                .font(.system(size: 14))
                .foregroundColor(AppColor.textPrimary)
                .padding(.top, 2)
        }
    }

    // MARK: - 方案摘要

    @ViewBuilder private func draftSummary(index: Int, draft: PredictionDraft) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(draftTitle(index: index, draft: draft))
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(AppColor.textPrimary)

            if !draft.redDanBalls.isEmpty {
                Text("红胆：\(joined(draft.redDanBalls))")
                    .font(.system(size: 14))
                    .foregroundColor(AppColor.textPrimary)
                Text("红拖：\(formattedReds(draft))")
                    .font(.system(size: 14))
                    .foregroundColor(AppColor.textPrimary)
            } else {
                Text("红球：\(formattedReds(draft))")
                    .font(.system(size: 14))
                    .foregroundColor(AppColor.textPrimary)
            }

            if !draft.blueDanBalls.isEmpty {
                Text("蓝胆：\(joined(draft.blueDanBalls))")
                    .font(.system(size: 14))
                    .foregroundColor(AppColor.textPrimary)
                Text("蓝拖：\(joined(draft.blueBalls))（\(draft.blueSource.title)）")
                    .font(.system(size: 14))
                    .foregroundColor(AppColor.textPrimary)
            } else if !draft.blueBalls.isEmpty {
                Text("蓝球：\(joined(draft.blueBalls))（\(draft.blueSource.title)）")
                    .font(.system(size: 14))
                    .foregroundColor(AppColor.textPrimary)
            }

            if draft.kind == .REFERENCE {
                Text("参考池只比对命中，不作为单注判断中奖。")
                    .font(.system(size: 14))
                    .foregroundColor(AppColor.textSecondary)
            }

            if draft.kind == .COMPOUND || draft.kind == .DAN_TUO {
                if draft.lotteryType == .SSQ || draft.lotteryType == .DLT {
                    Text(compoundCostText(draft: draft))
                        .font(.system(size: 14))
                        .foregroundColor(AppColor.textSecondary)
                } else {
                    Text("复式池只比对命中，不按单注展开判奖。")
                        .font(.system(size: 14))
                        .foregroundColor(AppColor.textSecondary)
                }
            }
        }
    }

    private func joined(_ balls: [Int]) -> String {
        balls.map { "\($0)" }.joined(separator: " ")
    }

    private func playTag(_ draft: PredictionDraft) -> String {
        if let play = draft.kl8PlayType { return " · \(play.title)" }
        if let play = draft.digit3PlayType { return " · \(play.title)" }
        return ""
    }

    private func draftTitle(index: Int, draft: PredictionDraft) -> String {
        let addTag = draft.isDltAddition ? " · 追加" : ""
        return "\(index + 1). \(draft.kind.title)\(playTag(draft))\(addTag)"
    }

    private func formattedReds(_ draft: PredictionDraft) -> String {
        draft.digit3PlayType?.formatBalls(reds: draft.redBalls) ?? joined(draft.redBalls)
    }

    private func compoundCostText(draft: PredictionDraft) -> String {
        let bets = PredictionRules.countBets(
            type: draft.lotteryType,
            redDans: draft.redDanBalls,
            redTuos: draft.redBalls,
            blueDans: draft.blueDanBalls,
            blueTuos: draft.blueBalls
        )
        let unitCost: Int64 = draft.isDltAddition ? 3 : 2
        let costText = bets > 0 ? "共 \(bets) 注（\(bets * unitCost) 元），" : ""
        return "\(costText)将按官方规则展开单注核验中奖。"
    }

    // MARK: - 交互

    private func syncFromState() {
        issue = state.pendingTargetIssue
        acknowledged = false
        blues = drafts.count == 1 ? joined(drafts[0].blueBalls) : ""
        inputError = nil
    }

    private func confirm() {
        var override: [Int]?
        if editableBlues {
            let tokens = blues
                .trimmingCharacters(in: .whitespaces)
                .split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == "，" })
                .map(String.init)
                .filter { !$0.isEmpty }
            if tokens.contains(where: { Int($0) == nil }) {
                inputError = "蓝球请输入数字"
                return
            }
            override = tokens.compactMap { Int($0) }
        }
        inputError = nil
        let finalOverride = override
        let targetIssue = issue
        adapter.send { await $0.confirmPendingPredictions(targetIssue, blueOverride: finalOverride) }
    }
}
