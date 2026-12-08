import SwiftUI
import LotteryCore
import LotteryState

/// 分析看板（对应 Android `LotteryDashboardScreen`）。
struct DashboardView: View {
    @ObservedObject var adapter: LotteryViewModelAdapter
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    private var state: LotteryUiState { adapter.state }
    private var records: [LotteryRecord] { state.recordsDesc }

    private var currentIndex: Int? {
        records.firstIndex { $0.issue == state.currentIssue }
    }

    private var hasPrev: Bool {
        guard let currentIndex else { return false }
        return currentIndex < records.count - 1
    }

    private var hasNext: Bool {
        guard let currentIndex else { return false }
        return currentIndex > 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 0. 彩种切换栏
                LotteryTypeSelectorBar(currentType: state.currentType) { type in
                    adapter.send { await $0.switchLotteryType(type) }
                }

                Spacer().frame(height: 10)

                // 1. 期号控制栏
                IssueSelectorBar(
                    currentIssue: state.currentIssue,
                    allIssues: records.map { $0.issue },
                    hasPrev: hasPrev,
                    hasNext: hasNext,
                    isSyncing: state.isSyncing,
                    onPrevClick: { adapter.send { await $0.gotoPrevIssue() } },
                    onNextClick: { adapter.send { await $0.gotoNextIssue() } },
                    onIssueSelect: { issue in adapter.send { await $0.selectIssue(issue) } },
                    onSyncClick: { adapter.send { await $0.syncLatestData() } }
                )

                Spacer().frame(height: 12)

                if state.isLoading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(AppColor.redPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 200)
                } else if let analysis = state.analysis {
                    // 2. 开奖号码展示卡片
                    LotteryBallsCardView(analysis: analysis)

                    Spacer().frame(height: 12)

                    // 2.5 本期逐期开奖复盘卡片
                    DashboardIssueReviewCardView(
                        issue: analysis.issue,
                        reviewDetail: state.dashboardIssueReview,
                        onOpenFullReview: { target in
                            adapter.send { await $0.openIssueReview(target) }
                        }
                    )

                    Spacer().frame(height: 12)

                    // 3. 核心统计指标网格
                    LotteryMetricsCardView(analysis: analysis)

                    Spacer().frame(height: 12)

                    // 4. 下期遗漏分组预测（联动心水红球与他人频次）
                    MissingLevelCardView(
                        title: "⚡ 下期遗漏分组预测 (参考池)",
                        subtitle: state.myHeartBalls.isEmpty
                            ? "模拟下期各遗漏层级的球号分布，提前预判冷热分流"
                            : "已高亮展示心水号码 (\(state.myHeartBalls.count)码)",
                        levels: analysis.nextSimulatedGroups,
                        initialExpanded: true,
                        isPrediction: true,
                        heartBalls: state.myHeartBalls,
                        freqMap: state.frequencyResult.frequencyMap,
                        onBallClick: { num in adapter.send { await $0.toggleHeartBall(num) } }
                    )

                    Spacer().frame(height: 12)

                    // 5. 本期开出号码遗漏卡片
                    DrawnBallsMissingCardView(analysis: analysis)

                    Spacer().frame(height: 12)

                    // 6. 本期全盘 0~9+ 遗漏层级卡片
                    MissingLevelCardView(
                        title: "🎯 本期开出号码遗漏分组",
                        subtitle: "开出前全盘号码在 0~9+ 层的分布，红色高亮为本期命中球",
                        levels: analysis.allMissingGroups,
                        initialExpanded: false,
                        isPrediction: false
                    )

                    Spacer().frame(height: 12)

                    // 7. 冷热温号全盘分布
                    ColdHotCardView(
                        hotNumbers: analysis.hotNumbers,
                        warmNumbers: analysis.warmNumbers,
                        coldNumbers: analysis.coldNumbers
                    )

                    Spacer().frame(height: 24)
                } else {
                    Text(state.errorMessage ?? "暂无开奖数据")
                        .foregroundColor(AppColor.textSecondary)
                        .padding(16)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(AppColor.background)
        .overlay(alignment: .bottom) { toastView }
        .onChange(of: state.syncMessageId) { id in
            guard id != 0, let message = state.syncMessage, !message.isEmpty else { return }
            adapter.send { await $0.consumeSyncMessage(id) }
            showToast(message)
        }
        .onDisappear { toastTask?.cancel() }
    }

