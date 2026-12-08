import SwiftUI
import LotteryCore

/// AI 大模型推演工作台卡片（对应 Android `AiLotteryWorkstationCard`）。
struct AiLotteryWorkstationCardView: View {
    let lotteryType: LotteryType
    let targetIssue: String
    let aiConfig: AiConfig
    let backupModelLabel: String?
    let aiFailoverNotice: String?
    let isLoading: Bool
    let aiResult: AiRecommendationResult?
    let aiError: String?
    let heartBallCount: Int
    let collectionError: String?
    let memoryOptions: AiMemoryOptions
    let onMemoryOptionsChange: (AiMemoryOptions) -> Void
    let otherBallSet: Set<Int>
    let otherBets: [[Int]]
    let kl8PlayType: Kl8PlayType
    let digit3PlayType: Digit3PlayType
    let windowOptions: AiWindowOptions
    let onWindowOptionsChange: (AiWindowOptions) -> Void
    let onKl8PlayTypeChange: ((Kl8PlayType) -> Void)?
    let onDigit3PlayTypeChange: ((Digit3PlayType) -> Void)?
    let onOpenSettings: () -> Void
    let onRunAnalysis: (AiAnalysisMode, Int) -> Void
    let onSaveBetToPrediction: (Int) -> Void
    let onSaveAllBetsToPrediction: (() -> Void)?
    let onApplyBetToHeart: (Int) -> Void
    let onClearResult: () -> Void
    let onViewLogs: (() -> Void)?

    @State private var selectedMode: AiAnalysisMode = .FULL_RECOMMEND
    @State private var selectedBetCount: Int = 3
    @State private var isThoughtExpanded: Bool = false
    @State private var windowText: String

    init(
        lotteryType: LotteryType,
        targetIssue: String,
        aiConfig: AiConfig,
        backupModelLabel: String? = nil,
        aiFailoverNotice: String? = nil,
        isLoading: Bool,
        aiResult: AiRecommendationResult?,
        aiError: String?,
        heartBallCount: Int,
        collectionError: String?,
        memoryOptions: AiMemoryOptions,
        onMemoryOptionsChange: @escaping (AiMemoryOptions) -> Void,
        otherBallSet: Set<Int> = [],
        otherBets: [[Int]] = [],
        kl8PlayType: Kl8PlayType = .XUAN_TEN,
        digit3PlayType: Digit3PlayType = .DIRECT,
        windowOptions: AiWindowOptions = AiWindowOptions(),
        onWindowOptionsChange: @escaping (AiWindowOptions) -> Void = { _ in },
        onKl8PlayTypeChange: ((Kl8PlayType) -> Void)? = nil,
        onDigit3PlayTypeChange: ((Digit3PlayType) -> Void)? = nil,
        onOpenSettings: @escaping () -> Void,
        onRunAnalysis: @escaping (AiAnalysisMode, Int) -> Void,
        onSaveBetToPrediction: @escaping (Int) -> Void,
        onSaveAllBetsToPrediction: (() -> Void)? = nil,
        onApplyBetToHeart: @escaping (Int) -> Void,
        onClearResult: @escaping () -> Void,
        onViewLogs: (() -> Void)? = nil
    ) {
        self.lotteryType = lotteryType
        self.targetIssue = targetIssue
        self.aiConfig = aiConfig
        self.backupModelLabel = backupModelLabel
        self.aiFailoverNotice = aiFailoverNotice
        self.isLoading = isLoading
        self.aiResult = aiResult
        self.aiError = aiError
        self.heartBallCount = heartBallCount
        self.collectionError = collectionError
        self.memoryOptions = memoryOptions
        self.onMemoryOptionsChange = onMemoryOptionsChange
        self.otherBallSet = otherBallSet
        self.otherBets = otherBets
        self.kl8PlayType = kl8PlayType
        self.digit3PlayType = digit3PlayType
        self.windowOptions = windowOptions
        self.onWindowOptionsChange = onWindowOptionsChange
        self.onKl8PlayTypeChange = onKl8PlayTypeChange
        self.onDigit3PlayTypeChange = onDigit3PlayTypeChange
        self.onOpenSettings = onOpenSettings
        self.onRunAnalysis = onRunAnalysis
        self.onSaveBetToPrediction = onSaveBetToPrediction
        self.onSaveAllBetsToPrediction = onSaveAllBetsToPrediction
        self.onApplyBetToHeart = onApplyBetToHeart
        self.onClearResult = onClearResult
        self.onViewLogs = onViewLogs
        _windowText = State(initialValue: String(windowOptions.periods))
    }

