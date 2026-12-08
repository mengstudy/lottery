import Foundation
import LotteryCore
import LotteryDB

extension LotteryViewModel {

    // MARK: - 收集批次归档

    public func saveCollectedBatch(_ targetIssue: String, origin: ArchiveOrigin, source: String) {
        let state = uiState
        if let error = CollectionInputPolicy.error(state.collectedBallsText, state.frequencyResult) {
            feedback(error)
            return
        }
        if state.isParsingCollectedText {
            feedback("号码正在解析，请稍后归档")
            return
        }
        let trimmedTarget = targetIssue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let snapshot = collectionSnapshot(state, trimmedTarget), !snapshot.groups.isEmpty else {
            feedback("请先输入并解析收集号码")
            return
        }
        do {
            try PredictionRules.validateTarget(trimmedTarget)
        } catch {
            feedback(Self.message(error, fallback: "期号无效"))
            return
        }
        let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let labeled = CollectionSnapshot(
            lotteryType: snapshot.lotteryType,
            targetIssue: snapshot.targetIssue,
            rawText: snapshot.rawText,
            groups: snapshot.groups,
            sourceLabel: trimmedSource.isBlankText ? "手工收集" : trimmedSource,
            origin: origin,
            parserVersion: snapshot.parserVersion,
            declaredKind: snapshot.declaredKind,
            kl8PlayType: snapshot.kl8PlayType
        )
        Task { await self.performSaveCollectedBatch(labeled, state.currentType) }
    }

    private func performSaveCollectedBatch(_ snapshot: CollectionSnapshot, _ type: LotteryType) async {
        do {
            _ = try archiveStore.saveCollection(snapshot, at: now())
            if uiState.currentType == type {
                feedback("收集批次已归档（相同内容自动去重）")
                refreshMemoryArchive()
            }
        } catch is CancellationError {
            // 任务被取消
        } catch {
            if uiState.currentType == type {
                feedback("归档失败，请检查期号、文本长度及存储")
            }
        }
    }

    // MARK: - 记忆归档总览

    public func refreshMemoryArchive() {
        let type = uiState.currentType
        archiveRefreshGeneration += 1
        let generation = archiveRefreshGeneration
        let periods = uiState.aiMemoryOptions.historyPeriods
        archiveRefreshJob?.cancel()
        archiveRefreshJob = Task { await self.performRefreshMemoryArchive(type, periods, generation) }
    }

    private func performRefreshMemoryArchive(_ type: LotteryType, _ periods: Int, _ generation: Int) async {
        mutate { $0.isSettlingArchive = true }
        do {
            let settlement = try archiveStore.settle(type) { try Task.checkCancellation() }
            let overview = try archiveStore.overview(type)
            let performance = try archiveStore.performance(type, periods: periods, cutoffIssue: nil)
            if generation == archiveRefreshGeneration && uiState.currentType == type {
                mutate { state in
                    state.memoryArchive = overview
                    state.performanceReport = performance
                    state.settlementResult = settlement
                    state.memoryArchiveError = nil
                }
                let currentIssue = uiState.currentIssue
                if !currentIssue.isBlankText {
                    loadDashboardReview(type, currentIssue)
                }
            }
        } catch is CancellationError {
            // 被新一轮刷新接管
        } catch {
            if generation == archiveRefreshGeneration && uiState.currentType == type {
                mutate { state in
                    state.memoryArchive = MemoryArchiveOverview()
                    state.performanceReport = PerformanceReport()
                    state.memoryArchiveError = "归档结算或读取失败，请检查存储后刷新"
                }
            }
        }
        if generation == archiveRefreshGeneration && uiState.currentType == type {
            mutate { $0.isSettlingArchive = false }
        }
    }

