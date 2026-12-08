import SwiftUI
import LotteryCore
import LotteryState

/// 心水比对（对应 Android `PredictCompareScreen`）。
struct PredictCompareView: View {
    @ObservedObject var adapter: LotteryViewModelAdapter
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    private var state: LotteryUiState { adapter.state }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 1. 彩种选择器
                LotteryTypeSelectorBar(currentType: state.currentType) { type in
                    adapter.send { await $0.switchLotteryType(type) }
                }

                Spacer().frame(height: 12)

                // 2. 心水红球自选面板
                HeartBallSelectorCardView(
                    lotteryType: state.currentType,
                    selectedBalls: state.myHeartBalls,
                    onToggleBall: { num in adapter.send { await $0.toggleHeartBall(num) } },
                    onSetBalls: { balls in adapter.send { await $0.setHeartBalls(balls) } },
                    onClear: { adapter.send { await $0.clearHeartBalls() } },
                    onSaveAsPrediction: {
                        let redList = Array(state.myHeartBalls)
                        adapter.send {
                            await $0.savePredictionRecord(
                                redBalls: redList,
                                blueBalls: [],
                                strategy: "心水参考(层级透视)",
                                kind: .REFERENCE
                            )
                        }
                    },
                    onAiFusion: { adapter.send { await $0.runAiAnalysis(.HEART_FUSION) } },
                    onAiDiagnose: { adapter.send { await $0.runAiAnalysis(.DIAGNOSE_SELECTION) } }
                )

                Spacer().frame(height: 12)

                // 3. 他人购买红球频次收集比对面板
                FrequencyCompareCardView(
                    inputText: state.collectedBallsText,
                    onInputChange: { text in adapter.send { await $0.updateCollectedBallsText(text) } },
                    analysisResult: state.frequencyResult,
                    onClear: { adapter.send { await $0.clearCollectedBalls() } },
                    isParsing: state.isParsingCollectedText
                )

                Spacer().frame(height: 12)

                // 4. 🤖 AI 大模型推演工作台卡片（结合历史指标、0~9+ 各层遗漏与心水融合推演）
                AiLotteryWorkstationCardView(
                    lotteryType: state.currentType,
                    targetIssue: state.nextIssueTarget,
                    aiConfig: state.aiConfig,
                    backupModelLabel: state.modelRegistry.backupProfile?.alias,
                    aiFailoverNotice: state.aiFailoverNotice,
                    isLoading: state.isAiLoading,
                    aiResult: state.aiResult,
                    aiError: state.aiError,
                    heartBallCount: state.myHeartBalls.count,
                    collectionError: CollectionInputPolicy.error(state.collectedBallsText, state.frequencyResult),
                    memoryOptions: state.aiMemoryOptions,
                    onMemoryOptionsChange: { options in
                        adapter.send { await $0.updateAiMemoryOptions(options) }
                    },
                    otherBallSet: Set(state.frequencyResult.frequencyMap.keys),
                    otherBets: state.frequencyResult.parsedBets,
                    kl8PlayType: state.kl8PlayType,
                    digit3PlayType: state.digit3PlayType,
                    windowOptions: state.aiWindowOptions,
                    onWindowOptionsChange: { options in
                        adapter.send { await $0.updateAiWindowOptions(options) }
                    },
                    onKl8PlayTypeChange: { playType in
                        adapter.send { await $0.setKl8PlayType(playType) }
                    },
                    onDigit3PlayTypeChange: { playType in
                        adapter.send { await $0.setDigit3PlayType(playType) }
                    },
                    onOpenSettings: { adapter.send { await $0.setAiSettingsDialogVisible(true) } },
                    onRunAnalysis: { mode, count in
                        adapter.send { await $0.runAiAnalysis(mode, betCount: count) }
                    },
                    onSaveBetToPrediction: { index in
                        adapter.send { await $0.saveAiBetToPrediction(index) }
                    },
                    onSaveAllBetsToPrediction: { adapter.send { await $0.saveAllAiBetsToPrediction() } },
                    onApplyBetToHeart: { index in
                        adapter.send { await $0.applyAiBetToHeartBalls(index) }
                    },
                    onClearResult: { adapter.send { await $0.clearAiResult() } },
                    onViewLogs: { adapter.send { await $0.setLogDialogVisible(true) } }
                )

