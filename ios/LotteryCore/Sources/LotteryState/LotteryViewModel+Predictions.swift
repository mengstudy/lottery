import Foundation
import LotteryCore
import LotteryDB

extension LotteryViewModel {

    /// 去重键：与 Android 的 `listOf(...)` 组合一一对应。
    private struct DedupKey: Hashable {
        let type: String
        let targetIssue: String
        let reds: [Int]
        let blues: [Int]
        let redDans: [Int]
        let blueDans: [Int]
        let addition: Bool
        let kl8: String?
        let digit3: String?
    }

    /// 加载当前彩种已保存的预测记录并完成自动比对验证
    public func loadPredictions(_ page: Int? = nil) {
        let targetType = uiState.currentType
        let pageSize = uiState.predictionPageSize
        let targetPage = page ?? uiState.predictionCurrentPage
        predictionJob?.cancel()
        predictionJob = Task { await self.performLoadPredictions(targetType, targetPage, pageSize) }
    }

    private func performLoadPredictions(_ type: LotteryType, _ page: Int, _ pageSize: Int) async {
        do {
            let result = try await repository.getVerifiedPredictionsPaged(type, page: page, pageSize: pageSize)
            if uiState.currentType != type { return }
            mutate { state in
                state.predictionRecords = result.records
                state.predictionTotalCount = result.totalCount
                state.predictionCurrentPage = result.validPage
            }
        } catch is CancellationError {
            // 被新一轮加载接管
        } catch {
            AppLogger.e("LotteryViewModel", "加载预测记录失败: \(Self.message(error))", error)
        }
    }

    /// 保存一条新的预测与选号策略记录（期号默认为预测下一期）
    public func savePredictionRecord(
        redBalls: [Int],
        blueBalls: [Int] = [],
        strategy: String,
        targetIssue: String = "",
        kind: PredictionKind? = nil,
        playType: Kl8PlayType? = nil,
        blueSource: BlueSource = .PROVIDED,
        archiveParentEntryId: String? = nil,
        digit3PlayType: Digit3PlayType? = nil,
        redDanBalls: [Int] = [],
        blueDanBalls: [Int] = [],
        isDltAddition: Bool = false
    ) {
        let type = uiState.currentType
        let sortedRedDan = Array(Set(redDanBalls)).sorted()
        let sortedBlueDan = Array(Set(blueDanBalls)).sorted()
        let resolvedKind: PredictionKind
        if let kind {
            resolvedKind = kind
        } else if !sortedRedDan.isEmpty || !sortedBlueDan.isEmpty {
            resolvedKind = .DAN_TUO
        } else {
            resolvedKind = PredictionRules.classify(type, redBalls, blueBalls)
        }
        let resolvedAddition = isDltAddition && type == .DLT
        let resolvedDigit3: Digit3PlayType?
        if type.isDigit3Type && resolvedKind == .SINGLE {
            resolvedDigit3 = digit3PlayType ?? uiState.digit3PlayType
        } else {
            resolvedDigit3 = nil
        }
        let keepOrder = type.keepRedOrder && resolvedDigit3?.isOrderInsensitive != true
        let draft = PredictionDraft(
            lotteryType: type,
            redBalls: keepOrder ? redBalls : redBalls.sorted(),
            blueBalls: blueBalls.sorted(),
            strategy: strategy,
            kind: resolvedKind,
            kl8PlayType: playType ?? (resolvedKind == .SINGLE ? PredictionRules.inferPlay(type, redBalls) : nil),
            blueSource: (blueBalls.isEmpty && sortedBlueDan.isEmpty) ? .NONE : blueSource,
            archiveParentEntryId: archiveParentEntryId,
            digit3PlayType: resolvedDigit3,
            redDanBalls: sortedRedDan,
            blueDanBalls: sortedBlueDan,
            isDltAddition: resolvedAddition
        )
        do {
            try PredictionRules.validate(draft)
        } catch {
            feedback(Self.message(error, fallback: "号码无效"))
            return
        }
        if uiState.isSavingPrediction { return }
        let alreadyQueued = uiState.pendingPredictions.contains { queued in
            queued.lotteryType == draft.lotteryType
                && queued.redBalls == draft.redBalls
                && queued.blueBalls == draft.blueBalls
                && queued.redDanBalls == draft.redDanBalls
                && queued.blueDanBalls == draft.blueDanBalls
                && queued.isDltAddition == draft.isDltAddition
                && queued.kl8PlayType == draft.kl8PlayType
                && queued.digit3PlayType == draft.digit3PlayType
        }
        if alreadyQueued {
            feedback("该组号码已在待保存列表中")
            return
        }
        mutate { state in
            state.pendingPredictions = state.pendingPredictions + [draft]
            state.pendingTargetIssue = targetIssue.isBlankText ? state.nextIssueTarget : targetIssue
            state.predictionSaveError = nil
            state.pendingEditedAtEpoch = nil
        }
    }

