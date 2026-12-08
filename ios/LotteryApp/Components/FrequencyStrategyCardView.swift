import SwiftUI
import LotteryCore

/// 窗口频次与策略选号卡片（对应 Android `FrequencyStrategyCard`）。
struct FrequencyStrategyCardView: View {
    let type: LotteryType
    let records: [LotteryRecord]
    let dataLoading: Bool
    let onSave: (WindowGeneration, Int) -> Void

    @State private var windowText: String
    @State private var strategy: WindowStrategy
    @State private var redCount: Int
    @State private var blueCount: Int

    @State private var stats: WindowFrequencyStats?
    @State private var analysisError: String?
    @State private var request: Pair<Int64, Int>?
    @State private var result: WindowGeneration?
    @State private var generationError: String?
    @State private var generating = false

    init(
        type: LotteryType,
        records: [LotteryRecord],
        dataLoading: Bool,
        onSave: @escaping (WindowGeneration, Int) -> Void
    ) {
        self.type = type
        self.records = records
        self.dataLoading = dataLoading
        self.onSave = onSave
        _windowText = State(initialValue: "50")
        _strategy = State(initialValue: .BALANCED)
        _redCount = State(initialValue: type.redCount)
        _blueCount = State(initialValue: type.blueCount)
    }

    // MARK: - 派生数据

    private var window: Int? {
        guard let value = Int(windowText), (1...1000).contains(value) else { return nil }
        return value
    }

    private var combinations: Int64 {
        (try? WindowStrategyEngine.combinationCount(type: type, reds: redCount, blues: blueCount)) ?? 0
    }

    private struct AnalyzeKey: Equatable {
        let type: LotteryType
        let records: [LotteryRecord]
        let window: Int?
        let dataLoading: Bool
    }

    private struct GenerationKey: Equatable {
        let stats: WindowFrequencyStats?
        let strategy: WindowStrategy
        let redCount: Int
        let blueCount: Int
        let request: Pair<Int64, Int>?
    }

    private var analyzeKey: AnalyzeKey {
        AnalyzeKey(type: type, records: records, window: window, dataLoading: dataLoading)
    }

    private var generateKey: GenerationKey {
        GenerationKey(
            stats: stats,
            strategy: strategy,
            redCount: redCount,
            blueCount: blueCount,
            request: request
        )
    }

    private var resetKey: GenerationKey {
        GenerationKey(
            stats: stats,
            strategy: strategy,
            redCount: redCount,
            blueCount: blueCount,
            request: nil
        )
    }

    private var windowTextBinding: Binding<String> {
        Binding(
            get: { windowText },
            set: { newValue in
                if newValue.count <= 4 && newValue.allSatisfy({ $0.isASCII && $0.isNumber }) {
                    windowText = newValue
                }
            }
        )
    }

    private var strategyDescription: String {
        switch strategy {
        case .BALANCED: return "高低频各取约一半；同频按号码排序分组。"
        case .HOT: return "按频次加权抽样，所有合法号码均保留被选机会。"
        case .COLD: return "按低频权重抽样，包含窗口内未出现号码。"
        case .SEGMENT: return "全号码范围分成三区，尽量平均分配选号数量。"
        case .CONSECUTIVE: return "红/前区至少包含一对连号，其余随机；蓝/后区随机。"
        }
    }

    private var countPresets: [(title: String, red: Int, blue: Int)] {
        [
            ("单注", type.redCount, type.blueCount),
            ("7+2", 7, 2),
            ("6+2", 6, 2)
        ]
    }

    // MARK: - Body

    @ViewBuilder var body: some View {
        if type.supportsWindowStrategy {
            cardBody
                .onChange(of: analyzeKey) { _ in
                    stats = nil
                    analysisError = nil
                }
                .task(id: analyzeKey) { await runAnalyze() }
                .task(id: generateKey) { await runGenerate() }
                .onChange(of: resetKey) { _ in resetGeneration() }
        }
    }

    private var cardBody: some View {
        AppCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("窗口频次与策略选号")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)

