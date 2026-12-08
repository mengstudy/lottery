import Foundation
import LotteryCore
import LotteryDB

/// 状态层入口（对应 Android `LotteryViewModel`）。
///
/// Android 用 `AndroidViewModel + viewModelScope + StateFlow`；iOS 侧用 actor 承载：
/// 状态变更与业务编排全部在 actor 内串行执行，阻塞式数据库调用不会占用主线程。
/// SwiftUI 通过 `observe(_:)` 订阅状态快照，不直接读写业务状态。
public actor LotteryViewModel {

    // MARK: - 依赖

    // 依赖与内部状态在同模块的扩展文件中共享（Swift 的 private 只在单文件内可见）。
    let repository: LotteryRepositoryContract
    let aiSettings: AiSettingsStore
    let archiveStore: MemoryArchiveStore
    let aiService: AiLotteryService
    let recommendationClient: AiRecommendationClient?
    let updateChecker: AppUpdateChecking?
    let viewState: ViewStateStore
    let appVersion: @Sendable () -> Pair<String, Int64>
    let now: @Sendable () -> Int64
    let seedSource: @Sendable () -> Int64

    // MARK: - 状态

    /// 界面状态快照。setter 仅限本模块（状态层扩展）写入，UI 只读。
    public internal(set) var uiState = LotteryUiState()
    var onStateChange: (@Sendable (LotteryUiState) -> Void)?

    struct RestoredInput {
        let hearts: Set<Int>
        let shrink: Set<Int>
        let text: String
        let play: Kl8PlayType
        let digit3Play: Digit3PlayType
    }

    var started = false
    var restoredType: LotteryType = .SSQ
    var restoredInput: RestoredInput?

    var switchJob: Task<Void, Never>?
    var syncJob: Task<Void, Never>?
    var shrinkJob: Task<Void, Never>?
    var aiJob: Task<Void, Never>?
    var aiTestJob: Task<Void, Never>?
    var aiGeneration = 0
    var trendJob: Task<Void, Never>?
    var issueJob: Task<Void, Never>?
    var predictionJob: Task<Void, Never>?
    let configMutex = AsyncMutex()
    var configGeneration = 0
    var switchGeneration = 0
    var feedbackGeneration: Int64 = 0
    var messageGeneration: Int64 = 0
    var syncGeneration = 0
    var trendGeneration = 0
    var shrinkGeneration = 0
    var parseJob: Task<Void, Never>?
    var textParsingGeneration = 0
    var archiveRefreshGeneration = 0
    var archiveRefreshJob: Task<Void, Never>?
    var archiveDetailGeneration = 0
    var archiveDetailJob: Task<Void, Never>?
    var reviewGeneration = 0
    var reviewJob: Task<Void, Never>?
    var dashboardReviewGeneration = 0
    var dashboardReviewJob: Task<Void, Never>?

    // MARK: - 生命周期

    public init(
        repository: LotteryRepositoryContract,
        aiSettings: AiSettingsStore,
        archiveStore: MemoryArchiveStore,
        aiService: AiLotteryService,
        recommendationClient: AiRecommendationClient? = nil,
        updateChecker: AppUpdateChecking? = nil,
        viewState: ViewStateStore = InMemoryViewStateStore(),
        appVersion: @escaping @Sendable () -> Pair<String, Int64> = { Pair("1.0.0", 1) },
        now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) },
        seedSource: @escaping @Sendable () -> Int64 = { Int64.random(in: Int64.min...Int64.max) }
    ) {
        self.repository = repository
        self.aiSettings = aiSettings
        self.archiveStore = archiveStore
        self.aiService = aiService
        self.recommendationClient = recommendationClient
        self.updateChecker = updateChecker
        self.viewState = viewState
        self.appVersion = appVersion
        self.now = now
        self.seedSource = seedSource

        // 同步恢复可持久化的输入态（等价于 Android init 中对 SavedStateHandle 的读取）。
        uiState.aiMemoryOptions = AiMemoryOptions(
            enabled: viewState.bool("memoryEnabled") ?? true,
            twoStage: viewState.bool("twoStage") ?? true,
            adaptive: viewState.bool("adaptive") ?? true,
            historyPeriods: min(max(viewState.int("memoryPeriods") ?? 30, 1), 200),
            candidateCount: min(max(viewState.int("candidateCount") ?? 16, 12), 20)
        )
        uiState.aiWindowOptions = AiWindowOptions(
            enabled: viewState.bool("aiWindowEnabled") ?? true,
            periods: min(max(viewState.int("aiWindowPeriods") ?? 50, 1), 1000),
            strategy: viewState.string("aiWindowStrategy").flatMap { WindowStrategy(rawValue: $0) } ?? .BALANCED
        )
        restoredType = LotteryType(rawValue: viewState.string("type") ?? "") ?? .SSQ
        restoredInput = RestoredInput(
            hearts: Set(viewState.intArray("hearts") ?? []),
            shrink: Set(viewState.intArray("shrink") ?? []),
            text: viewState.string("collected") ?? "",
            play: Kl8PlayType(rawValue: viewState.string("play") ?? "") ?? .XUAN_TEN,
            digit3Play: Digit3PlayType(rawValue: viewState.string("digit3Play") ?? "") ?? .DIRECT
        )
    }

    /// 启动状态层：读取 AI 配置并按恢复的输入切换彩种。
    /// Android 在 `init` 中完成；Swift 的 actor 初始化阶段不能调用隔离方法，因此改为显式启动。
    public func start() {
        if started { return }
        started = true
        Task { await self.loadInitialConfig() }
        switchLotteryType(restoredType, restored: restoredInput)
        if viewState.bool("reviewOpen") == true {
            openIssueReview(viewState.string("reviewIssue"))
        }
    }

    /// 订阅状态快照：注册后立即回放当前状态，之后每次变更回调。
    public func observe(_ handler: @escaping @Sendable (LotteryUiState) -> Void) {
        onStateChange = handler
        handler(uiState)
    }

    /// 统一的状态写入入口：变更后通知订阅者。
    internal func mutate(_ transform: (inout LotteryUiState) -> Void) {
        transform(&uiState)
        onStateChange?(uiState)
    }

    /// 错误文案：优先取业务错误自带文案，避免出现系统本地化串。
    internal static func message(_ error: Error, fallback: String? = nil) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription,
           !description.isEmpty {
            return description
        }
        let text = error.localizedDescription
        if !text.isEmpty { return text }
        return fallback ?? "未知异常"
    }

    internal static func emptyFrequency() -> FrequencyAnalysisResult {
        FrequencyAnalysisResult(
            validGroupsCount: 0,
            frequencyMap: OrderedMap<Int, Int>(),
            sortedByFreq: [],
            parsedBets: [],
            blueFrequencyMap: OrderedMap<Int, Int>(),
            sortedBluesByFreq: [],
            parsedCompleteBets: []
        )
    }

    // MARK: - AI 配置读取

    func loadInitialConfig() async {
        let store = aiSettings
        do {
            let loaded = try await configMutex.withLock {
                (
                    try store.getAiConfig(),
                    try store.getModelRegistry(),
                    try store.getBackupAiConfig()
                )
            }
            if configGeneration == 0 {
                mutate { state in
                    state.aiConfig = loaded.0
                    state.modelRegistry = loaded.1
                    state.backupAiConfig = loaded.2
                }
            }
        } catch {
            if configGeneration == 0 {
                mutate { $0.aiError = "AI配置读取失败，请重新配置：\(Self.message(error))" }
            }
        }
    }

    // MARK: - 彩种切换

    /// 切换彩种
    public func switchLotteryType(_ type: LotteryType) {
        switchLotteryType(type, restored: nil)
    }

    func switchLotteryType(_ type: LotteryType, restored: RestoredInput?) {
        archiveRefreshGeneration += 1
        archiveDetailGeneration += 1
        archiveRefreshJob?.cancel()
        archiveDetailJob?.cancel()
        switchGeneration += 1
        viewState.set(type.rawValue, for: "type")
        viewState.set([Int](), for: "hearts")
        viewState.set([Int](), for: "shrink")
        viewState.set("", for: "collected")
        aiGeneration += 1
        aiTestJob?.cancel()
        syncGeneration += 1
        trendGeneration += 1
        shrinkGeneration += 1
        textParsingGeneration += 1
        parseJob?.cancel()
        switchJob?.cancel()
        syncJob?.cancel()
        shrinkJob?.cancel()
        aiJob?.cancel()
        trendJob?.cancel()
        issueJob?.cancel()
        predictionJob?.cancel()
        reviewJob?.cancel()
        dashboardReviewJob?.cancel()
        if restored == nil {
            viewState.set(false, for: "reviewOpen")
            viewState.set(nil as String?, for: "reviewIssue")
        }
        switchJob = Task { await self.performSwitch(type, restored) }
    }

    func performSwitch(_ type: LotteryType, _ restored: RestoredInput?) async {
        mutate { state in
            state.currentType = type
            if type.isDigit3Type && !Digit3PlayType.availableFor(type).contains(state.digit3PlayType) {
                state.digit3PlayType = .DIRECT
            }
            state.memoryArchive = MemoryArchiveOverview()
            state.memoryArchiveDetail = nil
            state.memoryCollectionDetail = nil
            state.memoryArchiveError = nil
            state.performanceReport = PerformanceReport()
            state.settlementResult = SettlementResult()
            state.isSettlingArchive = false
            state.showIssueReviewDialog = false
            state.isReviewLoading = false
            state.reviewOptions = []
            state.selectedReviewIssue = nil
            state.issueReviewDetail = nil
            state.issueReviewError = nil
            state.dashboardIssueReview = nil
            state.isLoading = true
            state.errorMessage = nil
            state.myHeartBalls = []
            state.heartBallDistributions = []
            state.analysis = nil
            state.recordsDesc = []
            state.currentIssue = ""
            state.nextIssueTarget = ""
            state.predictionFeedback = nil
            state.pendingPredictions = []
            state.pendingEditedAtEpoch = nil
            state.pendingTargetIssue = ""
            state.predictionSaveError = nil
            state.isSavingPrediction = false
            state.predictionRecords = []
            state.predictionTotalCount = 0
            state.predictionCurrentPage = 0
            state.isParsingCollectedText = false
            state.collectedBallsText = ""
            state.frequencyResult = Self.emptyFrequency()
            state.shrinkSelectedBalls = []
            state.shrinkResult = nil
            state.isShrinking = false
            state.aiResult = nil
            state.aiError = nil
            state.isAiLoading = false
            state.isSyncing = false
            state.isSyncingAll = false
            state.syncAllProgress = nil
            state.syncMessage = nil
            state.trendMatrixData = nil
            state.isTrendLoading = false
        }
        if let restored {
            setHeartBalls(Set(restored.hearts.filter { type.redRange.contains($0) }))
            setShrinkBalls(Set(restored.shrink.filter { type.redRange.contains($0) }))
            setKl8PlayType(restored.play)
            setDigit3PlayType(restored.digit3Play)
            updateCollectedBallsText(restored.text)
        }
        do {
            let records = try await repository.getRecordsDesc(type)
            // 彩种异步一致性守卫：若彩种已被再次切换，终止过时赋值
            if uiState.currentType != type { return }
            let firstIssue = records.first?.issue ?? ""
            let analysis: IssueAnalysis?
            if firstIssue.isEmpty {
                analysis = nil
            } else {
                analysis = try await repository.getAnalysisForIssue(type, firstIssue)
            }
            let nextIssue = NextIssuePolicy.suggest(records.first)
            mutate { state in
                state.currentType = type
                state.recordsDesc = records
                state.currentIssue = firstIssue
                state.analysis = analysis
                state.nextIssueTarget = nextIssue
                state.isLoading = false
            }
            if !firstIssue.isEmpty {
                loadDashboardReview(type, firstIssue)
            }
            recalcHeartDistributions()
            loadPredictions()

            // 若初次启动检测到本地记录为空，自动拉取网络最新数据
            if records.isEmpty {
                syncLatestData()
            }
        } catch is CancellationError {
            // 任务被取消：状态已由新一轮切换接管
        } catch {
            if uiState.currentType != type { return }
            mutate { state in
                state.isLoading = false
                state.errorMessage = "加载数据失败: \(Self.message(error))"
            }
        }
    }

    // MARK: - 期号与看板

    /// 选择指定期号查看分析看板
    public func selectIssue(_ issue: String) {
        let type = uiState.currentType
        issueJob?.cancel()
        issueJob = Task { await self.performSelectIssue(type, issue) }
    }

    func performSelectIssue(_ type: LotteryType, _ issue: String) async {
        mutate { state in
            state.isLoading = true
            state.errorMessage = nil
        }
        do {
            let analysis = try await repository.getAnalysisForIssue(type, issue)
            if uiState.currentType != type { return }
            mutate { state in
                state.currentIssue = issue
                state.analysis = analysis
                state.isLoading = false
                state.errorMessage = nil
            }
            recalcHeartDistributions()
            loadDashboardReview(type, issue)
        } catch is CancellationError {
            // 被新一轮选择接管
        } catch {
            if uiState.currentType != type { return }
            mutate { state in
                state.isLoading = false
                state.errorMessage = "分析期号失败: \(Self.message(error))"
            }
        }
    }

    /// 上一期（历史更早的一期）
    public func gotoPrevIssue() {
        let records = uiState.recordsDesc
        let current = uiState.currentIssue
        guard let index = records.firstIndex(where: { $0.issue == current }), index < records.count - 1 else { return }
        selectIssue(records[index + 1].issue)
    }

    /// 下一期（历史更晚/更新的一期）
    public func gotoNextIssue() {
        let records = uiState.recordsDesc
        let current = uiState.currentIssue
        guard let index = records.firstIndex(where: { $0.issue == current }), index > 0 else { return }
        selectIssue(records[index - 1].issue)
    }

    // MARK: - 心水红球

    /// 切换心水红球选择状态
    public func toggleHeartBall(_ num: Int) {
        var current = uiState.myHeartBalls
        if current.contains(num) {
            current.remove(num)
        } else {
            current.insert(num)
        }
        viewState.set(Array(current), for: "hearts")
        mutate { $0.myHeartBalls = current }
        recalcHeartDistributions()
    }

    /// 批量设置心水红球
    public func setHeartBalls(_ balls: Set<Int>) {
        viewState.set(Array(balls), for: "hearts")
        mutate { $0.myHeartBalls = balls }
        recalcHeartDistributions()
    }

    /// 清空心水红球
    public func clearHeartBalls() {
        viewState.set([Int](), for: "hearts")
        mutate { state in
            state.myHeartBalls = []
            state.heartBallDistributions = []
        }
    }

    /// 重新计算心水红球在下一期遗漏层级上的分布
    func recalcHeartDistributions() {
        guard let analysis = uiState.analysis else { return }
        let heartBalls = uiState.myHeartBalls
        if heartBalls.isEmpty {
            mutate { $0.heartBallDistributions = [] }
            return
        }
        var distributions: [HeartBallLevelDistribution] = []
        for level in analysis.nextSimulatedGroups {
            let matched = level.allNumbers.filter { heartBalls.contains($0) }
            if !matched.isEmpty {
                distributions.append(HeartBallLevelDistribution(level: level.level, matchedBalls: matched.sorted()))
            }
        }
        mutate { $0.heartBallDistributions = distributions }
    }

    // MARK: - 他人购买号码

    /// 更新他人购买号码文本并进行频次解析与注数提取 (支持1行1注)
    public func updateCollectedBallsText(_ text: String) {
        if CollectionInputPolicy.error(text) == nil { viewState.set(text, for: "collected") }
        let currentType = uiState.currentType
        textParsingGeneration += 1
        let currentGen = textParsingGeneration
        parseJob?.cancel()

        if CollectionInputPolicy.error(text) != nil {
            // 保留可编辑草稿，但不复用旧输入的解析结果。
            mutate { state in
                state.collectedBallsText = text
                state.isParsingCollectedText = false
                state.frequencyResult = FrequencyAnalysisResult(
                    validGroupsCount: 0,
                    frequencyMap: OrderedMap<Int, Int>(),
                    sortedByFreq: []
                )
            }
            return
        }

        if text.isBlankText {
            mutate { state in
                state.collectedBallsText = ""
                state.isParsingCollectedText = false
                state.frequencyResult = Self.emptyFrequency()
            }
            return
        }

        // 即时回显文本与加载指示器
        mutate { state in
            state.collectedBallsText = text
            state.isParsingCollectedText = true
        }

        parseJob = Task { await self.performParse(text, currentType, currentGen) }
    }

    func performParse(_ text: String, _ type: LotteryType, _ generation: Int) async {
        do {
            try await Task.sleep(nanoseconds: 200_000_000) // 200ms 防抖
        } catch {
            return
        }
        let parsed: FrequencyAnalysisResult
        do {
            parsed = try CollectedNumbersParser.parse(text: text, type: type) { try Task.checkCancellation() }
        } catch {
            return
        }
        // 核心修复：校验代数与彩种后再写回，杜绝竞态覆盖清空
        if generation == textParsingGeneration && uiState.currentType == type {
            mutate { state in
                state.isParsingCollectedText = false
                state.frequencyResult = parsed
            }
        }
    }

    /// 清空他人购买号码
    public func clearCollectedBalls() {
        viewState.set("", for: "collected")
        textParsingGeneration += 1
        parseJob?.cancel()
        mutate { state in
            state.collectedBallsText = ""
            state.isParsingCollectedText = false
            state.frequencyResult = Self.emptyFrequency()
        }
    }

    // MARK: - 联网同步

    /// 联网同步最新开奖数据（同步完成后自动重算预测比对）
    public func syncLatestData() {
        launchSync(fullHistory: false)
    }

    /// 联网全量同步所有历史数据
    public func syncAllHistoryData() {
        launchSync(fullHistory: true)
    }

    func launchSync(fullHistory: Bool) {
        let type = uiState.currentType
        syncGeneration += 1
        let generation = syncGeneration
        syncJob?.cancel()
        syncJob = Task { await self.performSync(type, fullHistory, generation) }
    }

    func performSync(_ type: LotteryType, _ fullHistory: Bool, _ generation: Int) async {
        mutate { state in
            state.isSyncing = !fullHistory
            state.isSyncingAll = fullHistory
            state.syncAllProgress = fullHistory ? "正在连接数据源…" : nil
            state.syncMessage = nil
        }
        let report: SyncReport
        do {
            if fullHistory {
                report = try await repository.syncAllHistoryData(type) { page, count in
                    await self.updateSyncProgress(generation, type, page, count)
                }
            } else {
                report = try await repository.syncLatestData(type)
            }
        } catch is CancellationError {
            finishSync(generation)
            return
        } catch {
            if generation == syncGeneration && uiState.currentType == type {
                messageGeneration += 1
                let messageId = messageGeneration
                let message = "同步未完成：\(Self.message(error, fallback: "数据源异常"))"
                mutate { state in
                    state.syncMessage = message
                    state.syncMessageId = messageId
                }
            }
            finishSync(generation)
            return
        }

        do {
            let records = try await repository.getRecordsDesc(type)
            let first = records.first
            let analysis: IssueAnalysis?
            if let first {
                analysis = try await repository.getAnalysisForIssue(type, first.issue)
            } else {
                analysis = nil
            }
            if generation != syncGeneration || uiState.currentType != type {
                finishSync(generation)
                return
            }
            messageGeneration += 1
            let messageId = messageGeneration
            let message = "同步结束，更新 \(report.updatedCount) 条"
                + (report.invalidCount > 0 ? "；\(report.invalidCount) 条异常记录未导入，请查看日志" : "")
            mutate { state in
                state.recordsDesc = records
                state.currentIssue = first?.issue ?? ""
                state.analysis = analysis
                state.nextIssueTarget = NextIssuePolicy.suggest(first)
                state.syncMessage = message
                state.syncMessageId = messageId
            }
            recalcHeartDistributions()
            loadPredictions()
            refreshMemoryArchive()
            if fullHistory { loadTrendMatrixData() }
        } catch is CancellationError {
            // 被新一轮同步接管
        } catch {
            if generation == syncGeneration && uiState.currentType == type {
                messageGeneration += 1
                let messageId = messageGeneration
                let message = "同步失败：\(Self.message(error, fallback: "数据读取异常"))"
                mutate { state in
                    state.syncMessage = message
                    state.syncMessageId = messageId
                }
            }
        }
        finishSync(generation)
    }

    func finishSync(_ generation: Int) {
        if generation == syncGeneration {
            mutate { state in
                state.isSyncing = false
                state.isSyncingAll = false
                state.syncAllProgress = nil
            }
        }
    }

    /// 旧同步任务的进度回调绝不能触碰新彩种或新选择。
    func updateSyncProgress(_ generation: Int, _ type: LotteryType, _ page: Int, _ count: Int) {
        if generation == syncGeneration && uiState.currentType == type {
            mutate { $0.syncAllProgress = "正在拉取第 \(page) 页，已入库 \(count) 条" }
        }
    }

    /// 一键更新所有彩种最新开奖数据（最近 30 期）
    public func syncAllTypesLatestData() {
        syncGeneration += 1
        let generation = syncGeneration
        syncJob?.cancel()
        syncJob = Task { await self.performSyncAllTypes(generation) }
    }

    func performSyncAllTypes(_ generation: Int) async {
        mutate { state in
            state.isSyncing = true
            state.isSyncingAll = false
            state.syncAllProgress = nil
            state.syncMessage = nil
        }
        do {
            var summaryParts: [String] = []
            for targetType in LotteryType.allCases {
                try Task.checkCancellation()
                var report: SyncReport? = nil
                do {
                    report = try await repository.syncLatestData(targetType)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    report = nil
                }
                var settleFailed = false
                if report != nil {
                    do {
                        _ = try archiveStore.settle(targetType) { try Task.checkCancellation() }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        AppLogger.w("LotteryViewModel", "全彩种同步后结算失败: \(targetType.title)", error)
                        settleFailed = true
                    }
                }
                if let report {
                    var notes: [String] = []
                    if report.invalidCount > 0 { notes.append("\(report.invalidCount)条异常") }
                    if settleFailed { notes.append("结算失败") }
                    let suffix = notes.isEmpty ? "" : "(\(notes.joined(separator: ",")))"
                    summaryParts.append("\(targetType.title)+\(report.updatedCount)\(suffix)")
                } else {
                    summaryParts.append("\(targetType.title)失败")
                }
            }

            if generation != syncGeneration { return }
            let activeType = uiState.currentType
            let records = try await repository.getRecordsDesc(activeType)
            let first = records.first
            let analysis: IssueAnalysis?
            if let first {
                analysis = try await repository.getAnalysisForIssue(activeType, first.issue)
            } else {
                analysis = nil
            }
            messageGeneration += 1
            let messageId = messageGeneration
            mutate { state in
                state.recordsDesc = records
                state.currentIssue = first?.issue ?? ""
                state.analysis = analysis
                state.nextIssueTarget = NextIssuePolicy.suggest(first)
                state.syncMessage = "全彩种同步完成：\(summaryParts.joined(separator: "，"))"
                state.syncMessageId = messageId
            }
            recalcHeartDistributions()
            loadPredictions()
            refreshMemoryArchive()
            loadDashboardReview(activeType, first?.issue ?? "")
        } catch is CancellationError {
            // 被新一轮同步或切换接管
        } catch {
            if generation == syncGeneration {
                messageGeneration += 1
                let messageId = messageGeneration
                let message = "全彩种同步失败：\(Self.message(error, fallback: "数据读取异常"))"
                mutate { state in
                    state.syncMessage = message
                    state.syncMessageId = messageId
                }
            }
        }
        finishSync(generation)
    }

    /// 消费同步结果提示（按 id 精确消费，避免误清最新提示）
    public func consumeSyncMessage(_ id: Int64) {
        if uiState.syncMessageId == id {
            mutate { $0.syncMessage = nil }
        }
    }

    // MARK: - 号码走势

    /// 获取指定球号的走势
    public func getNumberTrend(_ number: Int, isBlue: Bool = false) async throws -> [Pair<String, Int>] {
        do {
            return try await repository.getNumberTrend(uiState.currentType, number, isBlue: isBlue, limit: 30)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            mutate { $0.errorMessage = "号码走势加载失败：\(Self.message(error))" }
            return []
        }
    }

    // MARK: - 弹窗与版本

    /// 显示/关闭 AI 配置弹窗
    public func setAiSettingsDialogVisible(_ visible: Bool) {
        mutate { state in
            state.showAiSettingsDialog = visible
            state.aiTestMessage = nil
        }
    }

    /// 显示/关闭 日志查看弹窗
    public func setLogDialogVisible(_ visible: Bool) {
        mutate { $0.showLogDialog = visible }
    }

    /// 显示/关闭 关于与更新弹窗
    public func setAboutDialogVisible(_ visible: Bool) {
        mutate { $0.showAboutDialog = visible }
    }

    /// 读取当前应用版本名称与版本号
    public func appVersionInfo() -> Pair<String, Int64> {
        appVersion()
    }

    /// 检查 GitHub Releases 是否有新版本
    public func checkForUpdates() {
        if uiState.isCheckingUpdate { return }
        let currentVersion = appVersion().first
        mutate { state in
            state.isCheckingUpdate = true
            state.updateCheckResult = nil
        }
        guard let checker = updateChecker else {
            mutate { state in
                state.isCheckingUpdate = false
                state.updateCheckResult = .error(message: "未配置更新检查")
            }
            return
        }
        Task {
            let result: AppUpdateCheckResult
            do {
                result = try await checker.checkForUpdate(currentVersion: currentVersion)
            } catch is CancellationError {
                mutate { $0.isCheckingUpdate = false }
                return
            } catch {
                result = .error(message: "网络请求失败：\(Self.message(error, fallback: "请检查网络连接"))")
            }
            mutate { state in
                state.isCheckingUpdate = false
                state.updateCheckResult = result
            }
        }
    }
}
