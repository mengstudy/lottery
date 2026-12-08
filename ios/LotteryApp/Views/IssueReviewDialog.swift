import SwiftUI
import LotteryCore
import LotteryState

/// 逐期开奖复盘全屏对话框（对应 Android `IssueReviewDialog`）。
/// 涵盖：选期、开奖对照、收集号码/本地候选/AI精选/用户最终保存、改号前后差异与命中影响。
struct IssueReviewDialog: View {
    @ObservedObject var adapter: LotteryViewModelAdapter

    private var state: LotteryUiState { adapter.state }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部标题栏
            topBar

            divider

            // 期号选择栏
            if !state.reviewOptions.isEmpty {
                issueSelectorBar
                divider
            }

            // 主体内容区域
            contentArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(AppColor.background)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 10)
        .padding(.vertical, 20)
        .background(Color.black.opacity(0.32).ignoresSafeArea())
    }

    // MARK: - 顶部标题栏

    private var topBar: some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(state.currentType.title) · 逐期开奖复盘")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)
                Text("沿用归档与结算数据，对照开奖、收集、候选、AI与最终保存")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
            }

            Spacer(minLength: 0)

            Button {
                close()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundColor(AppColor.textPrimary)
                    .frame(width: 48, height: 48)
            }
            .accessibilityLabel("关闭")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.white)
    }

    private var divider: some View {
        Rectangle()
            .fill(AppColor.border)
            .frame(height: 1)
    }

    // MARK: - 期号选择栏

    private var issueSelectorBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .center, spacing: 8) {
                ForEach(Array(state.reviewOptions.enumerated()), id: \.offset) { _, option in
                    IssueReviewChipView(
                        option: option,
                        selected: option.issue == state.selectedReviewIssue
                    ) {
                        selectIssue(option.issue)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.white)
    }

    // MARK: - 主体内容区域

    @ViewBuilder private var contentArea: some View {
        if state.isReviewLoading {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(AppColor.redPrimary)
        } else if let error = state.issueReviewError {
            Text(error)
                .font(.system(size: 13))
                .foregroundColor(Color(hex: 0xB3261E))
                .padding(16)
        } else if state.reviewOptions.isEmpty {
            Text("暂无可复盘的期号记录。请先进行号码收集、AI 推演或保存预测。")
                .font(.system(size: 13))
                .foregroundColor(AppColor.textSecondary)
                .padding(24)
        } else if let detail = state.issueReviewDetail {
            IssueReviewDetailContentView(detail: detail)
                .id(detail.issue)
        }
    }

    // MARK: - 状态层动作

    private func close() {
        adapter.send { await $0.closeIssueReview() }
    }

    private func selectIssue(_ issue: String) {
        adapter.send { await $0.selectReviewIssue(issue) }
    }
}