    public func showMemoryArchiveRun(_ id: String?) {
        archiveDetailGeneration += 1
        let generation = archiveDetailGeneration
        archiveDetailJob?.cancel()
        mutate { state in
            state.memoryArchiveDetail = nil
            state.memoryCollectionDetail = nil
        }
        guard let id else { return }
        let type = uiState.currentType
        archiveDetailJob = Task { await self.performShowArchiveRun(id, type, generation) }
    }

    private func performShowArchiveRun(_ id: String, _ type: LotteryType, _ generation: Int) async {
        do {
            let detail = try archiveStore.detail(id)
            if generation == archiveDetailGeneration && uiState.currentType == type {
                mutate { $0.memoryArchiveDetail = detail }
            }
        } catch is CancellationError {
            // 任务被取消
        } catch {
            feedback("归档详情读取失败")
        }
    }

    public func showMemoryCollection(_ id: String) {
        showMemoryArchiveRun(nil)
        let generation = archiveDetailGeneration
        let type = uiState.currentType
        archiveDetailJob = Task { await self.performShowCollection(id, type, generation) }
    }

    private func performShowCollection(_ id: String, _ type: LotteryType, _ generation: Int) async {
        do {
            let detail = try archiveStore.collection(id)
            if generation == archiveDetailGeneration && uiState.currentType == type {
                mutate { $0.memoryCollectionDetail = detail }
            }
        } catch is CancellationError {
            // 任务被取消
        } catch {
            feedback("收集批次读取失败")
        }
    }

    /// 用户手工编辑过待保存方案：记录编辑时刻，归档时据此标记"已编辑"。
    public func markPendingPredictionEdited() {
        if !uiState.isSavingPrediction {
            mutate { $0.pendingEditedAtEpoch = now() }
        }
    }

    // MARK: - 逐期开奖复盘

    public func openIssueReview(_ initialIssue: String? = nil) {
        let type = uiState.currentType
        reviewGeneration += 1
        let generation = reviewGeneration
        reviewJob?.cancel()
        viewState.set(true, for: "reviewOpen")
        if let initialIssue { viewState.set(initialIssue, for: "reviewIssue") }
        mutate { state in
            state.showIssueReviewDialog = true
            state.isReviewLoading = true
            state.issueReviewError = nil
        }
        reviewJob = Task { await self.performOpenIssueReview(type, initialIssue, generation) }
    }

    private func performOpenIssueReview(_ type: LotteryType, _ initialIssue: String?, _ generation: Int) async {
        do {
            // 确保最新开奖已同步结算
            _ = try archiveStore.settle(type) { try Task.checkCancellation() }
            let options = try archiveStore.reviewOptions(type, limit: 50)
            let chosen: String?
            if let initialIssue, options.contains(where: { $0.issue == initialIssue }) {
                chosen = initialIssue
            } else if let withDraw = options.first(where: { $0.hasDraw }) {
                chosen = withDraw.issue
            } else {
                chosen = options.first?.issue
            }
            var detail: IssueReviewDetail? = nil
            if let chosen {
                detail = try archiveStore.issueReview(type, chosen)
            }
            if generation == reviewGeneration && uiState.currentType == type {
                viewState.set(chosen, for: "reviewIssue")
                mutate { state in
                    state.reviewOptions = options
                    state.selectedReviewIssue = chosen
                    state.issueReviewDetail = detail
                    state.isReviewLoading = false
                    state.issueReviewError = nil
                }
            }
        } catch is CancellationError {
            // 被新一轮复盘请求接管
        } catch {
            if generation == reviewGeneration && uiState.currentType == type {
                mutate { state in
                    state.isReviewLoading = false
                    state.issueReviewError = "复盘数据加载失败，请检查存储后重试"
                }
            }
        }
    }

    public func selectReviewIssue(_ issue: String) {
        let type = uiState.currentType
        reviewGeneration += 1
        let generation = reviewGeneration
        reviewJob?.cancel()
        viewState.set(issue, for: "reviewIssue")
        mutate { state in
            state.selectedReviewIssue = issue
            state.isReviewLoading = true
            state.issueReviewError = nil
        }
        reviewJob = Task { await self.performSelectReviewIssue(type, issue, generation) }
    }