    // MARK: - 同步提示（对应 Android `SnackbarHost`）

    @ViewBuilder private var toastView: some View {
        if let toastMessage {
            Text(toastMessage)
                .font(.system(size: 13))
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.black.opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .transition(.opacity)
        }
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                toastMessage = nil
            }
        }
    }
}

/// 开奖号码卡片（对应 Android `LotteryBallsCard`）。
private struct LotteryBallsCardView: View {
    let analysis: IssueAnalysis

    private func missing(_ index: Int, _ values: [Int]) -> Int {
        index < values.count ? values[index] : 0
    }

    var body: some View {
        AppCard(padding: 16, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 0) {
                    HStack(alignment: .center, spacing: 8) {
                        Text("第 \(analysis.issue) 期")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(AppColor.redDark)
                        Text(analysis.lotteryType.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(AppColor.redPrimary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: 0xFEF2F2))
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }

                    Spacer(minLength: 0)

                    Text("开奖: \(analysis.drawDate)")
                        .font(.system(size: 12))
                        .foregroundColor(AppColor.textSecondary)
                }

                Spacer().frame(height: 14)

                ballsContent

                Text("注：球右上角数字为该号码开奖时的遗漏期数")
                    .font(.system(size: 10))
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.top, 10)
            }
        }
    }

    @ViewBuilder private var ballsContent: some View {
        switch analysis.lotteryType {
        case .SSQ:
            ssqRow
        case .DLT:
            dltRow
        case .KL8:
            kl8Grid
        case .FC3D, .PL3:
            digit3Row
        case .PL5:
            pl5Row
        }
    }

    private var ssqRow: some View {
        HStack(alignment: .center, spacing: 0) {
            ForEach(Array(analysis.redBalls.enumerated()), id: \.offset) { index, ball in
                LotteryBallView(
                    number: ball,
                    style: .red,
                    size: 40,
                    badgeText: "\(missing(index, analysis.redMissingValues))",
                    fontSize: 16
                )
                Spacer(minLength: 0)
            }
            if let blue = analysis.blueBalls.first {
                LotteryBallView(
                    number: blue,
                    style: .blue,
                    size: 40,
                    badgeText: "\(analysis.blueMissingValues.first ?? 0)",
                    fontSize: 16
                )
            }
        }
    }

    private var dltRow: some View {
        HStack(alignment: .center, spacing: 0) {
            ForEach(Array(analysis.redBalls.enumerated()), id: \.offset) { index, ball in
                LotteryBallView(
                    number: ball,
                    style: .red,
                    size: 40,
                    badgeText: "\(missing(index, analysis.redMissingValues))",
                    fontSize: 16
                )
                Spacer(minLength: 0)
            }
            ForEach(Array(analysis.blueBalls.enumerated()), id: \.offset) { index, blue in
                LotteryBallView(
                    number: blue,
                    style: .blue,
                    size: 40,
                    badgeText: "\(missing(index, analysis.blueMissingValues))",
                    fontSize: 16
                )
                if index < analysis.blueBalls.count - 1 {
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var kl8Grid: some View {
        FlowLayout(spacing: 6, lineSpacing: 8) {
            ForEach(Array(analysis.redBalls.enumerated()), id: \.offset) { index, ball in
                kl8Ball(index: index, ball: ball)
            }
        }
    }

    private func kl8Ball(index: Int, ball: Int) -> some View {
        let value = missing(index, analysis.redMissingValues)
        return LotteryBallView(
            number: ball,
            style: .orange,
            size: 30,
            badgeText: value > 0 ? "\(value)" : nil,
            fontSize: 12
        )
    }

    private var digit3Row: some View {
        let labels = ["百位", "十位", "个位"]
        return HStack(alignment: .center, spacing: 0) {
            Spacer(minLength: 0)
            ForEach(Array(analysis.redBalls.enumerated()), id: \.offset) { index, ball in
                VStack(alignment: .center, spacing: 0) {
                    LotteryBallView(
                        number: ball,
                        style: .red,
                        size: 44,
                        badgeText: "\(missing(index, analysis.redMissingValues))",
                        fontSize: 18
                    )
                    Spacer().frame(height: 4)
                    Text(index < labels.count ? labels[index] : "")
                        .font(.system(size: 11))
                        .foregroundColor(AppColor.textSecondary)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var pl5Row: some View {
        let labels = ["万位", "千位", "百位", "十位", "个位"]
        return HStack(alignment: .center, spacing: 0) {
            ForEach(Array(analysis.redBalls.enumerated()), id: \.offset) { index, ball in
                VStack(alignment: .center, spacing: 0) {
                    LotteryBallView(
                        number: ball,
                        style: .red,
                        size: 38,
                        badgeText: "\(missing(index, analysis.redMissingValues))",
                        fontSize: 15
                    )
                    Spacer().frame(height: 4)
                    Text(index < labels.count ? labels[index] : "")
                        .font(.system(size: 11))
                        .foregroundColor(AppColor.textSecondary)
                }
                if index < analysis.redBalls.count - 1 {
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

/// 核心指标网格卡片（对应 Android `LotteryMetricsCard`）。
private struct LotteryMetricsCardView: View {
    let analysis: IssueAnalysis

    private var consecutiveText: String {
        analysis.consecutivePairs.isEmpty ? "无" : analysis.consecutivePairs.joined(separator: " ")
    }

    private var sameTailText: String {
        if analysis.sameTailPairs.keys.isEmpty { return "无" }
        return analysis.sameTailPairs.keys.map { "\($0)" }.joined(separator: "尾") + "尾"
    }

    var body: some View {
        AppCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text("📊 本期核心形态指标")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)

                Spacer().frame(height: 10)

                // 第一行指标
                HStack(alignment: .top, spacing: 8) {
                    StatChipView(
                        title: "和值",
                        value: "\(analysis.sumValue)",
                        backgroundColor: Color(hex: 0xFEF2F2),
                        valueColor: AppColor.redPrimary
                    )
                    StatChipView(
                        title: "跨度",
                        value: "\(analysis.spanValue)",
                        backgroundColor: Color(hex: 0xF0FDF4),
                        valueColor: Color(hex: 0x16A34A)
                    )
                    StatChipView(
                        title: "奇偶比",
                        value: analysis.oddEvenRatio,
                        backgroundColor: Color(hex: 0xEFF6FF),
                        valueColor: AppColor.bluePrimary
                    )
                    StatChipView(
                        title: analysis.lotteryType == .KL8 ? "四区比" : "三区比",
                        value: analysis.zoneRatio,
                        backgroundColor: Color(hex: 0xFFF7ED),
                        valueColor: AppColor.orangePrimary
                    )
                }

                Spacer().frame(height: 8)

                // 第二行指标
                HStack(alignment: .top, spacing: 8) {
                    StatChipView(title: "最大遗漏", value: "\(analysis.maxRedMissing)期")
                    StatChipView(title: "遗漏总和", value: "\(analysis.missingSum)")
                    StatChipView(title: "连号", value: consecutiveText)
                    StatChipView(title: "同尾号", value: sameTailText)
                }
            }
        }
    }
}

/// 开出号码遗漏详情卡片（对应 Android `DrawnBallsMissingCard`）。
private struct DrawnBallsMissingCardView: View {
    let analysis: IssueAnalysis

    var body: some View {
        AppCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(AppColor.redPrimary)
                        .frame(width: 8, height: 16)
                    Text("🎯 开出号码遗漏详情与冷热判定")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(AppColor.textPrimary)
                }

                Spacer().frame(height: 10)

                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(Array(analysis.redBalls.enumerated()), id: \.offset) { index, ball in
                        missingChip(
                            ball: ball,
                            missing: index < analysis.redMissingValues.count ? analysis.redMissingValues[index] : 0
                        )
                    }
                }
            }
        }
    }

    private func missingChip(ball: Int, missing: Int) -> some View {
        let tag: String
        let tagColor: Color
        let backgroundColor: Color
        if missing <= 4 {
            tag = "热"
            tagColor = AppColor.hotRed
            backgroundColor = Color(hex: 0xFEF2F2)
        } else if missing <= 9 {
            tag = "温"
            tagColor = AppColor.warmOrange
            backgroundColor = Color(hex: 0xFFF7ED)
        } else {
            tag = "冷"
            tagColor = AppColor.coldBlue
            backgroundColor = Color(hex: 0xF0F9FF)
        }

        return HStack(alignment: .center, spacing: 4) {
            Text(NumberFormat.two(ball))
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(AppColor.redPrimary)
            Text("遗漏\(missing)期")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)
            Text(tag)
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(tagColor)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
