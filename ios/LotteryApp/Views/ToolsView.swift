import SwiftUI
import LotteryCore
import LotteryState

/// 工具箱（对应 Android `ToolsScreen`）：选号推演 / 旋转矩阵与缩水 / 全景网格走势。
struct ToolsView: View {
    @ObservedObject var adapter: LotteryViewModelAdapter

    @State private var selectedNumber = 1
    @State private var trendData: [Pair<String, Int>] = []
    @State private var generatedBets: [GeneratedLotteryBet] = []
    @State private var currentToolTab = 0
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    private var toolTabs: [String] {
        ["🎯 选号推演", "⚙️ 旋转矩阵与缩水", "📈 全景网格走势"]
    }

    private var state: LotteryUiState { adapter.state }

    private var trendKey: String {
        "\(selectedNumber)-\(state.currentType.rawValue)"
    }

    private var typeHint: String {
        switch state.currentType {
        case .SSQ: return "含 1 码蓝球"
        case .DLT: return "含 2 码后区蓝球"
        case .KL8: return "选十玩法推荐"
        case .FC3D, .PL3: return "\(state.digit3PlayType.title) (0~9)"
        case .PL5: return "万千百十个(0~9)"
        }
    }

    private var digit3PlayTypeForCard: Digit3PlayType? {
        state.currentType.isDigit3Type ? state.digit3PlayType : nil
    }