/// 期号选择胶囊（对应 Android `FilterChip`）。
private struct IssueReviewChipView: View {
    let option: IssueReviewOption
    let selected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .center, spacing: 4) {
                Text("第\(option.issue)期")
                    .font(.system(size: 12, weight: selected ? .bold : .regular))
                    .foregroundColor(selected ? Color(hex: 0x1D192B) : Color(hex: 0x49454F))
                Circle()
                    .fill(option.hasDraw ? AppColor.greenPrimary : Color(hex: 0xCBD5E1))
                    .frame(width: 6, height: 6)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(selected ? Color(hex: 0xE8DEF8) : Color.clear)
            .clipShape(Capsule())
            .overlay(
                Capsule().strokeBorder(selected ? Color.clear : Color(hex: 0xCAC4D0), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

/// 复盘详情主体（对应 Android `ReviewDetailContent`）。
private struct IssueReviewDetailContentView: View {
    let detail: IssueReviewDetail

    @State private var expandLocal = false
    @State private var expandRejectedAi = false

    private var hasDraw: Bool { detail.drawRecord != nil }

    private var acceptedAi: [IssueReviewItem] {
        detail.aiOriginalItems.filter { !$0.isRejected }
    }

    private var rejectedAi: [IssueReviewItem] {
        detail.aiOriginalItems.filter { $0.isRejected }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                // 1. 实际开奖号码置顶卡
                IssueReviewDrawHeaderCardView(detail: detail)

                // 口径说明卡片：明确区分“实际判奖”与“对照统计”
                caliberNoteCard

                // 2. 改号前后差异与命中影响（若有改号）
                if !detail.editComparisons.isEmpty {
                    ReviewSectionHeaderView(
                        title: "改号前后差异与影响 (\(detail.editComparisons.count))",
                        subtitle: "对比用户修改确认版本与改号前 AI 方案的号码及命中变化",
                        accentColor: AppColor.orangePrimary
                    )
                    ForEach(Array(detail.editComparisons.enumerated()), id: \.offset) { _, comp in
                        EditComparisonCardView(comparison: comp, hasDraw: hasDraw)
                    }
                }

                // 3. 用户最终保存号码
                ReviewSectionHeaderView(
                    title: "用户最终保存号码 (\(detail.userFinalItems.count))",
                    subtitle: "单注按规则核验奖级；复式与参考池仅统计命中数",
                    accentColor: AppColor.purplePrimary
                )
                if detail.userFinalItems.isEmpty {
                    EmptySectionHintView(text: "本期暂无用户最终保存记录")
                } else {
                    ForEach(Array(detail.userFinalItems.enumerated()), id: \.offset) { _, item in
                        ReviewItemCardView(item: item, hasDraw: hasDraw)
                    }
                }

                // 4. AI 精选方案
                ReviewSectionHeaderView(
                    title: "AI 精选方案 (\(acceptedAi.count))",
                    subtitle: "大模型通过规则校验并保留的方案",
                    accentColor: AppColor.bluePrimary
                )
                if acceptedAi.isEmpty {
                    EmptySectionHintView(text: "本期暂无 AI 精选记录")
                } else {
                    ForEach(Array(acceptedAi.enumerated()), id: \.offset) { _, item in
                        ReviewItemCardView(item: item, hasDraw: hasDraw)
                    }
                }

                // 5. 收集号码（参考池）
                if !detail.collectedItems.isEmpty {
                    ReviewSectionHeaderView(
                        title: "收集号码对照 (\(detail.collectedItems.count))",
                        subtitle: "外部或手工收集批次，作为参考池统计命中，不作单注判奖",
                        accentColor: AppColor.greenPrimary
                    )
                    ForEach(Array(detail.collectedItems.enumerated()), id: \.offset) { _, item in
                        ReviewItemCardView(item: item, hasDraw: hasDraw)
                    }
                }

                // 6. 本地候选池（默认折叠，避免刷屏）
                if !detail.localCandidates.isEmpty {
                    CollapsibleSectionHeaderView(
                        title: "本地候选池 (\(detail.localCandidates.count))",
                        expanded: expandLocal,
                        onToggle: { expandLocal.toggle() }
                    )
                    if expandLocal {
                        ForEach(Array(detail.localCandidates.enumerated()), id: \.offset) { _, item in
                            ReviewItemCardView(item: item, hasDraw: hasDraw)
                        }
                    }
                }

                // 7. 未采纳的 AI 原始方案（默认折叠）
                if !rejectedAi.isEmpty {
                    CollapsibleSectionHeaderView(
                        title: "AI 未通过校验 / 未采纳方案 (\(rejectedAi.count))",
                        expanded: expandRejectedAi,
                        onToggle: { expandRejectedAi.toggle() }
                    )
                    if expandRejectedAi {
                        ForEach(Array(rejectedAi.enumerated()), id: \.offset) { _, item in
                            ReviewItemCardView(item: item, hasDraw: hasDraw)
                        }
                    }
                }
            }
            .padding(12)
        }
    }

    private var caliberNoteCard: some View {
        Text("口径说明：标注「单注」的方案按官方规则核验奖级；标注「参考池 / 复式 / 旧记录」的条目仅作对照统计命中数，不作为单注中奖依据。")
            .font(.system(size: 11))
            .foregroundColor(Color(hex: 0x1E40AF))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: 0xEFF6FF))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color(hex: 0xBFDBFE), lineWidth: 1)
            )
    }
}

/// 实际开奖号码置顶卡（对应 Android `DrawHeaderCard`）。
private struct IssueReviewDrawHeaderCardView: View {
    let detail: IssueReviewDetail

    private var revisionText: String? {
        guard let revision = detail.drawRevision else { return nil }
        return "已按当前活跃开奖修订版 (\(String(revision.prefix(8)))) 完成结算对齐"
    }

    var body: some View {
        AppCard(padding: 12, background: Color.white, cornerRadius: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 0) {
                    Text("第 \(detail.issue) 期 · 官方开奖号码")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(AppColor.textPrimary)

                    Spacer(minLength: 0)

                    if let drawRecord = detail.drawRecord {
                        Text(drawRecord.drawDate)
                            .font(.system(size: 11))
                            .foregroundColor(AppColor.textSecondary)
                    }
                }

                if let drawRecord = detail.drawRecord {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Array(drawRecord.redBalls.enumerated()), id: \.offset) { _, num in
                            ReviewBallView(number: num, isBlue: false, isHit: true)
                        }
                        ForEach(Array(drawRecord.blueBalls.enumerated()), id: \.offset) { _, num in
                            ReviewBallView(number: num, isBlue: true, isHit: true)
                        }
                    }

                    if let revisionText {
                        Text(revisionText)
                            .font(.system(size: 10))
                            .foregroundColor(AppColor.textSecondary)
                    }
                } else {
                    Text("本期暂未同步到本地开奖结果，待同步后将自动核对红蓝球命中。")
                        .font(.system(size: 12))
                        .foregroundColor(AppColor.orangePrimary)
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
    }
}
