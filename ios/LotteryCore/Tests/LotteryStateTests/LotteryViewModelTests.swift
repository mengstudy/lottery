import XCTest
import LotteryCore
import LotteryDB
@testable import LotteryState

// MARK: - 测试替身

/// 一次性闸门：`wait()` 挂起直到 `open()`。
final class AsyncGate {
    private let lock = NSLock()
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func open() {
        lock.lock()
        isOpen = true
        let pending = waiters
        waiters = []
        lock.unlock()
        for continuation in pending { continuation.resume() }
    }

    func wait() async {
        lock.lock()
        if isOpen {
            lock.unlock()
            return
        }
        lock.unlock()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if isOpen {
                lock.unlock()
                continuation.resume()
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }
}

/// 永远离线的 HTTP 传输：状态层的 AI 服务默认走这里。
struct OfflineHttpClient: HttpClient {
    func send(_ request: HttpRequest) async throws -> HttpResponse {
        throw HttpTransportError(kind: .timeout, detail: "offline")
    }
}

final class FakeAiSettingsStore: AiSettingsStore {
    private let config: AiConfig

    init(config: AiConfig = AiConfig(apiKey: "offline-test")) {
        self.config = config
    }

    func getAiConfig() throws -> AiConfig { config }
    func saveAiConfig(_ config: AiConfig) throws {}
    func selectProviderPreset(_ provider: AiProvider) throws -> AiConfig { AiConfig(provider: provider) }
}

final class CapturingClient: AiRecommendationClient {
    private let lock = NSLock()
    private var stored: AiRecommendationRequest?
    private(set) var calls = 0
    var gate: AsyncGate?
    var factory: ((AiRecommendationRequest) throws -> AiRecommendationResult)?

    var captured: AiRecommendationRequest? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func generateRecommendation(request: AiRecommendationRequest) async throws -> AiRecommendationResult {
        lock.lock()
        stored = request
        calls += 1
        lock.unlock()
        if let gate { await gate.wait() }
        guard let factory else { throw RuleViolation("offline") }
        return try factory(request)
    }
}

actor FakeRepository: LotteryRepositoryContract {
    var recordsByType: [LotteryType: [LotteryRecord]] = [
        .SSQ: [LotteryRecord(issue: "2026123", drawDate: "2026-11-01", redBalls: [1, 2, 3, 4, 5, 6], blueBalls: [1])],
        .KL8: [LotteryRecord(issue: "2026123", drawDate: "2026-11-01", redBalls: Array(1...20))],
        .DLT: [LotteryRecord(issue: "2026123", drawDate: "2026-11-01", redBalls: [1, 2, 3, 4, 5], blueBalls: [1, 2])]
    ]
    var saved: [PredictionRecord] = []
    var failSave = false
    var failTrend = false
    var syncGate: AsyncGate?
    var progress: (@Sendable (Int, Int) async -> Void)?

    func getRecordsDesc(_ type: LotteryType) async throws -> [LotteryRecord] {
        recordsByType[type] ?? []
    }

    func getAnalysisForIssue(_ type: LotteryType, _ issue: String) async throws -> IssueAnalysis? { nil }

    func getNumberTrend(
        _ type: LotteryType,
        _ number: Int,
        isBlue: Bool,
        limit: Int
    ) async throws -> [Pair<String, Int>] { [] }

    func syncLatestData(_ type: LotteryType) async throws -> SyncReport {
        SyncReport(updatedCount: 1)
    }

    func syncAllHistoryData(
        _ type: LotteryType,
        onProgress: (@Sendable (Int, Int) async -> Void)?
    ) async throws -> SyncReport {
        progress = onProgress
        if let syncGate { await syncGate.wait() }
        return SyncReport(updatedCount: 1)
    }

    func savePredictions(_ records: [PredictionRecord]) async throws -> Int {
        if failSave { throw RuleViolation("保存失败") }
        saved.append(contentsOf: records)
        return records.count
    }

    func deletePrediction(_ id: Int64) async throws -> Bool { false }

    func clearPredictions(_ type: LotteryType?) async throws -> Bool { true }

    func getVerifiedPredictionsPaged(
        _ type: LotteryType?,
        page: Int,
        pageSize: Int
    ) async throws -> PagedPredictionsResult {
        PagedPredictionsResult(totalCount: saved.count, validPage: 0, records: [])
    }

    func executeShrink(
        _ type: LotteryType,
        _ selectedBalls: [Int],
        _ config: ShrinkFilterConfig
    ) async throws -> ShrinkResult {
        throw RuleViolation("unsupported")
    }

    func getTrendMatrixData(_ type: LotteryType, limit: Int, descOrder: Bool) async throws -> TrendMatrixData {
        if failTrend { throw RuleViolation("走势读取失败") }
        throw RuleViolation("unsupported")
    }
}

final class FakeArchiveStore: MemoryArchiveStore {
    private let lock = NSLock()
    private var storedCollections: [CollectionSnapshot] = []
    private var storedRuns: [ArchiveRunStart] = []