    private func performSelectReviewIssue(_ type: LotteryType, _ issue: String, _ generation: Int) async {
        do {
            _ = try archiveStore.settle(type) { try Task.checkCancellation() }
            let detail = try archiveStore.issueReview(type, issue)
            if generation == reviewGeneration && uiState.currentType == type {
                mutate { state in
                    state.issueReviewDetail = detail
                    state.isReviewLoading = false
                    state.issueReviewError = nil
                }
            }
        } catch is CancellationError {
            // 被新一轮复盘请求接管
        } catch {
            if generation == reviewGeneration && uiState.currentType == type {
                mutate { state in
                    state.isReviewLoading = false
                    state.issueReviewError = "第 \(issue) 期复盘详情读取失败"
                }
            }
        }
    }

    public func closeIssueReview() {
        reviewGeneration += 1
        reviewJob?.cancel()
        viewState.set(false, for: "reviewOpen")
        mutate { state in
            state.showIssueReviewDialog = false
            state.isReviewLoading = false
            state.issueReviewError = nil
        }
    }

    /// 看板复盘摘要：加载失败不影响主看板展示。
    func loadDashboardReview(_ type: LotteryType, _ issue: String) {
        if issue.isBlankText { return }
        dashboardReviewGeneration += 1
        let generation = dashboardReviewGeneration
        dashboardReviewJob?.cancel()
        dashboardReviewJob = Task { await self.performLoadDashboardReview(type, issue, generation) }
    }

    private func performLoadDashboardReview(_ type: LotteryType, _ issue: String, _ generation: Int) async {
        do {
            let detail = try archiveStore.issueReview(type, issue)
            if generation == dashboardReviewGeneration
                && uiState.currentType == type
                && uiState.currentIssue == issue {
                mutate { $0.dashboardIssueReview = detail }
            }
        } catch is CancellationError {
            // 被新一轮请求接管
        } catch {
            // 看板复盘摘要加载失败不影响主看板展示
        }
    }

    // MARK: - 复式缩水与旋转矩阵

    public func toggleShrinkBall(_ ball: Int) {
        var current = uiState.shrinkSelectedBalls
        if current.contains(ball) {
            current.remove(ball)
        } else {
            current.insert(ball)
        }
        viewState.set(Array(current), for: "shrink")
        mutate { $0.shrinkSelectedBalls = current }
    }

    public func setShrinkBalls(_ balls: Set<Int>) {
        viewState.set(Array(balls), for: "shrink")
        mutate { $0.shrinkSelectedBalls = balls }
    }

    public func clearShrinkBalls() {
        viewState.set([Int](), for: "shrink")
        mutate { state in
            state.shrinkSelectedBalls = []
            state.shrinkResult = nil
        }
    }

    public func importHeartToShrink() {
        setShrinkBalls(uiState.myHeartBalls)
    }

    public func updateShrinkConfig(_ config: ShrinkFilterConfig) {
        mutate { $0.shrinkConfig = config }
    }

    public func runShrinkCalculation() {
        let selected = Array(uiState.shrinkSelectedBalls)
        let type = uiState.currentType
        let config = uiState.shrinkConfig
        let minCount: Int
        if type == .KL8 {
            minCount = config.kl8PlayType.pickCount
        } else if type.isDigit3Type && config.digit3PlayType == .GROUP_3 {
            minCount = 2
        } else {
            minCount = type.redCount
        }
        let titleText: String
        if type == .KL8 {
            titleText = "快乐8[\(config.kl8PlayType.title)]"
        } else if type.isDigit3Type {
            titleText = "\(type.title)[\(config.digit3PlayType.title)]"
        } else {
            titleText = type.title
        }
        let maxCount: Int
        if type == .KL8 {
            maxCount = 14
        } else if type.isDigitType {
            maxCount = 10
        } else {
            maxCount = 16
        }
        if selected.count < minCount {
            mutate {
                $0.errorMessage = "选号池号码不足：" + titleText + "至少需要选择 " + String(minCount) + " 个红球"
            }
            return
        }
        if selected.count > maxCount {
            mutate {
                $0.errorMessage = "选号池超出上限：" + titleText + "最多支持选择 " + String(maxCount) + " 个红球，以防内存溢出"
            }
            return
        }

        shrinkGeneration += 1
        let generation = shrinkGeneration
        shrinkJob?.cancel()
        shrinkJob = Task { await self.performShrink(type, selected, config, generation) }
    }