                Text("按窗口出现次数统计，与遗漏冷热分别计算。历史频次不代表下期中奖概率。")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textPrimary)

                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(Array([30, 50, 100].enumerated()), id: \.offset) { item in
                        filterChip(title: "\(item.element)期", selected: windowText == "\(item.element)") {
                            windowText = "\(item.element)"
                        }
                    }
                }

                windowField

                statsSection

                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(WindowStrategy.allCases, id: \.rawValue) { item in
                        filterChip(title: item.title, selected: strategy == item) {
                            strategy = item
                        }
                    }
                }

                Text(strategyDescription)
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textPrimary)

                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(Array(countPresets.enumerated()), id: \.offset) { item in
                        presetChip(item.element)
                    }
                }

                countSelector(title: "红/前区", value: redCount, min: type.redCount, max: 16) { redCount = $0 }
                countSelector(title: "蓝/后区", value: blueCount, min: type.blueCount, max: 6) { blueCount = $0 }

                Text("每组 \(redCount)+\(blueCount) · \(combinations) 注组合" + (combinations > 1 ? "（复式池）" : "（单注）"))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)

                if combinations > 1 {
                    Text("仅计算组合注数；保存后展示命中，尚不提供复式奖级明细。不同组可能包含相同的单注组合。")
                        .font(.system(size: 11))
                        .foregroundColor(AppColor.textPrimary)
                }

                HStack(spacing: 8) {
                    ForEach(Array([1, 5].enumerated()), id: \.offset) { item in
                        filledButton(
                            title: "生成 \(item.element) 组",
                            enabled: stats != nil && !generating && !dataLoading
                        ) {
                            request = Pair(Int64.random(in: Int64.min...Int64.max), item.element)
                        }
                    }
                }

                if generating {
                    Text("正在生成…")
                        .font(.system(size: 12))
                        .foregroundColor(AppColor.textPrimary)
                }

                if let generationError {
                    Text(generationError)
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: 0xB3261E))
                }

                resultSection
            }
        }
    }

    // MARK: - 统计区

    @ViewBuilder private var statsSection: some View {
        if let source = stats {
            Text("实取 \(source.sampleCount) / 请求 \(source.requestedPeriods) 期 · \(source.firstIssue)—\(source.lastIssue)")
                .font(.system(size: 12))
                .foregroundColor(AppColor.textPrimary)

            if source.excludedCount > 0 {
                Text("输入中排除无效或重复记录 \(source.excludedCount) 条")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textPrimary)
            }

            Text("频次排名（括号为出现期数；同频按号码排序）")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textPrimary)

            Text("红/前区高频：\(ranking(source: source, blue: false, cold: false))\n红/前区低频：\(ranking(source: source, blue: false, cold: true))")
                .font(.system(size: 12))
                .foregroundColor(AppColor.textPrimary)

            Text("蓝/后区高频：\(ranking(source: source, blue: true, cold: false))\n蓝/后区低频：\(ranking(source: source, blue: true, cold: true))")
                .font(.system(size: 12))
                .foregroundColor(AppColor.textPrimary)

            Text("红/前区和值：均值 \(NumberFormat.fixed(source.sumMean, fractionDigits: 1)) · 中位数 \(NumberFormat.fixed(source.sumMedian, fractionDigits: 1)) · 样本标准差 \(NumberFormat.fixed(source.sumStdDev, fractionDigits: 1))")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textPrimary)

            Text("和值分布：" + joinHistogram(source.sumHistogram, { key, value in "\(key)~\(key + 19):\(value)期" }))
                .font(.system(size: 11))
                .foregroundColor(AppColor.textPrimary)

            Text("奇偶分布：" + joinHistogram(source.oddHistogram, { key, value in "\(key):\(type.redCount - key)=\(value)期" }))
                .font(.system(size: 11))
                .foregroundColor(AppColor.textPrimary)

            Text("连号相邻对数：" + joinHistogram(source.consecutiveHistogram, { key, value in "\(key)对=\(value)期" }))
                .font(.system(size: 11))
                .foregroundColor(AppColor.textPrimary)
        } else {
            Text(analysisError ?? (window == nil ? "请输入有效窗口" : "正在加载统计…"))
                .font(.system(size: 12))
                .foregroundColor(AppColor.textPrimary)
        }
    }

    // MARK: - 生成结果区

    @ViewBuilder private var resultSection: some View {
        if let output = result {
            Text("\(output.strategy.title) · \(output.bets.count) 组 · 每组 \((try? output.combinationsPerGroup) ?? 0) 注组合")
                .font(.system(size: 12))
                .foregroundColor(AppColor.textPrimary)

            ForEach(Array(output.bets.enumerated()), id: \.offset) { item in
                Text("第 \(item.offset + 1) 组")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)

                FlowLayout(spacing: 5, lineSpacing: 5) {
                    ForEach(Array(item.element.redBalls.enumerated()), id: \.offset) { ball in
                        LotteryBallView(number: ball.element, style: .red, size: 30, fontSize: 12)
                    }
                    ForEach(Array(item.element.blueBalls.enumerated()), id: \.offset) { ball in
                        LotteryBallView(number: ball.element, style: .blue, size: 30, fontSize: 12)
                    }
                }

                outlinedButton(title: "核对并记录第 \(item.offset + 1) 组") {
                    onSave(output, item.offset)
                }
            }

            if output.bets.count > 1 {
                outlinedButton(title: "核对并记录全部 \(output.bets.count) 组") {
                    for index in output.bets.indices {
                        onSave(output, index)
                    }
                }
            }
        }
    }

    // MARK: - 自定义窗口输入框（对应 `OutlinedTextField`）

    private var windowField: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("自定义窗口（1~1000期）")
                .font(.system(size: 12))
                .foregroundColor(window == nil ? Color(hex: 0xB3261E) : Color(hex: 0x49454F))
                .padding(.horizontal, 16)
                .padding(.top, 6)
            TextField("", text: windowTextBinding)
                .font(.system(size: 16))
                .foregroundColor(AppColor.textPrimary)
                .keyboardType(.numberPad)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(window == nil ? Color(hex: 0xB3261E) : AppColor.border, lineWidth: 1)
        )
    }

    // MARK: - 数量加减（对应 `CountSelector`）

    private func countSelector(
        title: String,
        value: Int,
        min: Int,
        max: Int,
        onChange: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 8) {
            outlinedButton(title: "−", enabled: value > min) { onChange(value - 1) }
            Text("\(title) \(value) 码")
                .font(.system(size: 12))
                .foregroundColor(AppColor.textPrimary)
                .padding(.top, 12)
            outlinedButton(title: "＋", enabled: value < max) { onChange(value + 1) }
        }
    }

    // MARK: - 通用控件

    private func presetChip(_ preset: (title: String, red: Int, blue: Int)) -> some View {
        filterChip(
            title: preset.title,
            selected: redCount == preset.red && blueCount == preset.blue
        ) {
            redCount = preset.red
            blueCount = preset.blue
        }
    }

    private func filterChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(selected ? Color(hex: 0x1D192B) : Color(hex: 0x49454F))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(selected ? Color(hex: 0xE8DEF8) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? Color.clear : AppColor.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }

    private func filledButton(
        title: String,
        enabled: Bool = true,
        color: Color = AppColor.redPrimary,
        action: @escaping () -> Void
    ) -> some View {
        Text(title)
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(enabled ? Color.white : AppColor.textPrimary.opacity(0.38))
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .frame(minHeight: 40)
            .background(enabled ? color : AppColor.textPrimary.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { if enabled { action() } }
    }

    private func outlinedButton(
        title: String,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Text(title)
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(enabled ? AppColor.redPrimary : AppColor.textPrimary.opacity(0.38))
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .frame(minHeight: 40)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(enabled ? AppColor.border : AppColor.textPrimary.opacity(0.12), lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture { if enabled { action() } }
    }

    // MARK: - 文本工具

    private func ranking(source: WindowFrequencyStats, blue: Bool, cold: Bool) -> String {
        let counts = blue ? source.blueFrequency : source.redFrequency
        return source.ranked(blue: blue, cold: cold)
            .prefix(blue ? 5 : 8)
            .map { "\($0)(\(counts[$0] ?? 0))" }
            .joined(separator: " ")
    }

    private func joinHistogram(_ map: OrderedMap<Int, Int>, _ transform: (Int, Int) -> String) -> String {
        map.pairs.map { transform($0.key, $0.value) }.joined(separator: " / ")
    }

    private func errorText(_ error: Error, fallback: String) -> String {
        let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        return message.isEmpty ? fallback : message
    }

    // MARK: - 副作用

    private func resetGeneration() {
        request = nil
        result = nil
        generationError = nil
        generating = false
    }

    @MainActor private func runAnalyze() async {
        guard let window, !dataLoading else { return }
        do {
            stats = try WindowStrategyEngine.analyze(
                type: type,
                records: records,
                periods: window,
                checkCancelled: { try Task.checkCancellation() }
            )
        } catch is CancellationError {
            return
        } catch {
            analysisError = errorText(error, fallback: "统计失败")
        }
    }

    @MainActor private func runGenerate() async {
        guard let source = stats, let action = request else { return }
        generating = true
        result = nil
        generationError = nil
        defer { generating = false }
        do {
            result = try WindowStrategyEngine.generate(
                stats: source,
                strategy: strategy,
                redCount: redCount,
                blueCount: blueCount,
                count: action.second,
                seed: action.first,
                checkCancelled: { try Task.checkCancellation() }
            )
        } catch is CancellationError {
            return
        } catch {
            generationError = errorText(error, fallback: "生成失败")
        }
    }
}