    var collections: [CollectionSnapshot] {
        lock.lock()
        defer { lock.unlock() }
        return storedCollections
    }

    var runs: [ArchiveRunStart] {
        lock.lock()
        defer { lock.unlock() }
        return storedRuns
    }

    func begin(_ start: ArchiveRunStart) throws {
        lock.lock()
        storedRuns.append(start)
        lock.unlock()
    }

    func complete(_ id: String, _ result: AiRecommendationResult, at: Int64) throws -> [String] {
        result.recommendedBets.indices.map { "\(id)-\($0)" }
    }

    func finish(_ id: String, status: ArchiveRunStatus, at: Int64, category: String) throws {}

    func saveCollection(_ snapshot: CollectionSnapshot, at: Int64) throws -> String {
        lock.lock()
        storedCollections.append(snapshot)
        lock.unlock()
        return UUID().uuidString
    }

    func recoverInterrupted(sessionId: String, at: Int64) throws {}

    func overview(_ type: LotteryType) throws -> MemoryArchiveOverview { MemoryArchiveOverview() }

    func detail(_ id: String) throws -> ArchiveRunDetail? { nil }

    func collection(_ id: String) throws -> ArchiveCollectionDetail? { nil }

    func settle(_ type: LotteryType, check: CancellationCheck) throws -> SettlementResult {
        try check()
        return SettlementResult()
    }

    func performance(_ type: LotteryType, periods: Int, cutoffIssue: String?) throws -> PerformanceReport {
        PerformanceReport()
    }

    func learning(_ request: AiRecommendationRequest, _ options: AiMemoryOptions) throws -> LearningContext {
        LearningContext(
            asOfIssue: request.targetNextIssue,
            historyPeriods: options.historyPeriods,
            formalIssues: 0,
            observationIssues: 0,
            evaluatedPlans: 0,
            requestedGroups: 0,
            retainedGroups: 0,
            formalSummary: "",
            weights: OrderedMap<String, Double>(),
            policyKey: "",
            policyStatus: "",
            policyVersion: "",
            evidenceDigest: ""
        )
    }

    func reviewOptions(_ type: LotteryType, limit: Int) throws -> [IssueReviewOption] { [] }

    func issueReview(_ type: LotteryType, issue: String) throws -> IssueReviewDetail {
        throw RuleViolation("unsupported")
    }

    func exportBackupJson(nowEpoch: Int64) throws -> String { "{}" }

    func inspectBackup(_ jsonText: String) throws -> ArchiveBackupSummary {
        throw RuleViolation("unsupported")
    }

    func restoreBackupJson(_ jsonText: String) throws -> ArchiveBackupRestoreResult {
        throw RuleViolation("unsupported")
    }
}

// MARK: - 用例

final class LotteryViewModelTests: XCTestCase {

    private func makeModel(
        repo: FakeRepository = FakeRepository(),
        store: ViewStateStore = InMemoryViewStateStore(),
        client: AiRecommendationClient? = nil,
        archive: FakeArchiveStore = FakeArchiveStore()
    ) -> LotteryViewModel {
        LotteryViewModel(
            repository: repo,
            aiSettings: FakeAiSettingsStore(),
            archiveStore: archive,
            aiService: AiLotteryService(http: OfflineHttpClient()),
            recommendationClient: client,
            viewState: store
        )
    }

