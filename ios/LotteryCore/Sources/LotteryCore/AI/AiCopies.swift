import Foundation

/// 值类型没有 Kotlin 的 `copy(...)`，状态层与归档状态机需要的字段替换在这里集中定义。
public extension AiRecommendationRequest {
    private func copy(
        config: AiConfig? = nil,
        preparedPrompt: AiPromptContent?? = nil,
        memoryContext: LearningContext?? = nil,
        selectionContext: CandidateSelectionContext?? = nil
    ) -> AiRecommendationRequest {
        AiRecommendationRequest(
            config: config ?? self.config,
            lotteryType: lotteryType,
            analysis: analysis,
            targetNextIssue: targetNextIssue,
            mode: mode,
            userSelection: userSelection,
            topOtherBalls: topOtherBalls,
            topOtherBlues: topOtherBlues,
            otherBets: otherBets,
            otherCompleteBets: otherCompleteBets,
            betCount: betCount,
            kl8PlayType: kl8PlayType,
            digit3PlayType: digit3PlayType,
            windowContext: windowContext,
            preparedPrompt: preparedPrompt ?? self.preparedPrompt,
            memoryContext: memoryContext ?? self.memoryContext,
            selectionContext: selectionContext ?? self.selectionContext
        )
    }

    /// 等价于 `copy(preparedPrompt = prompt)`：归档与发送必须使用同一份提示词。
    func withPreparedPrompt(_ prompt: AiPromptContent?) -> AiRecommendationRequest {
        copy(preparedPrompt: .some(prompt))
    }

    /// 等价于 `copy(memoryContext = memory)`。
    func withMemoryContext(_ memory: LearningContext?) -> AiRecommendationRequest {
        copy(memoryContext: .some(memory))
    }

    /// 等价于 `copy(selectionContext = selection)`。
    func withSelectionContext(_ selection: CandidateSelectionContext?) -> AiRecommendationRequest {
        copy(selectionContext: .some(selection))
    }

    /// 等价于 `copy(config = config)`：主模型故障后改用备用模型重试。
    func withConfig(_ config: AiConfig) -> AiRecommendationRequest {
        copy(config: config)
    }
}

public extension AiRecommendationResult {
    /// 等价于 `copy(archiveRunId = id, archiveEntryIds = ids)`。
    func withArchive(runId: String?, entryIds: [String]) -> AiRecommendationResult {
        AiRecommendationResult(
            mode: mode,
            targetIssue: targetIssue,
            rawResponse: rawResponse,
            analysisText: analysisText,
            recommendedBets: recommendedBets,
            strategySummary: strategySummary,
            lotteryType: lotteryType,
            kl8PlayType: kl8PlayType,
            digit3PlayType: digit3PlayType,
            requestedCount: requestedCount,
            parsedCount: parsedCount,
            rejectionReasons: rejectionReasons,
            windowContext: windowContext,
            baseIssue: baseIssue,
            providerName: providerName,
            modelName: modelName,
            candidateAudit: candidateAudit,
            finishReason: finishReason,
            archiveRunId: runId,
            archiveEntryIds: entryIds,
            responseReceivedAtEpoch: responseReceivedAtEpoch,
            memoryContext: memoryContext,
            selectionContext: selectionContext,
            failoverNote: failoverNote
        )
    }

    /// 等价于 `copy(failoverNote = note)`。
    func withFailoverNote(_ note: String?) -> AiRecommendationResult {
        AiRecommendationResult(
            mode: mode,
            targetIssue: targetIssue,
            rawResponse: rawResponse,
            analysisText: analysisText,
            recommendedBets: recommendedBets,
            strategySummary: strategySummary,
            lotteryType: lotteryType,
            kl8PlayType: kl8PlayType,
            digit3PlayType: digit3PlayType,
            requestedCount: requestedCount,
            parsedCount: parsedCount,
            rejectionReasons: rejectionReasons,
            windowContext: windowContext,
            baseIssue: baseIssue,
            providerName: providerName,
            modelName: modelName,
            candidateAudit: candidateAudit,
            finishReason: finishReason,
            archiveRunId: archiveRunId,
            archiveEntryIds: archiveEntryIds,
            responseReceivedAtEpoch: responseReceivedAtEpoch,
            memoryContext: memoryContext,
            selectionContext: selectionContext,
            failoverNote: note
        )
    }
}