    var body: some View {
        AppCard(padding: 16, background: AppColor.surface, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 14) {
                // 1. 顶部标头
                headerRow

                // 若未配置 API Key 则醒目提示
                apiKeyNotice

                // 快乐8官方10种玩法 / 福彩3D / 排列3 玩法选择切换
                playTypeSections

                // 2. 推演模式选择
                modeSection

                if lotteryType.supportsWindowStrategy {
                    windowSection
                }

                AiMemoryOptionsCardView(options: memoryOptions, onChange: onMemoryOptionsChange)

                // 3. 注数与执行栏
                runBar

                // collectionError / 4. 正在加载的提示 / 5. 错误提示
                statusSections

                // 6. AI 结果展示区
                if let aiResult, !isLoading {
                    resultSection(aiResult)
                }
            }
        }
        // 等价于 rememberSaveable(windowOptions.periods, lotteryType)
        .onChange(of: windowOptions.periods) { newValue in
            windowText = String(newValue)
        }
        .onChange(of: lotteryType) { _ in
            windowText = String(windowOptions.periods)
        }
    }

    // MARK: - 顶部标头

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                ZStack {
                    Circle()
                        .fill(AppColor.purpleLight)
                        .frame(width: 34, height: 34)
                    Image(systemName: "sparkles")
                        .font(.system(size: 20))
                        .foregroundColor(AppColor.purplePrimary)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 6) {
                        Text("AI 大模型推演工作台")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(AppColor.textPrimary)
                        Text("下一期 \(targetIssue)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(AppColor.purplePrimary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AppColor.purpleLight)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    Text(modelSummary)
                        .font(.system(size: 11))
                        .foregroundColor(AppColor.textSecondary)
                }
            }

            Spacer(minLength: 0)

            Button {
                onOpenSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 20))
                    .foregroundColor(AppColor.textSecondary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(PlainButtonStyle())
            .accessibilityLabel("AI平台配置")
        }
    }

    private var modelSummary: String {
        var text = "主: \(aiConfig.provider.title) (\(aiConfig.modelName))"
        if let backupModelLabel, !isBlank(backupModelLabel) {
            text += " | 备: \(backupModelLabel)"
        }
        return text
    }

    @ViewBuilder
    private var apiKeyNotice: some View {
        if isBlank(aiConfig.apiKey) {
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.system(size: 16))
                    .foregroundColor(AppColor.orangePrimary)
                Text("未配置 API Key，点击此处快速配置各平台大模型")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AppColor.orangePrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(AppColor.orangeLight)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { onOpenSettings() }
        }
    }

    // MARK: - 快乐8玩法

    @ViewBuilder
    private var playTypeSections: some View {
        // 快乐8官方10种玩法选择切换
        if lotteryType == .KL8 {
            kl8Section
            sectionDivider
        }

        // 福彩3D / 排列3 玩法选择切换 (直选 / 组选3 / 组选6)
        if lotteryType.isDigit3Type {
            digit3Section
            sectionDivider
        }
    }

    private var kl8Section: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 0) {
                Text("快乐8玩法选择 (官方10种玩法)：")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppColor.textPrimary)
                Spacer(minLength: 0)
                Text("\(kl8PlayType.title) (\(kl8PlayType.pickCount)码)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AppColor.orangePrimary)
            }

            // 10种玩法单选 Chip (选十 至 选一)
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(Kl8PlayType.allCases, id: \.self) { play in
                    playChip(
                        title: play.title,
                        isSelected: play == kl8PlayType,
                        accent: AppColor.orangePrimary
                    ) {
                        onKl8PlayTypeChange?(play)
                    }
                }
            }

            // 特色玩法奖级说明
            Text("💡 \(kl8PlayType.title)：\(kl8PlayType.desc)")
                .font(.system(size: 11))
                .foregroundColor(Color(hex: 0xD97706))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(hex: 0xFFFBEB))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    // MARK: - 福彩3D / 排列3 玩法

    private var digit3Section: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 0) {
                Text("\(lotteryType.title)玩法选择：")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppColor.textPrimary)
                Spacer(minLength: 0)
                Text(digit3PlayType.title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AppColor.purplePrimary)
            }

            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(Digit3PlayType.availableFor(lotteryType), id: \.self) { play in
                    playChip(
                        title: play.title,
                        isSelected: play == digit3PlayType,
                        accent: AppColor.purplePrimary
                    ) {
                        onDigit3PlayTypeChange?(play)
                    }
                }
            }

            Text("💡 \(digit3PlayType.title)：\(digit3PlayType.desc)")
                .font(.system(size: 11))
                .foregroundColor(AppColor.purplePrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(hex: 0xF5F3FF))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private var sectionDivider: some View {
        Rectangle()
            .fill(AppColor.border)
            .frame(height: 0.6)
    }

    // MARK: - 推演模式选择

    @ViewBuilder
    private var modeSection: some View {
        Text("推演模式选择：")
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(AppColor.textPrimary)

        VStack(alignment: .leading, spacing: 8) {
            ForEach(AiAnalysisMode.allCases, id: \.self) { mode in
                modeRow(mode)
            }
        }
    }

    private func modeRow(_ mode: AiAnalysisMode) -> some View {
        let isSelected = mode == selectedMode
        let borderColor = isSelected ? AppColor.purplePrimary : AppColor.border
        let backgroundColor = isSelected ? AppColor.purpleLight.opacity(0.4) : Color.clear
        return HStack(alignment: .center, spacing: 8) {
            ZStack {
                Circle()
                    .strokeBorder(isSelected ? AppColor.purplePrimary : AppColor.border, lineWidth: 1.5)
                    .frame(width: 16, height: 16)
                if isSelected {
                    Circle()
                        .fill(AppColor.purplePrimary)
                        .frame(width: 8, height: 8)
                }
            }
            .frame(width: 16, height: 16)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    Text(mode.title)
                        .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                        .foregroundColor(isSelected ? AppColor.purplePrimary : AppColor.textPrimary)
                    if mode == .HEART_FUSION || mode == .DIAGNOSE_SELECTION {
                        Text("(已选心水: \(heartBallCount)码)")
                            .font(.system(size: 11))
                            .foregroundColor(heartBallCount > 0 ? AppColor.redPrimary : AppColor.textSecondary)
                    }
                }
                Text(mode.desc)
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
                    .lineSpacing(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { selectedMode = mode }
    }

    // MARK: - 历史开奖频次窗口

    @ViewBuilder
    private var windowSection: some View {
        HStack(alignment: .center, spacing: 8) {
            Toggle(
                "",
                isOn: Binding(
                    get: { windowOptions.enabled },
                    set: { onWindowOptionsChange(updatedWindowOptions(enabled: $0)) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            Text("结合历史开奖频次")
                .font(.system(size: 13))
        }

        if windowOptions.enabled {
            Text("使用本地最新有效开奖作为截止期；频次与遗漏、他人选号分别计算。")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)

            FlowLayout(spacing: 6, lineSpacing: 0) {
                ForEach([30, 50, 100], id: \.self) { periods in
                    filterChip(title: "\(periods)期", isSelected: validWindow == periods) {
                        windowText = String(periods)
                        onWindowOptionsChange(updatedWindowOptions(periods: periods))
                    }
                }
            }

            windowTextField

            FlowLayout(spacing: 6, lineSpacing: 0) {
                ForEach(WindowStrategy.allCases, id: \.self) { strategy in
                    filterChip(title: strategy.title, isSelected: windowOptions.strategy == strategy) {
                        onWindowOptionsChange(updatedWindowOptions(strategy: strategy))
                    }
                }
            }

            Text("冷热为软偏好；分区均衡、包含连号由本地严格核验。本轮只生成单注。")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)
        }
    }

    private var windowTextField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("统计窗口（1~1000期）")
                .font(.system(size: 12))
                .foregroundColor(AppColor.textSecondary)
            TextField(
                "",
                text: Binding(
                    get: { windowText },
                    set: { value in
                        guard value.count <= 4, value.allSatisfy({ $0.isASCII && $0.isNumber }) else { return }
                        windowText = value
                        let periods = Int(value)
                        // Cancel an in-flight request even when the new draft is incomplete.
                        let resolved = periods.flatMap { (1...1000).contains($0) ? $0 : nil } ?? windowOptions.periods
                        onWindowOptionsChange(updatedWindowOptions(periods: resolved))
                    }
                )
            )
            .textFieldStyle(PlainTextFieldStyle())
            .font(.system(size: 14))
            .foregroundColor(AppColor.textPrimary)
            .keyboardType(.numberPad)
            .autocorrectionDisabled()
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(validWindow == nil ? materialErrorColor : AppColor.border, lineWidth: validWindow == nil ? 2 : 1)
            )
        }
    }

    private var validWindow: Int? {
        guard let value = Int(windowText), (1...1000).contains(value) else { return nil }
        return value
    }

    // MARK: - 注数与执行栏

    private var runBar: some View {
        HStack(alignment: .center, spacing: 0) {
            // 注数选择 (1注 / 3注 / 5注)
            HStack(alignment: .center, spacing: 4) {
                Text("生成注数:")
                    .font(.system(size: 12))
                    .foregroundColor(AppColor.textSecondary)
                ForEach([1, 3, 5], id: \.self) { count in
                    betCountChip(count)
                }
            }

            Spacer(minLength: 0)

            // 发起推演按钮
            runButton
        }
    }

    private func betCountChip(_ count: Int) -> some View {
        let isCountSelected = count == selectedBetCount
        return Text("\(count)注")
            .font(.system(size: 11, weight: isCountSelected ? .bold : .regular))
            .foregroundColor(isCountSelected ? Color.white : AppColor.textPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isCountSelected ? AppColor.purplePrimary : Color(hex: 0xF1F5F9))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { selectedBetCount = count }
    }

    private var runButton: some View {
        Button {
            onRunAnalysis(selectedMode, selectedBetCount)
        } label: {
            HStack(alignment: .center, spacing: isLoading ? 6 : 4) {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: Color.white))
                        .scaleEffect(0.8)
                        .frame(width: 16, height: 16)
                    Text("推演中...")
                        .font(.system(size: 13))
                } else {
                    Image(systemName: "play.fill")
                        .font(.system(size: 16))
                    Text(selectedMode == .DIAGNOSE_SELECTION ? "开始诊断" : "AI 智能推演")
                        .font(.system(size: 13))
                }
            }
            .foregroundColor(isRunEnabled ? Color.white : AppColor.textPrimary.opacity(0.38))
            .padding(.horizontal, 24)
            .frame(height: 40)
            .background(isRunEnabled ? AppColor.purplePrimary : AppColor.textPrimary.opacity(0.12))
            .clipShape(Capsule())
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(!isRunEnabled)
    }

    private var isRunEnabled: Bool {
        !isLoading
            && !isBlank(aiConfig.apiKey)
            && collectionError == nil
            && (!lotteryType.supportsWindowStrategy || !windowOptions.enabled || validWindow != nil)
    }

    // MARK: - 加载与错误提示

    @ViewBuilder
    private var statusSections: some View {
        if let collectionError {
            Text(collectionError)
                .font(.system(size: 12))
                .foregroundColor(materialErrorColor)
        }

        // 4. 正在加载的提示
        if isLoading {
            loadingBox
        }

        // 5. 错误提示
        if !isBlank(aiError ?? "") {
            errorBox
        }
    }

    private var loadingBox: some View {
        VStack(alignment: .center, spacing: 6) {
            Text("🧠 AI 正在结合 0~9+ 遗漏层级与统计指标进行深度分析...")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(AppColor.purplePrimary)
            Text(aiFailoverNotice ?? "耗时取决于模型与网络，请稍候")
                .font(.system(size: 11))
                .foregroundColor(aiFailoverNotice != nil ? AppColor.orangePrimary : AppColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(AppColor.purpleLight.opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var errorBox: some View {
        HStack(alignment: .center, spacing: 6) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 18))
                .foregroundColor(AppColor.redPrimary)
            Text(aiError ?? "")
                .font(.system(size: 12))
                .foregroundColor(AppColor.redPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let onViewLogs {
                Text("排查日志")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Color.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AppColor.redPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture { onViewLogs() }
            }
            Button {
                onClearResult()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16))
                    .foregroundColor(AppColor.redPrimary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(PlainButtonStyle())
            .accessibilityLabel("清除")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(AppColor.redLight)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - AI 结果展示区

    @ViewBuilder
    private func resultSection(_ result: AiRecommendationResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let note = result.failoverNote {
                Text("⚠ \(note)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AppColor.orangePrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(AppColor.orangeLight)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            // 策略摘要
            strategySummaryRow(result)

            resultCounts(result)

            resultContextTexts(result)

            // 思考与推演逻辑折叠区
            thoughtToggle

            if isThoughtExpanded {
                thoughtBody(result)
            }

            // 推荐号码列表展示
            if !result.recommendedBets.isEmpty {
                betsHeader(result)

                ForEach(Array(result.recommendedBets.enumerated()), id: \.offset) { index, bet in
                    betCard(index: index, bet: bet, result: result)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(hex: 0xFAF5FF))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppColor.purpleLight, lineWidth: 1)
        )
    }

    private func strategySummaryRow(_ result: AiRecommendationResult) -> some View {
        HStack(alignment: .center, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundColor(AppColor.purplePrimary)
                Text("【核心策略】" + result.strategySummary)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AppColor.purplePrimary)
            }

            Spacer(minLength: 0)

            Button {
                onClearResult()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14))
                    .foregroundColor(AppColor.textSecondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(PlainButtonStyle())
            .accessibilityLabel("清除")
        }
    }

    @ViewBuilder
    private func resultCounts(_ result: AiRecommendationResult) -> some View {
        Text("请求 \(result.requestedCount) 注，识别 \(result.parsedCount) 组，本地核验保留 \(result.recommendedBets.count) 注。")
            .font(.system(size: 12))
            .foregroundColor(AppColor.purplePrimary)

        if result.recommendedBets.isEmpty {
            Text("没有通过核验的推荐，可调整参数后手动重试。")
                .font(.system(size: 12))
                .foregroundColor(AppColor.redPrimary)
        }

        if !result.rejectionReasons.isEmpty {
            Text("剔除：" + result.rejectionReasons.pairs.map { "\($0.key) \($0.value)组" }.joined(separator: "；"))
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)
        }

        Text("请求模型：\(result.providerName)/\(result.modelName) · 分析截止 \(result.baseIssue)")
            .font(.system(size: 11))
            .foregroundColor(AppColor.textSecondary)
    }

    @ViewBuilder
    private func resultContextTexts(_ result: AiRecommendationResult) -> some View {
        if let memory = result.memoryContext {
            Text("记忆截止\(memory.asOfIssue) · 正式\(memory.formalIssues)期 · 观察\(memory.observationIssues)期\n\(memoryPolicyTitle(memory.policyStatus))")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)
            Text("候选配额：" + memory.weights.pairs.map { "\($0.key) \(NumberFormat.fixed($0.value * 100, fractionDigits: 0))%" }.joined(separator: " / "))
                .font(.system(size: 10))
                .foregroundColor(AppColor.textSecondary)
        }

        if let selection = result.selectionContext {
            Text("本地\(selection.candidates.count)组合法候选 → AI选择\(result.recommendedBets.count)组；同池随机对照已固定。")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)
        }

        if let context = result.windowContext {
            Text("\(context.strategy.title) · 请求\(context.stats.requestedPeriods)期/实取\(context.stats.sampleCount)期 · \(context.stats.firstIssue)—\(context.stats.lastIssue)")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)
            if context.stats.excludedCount > 0 {
                Text("统计排除无效或重复记录 \(context.stats.excludedCount) 条")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
            }
        }
    }

    private var thoughtToggle: some View {
        HStack(alignment: .center, spacing: 0) {
            Text(isThoughtExpanded ? "收起 AI 分析原文" : "展开 AI 分析原文（未经规则校验）")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(AppColor.purplePrimary)
            Spacer(minLength: 0)
            Image(systemName: isThoughtExpanded ? "chevron.up" : "chevron.down")
                .font(.system(size: 18))
                .foregroundColor(AppColor.purplePrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) {
                isThoughtExpanded.toggle()
            }
        }
    }

    private func thoughtBody(_ result: AiRecommendationResult) -> some View {
        Text(result.analysisText)
            .font(.system(size: 11))
            .foregroundColor(AppColor.textPrimary)
            .lineSpacing(4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(AppColor.border, lineWidth: 1)
            )
            .transition(.opacity)
    }

    private func betsHeader(_ result: AiRecommendationResult) -> some View {
        HStack(alignment: .center, spacing: 0) {
            Text("AI 推荐注数方案 (\(result.recommendedBets.count) 注)：")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(AppColor.textPrimary)

            Spacer(minLength: 0)

            if let onSaveAllBetsToPrediction {
                HStack(alignment: .center, spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(AppColor.purplePrimary)
                    Text(result.recommendedBets.count > 1 ? "一键记录全部 \(result.recommendedBets.count) 注" : "一键记录预测")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(AppColor.purplePrimary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(AppColor.purpleLight)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .contentShape(Rectangle())
                .onTapGesture { onSaveAllBetsToPrediction() }
            }
        }
    }

    private func betCard(index: Int, bet: Pair<[Int], [Int]>, result: AiRecommendationResult) -> some View {
        let redBalls = bet.first
        let blueBalls = bet.second
        let tagStyle = isTagStyle(result.digit3PlayType)
        return AppCard(padding: 10, background: Color.white, cornerRadius: 8) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 0) {
                    HStack(alignment: .center, spacing: 6) {
                        Text("第 \(index + 1) 注")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(AppColor.purplePrimary)
                        if result.mode == .HEART_FUSION, let badge = overlapBadge(redBalls: redBalls) {
                            Text(badge.text)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(badge.color)
                        }
                    }

                    Spacer(minLength: 0)

                    HStack(alignment: .center, spacing: 6) {
                        // 设为心水
                        HStack(alignment: .center, spacing: 2) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 12))
                                .foregroundColor(AppColor.redPrimary)
                            Text("设为心水")
                                .font(.system(size: 11))
                                .foregroundColor(AppColor.redPrimary)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(AppColor.redLight)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { onApplyBetToHeart(index) }

                        // 记录为下期预测
                        HStack(alignment: .center, spacing: 2) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundColor(AppColor.purplePrimary)
                            Text("记录预测")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(AppColor.purplePrimary)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(AppColor.purpleLight)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { onSaveBetToPrediction(index) }
                    }
                }

                // 号码球展示
                if tagStyle, let digit3Play = result.digit3PlayType {
                    Text(digit3Play.formatBalls(reds: redBalls))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(AppColor.purplePrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(AppColor.purpleLight)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(Array(redBalls.enumerated()), id: \.offset) { _, num in
                            LotteryBallView(number: num, style: .red, size: 30, fontSize: 13)
                        }
                        if !blueBalls.isEmpty {
                            Color.clear.frame(width: 4, height: 0)
                            ForEach(Array(blueBalls.enumerated()), id: \.offset) { _, num in
                                LotteryBallView(number: num, style: .blue, size: 30, fontSize: 13)
                            }
                        }
                    }
                }
            }
        }
    }

    /// 号码球展示是否改用标签文本（对应 Android 的 `isTagStyle`）。
    private func isTagStyle(_ play: Digit3PlayType?) -> Bool {
        guard let play = play else { return false }
        if play.usesThreeDigitPool { return false }
        return play != .ONE_D && play != .TWO_D && play != .GUESS_1D && play != .GUESS_2D
    }

    /// 他人号码重合提示（仅心水融合模式下展示）。
    private func overlapBadge(redBalls: [Int]) -> (text: String, color: Color)? {
        if !otherBets.isEmpty {
            let maxOverlap = otherBets.map { oBet in redBalls.filter { oBet.contains($0) }.count }.max() ?? 0
            return (
                "他人单注重合:\(maxOverlap)码",
                (1...4).contains(maxOverlap) ? AppColor.greenPrimary : AppColor.orangePrimary
            )
        }
        if !otherBallSet.isEmpty {
            let overlap = redBalls.filter { otherBallSet.contains($0) }.count
            return (
                "他人重合:\(overlap)码",
                (1...4).contains(overlap) ? AppColor.greenPrimary : AppColor.orangePrimary
            )
        }
        return nil
    }

    // MARK: - 通用小部件

    /// 玩法单选 Chip（对应 Android 的 Box + border + background + clickable）。
    private func playChip(
        title: String,
        isSelected: Bool,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Text(title)
            .font(.system(size: 12, weight: isSelected ? .bold : .medium))
            .foregroundColor(isSelected ? Color.white : AppColor.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isSelected ? accent : Color(hex: 0xF1F5F9))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isSelected ? accent : Color(hex: 0xE2E8F0), lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }

    /// Material3 `FilterChip` 的等价实现（未选中透明底 + 描边，选中 secondaryContainer）。
    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(isSelected ? Color(hex: 0x1D192B) : Color(hex: 0x49454F))
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(minHeight: 32)
            .background(isSelected ? Color(hex: 0xE8DEF8) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(AppColor.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }

    // MARK: - 辅助

    /// 等价于 Kotlin 的 `AiWindowOptions.copy(...)`。
    private func updatedWindowOptions(
        enabled: Bool? = nil,
        periods: Int? = nil,
        strategy: WindowStrategy? = nil
    ) -> AiWindowOptions {
        AiWindowOptions(
            enabled: enabled ?? windowOptions.enabled,
            periods: periods ?? windowOptions.periods,
            strategy: strategy ?? windowOptions.strategy
        )
    }

    /// 等价于 Kotlin 的 `String.isBlank()`。
    private func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Material3 `colorScheme.error` 默认值（主题未覆盖 error 角色）。
    private var materialErrorColor: Color {
        Color(hex: 0xB3261E)
    }
}
