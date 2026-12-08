import Foundation

public enum ArchiveOrigin: String, CaseIterable {
    case REALTIME_RECOMMEND = "REALTIME_RECOMMEND"
    case HISTORY_REVIEW = "HISTORY_REVIEW"
    case MANUAL_BACKFILL = "MANUAL_BACKFILL"
}

public enum ArchiveRunStatus: String, CaseIterable {
    case PENDING = "PENDING"
    case COMPLETED = "COMPLETED"
    case PARTIAL = "PARTIAL"
    case FAILED = "FAILED"
    case CANCELLED = "CANCELLED"
    case INTERRUPTED = "INTERRUPTED"
}

public enum ArchiveTiming: String, CaseIterable {
    case CONFIRMED_PRE_DRAW = "CONFIRMED_PRE_DRAW"
    case POST_DRAW = "POST_DRAW"
    case INSUFFICIENT_TIMING_EVIDENCE = "INSUFFICIENT_TIMING_EVIDENCE"
}

public enum CollectionInputPolicy {
    public static let MAX_CHARS = 20000

    /// 文本长度按 UTF-16 码元计数，与 Kotlin `String.length` 保持一致。
    public static func error(_ text: String) -> String? {
        if text.utf16.count > MAX_CHARS {
            return "收集文本共\(text.utf16.count)字符，超过\(MAX_CHARS)字符上限，请缩短后再推荐或归档"
        }
        return nil
    }

    public static func error(_ text: String, _ parsed: FrequencyAnalysisResult) -> String? {
        if let message = error(text) { return message }
        guard let issue = parsed.validationIssues.first else { return nil }
        return "收集号码有\(parsed.rejectedRows)行未通过校验：\(issue)；请修正后再推荐或归档"
    }
}

public struct CollectionSnapshot: Equatable {
    public let lotteryType: LotteryType
    public let targetIssue: String
    public let rawText: String
    public let groups: [Pair<[Int], [Int]>]
    public let sourceLabel: String
    public let origin: ArchiveOrigin
    public let parserVersion: String
    public let declaredKind: PredictionKind
    public let kl8PlayType: Kl8PlayType?

    public init(
        lotteryType: LotteryType,
        targetIssue: String,
        rawText: String,
        groups: [Pair<[Int], [Int]>],
        sourceLabel: String = "手工收集",
        origin: ArchiveOrigin = .REALTIME_RECOMMEND,
        parserVersion: String = "collected-v1",
        declaredKind: PredictionKind = .REFERENCE,
        kl8PlayType: Kl8PlayType? = nil
    ) {
        self.lotteryType = lotteryType
        self.targetIssue = targetIssue
        self.rawText = rawText
        self.groups = groups
        self.sourceLabel = sourceLabel
        self.origin = origin
        self.parserVersion = parserVersion
        self.declaredKind = declaredKind
        self.kl8PlayType = kl8PlayType
    }
}

public struct ArchivedCandidate: Equatable {
    public let ordinal: Int
    public let rawLine: String
    public let reds: [Int]?
    public let blues: [Int]?
    public let rejection: String?
    public let acceptedIndex: Int?
    public let candidateId: String?

    public init(
        ordinal: Int,
        rawLine: String,
        reds: [Int]?,
        blues: [Int]?,
        rejection: String? = nil,
        acceptedIndex: Int? = nil,
        candidateId: String? = nil
    ) {
        self.ordinal = ordinal
        self.rawLine = rawLine
        self.reds = reds
        self.blues = blues
        self.rejection = rejection
        self.acceptedIndex = acceptedIndex
        self.candidateId = candidateId
    }
}

public struct AiPromptContent: Equatable {
    public let system: String
    public let user: String

    public init(system: String, user: String) {
        self.system = system
        self.user = user
    }
}

/// Explicit allowlist: no AiConfig, request object, headers or credentials are serializable here.
public struct SafeAiArchiveFacts: Equatable {
    public let lotteryType: LotteryType
    public let targetIssue: String
    public let mode: AiAnalysisMode
    public let analysis: IssueAnalysis
    public let windowContext: AiWindowContext?
    public let hearts: [Int]
    public let otherRedFrequency: [Pair<Int, Int>]
    public let otherBlueFrequency: [Pair<Int, Int>]
    public let collectedGroups: [Pair<[Int], [Int]>]
    public let kl8PlayType: Kl8PlayType?
    public let requestedCount: Int
    public let memoryContext: LearningContext?
    public let selectionContext: CandidateSelectionContext?

    public init(
        lotteryType: LotteryType,
        targetIssue: String,
        mode: AiAnalysisMode,
        analysis: IssueAnalysis,
        windowContext: AiWindowContext?,
        hearts: [Int],
        otherRedFrequency: [Pair<Int, Int>],
        otherBlueFrequency: [Pair<Int, Int>],
        collectedGroups: [Pair<[Int], [Int]>],
        kl8PlayType: Kl8PlayType?,
        requestedCount: Int,
        memoryContext: LearningContext? = nil,
        selectionContext: CandidateSelectionContext? = nil
    ) {
        self.lotteryType = lotteryType
        self.targetIssue = targetIssue
        self.mode = mode
        self.analysis = analysis
        self.windowContext = windowContext
        self.hearts = hearts
        self.otherRedFrequency = otherRedFrequency
        self.otherBlueFrequency = otherBlueFrequency
        self.collectedGroups = collectedGroups
        self.kl8PlayType = kl8PlayType
        self.requestedCount = requestedCount
        self.memoryContext = memoryContext
        self.selectionContext = selectionContext
    }

