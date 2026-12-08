import Foundation
import LotteryCore
import LotteryDB

extension LotteryViewModel {

    // MARK: - AI 配置与多模型列表

    /// 更新 AI 配置
    public func updateAiConfig(_ config: AiConfig) {
        configGeneration += 1
        let generation = configGeneration
        clearAiResult()
        Task { await self.performUpdateAiConfig(config, generation) }
    }

    private func performUpdateAiConfig(_ config: AiConfig, _ generation: Int) async {
        let store = aiSettings
        do {
            let loaded = try await configMutex.withLock {
                try store.saveAiConfig(config)
                return (try store.getModelRegistry(), try store.getBackupAiConfig())
            }
            if generation == configGeneration {
                mutate { state in
                    state.aiConfig = config
                    state.modelRegistry = loaded.0
                    state.backupAiConfig = loaded.1
                    state.aiError = nil
                }
            }
        } catch {
            if generation == configGeneration {
                mutate { state in
                    state.aiError = "配置保存失败：\(Self.message(error))"
                    state.showAiSettingsDialog = true
                }
            }
        }
    }

    public func upsertModelProfile(
        _ profile: AiModelProfile,
        apiKey: String?,
        setAsDefault: Bool = false,
        setAsBackup: Bool = false
    ) {
        configGeneration += 1
        let generation = configGeneration
        clearAiResult()
        Task {
            await self.performUpsertModelProfile(profile, apiKey, setAsDefault, setAsBackup, generation)
        }
    }

    private func performUpsertModelProfile(
        _ profile: AiModelProfile,
        _ apiKey: String?,
        _ setAsDefault: Bool,
        _ setAsBackup: Bool,
        _ generation: Int
    ) async {
        let store = aiSettings
        do {
            let loaded = try await configMutex.withLock {
                let next = try store.upsertModelProfile(
                    profile,
                    apiKey: apiKey,
                    setAsDefault: setAsDefault,
                    setAsBackup: setAsBackup
                )
                return (next, try store.getAiConfig(), try store.getBackupAiConfig())
            }
            if generation == configGeneration {
                mutate { state in
                    state.modelRegistry = loaded.0
                    state.aiConfig = loaded.1
                    state.backupAiConfig = loaded.2
                    state.aiError = nil
                }
            }
        } catch {
            if generation == configGeneration {
                mutate { $0.aiError = "模型保存失败：\(Self.message(error))" }
            }
        }
    }

    public func deleteModelProfile(_ profileId: String) {
        configGeneration += 1
        let generation = configGeneration
        clearAiResult()
        Task { await self.performDeleteModelProfile(profileId, generation) }
    }

    private func performDeleteModelProfile(_ profileId: String, _ generation: Int) async {
        let store = aiSettings
        do {
            let loaded = try await configMutex.withLock {
                let next = try store.deleteModelProfile(profileId)
                return (next, try store.getAiConfig(), try store.getBackupAiConfig())
            }
            if generation == configGeneration {
                mutate { state in
                    state.modelRegistry = loaded.0
                    state.aiConfig = loaded.1
                    state.backupAiConfig = loaded.2
                    state.aiError = nil
                }
            }
        } catch {
            if generation == configGeneration {
                mutate { $0.aiError = "删除模型失败：\(Self.message(error))" }
            }
        }
    }

    public func setDefaultModelProfile(_ profileId: String) {
        configGeneration += 1
        let generation = configGeneration
        clearAiResult()
        Task { await self.performSetDefaultModelProfile(profileId, generation) }
    }

    private func performSetDefaultModelProfile(_ profileId: String, _ generation: Int) async {
        let store = aiSettings
        do {
            let loaded = try await configMutex.withLock {
                let next = try store.setDefaultModelProfile(profileId)
                return (next, try store.getAiConfig(), try store.getBackupAiConfig())
            }
            if generation == configGeneration {
                mutate { state in
                    state.modelRegistry = loaded.0
                    state.aiConfig = loaded.1
                    state.backupAiConfig = loaded.2
                    state.aiError = nil
                }
            }
        } catch {
            if generation == configGeneration {
                mutate { $0.aiError = "设置默认模型失败：\(Self.message(error))" }
            }
        }
    }