    /// 轮询等待条件成立（等价于 Android 测试里的 `advanceUntilIdle`）。
    private func wait(
        _ label: String,
        timeoutMs: Int = 5000,
        until condition: () async -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(Double(timeoutMs) / 1000.0)
        while Date() < deadline {
            if await condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("等待超时: \(label)")
    }

    private func startAndLoad(_ vm: LotteryViewModel) async throws {
        await vm.start()
        try await wait("首屏加载完成") { await !vm.uiState.isLoading && !vm.uiState.recordsDesc.isEmpty }
        try await wait("AI 配置读取完成") { await !vm.uiState.aiConfig.apiKey.isEmpty }
    }

    func testSavedBusinessInputIsRestoredWithoutPersistingApiKey() async throws {
        let store = InMemoryViewStateStore()
        store.set("KL8", for: "type")
        store.set([1, 80], for: "hearts")
        store.set("010203", for: "collected")
        store.set("XUAN_THREE", for: "play")

        let vm = makeModel(store: store)
        await vm.start()
        try await wait("KL8 恢复") { await vm.uiState.currentType == .KL8 && !vm.uiState.isLoading }

        let state = await vm.uiState
        XCTAssertEqual(LotteryType.KL8, state.currentType)
        XCTAssertEqual(Set([1, 80]), state.myHeartBalls)
        XCTAssertEqual(Kl8PlayType.XUAN_THREE, state.kl8PlayType)
        XCTAssertEqual("010203", state.collectedBallsText)
        XCTAssertFalse(store.keys.contains { $0.lowercased().contains("key") })
    }

    func testCollectionOnlyArchivesOnExplicitActionAndRetainsTheOriginalSnapshot() async throws {
        let archive = FakeArchiveStore()
        let vm = makeModel(archive: archive)
        try await startAndLoad(vm)

        await vm.updateCollectedBallsText("01 02 03 04 05 06 + 01")
        try await wait("解析完成") { await !vm.uiState.isParsingCollectedText }
        XCTAssertTrue(archive.collections.isEmpty)

        await vm.saveCollectedBatch("2026124", origin: .REALTIME_RECOMMEND, source: "source")
        try await wait("归档落库") { archive.collections.count == 1 }
        let snapshot = archive.collections[0]

        await vm.updateCollectedBallsText("07 08 09 10 11 12 + 02")
        XCTAssertEqual("01 02 03 04 05 06 + 01", snapshot.rawText)
        XCTAssertEqual(Array(1...6), snapshot.groups.first?.first)
        XCTAssertEqual(1, archive.collections.count)
    }

    func testInvalidCollectorRowsBlockArchiveAndModelRatherThanUsingValidSubset() async throws {
        let client = CapturingClient()
        let archive = FakeArchiveStore()
        let vm = makeModel(client: client, archive: archive)
        try await startAndLoad(vm)

        await vm.updateCollectedBallsText("01 02 03 04 05 06 + 01\n01 99 + 01")
        try await wait("解析完成") { await !vm.uiState.isParsingCollectedText }
        let parsed = await vm.uiState.frequencyResult
        XCTAssertEqual(1, parsed.validGroupsCount)
        XCTAssertEqual(1, parsed.rejectedRows)

        await vm.runAiAnalysis(.FULL_RECOMMEND)
        try await wait("AI 被拦截") { await vm.uiState.aiError != nil }
        await vm.saveCollectedBatch("2026124", origin: .REALTIME_RECOMMEND, source: "")
        let aiError = await vm.uiState.aiError
        XCTAssertEqual(0, client.calls)
        XCTAssertTrue(archive.collections.isEmpty)
        XCTAssertTrue(aiError?.contains("未通过校验") ?? false)
    }

    func testOversizedDraftClearsOldStatsStopsParsingAndBlocksNewAiOrManualConfirmation() async throws {
        let repo = FakeRepository()
        let client = CapturingClient()
        let archive = FakeArchiveStore()
        let store = InMemoryViewStateStore()
        let vm = makeModel(repo: repo, store: store, client: client, archive: archive)
        try await startAndLoad(vm)

        let valid = "01 02 03 04 05 06 + 01"
        await vm.updateCollectedBallsText(valid)
        try await wait("解析完成") { await !vm.uiState.isParsingCollectedText }
        let validGroups = await vm.uiState.frequencyResult.validGroupsCount
        XCTAssertEqual(1, validGroups)

        let oversized = String(repeating: " ", count: CollectionInputPolicy.MAX_CHARS + 1)
        await vm.updateCollectedBallsText(oversized)
        let afterOversized = await vm.uiState
        XCTAssertFalse(afterOversized.isParsingCollectedText)
        XCTAssertEqual(0, afterOversized.frequencyResult.validGroupsCount)
        XCTAssertEqual(valid, store.string("collected"))

        await vm.runAiAnalysis(.FULL_RECOMMEND)
        try await wait("AI 被拦截") { await vm.uiState.aiError != nil }
        let aiError = await vm.uiState.aiError
        XCTAssertEqual(0, client.calls)
        XCTAssertTrue(aiError?.contains("20000") ?? false)

        await vm.saveCollectedBatch("2026124", origin: .REALTIME_RECOMMEND, source: "")
        XCTAssertTrue(archive.collections.isEmpty)

        await vm.savePredictionRecord(redBalls: Array(1...6), blueBalls: [1], strategy: "manual")
        await vm.confirmPendingPredictions("2026124")
        try await wait("保存被拦截") { await vm.uiState.predictionSaveError != nil }
        let saveError = await vm.uiState.predictionSaveError
        let savedAfterBlock = await repo.saved
        XCTAssertTrue(savedAfterBlock.isEmpty)
        XCTAssertTrue(saveError?.contains("20000") ?? false)

        await vm.updateCollectedBallsText(valid)
        try await wait("重新解析完成") { await !vm.uiState.isParsingCollectedText }
        await vm.confirmPendingPredictions("2026124")
        try await wait("保存成功") { await repo.saved.count == 1 }
    }

    func testClearedInputCannotBeRestoredByOldParser() async throws {
        let vm = makeModel()
        try await startAndLoad(vm)

        let text = "01020304 05 06 + 0510 12 16"
        await vm.updateCollectedBallsText(text)
        await vm.clearCollectedBalls()
        try await Task.sleep(nanoseconds: 400_000_000)
        let cleared = await vm.uiState
        XCTAssertEqual("", cleared.collectedBallsText)
        XCTAssertEqual(0, cleared.frequencyResult.validGroupsCount)

        await vm.updateCollectedBallsText(text)
        try await wait("重新解析完成") { await !vm.uiState.isParsingCollectedText }
        let parsed = await vm.uiState.frequencyResult
        XCTAssertEqual(Array(1...6), parsed.parsedBets.first)
    }

    func testAiCannotUseOldFrequencyWhileNewInputIsParsing() async throws {
        let vm = makeModel()
        try await startAndLoad(vm)

        await vm.updateCollectedBallsText("010203040506 + 01")
        await vm.runAiAnalysis(.HEART_FUSION)
        let state = await vm.uiState
        XCTAssertFalse(state.isAiLoading)
        XCTAssertTrue(state.aiError?.contains("解析") ?? false)
    }

    func testKl8RequestHasNoWindowFactsEvenWhenWindowSettingIsEnabled() async throws {
        let client = CapturingClient()
        let vm = makeModel(client: client)
        try await startAndLoad(vm)

        await vm.switchLotteryType(.KL8)
        try await wait("KL8 加载完成") {
            await vm.uiState.currentType == .KL8 && !vm.uiState.isLoading
        }
        await vm.runAiAnalysis(.FULL_RECOMMEND)
        try await wait("AI 请求结束") { await !vm.uiState.isAiLoading }

        let captured = client.captured
        XCTAssertEqual(LotteryType.KL8, captured?.lotteryType)
        XCTAssertNil(captured?.windowContext)
    }

    func testMemoryAndCandidateOptionsPersistAndFrozenSelectionReachesClient() async throws {
        let client = CapturingClient()
        let store = InMemoryViewStateStore()
        let vm = makeModel(store: store, client: client)
        try await startAndLoad(vm)

        let options = AiMemoryOptions(
            enabled: true,
            twoStage: true,
            adaptive: false,
            historyPeriods: 60,
            candidateCount: 12
        )
        await vm.updateAiMemoryOptions(options)
        await vm.runAiAnalysis(.FULL_RECOMMEND)
        try await wait("AI 请求结束") { await !vm.uiState.isAiLoading }

        let captured = client.captured
        XCTAssertEqual(60, captured?.memoryContext?.historyPeriods)
        XCTAssertEqual(12, captured?.selectionContext?.candidates.count)
        XCTAssertNotNil(captured?.preparedPrompt)

        let restored = makeModel(store: store)
        await restored.start()
        let restoredOptions = await restored.uiState.aiMemoryOptions
        XCTAssertEqual(options, restoredOptions)
    }

    func testProgressFromOldSyncCannotTouchNewTypeOrSelection() async throws {
        let repo = FakeRepository()
        let vm = makeModel(repo: repo)
        try await startAndLoad(vm)

        let gate = AsyncGate()
        await repo.setSyncGate(gate)
        await vm.syncAllHistoryData()
        try await wait("进度回调已捕获") { await repo.progress != nil }
        let old = await repo.progress

        await vm.switchLotteryType(.DLT)
        try await wait("DLT 加载完成") {
            await vm.uiState.currentType == .DLT && !vm.uiState.isLoading
        }
        await vm.toggleHeartBall(35)
        await old?(99, 999)

        let state = await vm.uiState
        XCTAssertEqual(Set([35]), state.myHeartBalls)
        XCTAssertNil(state.syncAllProgress)
    }

    func testCurrentSyncProgressPreservesUserSelection() async throws {
        let repo = FakeRepository()
        let vm = makeModel(repo: repo)
        try await startAndLoad(vm)

        let gate = AsyncGate()
        await repo.setSyncGate(gate)
        await vm.syncAllHistoryData()
        try await wait("进度回调已捕获") { await repo.progress != nil }
        await vm.toggleHeartBall(33)
        let progress = await repo.progress
        await progress?(2, 60)

        let state = await vm.uiState
        XCTAssertEqual(Set([33]), state.myHeartBalls)
        XCTAssertTrue(state.syncAllProgress?.contains("60") ?? false)

        gate.open()
        try await wait("同步结束") { await !vm.uiState.isSyncingAll }
    }

    func testTrendFailureClearsBusyAndSurfacesError() async throws {
        let repo = FakeRepository()
        await repo.setFailTrend(true)
        let vm = makeModel(repo: repo)
        try await startAndLoad(vm)

        await vm.loadTrendMatrixData()
        try await wait("走势加载结束") { await !vm.uiState.isTrendLoading }
        let message = await vm.uiState.errorMessage
        XCTAssertTrue(message?.contains("走势") ?? false)
    }

    func testSaveRequiresConfirmationAndFailureDoesNotReportSuccess() async throws {
        let repo = FakeRepository()
        let vm = makeModel(repo: repo)
        try await startAndLoad(vm)

        await vm.savePredictionRecord(
            redBalls: [1, 2],
            strategy: "reference",
            kind: .REFERENCE
        )
        let pending = await vm.uiState.pendingPredictions
        XCTAssertFalse(pending.isEmpty)
        let savedBeforeConfirm = await repo.saved
        XCTAssertTrue(savedBeforeConfirm.isEmpty)

        await repo.setFailSave(true)
        await vm.confirmPendingPredictions("2026124")
        try await wait("保存失败已回写") { await vm.uiState.predictionSaveError != nil }
        let failed = await vm.uiState
        let savedAfterFailure = await repo.saved
        XCTAssertTrue(savedAfterFailure.isEmpty)
        XCTAssertNotNil(failed.predictionSaveError)
        XCTAssertFalse(failed.isSavingPrediction)

        await repo.setFailSave(false)
        await vm.confirmPendingPredictions("2026124")
        try await wait("保存成功") { await repo.saved.count == 1 }
        let saved = await repo.saved[0]
        XCTAssertEqual(PredictionKind.REFERENCE, saved.kind)
        XCTAssertTrue(saved.blueBalls.isEmpty)
        XCTAssertTrue(saved.createdAtEpoch > 0)
        let afterSave = await vm.uiState
        XCTAssertTrue(afterSave.pendingPredictions.isEmpty)
    }

    func testRepeatedFeedbackHasDifferentIdentityAndCanBeConsumed() async throws {
        let vm = makeModel()
        try await startAndLoad(vm)

        await vm.deletePredictionRecord(99)
        try await wait("首次反馈") { await vm.uiState.predictionFeedback != nil }
        let first = await vm.uiState.predictionFeedbackId
        await vm.consumePredictionFeedback(first)
        let afterConsume = await vm.uiState.predictionFeedback
        XCTAssertNil(afterConsume)

        await vm.deletePredictionRecord(99)
        try await wait("二次反馈") { await vm.uiState.predictionFeedbackId > first }
        let second = await vm.uiState.predictionFeedbackId
        XCTAssertTrue(second > first)
        await vm.consumePredictionFeedback(first)
        let stillThere = await vm.uiState.predictionFeedback
        XCTAssertNotNil(stillThere)
    }
}

private extension FakeRepository {
    func setSyncGate(_ gate: AsyncGate?) {
        syncGate = gate
    }

    func setFailTrend(_ value: Bool) {
        failTrend = value
    }

    func setFailSave(_ value: Bool) {
        failSave = value
    }
}