                Spacer().frame(height: 12)

                // 5. 心水红球在各遗漏层级的穿透分布卡片
                if !state.myHeartBalls.isEmpty, state.analysis != nil {
                    HeartBallStatsCardView(
                        distributions: state.heartBallDistributions,
                        totalSelected: state.myHeartBalls.count
                    )
                    Spacer().frame(height: 12)
                }

                // 6. 核心联动比对卡片：下期遗漏分组预测（心水标红 + 频次角标）
                if state.isLoading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(AppColor.redPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 160)
                } else if let analysis = state.analysis {
                    MissingLevelCardView(
                        title: "⚡ 预测分组与心水比对透视",
                        subtitle: "🔴 金边红球为您的心水号码 | 🟣 紫色角标为他人高频出现号码",
                        levels: analysis.nextSimulatedGroups,
                        initialExpanded: true,
                        isPrediction: true,
                        heartBalls: state.myHeartBalls,
                        freqMap: state.frequencyResult.frequencyMap,
                        onBallClick: { num in adapter.send { await $0.toggleHeartBall(num) } }
                    )
                    Spacer().frame(height: 12)
                }

                // 7. 预测选号记录与开奖自动比对卡片（含删除和清空）
                MemoryArchiveCard(adapter: adapter)

                Spacer().frame(height: 12)

                PredictionRecordsCardView(
                    lotteryType: state.currentType,
                    records: state.predictionRecords,
                    totalCount: state.predictionTotalCount,
                    currentPage: state.predictionCurrentPage,
                    pageSize: state.predictionPageSize,
                    onPageChange: { page in adapter.send { await $0.loadPredictions(page) } },
                    onDelete: { id in adapter.send { await $0.deletePredictionRecord(id) } },
                    onClearAll: { adapter.send { await $0.clearPredictionRecords() } },
                    onOpenReview: { adapter.send { await $0.openIssueReview() } }
                )

                Spacer().frame(height: 24)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(AppColor.background)
        .overlay(alignment: .bottom) { toastView }
        .onChange(of: state.predictionFeedbackId) { id in
            guard id != 0, let message = state.predictionFeedback, !message.isEmpty else { return }
            adapter.send { await $0.consumePredictionFeedback(id) }
            showToast(message)
        }
        .onDisappear { toastTask?.cancel() }
    }

    // MARK: - 预测记录提示（对应 Android `SnackbarHost`）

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

/// 心水球层级分布透视卡片（对应 Android `HeartBallStatsCard`）。
private struct HeartBallStatsCardView: View {
    let distributions: [HeartBallLevelDistribution]
    let totalSelected: Int

    var body: some View {
        AppCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 0) {
                    HStack(alignment: .center, spacing: 6) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(AppColor.redPrimary)
                            .frame(width: 8, height: 16)
                        Text("🎯 心水号码层级穿透统计")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(AppColor.textPrimary)
                    }

                    Spacer(minLength: 0)

                    Text("共 \(totalSelected) 码")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(AppColor.redDark)
                }

                Text("评估选号结构是否科学：建议覆盖重号(0层)、热号(1-2层)、温号(3-8层)与冷号(9+层)")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.leading, 14)
                    .padding(.top, 2)
                    .padding(.bottom, 10)

                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(Array(distributions.enumerated()), id: \.offset) { _, dist in
                        levelChip(dist)
                    }
                }
            }
        }
    }

    private func levelChip(_ dist: HeartBallLevelDistribution) -> some View {
        let desc: String
        switch dist.level {
        case "0": desc = "0层 (重号)"
        case "1": desc = "1层"
        case "9+": desc = "9+ (冷号)"
        default: desc = "\(dist.level)层"
        }

        return HStack(alignment: .center, spacing: 6) {
            Text(desc)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(AppColor.redDark)
            Text("\(dist.matchedBalls.count)码: " + dist.matchedBalls.map { NumberFormat.two($0) }.joined(separator: " "))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppColor.redPrimary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color(hex: 0xFEF2F2))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