    public static func from(_ request: AiRecommendationRequest) -> SafeAiArchiveFacts {
        let collectedGroups: [Pair<[Int], [Int]>] = request.otherCompleteBets.isEmpty
            ? request.otherBets.map { Pair($0, [Int]()) }
            : request.otherCompleteBets
        return SafeAiArchiveFacts(
            lotteryType: request.lotteryType,
            targetIssue: request.targetNextIssue,
            mode: request.mode,
            analysis: request.analysis,
            windowContext: request.windowContext,
            hearts: request.userSelection.sorted(),
            otherRedFrequency: request.topOtherBalls,
            otherBlueFrequency: request.topOtherBlues,
            collectedGroups: collectedGroups,
            kl8PlayType: request.lotteryType == .KL8 ? request.kl8PlayType : nil,
            requestedCount: request.betCount,
            memoryContext: request.memoryContext,
            selectionContext: request.selectionContext
        )
    }
}

public struct ArchiveRunStart: Equatable {
    public let id: String
    public let sessionId: String
    public let lotteryType: LotteryType
    public let targetIssue: String
    public let createdAt: Int64
    public let provider: String
    public let endpointHost: String
    public let model: String
    public let temperature: Float
    public let facts: SafeAiArchiveFacts
    public let prompt: AiPromptContent
    public let collection: CollectionSnapshot?
    public let origin: ArchiveOrigin

    public init(
        id: String,
        sessionId: String,
        lotteryType: LotteryType,
        targetIssue: String,
        createdAt: Int64,
        provider: String,
        endpointHost: String,
        model: String,
        temperature: Float,
        facts: SafeAiArchiveFacts,
        prompt: AiPromptContent,
        collection: CollectionSnapshot?,
        origin: ArchiveOrigin = .REALTIME_RECOMMEND
    ) {
        self.id = id
        self.sessionId = sessionId
        self.lotteryType = lotteryType
        self.targetIssue = targetIssue
        self.createdAt = createdAt
        self.provider = provider
        self.endpointHost = endpointHost
        self.model = model
        self.temperature = temperature
        self.facts = facts
        self.prompt = prompt
        self.collection = collection
        self.origin = origin
    }
}

public struct ArchiveRunSummary: Equatable {
    public let id: String
    public let targetIssue: String
    public let status: String
    public let createdAt: Int64
    public let requested: Int
    public let accepted: Int
    public let timing: String

    public init(
        id: String,
        targetIssue: String,
        status: String,
        createdAt: Int64,
        requested: Int,
        accepted: Int,
        timing: String
    ) {
        self.id = id
        self.targetIssue = targetIssue
        self.status = status
        self.createdAt = createdAt
        self.requested = requested
        self.accepted = accepted
        self.timing = timing
    }
}

public struct MemoryArchiveOverview: Equatable {
    public let batchCount: Int
    public let runCount: Int
    public let originalCount: Int
    public let finalCount: Int
    public let recentRuns: [ArchiveRunSummary]
    public let recentBatches: [ArchiveCollectionSummary]

    public init(
        batchCount: Int = 0,
        runCount: Int = 0,
        originalCount: Int = 0,
        finalCount: Int = 0,
        recentRuns: [ArchiveRunSummary] = [],
        recentBatches: [ArchiveCollectionSummary] = []
    ) {
        self.batchCount = batchCount
        self.runCount = runCount
        self.originalCount = originalCount
        self.finalCount = finalCount
        self.recentRuns = recentRuns
        self.recentBatches = recentBatches
    }
}

public struct ArchiveCollectionSummary: Equatable {
    public let id: String
    public let targetIssue: String
    public let source: String
    public let count: Int

    public init(id: String, targetIssue: String, source: String, count: Int) {
        self.id = id
        self.targetIssue = targetIssue
        self.source = source
        self.count = count
    }
}

public struct ArchiveCollectionDetail: Equatable {
    public let summary: ArchiveCollectionSummary
    public let rawText: String?
    public let groups: [Pair<[Int], [Int]>]

    public init(summary: ArchiveCollectionSummary, rawText: String?, groups: [Pair<[Int], [Int]>]) {
        self.summary = summary
        self.rawText = rawText
        self.groups = groups
    }
}

public struct ArchiveEntrySummary: Equatable {
    public let stage: String
    public let reds: [Int]?
    public let blues: [Int]?
    public let rejection: String?
    public let timing: String
    public let edited: Bool

    public init(
        stage: String,
        reds: [Int]?,
        blues: [Int]?,
        rejection: String?,
        timing: String,
        edited: Bool
    ) {
        self.stage = stage
        self.reds = reds
        self.blues = blues
        self.rejection = rejection
        self.timing = timing
        self.edited = edited
    }
}

public struct ArchiveRunDetail: Equatable {
    public let id: String
    public let targetIssue: String
    public let provider: String
    public let model: String
    public let status: String
    public let finishReason: String?
    public let rejectionJson: String
    public let entries: [ArchiveEntrySummary]

    public init(
        id: String,
        targetIssue: String,
        provider: String,
        model: String,
        status: String,
        finishReason: String?,
        rejectionJson: String,
        entries: [ArchiveEntrySummary]
    ) {
        self.id = id
        self.targetIssue = targetIssue
        self.provider = provider
        self.model = model
        self.status = status
        self.finishReason = finishReason
        self.rejectionJson = rejectionJson
        self.entries = entries
    }
}

/// Phase 1 has no trusted draw-time authority. Local absence never establishes pre-draw eligibility.
public enum ArchiveTimingPolicy {
    public static func classify(hasKnownDraw: Bool) -> ArchiveTiming {
        hasKnownDraw ? .POST_DRAW : .INSUFFICIENT_TIMING_EVIDENCE
    }
}