    public func setBackupModelProfile(_ profileId: String?) {
        configGeneration += 1
        let generation = configGeneration
        Task { await self.performSetBackupModelProfile(profileId, generation) }
    }

    private func performSetBackupModelProfile(_ profileId: String?, _ generation: Int) async {
        let store = aiSettings
        do {
            let loaded = try await configMutex.withLock {
                let next = try store.setBackupModelProfile(profileId)
                return (next, try store.getBackupAiConfig())
            }
            if generation == configGeneration {
                mutate { state in
                    state.modelRegistry = loaded.0
                    state.backupAiConfig = loaded.1
                    state.aiError = nil
                }
            }
        } catch {
            if generation == configGeneration {
                mutate { $0.aiError = "设置备用模型失败：\(Self.message(error))" }
            }
        }
    }

    public func loadConfigForProfile(_ profileId: String) async throws -> AiConfig? {
        let store = aiSettings
        return try await configMutex.withLock { try store.getConfigForProfile(profileId) }
    }

    public func testModelProfileConnection(_ profileId: String) {
        Task { await self.performTestModelProfile(profileId) }
    }

    private func performTestModelProfile(_ profileId: String) async {
        let config = try? await loadConfigForProfile(profileId)
        guard let config else {
            mutate { $0.aiTestMessage = "❌ 未找到该模型配置" }
            return
        }
        testAiConnection(config)
    }

    public func selectAiProviderPreset(_ provider: AiProvider) {
        configGeneration += 1
        let generation = configGeneration
        clearAiResult()
        Task { await self.performSelectProviderPreset(provider, generation) }
    }

    private func performSelectProviderPreset(_ provider: AiProvider, _ generation: Int) async {
        let store = aiSettings
        do {
            let config = try await configMutex.withLock { try store.selectProviderPreset(provider) }
            if generation == configGeneration {
                mutate { $0.aiConfig = config }
            }
        } catch {
            if generation == configGeneration {
                mutate { $0.aiError = "平台切换失败：\(Self.message(error))" }
            }
        }
    }

    // MARK: - AI 连通性测试

    /// 测试 AI API 连通性
    public func testAiConnection(_ config: AiConfig? = nil) {
        let target = config ?? uiState.aiConfig
        aiGeneration += 1
        let generation = aiGeneration
        aiTestJob?.cancel()
        aiJob?.cancel()
        aiTestJob = Task { await self.performTestConnection(target, generation) }
    }

    private func performTestConnection(_ config: AiConfig, _ generation: Int) async {
        mutate { state in
            state.isAiLoading = true
            state.aiTestMessage = nil
            state.aiError = nil
        }
        do {
            let reply = try await aiService.testConnection(config)
            if generation == aiGeneration {
                mutate { $0.aiTestMessage = "✅ 连接成功：\(reply)" }
            }
        } catch is CancellationError {
            // 被新一轮测试或推演接管
        } catch {
            if generation == aiGeneration {
                mutate { $0.aiTestMessage = "❌ 连接失败：\(Self.message(error))" }
            }
        }
        if generation == aiGeneration {
            mutate { $0.isAiLoading = false }
        }
    }

    // MARK: - 玩法与推演选项

    /// 设置快乐8所选玩法 (选一 至 选十)
    public func setKl8PlayType(_ playType: Kl8PlayType) {
        if playType != uiState.kl8PlayType { clearAiResult() }
        viewState.set(playType.rawValue, for: "play")
        mutate { state in
            state.kl8PlayType = playType
            state.shrinkConfig = state.shrinkConfig.settingKl8PlayType(playType)
        }
    }

    /// 设置福彩3D / 排列3 玩法 (直选 / 组选3 / 组选6)
    public func setDigit3PlayType(_ playType: Digit3PlayType) {
        if playType != uiState.digit3PlayType { clearAiResult() }
        viewState.set(playType.rawValue, for: "digit3Play")
        mutate { state in
            state.digit3PlayType = playType
            state.shrinkConfig = state.shrinkConfig.settingDigit3PlayType(playType)
        }
    }

