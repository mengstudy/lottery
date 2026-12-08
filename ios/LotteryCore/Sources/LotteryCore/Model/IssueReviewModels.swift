import Foundation

/// 逐期复盘可供选择的期号概要
public struct IssueReviewOption: Equatable {
    public let issue: String
    public let hasDraw: Bool
    public let drawDate: String?
    public let hasCollection: Bool
    public let hasAiRun: Bool
    public let hasUserFinal: Bool

    public init(
        issue: String,
        hasDraw: Bool,
        drawDate: String? = nil,
        hasCollection: Bool = false,
        hasAiRun: Bool = false,
        hasUserFinal: Bool = false
    ) {
        self.issue = issue
        self.hasDraw = hasDraw
        self.drawDate = drawDate
        self.hasCollection = hasCollection
        self.hasAiRun = hasAiRun
        self.hasUserFinal = hasUserFinal
    }
}

/// 复盘对照中的单条号码方案
public struct IssueReviewItem: Equatable {
    public let id: String
    /// COLLECTED, LOCAL_CANDIDATE, AI_ORIGINAL, USER_FINAL, USER_PREDICTION
    public let stage: String
    public let label: String
    public let reds: [Int]
    public let blues: [Int]
    public let kind: PredictionKind
    public let playType: Kl8PlayType?
    public let redHits: Int?
    public let blueHits: Int?
    public let hitReds: Set<Int>
    public let hitBlues: Set<Int>
    public let isRejected: Bool
    public let rejectionReason: String?
    public let timingStatus: String
    public let parentEntryId: String?
    public let edited: Bool
    public let prizeSummary: String?
    public let isWon: Bool
    public let strategyId: String?
    public let createdAtEpoch: Int64

    public init(
        id: String,
        stage: String,
        label: String,
        reds: [Int],
        blues: [Int],
        kind: PredictionKind,
        playType: Kl8PlayType?,
        redHits: Int?,
        blueHits: Int?,
        hitReds: Set<Int>,
        hitBlues: Set<Int>,
        isRejected: Bool = false,
        rejectionReason: String? = nil,
        timingStatus: String = ArchiveTiming.INSUFFICIENT_TIMING_EVIDENCE.rawValue,
        parentEntryId: String? = nil,
        edited: Bool = false,
        prizeSummary: String? = nil,
        isWon: Bool = false,
        strategyId: String? = nil,
        createdAtEpoch: Int64 = 0
    ) {
        self.id = id
        self.stage = stage
        self.label = label
        self.reds = reds
        self.blues = blues
        self.kind = kind
        self.playType = playType
        self.redHits = redHits
        self.blueHits = blueHits
        self.hitReds = hitReds
        self.hitBlues = hitBlues
        self.isRejected = isRejected
        self.rejectionReason = rejectionReason
        self.timingStatus = timingStatus
        self.parentEntryId = parentEntryId
        self.edited = edited
        self.prizeSummary = prizeSummary
        self.isWon = isWon
        self.strategyId = strategyId
        self.createdAtEpoch = createdAtEpoch
    }
}

/// 改号前后差异与命中影响对比
public struct IssueEditComparison: Equatable {
    public let finalItem: IssueReviewItem
    public let originalItem: IssueReviewItem
    public let addedReds: [Int]
    public let removedReds: [Int]
    public let addedBlues: [Int]
    public let removedBlues: [Int]
    public let redHitDelta: Int?
    public let blueHitDelta: Int?

    public init(
        finalItem: IssueReviewItem,
        originalItem: IssueReviewItem,
        addedReds: [Int],
        removedReds: [Int],
        addedBlues: [Int],
        removedBlues: [Int],
        redHitDelta: Int?,
        blueHitDelta: Int?
    ) {
        self.finalItem = finalItem
        self.originalItem = originalItem
        self.addedReds = addedReds
        self.removedReds = removedReds
        self.addedBlues = addedBlues
        self.removedBlues = removedBlues
        self.redHitDelta = redHitDelta
        self.blueHitDelta = blueHitDelta
    }
}

/// 单期开奖复盘完整聚合数据
public struct IssueReviewDetail: Equatable {
    public let lotteryType: LotteryType
    public let issue: String
    public let drawRecord: LotteryRecord?
    public let drawRevision: String?
    public let collectedItems: [IssueReviewItem]
    public let localCandidates: [IssueReviewItem]
    public let aiOriginalItems: [IssueReviewItem]
    public let userFinalItems: [IssueReviewItem]
    public let editComparisons: [IssueEditComparison]

    public init(
        lotteryType: LotteryType,
        issue: String,
        drawRecord: LotteryRecord?,
        drawRevision: String?,
        collectedItems: [IssueReviewItem],
        localCandidates: [IssueReviewItem],
        aiOriginalItems: [IssueReviewItem],
        userFinalItems: [IssueReviewItem],
        editComparisons: [IssueEditComparison]
    ) {
        self.lotteryType = lotteryType
        self.issue = issue
        self.drawRecord = drawRecord
        self.drawRevision = drawRevision
        self.collectedItems = collectedItems
        self.localCandidates = localCandidates
        self.aiOriginalItems = aiOriginalItems
        self.userFinalItems = userFinalItems
        self.editComparisons = editComparisons
    }
}