    public func dismissPendingPredictions() {
        if !uiState.isSavingPrediction {
            mutate { state in
                state.pendingPredictions = []
                state.predictionSaveError = nil
            }
        }
    }

    public func confirmPendingPredictions(_ targetIssue: String, blueOverride: [Int]? = nil) {
        if uiState.isSavingPrediction { return }
        let pending = uiState.pendingPredictions
        if pending.isEmpty { return }
        if pending.contains(where: { $0.archiveParentEntryId == nil }) {
            if let error = CollectionInputPolicy.error(uiState.collectedBallsText, uiState.frequencyResult) {
                mutate { $0.predictionSaveError = error }
                return
            }
        }
        let type = uiState.currentType
        let generation = switchGeneration
        let trimmedTarget = targetIssue.trimmingCharacters(in: .whitespacesAndNewlines)
        let records: [PredictionRecord]
        do {
            try PredictionRules.validateTarget(trimmedTarget)
            let epoch = now()
            let createdAt = Self.instantText(epoch)
            var list: [PredictionRecord] = []
            for original in pending {
                let draft: PredictionDraft
                if pending.count == 1, let blueOverride {
                    let sortedOverride = blueOverride.sorted()
                    draft = PredictionDraft(
                        lotteryType: original.lotteryType,
                        redBalls: original.redBalls,
                        blueBalls: sortedOverride,
                        strategy: original.strategy,
                        kind: original.kind,
                        kl8PlayType: original.kl8PlayType,
                        blueSource: sortedOverride == original.blueBalls ? original.blueSource : .PROVIDED,
                        archiveParentEntryId: original.archiveParentEntryId,
                        digit3PlayType: original.digit3PlayType,
                        redDanBalls: original.redDanBalls,
                        blueDanBalls: original.blueDanBalls,
                        isDltAddition: original.isDltAddition
                    )
                } else {
                    draft = original
                }
                try requireRule(draft.lotteryType == type, "彩种已改变，请重新选择方案")
                try PredictionRules.validate(draft)
                list.append(PredictionRecord(
                    lotteryType: type,
                    targetIssue: trimmedTarget,
                    redBalls: draft.redBalls,
                    blueBalls: draft.blueBalls,
                    strategy: draft.strategy,
                    createdAt: createdAt,
                    kind: draft.kind,
                    kl8PlayType: draft.kl8PlayType,
                    blueSource: draft.blueSource,
                    createdAtEpoch: epoch,
                    archiveParentEntryId: original.archiveParentEntryId,
                    collectionSnapshot: original.archiveParentEntryId == nil
                        ? collectionSnapshot(uiState, trimmedTarget)
                        : nil,
                    archiveEditedAtEpoch: uiState.pendingEditedAtEpoch,
                    digit3PlayType: draft.digit3PlayType,
                    redDanBalls: draft.redDanBalls,
                    blueDanBalls: draft.blueDanBalls,
                    isDltAddition: draft.isDltAddition
                ))
            }
            var keys = Set<DedupKey>()
            for record in list {
                let keep = record.lotteryType.keepRedOrder && record.digit3PlayType?.isOrderInsensitive != true
                keys.insert(DedupKey(
                    type: record.lotteryType.rawValue,
                    targetIssue: record.targetIssue,
                    reds: keep ? record.redBalls : record.redBalls.sorted(),
                    blues: record.blueBalls.sorted(),
                    redDans: record.redDanBalls.sorted(),
                    blueDans: record.blueDanBalls.sorted(),
                    addition: record.isDltAddition,
                    kl8: record.kl8PlayType?.rawValue,
                    digit3: record.digit3PlayType?.rawValue
                ))
            }
            try requireRule(keys.count == list.count, "待保存方案中存在重复的号码组合")
            records = list
        } catch {
            mutate { $0.predictionSaveError = Self.message(error, fallback: "方案无效") }
            return
        }
        Task { await self.performSavePredictions(records, type, generation, trimmedTarget) }
    }