    public func updateAiWindowOptions(_ options: AiWindowOptions) {
        if !(1...1000).contains(options.periods) { return }
        clearAiResult()
        viewState.set(options.enabled, for: "aiWindowEnabled")
        viewState.set(options.periods, for: "aiWindowPeriods")
        viewState.set(options.strategy.rawValue, for: "aiWindowStrategy")
        mutate { $0.aiWindowOptions = options }
    }

    public func updateAiMemoryOptions(_ options: AiMemoryOptions) {
        if !(1...200).contains(options.historyPeriods) || !(12...20).contains(options.candidateCount) { return }
        clearAiResult()
        viewState.set(options.enabled, for: "memoryEnabled")
        viewState.set(options.twoStage, for: "twoStage")
        viewState.set(options.adaptive, for: "adaptive")
        viewState.set(options.historyPeriods, for: "memoryPeriods")
        viewState.set(options.candidateCount, for: "candidateCount")
        mutate { $0.aiMemoryOptions = options }
        refreshMemoryArchive()
    }

    // MARK: - AI 推演

    /// 发起 AI 选号推演或诊断
    public func runAiAnalysis(_ mode: AiAnalysisMode, betCount: Int = 3) {
        let state = uiState
        if let error = CollectionInputPolicy.error(state.collectedBallsText, state.frequencyResult) {
            mutate { $0.aiError = error }
            return
        }
        if state.isParsingCollectedText {
            mutate { $0.aiError = "他人号码正在解析，请稍后再发起推荐" }
            return
        }
        if state.recordsDesc.isEmpty || state.isLoading {
            mutate { $0.aiError = "尚未加载到当前彩种分析数据" }
            return
        }
        if !(1...20).contains(betCount) {
            mutate { $0.aiError = "推荐注数须为1~20" }
            return
        }
        if state.aiConfig.apiKey.isBlankText {
            mutate { state in
                state.showAiSettingsDialog = true
                state.aiError = "请先配置 AI API Key"
            }
            return
        }
        aiGeneration += 1
        let generation = aiGeneration
        aiTestJob?.cancel()
        aiJob?.cancel()
        aiJob = Task { await self.performAiAnalysis(state, mode, betCount, generation) }
    }