    private var numberChoices: [Int] {
        let maxNumber = state.currentType == .KL8 ? 40 : state.currentType.maxRedNumber
        let upper = min(maxNumber, 35)
        guard state.currentType.minRedNumber <= upper else { return [] }
        return Array(state.currentType.minRedNumber...upper)
    }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                tabBar
                tabContent
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            toastView
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: trendKey) { await loadTrend() }
        .onChange(of: state.predictionFeedbackId) { id in
            guard id != 0, let message = state.predictionFeedback, !message.isEmpty else { return }
            adapter.send { await $0.consumePredictionFeedback(id) }
            showToast(message)
        }
        .onDisappear { toastTask?.cancel() }
    }

    // MARK: - 顶部三段式功能切换导航栏

    private var tabBar: some View {
        HStack(spacing: 8) {
            ForEach(Array(toolTabs.enumerated()), id: \.offset) { item in
                tabChip(item.element, selected: currentToolTab == item.offset) {
                    currentToolTab = item.offset
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.white)
    }

    private func tabChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(.system(size: 12, weight: selected ? .bold : .medium))
            .foregroundColor(selected ? Color.white : AppColor.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(selected ? AppColor.redPrimary : Color(hex: 0xF1F5F9))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }

    @ViewBuilder private var tabContent: some View {
        switch currentToolTab {
        case 0:
            selectionTab
        case 1:
            shrinkTab
        default:
            TrendChartView(adapter: adapter)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Tab 0：选号推演

    private var selectionTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 1. 彩种选择器
                LotteryTypeSelectorBar(currentType: state.currentType) { type in
                    adapter.send { await $0.switchLotteryType(type) }
                    generatedBets = [] // 切换彩种重置
                }

                Spacer().frame(height: 14)

                // 2. 智能冷温热过滤组号模拟器（支持红球+蓝球完整随机）
                simulationCard

                Spacer().frame(height: 14)

                FrequencyStrategyCardView(
                    type: state.currentType,
                    records: state.recordsDesc,
                    dataLoading: state.isLoading
                ) { output, index in
                    saveWindowBet(output: output, index: index)
                }

                Spacer().frame(height: 14)

                if state.currentType == .SSQ || state.currentType == .DLT {
                    SsqDltPlayCardView(lotteryType: state.currentType, adapter: adapter)
                    Spacer().frame(height: 14)
                }

                // 3. 🤖 AI 大模型智能推演工作台
                aiWorkstationCard

                Spacer().frame(height: 14)

                MemoryArchiveCard(adapter: adapter)

                Spacer().frame(height: 14)

                // 4. 预测选号记录与开奖自动比对卡片 (含删除和清空)
                predictionRecordsCard

                Spacer().frame(height: 14)

                // 5. 号码遗漏走势图卡片
                singleNumberTrendCard

                Spacer().frame(height: 24)
            }
            .padding(14)
        }
        .background(AppColor.background)
    }

    // MARK: - 遗漏冷热过滤组号模拟

    private var simulationCard: some View {
        AppCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    HStack(alignment: .center, spacing: 6) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(AppColor.redPrimary)
                            .frame(width: 8, height: 16)
                        Text("🎲 遗漏冷热过滤组号模拟")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(AppColor.textPrimary)
                    }
                    Spacer(minLength: 0)
                    Text(typeHint)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(AppColor.bluePrimary)
                }

                Text("依据下期遗漏分组算法，按黄金比例 (热+温+冷) 推荐红球并随机蓝球，支持记录到下期进行开奖比对")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.leading, 14)
                    .padding(.top, 2)
                    .padding(.bottom, 12)

                if state.currentType.isDigit3Type {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Digit3PlayType.availableFor(state.currentType), id: \.rawValue) { play in
                            digit3Chip(play)
                        }
                    }
                    .padding(.bottom, 10)
                }

                // 动作按钮栏
                HStack(spacing: 8) {
                    generateButton(title: "生成 1 注", color: AppColor.redPrimary) {
                        generatedBets = [generateSingleBet()]
                    }
                    generateButton(title: "生成 5 注", color: Color(hex: 0x1E88E5)) {
                        generatedBets = fiveBets()
                    }
                }

                // 批量保存全部按钮
                if generatedBets.count > 1 {
                    Spacer().frame(height: 8)
                    Text("💾 一键记录全部 \(generatedBets.count) 注为下期预测")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(AppColor.redPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(AppColor.border, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture { saveAllGeneratedBets() }
                }

                // 展示生成的注数列表
                if !generatedBets.isEmpty {
                    Spacer().frame(height: 14)
                    ForEach(Array(generatedBets.enumerated()), id: \.offset) { item in
                        SingleBetResultCardView(
                            index: item.offset + 1,
                            bet: item.element,
                            lotteryType: state.currentType,
                            digit3PlayType: digit3PlayTypeForCard,
                            onSyncToHeartBalls: {
                                let hearts = Set(item.element.redBalls)
                                adapter.send { await $0.setHeartBalls(hearts) }
                                showToast("已将第 \(item.offset + 1) 注红球设为您的心水红球！")
                            },
                            onSavePrediction: {
                                saveSingleBet(bet: item.element)
                            }
                        )
                        if item.offset < generatedBets.count - 1 {
                            Spacer().frame(height: 10)
                        }
                    }
                }
            }
        }
    }

    private func digit3Chip(_ play: Digit3PlayType) -> some View {
        let isSelected = play == state.digit3PlayType
        return Text(play.title)
            .font(.system(size: 12, weight: isSelected ? .bold : .medium))
            .foregroundColor(isSelected ? Color.white : AppColor.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isSelected ? AppColor.redPrimary : Color(hex: 0xF1F5F9))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { adapter.send { await $0.setDigit3PlayType(play) } }
    }

    private func generateButton(title: String, color: Color, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }

    // MARK: - AI 工作台与预测记录

    private var aiWorkstationCard: some View {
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
    }

    private var predictionRecordsCard: some View {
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
    }

    // MARK: - 单号遗漏走势分析

    private var singleNumberTrendCard: some View {
        AppCard(padding: 14, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(AppColor.bluePrimary)
                        .frame(width: 8, height: 16)
                    Text("📈 单号遗漏走势分析")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(AppColor.textPrimary)
                }

                Text("点击下方号码，查看其最近 20 期遗漏值起伏曲线")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.leading, 14)
                    .padding(.top, 2)
                    .padding(.bottom, 10)

                // 号码选择横向球
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(Array(numberChoices.enumerated()), id: \.offset) { item in
                        numberChip(item.element)
                    }
                }

                Spacer().frame(height: 14)

                // 折线图绘制
                if !trendData.isEmpty {
                    TrendLineChartView(data: Array(trendData.suffix(16)), number: selectedNumber)
                }
            }
        }
    }

    private func numberChip(_ num: Int) -> some View {
        let isSelected = num == selectedNumber
        return Text(NumberFormat.two(num))
            .font(.system(size: 11, weight: isSelected ? .bold : .medium))
            .foregroundColor(isSelected ? Color.white : AppColor.textPrimary)
            .frame(width: 30, height: 30)
            .background(isSelected ? AppColor.redPrimary : Color(hex: 0xF1F5F9))
            .clipShape(Circle())
            .contentShape(Circle())
            .onTapGesture { selectedNumber = num }
    }

    // MARK: - Tab 1：旋转矩阵与复式缩水

    private var shrinkTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                LotteryTypeSelectorBar(currentType: state.currentType) { type in
                    adapter.send { await $0.switchLotteryType(type) }
                }

                Spacer().frame(height: 14)

                ShrinkFilterCardView(lotteryType: state.currentType, adapter: adapter)

                Spacer().frame(height: 24)
            }
            .padding(14)
        }
        .background(AppColor.background)
    }

    // MARK: - 提示条（对应 Android `SnackbarHost`）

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

    // MARK: - 业务动作

    @MainActor private func loadTrend() async {
        let number = selectedNumber
        adapter.run({ try await $0.getNumberTrend(number) }) { result in
            if case .success(let data) = result {
                trendData = data
            }
        }
    }

    private func generateSingleBet() -> GeneratedLotteryBet {
        LotteryBetGenerator.generate(
            type: state.currentType,
            analysis: state.analysis,
            digit3PlayType: state.digit3PlayType
        )
    }

    private func fiveBets() -> [GeneratedLotteryBet] {
        (0..<5).map { _ in generateSingleBet() }
    }

    private func saveSingleBet(bet: GeneratedLotteryBet) {
        let reds = bet.redBalls
        let blues = bet.blueBalls
        adapter.send { vm in
            await vm.savePredictionRecord(
                redBalls: reds,
                blueBalls: blues,
                strategy: "遗漏黄金比例智能模拟",
                blueSource: .GENERATED_CONFIRMED
            )
        }
    }

    private func saveAllGeneratedBets() {
        let isDigit3 = state.currentType.isDigit3Type
        let playTitle = state.digit3PlayType.title
        for (index, bet) in generatedBets.enumerated() {
            let playSuffix = isDigit3 ? "[\(playTitle)]" : ""
            let strategy = "黄金比例智能模拟\(playSuffix)(第\(index + 1)注)"
            let reds = bet.redBalls
            let blues = bet.blueBalls
            adapter.send { vm in
                await vm.savePredictionRecord(
                    redBalls: reds,
                    blueBalls: blues,
                    strategy: strategy,
                    blueSource: .GENERATED_CONFIRMED
                )
            }
        }
    }

    private func saveWindowBet(output: WindowGeneration, index: Int) {
        guard output.stats.type == state.currentType, output.bets.indices.contains(index) else { return }
        let bet = output.bets[index]
        let strategy = output.description(index: index)
        let reds = bet.redBalls
        let blues = bet.blueBalls
        adapter.send { vm in
            await vm.savePredictionRecord(
                redBalls: reds,
                blueBalls: blues,
                strategy: strategy,
                blueSource: .GENERATED_CONFIRMED
            )
        }
    }
}