    private func performShrink(
        _ type: LotteryType,
        _ selected: [Int],
        _ config: ShrinkFilterConfig,
        _ generation: Int
    ) async {
        mutate { state in
            state.isShrinking = true
            state.errorMessage = nil
        }
        do {
            let result = try await repository.executeShrink(type, selected, config)
            // 核心修复：校验当前任务版本与彩种，旧任务结果直接废弃
            if generation != shrinkGeneration || uiState.currentType != type { return }
            mutate { $0.shrinkResult = result }
        } catch is CancellationError {
            // 被新一轮计算接管
        } catch {
            if generation == shrinkGeneration && uiState.currentType == type {
                mutate { $0.errorMessage = "缩水计算失败: \(Self.message(error))" }
            }
        }
        // 严格校验代数：旧任务退出绝不冲掉新任务的 isShrinking
        if generation == shrinkGeneration {
            mutate { $0.isShrinking = false }
        }
    }

    public func saveShrinkBetToPrediction(_ reds: [Int]) {
        let type = uiState.currentType
        let blueList = Self.randomBlues(type)
        let playSuffix: String
        if type == .KL8 {
            playSuffix = "[\(uiState.shrinkConfig.kl8PlayType.title)]"
        } else if type.isDigit3Type {
            playSuffix = "[\(uiState.shrinkConfig.digit3PlayType.title)]"
        } else {
            playSuffix = ""
        }
        let strategy = "复式缩水\(playSuffix)[\(uiState.shrinkConfig.wheelMode.title)]"
        savePredictionRecord(
            redBalls: reds,
            blueBalls: blueList,
            strategy: strategy,
            kind: .SINGLE,
            playType: type == .KL8 ? uiState.shrinkConfig.kl8PlayType : nil,
            blueSource: blueList.isEmpty ? .NONE : .GENERATED_CONFIRMED,
            digit3PlayType: type.isDigit3Type ? uiState.shrinkConfig.digit3PlayType : nil
        )
    }

    // MARK: - 全景网格走势图

    public func loadTrendMatrixData() {
        let type = uiState.currentType
        let limit = uiState.trendMatrixLimit
        let desc = uiState.trendDescOrder
        trendGeneration += 1
        let generation = trendGeneration
        trendJob?.cancel()
        trendJob = Task { await self.performLoadTrend(type, limit, desc, generation) }
    }

    private func performLoadTrend(_ type: LotteryType, _ limit: Int, _ desc: Bool, _ generation: Int) async {
        mutate { $0.isTrendLoading = true }
        do {
            let data = try await repository.getTrendMatrixData(type, limit: limit, descOrder: desc)
            if generation == trendGeneration && uiState.currentType == type {
                mutate { $0.trendMatrixData = data }
            }
        } catch is CancellationError {
            // 被新一轮加载接管
        } catch {
            if generation == trendGeneration && uiState.currentType == type {
                mutate { $0.errorMessage = "走势加载失败：\(Self.message(error))" }
            }
        }
        if generation == trendGeneration {
            mutate { $0.isTrendLoading = false }
        }
    }

    public func setTrendLimit(_ limit: Int) {
        if uiState.trendMatrixLimit == limit { return }
        mutate { $0.trendMatrixLimit = limit }
        loadTrendMatrixData()
    }