    private func performAiAnalysis(
        _ state: LotteryUiState,
        _ mode: AiAnalysisMode,
        _ betCount: Int,
        _ generation: Int
    ) async {
        mutate { current in
            current.isAiLoading = true
            current.aiError = nil
            current.aiResult = nil
            current.aiFailoverNotice = nil
        }
        do {
            let facts = try AiAnalysisFactsBuilder.prepare(
                type: state.currentType,
                records: state.recordsDesc,
                targetIssue: state.nextIssueTarget,
                options: state.aiWindowOptions,
                checkCancelled: { try Task.checkCancellation() }
            )
            try Task.checkCancellation()
            let baseRequest = AiRecommendationRequest(
                config: state.aiConfig,
                lotteryType: state.currentType,
                analysis: facts.analysis,
                targetNextIssue: state.nextIssueTarget,
                mode: mode,
                userSelection: state.myHeartBalls,
                topOtherBalls: state.frequencyResult.sortedByFreq,
                topOtherBlues: state.frequencyResult.sortedBluesByFreq,
                otherBets: state.frequencyResult.parsedBets,
                otherCompleteBets: state.frequencyResult.parsedCompleteBets,
                betCount: betCount,
                kl8PlayType: state.kl8PlayType,
                digit3PlayType: state.digit3PlayType,
                windowContext: facts.windowContext
            )
            var memory: LearningContext? = nil
            if state.aiMemoryOptions.enabled {
                _ = try archiveStore.settle(state.currentType) { try Task.checkCancellation() }
                memory = try archiveStore.learning(baseRequest, state.aiMemoryOptions)
            }
            let contextual = baseRequest.withMemoryContext(memory)
            var selection: CandidateSelectionContext? = nil
            if state.aiMemoryOptions.twoStage {
                selection = try CandidatePoolEngine.generate(
                    r: contextual,
                    limit: state.aiMemoryOptions.candidateCount,
                    seed: seedSource(),
                    check: { try Task.checkCancellation() }
                )
            }
            let request = contextual.withSelectionContext(selection)
            let archived = ArchivedAiRecommendationClient(
                delegate: recommendationClient ?? aiService,
                archive: archiveStore,
                sessionId: ArchiveProcessSession.id,
                now: now
            )
            let snapshot = collectionSnapshot(state, state.nextIssueTarget)

            var primaryResult: AiRecommendationResult? = nil
            var primaryError: Error? = nil
            do {
                primaryResult = try await archived.generate(request: request, collection: snapshot)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                primaryError = error
            }

            if generation != aiGeneration || uiState.currentType != state.currentType { return }

            let backupConfig = state.backupAiConfig.flatMap { $0.apiKey.isBlankText ? nil : $0 }
            if primaryResult == nil, let primaryError,
               Self.shouldFailoverToBackup(primaryError), let backupConfig {
                let backupLabel = state.modelRegistry.backupProfile?.alias ?? backupConfig.modelName
                let primaryLabel = state.modelRegistry.defaultProfile?.alias ?? state.aiConfig.modelName
                mutate {
                    $0.aiFailoverNotice = "主模型 [\(primaryLabel)] 遇故障（超时/限流/服务端异常），正切换备用模型 [\(backupLabel)] 重试…"
                }
                do {
                    let backupResult = try await archived.generate(
                        request: request.withConfig(backupConfig),
                        collection: snapshot
                    )
                    if generation != aiGeneration || uiState.currentType != state.currentType { return }
                    let note = "主模型 (\(primaryLabel)) 异常，已自动由备用模型 (\(backupLabel)) 接管完成"
                    mutate { current in
                        current.aiResult = backupResult.withFailoverNote(note)
                        current.aiError = nil
                        current.aiFailoverNotice = nil
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if generation != aiGeneration || uiState.currentType != state.currentType { return }
                    let backupMessage = Self.message(error, fallback: "未知异常")
                    mutate { current in
                        current.aiResult = nil
                        current.aiError = "主模型失败（\(Self.message(primaryError))）；切换备用模型 [\(backupLabel)] 仍失败：\(backupMessage)"
                        current.aiFailoverNotice = nil
                    }
                }
            } else {
                mutate { current in
                    current.aiResult = primaryResult
                    current.aiError = primaryError.map { Self.message($0) }
                    current.aiFailoverNotice = nil
                }
            }
        } catch is CancellationError {
            // 被取消：结果与加载态由新一轮请求接管
        } catch {
            if generation == aiGeneration {
                mutate { current in
                    current.aiError = Self.message(error, fallback: "AI推演失败")
                    current.aiFailoverNotice = nil
                }
            }
        }
        refreshMemoryArchive()
        if generation == aiGeneration {
            mutate { current in
                current.isAiLoading = false
                current.aiFailoverNotice = nil
            }
        }
    }

    /// 仅在主模型遇到网络超时、429限流或5xx服务端故障时允许自动切换备用模型
    static func shouldFailoverToBackup(_ error: Error?) -> Bool {
        var current: Error? = error
        for _ in 0..<8 {
            guard let value = current else { break }
            if let transport = value as? HttpTransportError, transport.kind == .timeout { return true }
            if let http = value as? AiHttpFailure, http.statusCode == 429 || (500...599).contains(http.statusCode) {
                return true
            }
            if let service = value as? AiServiceFailure {
                current = service.underlying
                continue
            }
            current = (value as NSError).userInfo[NSUnderlyingErrorKey] as? Error
        }
        return false
    }

    // MARK: - AI 结果落地

    /// 将 AI 推荐的指定注数号码保存为下期预测记录
    public func saveAiBetToPrediction(_ betIndex: Int) {
        guard let result = uiState.aiResult else { return }
        if result.lotteryType != uiState.currentType { return }
        guard result.recommendedBets.indices.contains(betIndex) else { return }
        let bet = result.recommendedBets[betIndex]
        let reds = bet.first
        let blues = bet.second
        let playSuffix: String
        if result.lotteryType == .KL8, let play = result.kl8PlayType {
            playSuffix = "-\(play.title)"
        } else if result.lotteryType.isDigit3Type, let play = result.digit3PlayType {
            playSuffix = "-\(play.title)"
        } else {
            playSuffix = ""
        }
        let provenance: String
        if let window = result.windowContext {
            provenance = "频次v1/\(window.strategy.title)/\(window.stats.requestedPeriods)期(实\(window.stats.sampleCount))/\(window.stats.firstIssue)-\(window.stats.lastIssue)"
        } else {
            provenance = "未启用历史频次/截止\(result.baseIssue)"
        }
        let aiVersion = result.selectionContext == nil ? "AIv2" : "AIv3"
        let strategy = "\(aiVersion)[\(result.providerName)/\(result.modelName)]-\(result.mode.title)\(playSuffix)/\(provenance)#\(betIndex + 1)"
        let target = result.targetIssue.isBlankText ? uiState.nextIssueTarget : result.targetIssue
        savePredictionRecord(
            redBalls: reds,
            blueBalls: blues,
            strategy: strategy,
            targetIssue: target,
            kind: .SINGLE,
            playType: result.kl8PlayType,
            archiveParentEntryId: result.archiveEntryIds.indices.contains(betIndex) ? result.archiveEntryIds[betIndex] : nil,
            digit3PlayType: result.digit3PlayType
        )
    }

    /// 将 AI 推荐的所有注数方案一键保存为下期预测记录
    public func saveAllAiBetsToPrediction() {
        guard let result = uiState.aiResult else { return }
        if result.lotteryType != uiState.currentType { return }
        if result.recommendedBets.isEmpty { return }
        let type = uiState.currentType
        let target = result.targetIssue.isBlankText ? uiState.nextIssueTarget : result.targetIssue
        let playSuffix: String
        if result.lotteryType == .KL8, let play = result.kl8PlayType {
            playSuffix = "-\(play.title)"
        } else if result.lotteryType.isDigit3Type, let play = result.digit3PlayType {
            playSuffix = "-\(play.title)"
        } else {
            playSuffix = ""
        }
        let provenance: String
        if let window = result.windowContext {
            provenance = "频次v1/\(window.strategy.title)/\(window.stats.requestedPeriods)期(实\(window.stats.sampleCount))/\(window.stats.firstIssue)-\(window.stats.lastIssue)"
        } else {
            provenance = "未启用历史频次/截止\(result.baseIssue)"
        }
        let aiVersion = result.selectionContext == nil ? "AIv2" : "AIv3"
        let keepOrder = type.keepRedOrder && result.digit3PlayType?.isOrderInsensitive != true

        var drafts: [PredictionDraft] = []
        for (betIndex, bet) in result.recommendedBets.enumerated() {
            let reds = bet.first
            let blues = bet.second
            let strategy = "\(aiVersion)[\(result.providerName)/\(result.modelName)]-\(result.mode.title)\(playSuffix)/\(provenance)#\(betIndex + 1)"
            let draft = PredictionDraft(
                lotteryType: type,
                redBalls: keepOrder ? reds : reds.sorted(),
                blueBalls: blues.sorted(),
                strategy: strategy,
                kind: .SINGLE,
                kl8PlayType: result.kl8PlayType ?? PredictionRules.inferPlay(type, reds),
                blueSource: blues.isEmpty ? .NONE : .PROVIDED,
                archiveParentEntryId: result.archiveEntryIds.indices.contains(betIndex)
                    ? result.archiveEntryIds[betIndex]
                    : nil,
                digit3PlayType: type.isDigit3Type ? (result.digit3PlayType ?? uiState.digit3PlayType) : nil
            )
            if (try? PredictionRules.validate(draft)) == nil {
                drafts.append(draft)
            }
        }
        if drafts.isEmpty {
            feedback("未找到有效的推荐号码")
            return
        }
        if uiState.isSavingPrediction { return }
        mutate { state in
            state.pendingPredictions = state.pendingPredictions + drafts
            state.pendingTargetIssue = target
            state.predictionSaveError = nil
            state.pendingEditedAtEpoch = nil
        }
    }

    /// 将缩水过滤生成的方案批量保存为下期预测记录
    public func saveAllShrinkBetsToPrediction(_ bets: [[Int]]) {
        if bets.isEmpty { return }
        let type = uiState.currentType
        let playSuffix: String
        if type == .KL8 {
            playSuffix = "[\(uiState.shrinkConfig.kl8PlayType.title)]"
        } else if type.isDigit3Type {
            playSuffix = "[\(uiState.shrinkConfig.digit3PlayType.title)]"
        } else {
            playSuffix = ""
        }
        let strategyPrefix = "复式缩水\(playSuffix)[\(uiState.shrinkConfig.wheelMode.title)]"
        let digit3Play = type.isDigit3Type ? uiState.shrinkConfig.digit3PlayType : nil
        let keepOrder = type.keepRedOrder && digit3Play?.isOrderInsensitive != true

        var drafts: [PredictionDraft] = []
        for (index, reds) in bets.enumerated() {
            let blueList = Self.randomBlues(type)
            let strategy = "\(strategyPrefix)#\(index + 1)"
            let draft = PredictionDraft(
                lotteryType: type,
                redBalls: keepOrder ? reds : reds.sorted(),
                blueBalls: blueList,
                strategy: strategy,
                kind: .SINGLE,
                kl8PlayType: type == .KL8 ? uiState.shrinkConfig.kl8PlayType : nil,
                blueSource: blueList.isEmpty ? .NONE : .GENERATED_CONFIRMED,
                digit3PlayType: digit3Play
            )
            if (try? PredictionRules.validate(draft)) == nil {
                drafts.append(draft)
            }
        }
        if drafts.isEmpty {
            feedback("未找到有效的缩水注数")
            return
        }
        if uiState.isSavingPrediction { return }
        mutate { state in
            state.pendingPredictions = state.pendingPredictions + drafts
            state.pendingTargetIssue = state.nextIssueTarget
            state.predictionSaveError = nil
            state.pendingEditedAtEpoch = nil
        }
    }

    /// 缩水方案补全蓝球：与 Android 一致，双色球机选 1 个、大乐透机选 2 个，其余彩种无蓝球。
    static func randomBlues(_ type: LotteryType) -> [Int] {
        switch type {
        case .SSQ:
            return [Int.random(in: 1...16)]
        case .DLT:
            return Array((1...12).shuffled().prefix(2)).sorted()
        case .KL8, .FC3D, .PL3, .PL5:
            return []
        }
    }

    /// 将 AI 推荐的红球一键设置为心水红球
    public func applyAiBetToHeartBalls(_ betIndex: Int) {
        guard let result = uiState.aiResult else { return }
        if result.lotteryType != uiState.currentType { return }
        guard result.recommendedBets.indices.contains(betIndex) else { return }
        setHeartBalls(Set(result.recommendedBets[betIndex].first))
    }

    /// 清除当前 AI 结果
    public func clearAiResult() {
        aiGeneration += 1
        aiJob?.cancel()
        aiTestJob?.cancel()
        mutate { state in
            state.aiResult = nil
            state.aiError = nil
            state.isAiLoading = false
        }
    }

    /// 归档用的收集快照：仅在存在收集文本或完整注数时生成。
    func collectionSnapshot(_ state: LotteryUiState, _ target: String) -> CollectionSnapshot? {
        if state.collectedBallsText.isBlankText && state.frequencyResult.parsedCompleteBets.isEmpty { return nil }
        return CollectionSnapshot(
            lotteryType: state.currentType,
            targetIssue: target,
            rawText: state.collectedBallsText,
            groups: state.frequencyResult.parsedCompleteBets.map { Pair($0.first, $0.second) },
            parserVersion: state.frequencyResult.parserVersion
        )
    }
}