/// 单注生成结果展示组件（对应 Android `SingleBetResultCard`）。
private struct SingleBetResultCardView: View {
    let index: Int
    let bet: GeneratedLotteryBet
    let lotteryType: LotteryType
    var digit3PlayType: Digit3PlayType? = nil
    let onSyncToHeartBalls: () -> Void
    let onSavePrediction: () -> Void

    private var sum: Int { bet.redBalls.reduce(0, +) }
    private var odd: Int { bet.redBalls.filter { $0 % 2 != 0 }.count }
    private var even: Int { bet.redBalls.count - odd }

    private var isTagStyle: Bool {
        guard let play = digit3PlayType else { return false }
        if play.usesThreeDigitPool { return false }
        return play != .ONE_D && play != .TWO_D && play != .GUESS_1D && play != .GUESS_2D
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text("第 \(index) 注推荐")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AppColor.redDark)
                Spacer(minLength: 0)
                HStack(alignment: .center, spacing: 0) {
                    Text("和值:\(sum) | 奇偶:\(odd):\(even)")
                        .font(.system(size: 10))
                        .foregroundColor(AppColor.textSecondary)
                    Spacer().frame(width: 6)
                    Text("设为心水")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(AppColor.redPrimary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color(hex: 0xFEF2F2))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { onSyncToHeartBalls() }
                    Spacer().frame(width: 4)
                    Text("记录预测")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color(hex: 0x059669))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color(hex: 0xECFDF5))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { onSavePrediction() }
                }
            }

            Spacer().frame(height: 8)

            // 彩球排布 (红球 + 蓝球)
            ballsLayout
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(hex: 0xF8FAFC))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder private var ballsLayout: some View {
        switch lotteryType {
        case .SSQ:
            HStack(alignment: .center, spacing: 6) {
                ForEach(Array(bet.redBalls.enumerated()), id: \.offset) { item in
                    LotteryBallView(number: item.element, style: .red, size: 34, fontSize: 13)
                }
                Text("+")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color(hex: 0x94A3B8))
                    .padding(.horizontal, 2)
                if let blue = bet.blueBalls.first {
                    LotteryBallView(number: blue, style: .blue, size: 34, fontSize: 13)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .DLT:
            HStack(alignment: .center, spacing: 6) {
                ForEach(Array(bet.redBalls.enumerated()), id: \.offset) { item in
                    LotteryBallView(number: item.element, style: .red, size: 34, fontSize: 13)
                }
                Text("+")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color(hex: 0x94A3B8))
                    .padding(.horizontal, 2)
                ForEach(Array(bet.blueBalls.enumerated()), id: \.offset) { item in
                    LotteryBallView(number: item.element, style: .blue, size: 34, fontSize: 13)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .KL8:
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(Array(bet.redBalls.enumerated()), id: \.offset) { item in
                    LotteryBallView(number: item.element, style: .orange, size: 28, fontSize: 11)
                }
            }
        case .FC3D, .PL3, .PL5:
            if isTagStyle, let play = digit3PlayType {
                Text(play.formatBalls(reds: bet.redBalls))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(AppColor.redDark)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color(hex: 0xFEF2F2))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                HStack(alignment: .center, spacing: 8) {
                    ForEach(Array(bet.redBalls.enumerated()), id: \.offset) { item in
                        LotteryBallView(number: item.element, style: .red, size: 34, fontSize: 13)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// 手机端轻量级遗漏走势折线图（对应 Android `TrendLineChart`）。
private struct TrendLineChartView: View {
    let data: [Pair<String, Int>]
    let number: Int

    private var maxVal: Double {
        Double(max(data.map { $0.second }.max() ?? 1, 10))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("号码 \(NumberFormat.two(number)) 近期各期遗漏期数 (值越小说明开出越频繁):")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppColor.textPrimary)

            Spacer().frame(height: 8)

            Canvas { context, size in
                let width = size.width
                let height = size.height
                let stepX = width / CGFloat(max(data.count - 1, 1))
                var path = Path()
                var points: [CGPoint] = []

                for (offset, pair) in data.enumerated() {
                    let x = CGFloat(offset) * stepX
                    let y = height - CGFloat(Double(pair.second) / maxVal * Double(height - 30)) - 15
                    let point = CGPoint(x: x, y: y)
                    points.append(point)
                    if offset == 0 {
                        path.move(to: point)
                    } else {
                        path.addLine(to: point)
                    }
                }

                // 绘制平滑线条
                context.stroke(path, with: .color(AppColor.redPrimary), style: StrokeStyle(lineWidth: 3))

                // 绘制关键节点圆圈
                for point in points {
                    context.fill(
                        Path(ellipseIn: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)),
                        with: .color(Color.white)
                    )
                    context.fill(
                        Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)),
                        with: .color(AppColor.redDark)
                    )
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 120)

            // 底部期号标签（简版展示首尾）
            HStack(alignment: .center) {
                Text("第 \(data.first?.first ?? "") 期")
                    .font(.system(size: 10))
                    .foregroundColor(AppColor.textSecondary)
                Spacer(minLength: 0)
                Text("第 \(data.last?.first ?? "") 期 (最新)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(AppColor.redPrimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(hex: 0xF8FAFC))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