    private func performSavePredictions(
        _ records: [PredictionRecord],
        _ type: LotteryType,
        _ generation: Int,
        _ targetIssue: String
    ) async {
        mutate { state in
            state.isSavingPrediction = true
            state.predictionSaveError = nil
        }
        do {
            let count = try await repository.savePredictions(records)
            try requireRule(count == records.count, "方案未全部保存")
            if uiState.currentType == type && generation == switchGeneration {
                mutate { $0.pendingPredictions = [] }
                loadPredictions(0)
                refreshMemoryArchive()
                feedback("已保存 \(count) 条第 \(targetIssue) 期方案")
            }
        } catch is CancellationError {
            // 任务被取消：状态由新一轮操作接管
        } catch {
            if uiState.currentType == type && generation == switchGeneration {
                mutate { $0.predictionSaveError = "保存失败：\(Self.message(error))" }
            }
        }
        if uiState.currentType == type && generation == switchGeneration {
            mutate { $0.isSavingPrediction = false }
        }
    }

    public func deletePredictionRecord(_ id: Int64) {
        let type = uiState.currentType
        Task { await self.performDeletePrediction(id, type) }
    }

    private func performDeletePrediction(_ id: Int64, _ type: LotteryType) async {
        do {
            let deleted = try await repository.deletePrediction(id)
            try requireRule(deleted, "记录不存在或已被删除")
            if uiState.currentType == type {
                loadPredictions()
                refreshMemoryArchive()
                loadDashboardReview(type, uiState.currentIssue)
                feedback("已删除预测记录")
            }
        } catch is CancellationError {
            // 任务被取消
        } catch {
            if uiState.currentType == type { feedback("删除失败：\(Self.message(error))") }
        }
    }

    public func clearPredictionRecords() {
        let type = uiState.currentType
        Task { await self.performClearPredictions(type) }
    }

    private func performClearPredictions(_ type: LotteryType) async {
        do {
            let cleared = try await repository.clearPredictions(type)
            try requireRule(cleared, "清空失败")
            if uiState.currentType == type {
                loadPredictions(0)
                refreshMemoryArchive()
                loadDashboardReview(type, uiState.currentIssue)
                feedback("已清空预测记录")
            }
        } catch is CancellationError {
            // 任务被取消
        } catch {
            if uiState.currentType == type { feedback("清空失败：\(Self.message(error))") }
        }
    }

    /// 预测操作反馈：每次反馈都带新的 id，UI 据此判断是否已消费。
    internal func feedback(_ message: String) {
        feedbackGeneration += 1
        let id = feedbackGeneration
        mutate { state in
            state.predictionFeedback = message
            state.predictionFeedbackId = id
        }
    }

    public func consumePredictionFeedback(_ id: Int64) {
        if uiState.predictionFeedbackId == id {
            mutate { $0.predictionFeedback = nil }
        }
    }

    /// 等价于 Kotlin `Instant.ofEpochMilli(epoch).toString()` 的 ISO-8601 文本。
    internal static func instantText(_ epochMillis: Int64) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: Date(timeIntervalSince1970: Double(epochMillis) / 1000))
    }
}