    public func toggleTrendOrder() {
        let newDesc = !uiState.trendDescOrder
        mutate { $0.trendDescOrder = newDesc }
        loadTrendMatrixData()
    }

    // MARK: - 数据备份与迁移

    /// 导出归档备份（不含 API Key）。`writer` 负责把 JSON 落盘，App 层传入文件写入实现。
    public func exportArchiveBackup(writer: @escaping @Sendable (String) throws -> Void) {
        if uiState.isBackupBusy { return }
        mutate { state in
            state.isBackupBusy = true
            state.backupError = nil
            state.backupMessage = nil
        }
        Task { await self.performExportBackup(writer) }
    }

    private func performExportBackup(_ writer: @escaping @Sendable (String) throws -> Void) async {
        do {
            let json = try archiveStore.exportBackupJson(nowEpoch: now())
            try writer(json)
            let summary = try archiveStore.inspectBackup(json)
            mutate { state in
                state.isBackupBusy = false
                state.backupMessage = "导出成功（不含 API Key）：共 \(summary.predictionCount) 条预测、\(summary.collectionBatchCount) 批收集、\(summary.aiRunCount) 次推演"
            }
        } catch is CancellationError {
            // 任务被取消
        } catch {
            mutate { state in
                state.isBackupBusy = false
                state.backupError = "备份导出失败：\(Self.message(error, fallback: "存储异常"))"
            }
        }
    }

    /// 读取并校验备份文件；`reader` 负责读取文本，App 层传入文件读取实现。
    public func prepareBackupRestore(reader: @escaping @Sendable () throws -> String) {
        if uiState.isBackupBusy { return }
        mutate { state in
            state.isBackupBusy = true
            state.backupError = nil
            state.backupMessage = nil
        }
        Task { await self.performPrepareRestore(reader) }
    }

    private func performPrepareRestore(_ reader: @escaping @Sendable () throws -> String) async {
        do {
            let rawJson = try reader()
            let summary = try archiveStore.inspectBackup(rawJson)
            mutate { state in
                state.isBackupBusy = false
                state.pendingBackupSummary = summary
                state.pendingBackupRawJson = rawJson
            }
        } catch is CancellationError {
            // 任务被取消
        } catch {
            mutate { state in
                state.isBackupBusy = false
                state.backupError = "备份文件校验失败：\(Self.message(error, fallback: "格式无效"))"
            }
        }
    }

    public func confirmBackupRestore() {
        guard let rawJson = uiState.pendingBackupRawJson else { return }
        if uiState.isBackupBusy { return }
        mutate { state in
            state.isBackupBusy = true
            state.backupError = nil
        }
        Task { await self.performConfirmRestore(rawJson) }
    }

    private func performConfirmRestore(_ rawJson: String) async {
        do {
            let result = try archiveStore.restoreBackupJson(rawJson)
            mutate { state in
                state.isBackupBusy = false
                state.pendingBackupSummary = nil
                state.pendingBackupRawJson = nil
                state.backupMessage = "恢复完成：已还原 \(result.predictionCount) 条预测、\(result.collectionBatchCount) 批收集、\(result.aiRunCount) 次推演（API Key 需在设置中单独配置）"
            }
            // 刷新全部业务数据并按当前开奖重结算
            loadPredictions(0)
            refreshMemoryArchive()
        } catch is CancellationError {
            // 任务被取消
        } catch {
            mutate { state in
                state.isBackupBusy = false
                state.backupError = "恢复失败（已自动回滚原数据）：\(Self.message(error, fallback: "写入异常"))"
            }
        }
    }

    public func dismissBackupRestore() {
        mutate { state in
            state.pendingBackupSummary = nil
            state.pendingBackupRawJson = nil
            state.backupError = nil
            state.backupMessage = nil
        }
    }
}
