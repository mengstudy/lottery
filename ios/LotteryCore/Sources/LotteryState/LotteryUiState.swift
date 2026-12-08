import Foundation
import LotteryCore

/// 界面状态快照（对应 Android `LotteryUiState`）。
/// 所有字段都有默认值，状态层通过"拷贝 + 改字段"的方式演进，UI 只读不写。
public struct LotteryUiState: Equatable {
    public var currentType: LotteryType = .SSQ
    public var recordsDesc: [LotteryRecord] = []
    public var currentIssue: String = ""
    public var analysis: IssueAnalysis?
    public var isLoading: Bool = false
    public var isSyncing: Bool = false
    public var isSyncingAll: Bool = false
    public var syncAllProgress: String?
    public var errorMessage: String?
    public var syncMessage: String?
    // 心水红球与他人频次比对状态
    public var myHeartBalls: Set<Int> = []
    public var collectedBallsText: String = ""
    public var isParsingCollectedText: Bool = false
    public var frequencyResult: FrequencyAnalysisResult = FrequencyAnalysisResult(
        validGroupsCount: 0,
        frequencyMap: OrderedMap<Int, Int>(),
        sortedByFreq: []
    )
    public var heartBallDistributions: [HeartBallLevelDistribution] = []
    // 预测与选号策略记录状态
    public var nextIssueTarget: String = ""
    public var predictionRecords: [PredictionVerificationResult] = []
    public var predictionTotalCount: Int = 0
    public var predictionCurrentPage: Int = 0
    public var predictionPageSize: Int = 10
    public var predictionFeedback: String?
    public var predictionFeedbackId: Int64 = 0
    public var syncMessageId: Int64 = 0
    public var pendingPredictions: [PredictionDraft] = []
    public var pendingEditedAtEpoch: Int64?
    public var pendingTargetIssue: String = ""
    public var isSavingPrediction: Bool = false
    public var predictionSaveError: String?
    // AI 大模型状态
    public var aiConfig: AiConfig = AiConfig()
    public var modelRegistry: AiModelRegistryState = AiModelRegistryState()
    public var backupAiConfig: AiConfig?
    public var aiFailoverNotice: String?
    public var isAiLoading: Bool = false
    public var aiResult: AiRecommendationResult?
    public var aiWindowOptions: AiWindowOptions = AiWindowOptions()
    public var aiMemoryOptions: AiMemoryOptions = AiMemoryOptions()
    public var performanceReport: PerformanceReport = PerformanceReport()
    public var settlementResult: SettlementResult = SettlementResult()
    public var isSettlingArchive: Bool = false
    public var memoryArchive: MemoryArchiveOverview = MemoryArchiveOverview()
    public var memoryArchiveError: String?
    public var memoryArchiveDetail: ArchiveRunDetail?
    public var memoryCollectionDetail: ArchiveCollectionDetail?
    public var aiError: String?
    public var aiTestMessage: String?
    public var showAiSettingsDialog: Bool = false
    public var showLogDialog: Bool = false
    // 关于与版本更新状态
    public var showAboutDialog: Bool = false
    public var isCheckingUpdate: Bool = false
    public var updateCheckResult: AppUpdateCheckResult?
    // 缩水与旋转矩阵状态
    public var kl8PlayType: Kl8PlayType = .XUAN_TEN
    public var digit3PlayType: Digit3PlayType = .DIRECT
    public var shrinkSelectedBalls: Set<Int> = []
    public var shrinkConfig: ShrinkFilterConfig = ShrinkFilterConfig()
    public var shrinkResult: ShrinkResult?
    public var isShrinking: Bool = false
    // 全景网格走势图状态
    public var trendMatrixLimit: Int = 30
    public var trendDescOrder: Bool = false
    public var trendMatrixData: TrendMatrixData?
    public var isTrendLoading: Bool = false
    // 逐期开奖复盘状态
    public var showIssueReviewDialog: Bool = false
    public var isReviewLoading: Bool = false
    public var reviewOptions: [IssueReviewOption] = []
    public var selectedReviewIssue: String?
    public var issueReviewDetail: IssueReviewDetail?
    public var issueReviewError: String?
    public var dashboardIssueReview: IssueReviewDetail?
    // 数据备份与迁移状态
    public var isBackupBusy: Bool = false
    public var pendingBackupSummary: ArchiveBackupSummary?
    public var pendingBackupRawJson: String?
    public var backupMessage: String?
    public var backupError: String?

    public init() {}
}

extension ShrinkFilterConfig {
    /// 等价于 Kotlin 的 `copy(kl8PlayType = playType)`。
    func settingKl8PlayType(_ playType: Kl8PlayType) -> ShrinkFilterConfig {
        ShrinkFilterConfig(
            enableSumFilter: enableSumFilter,
            sumMin: sumMin,
            sumMax: sumMax,
            enableOddEvenFilter: enableOddEvenFilter,
            allowedOddCounts: allowedOddCounts,
            enableConsecutiveFilter: enableConsecutiveFilter,
            allowedConsecutiveCounts: allowedConsecutiveCounts,
            enableSameTailFilter: enableSameTailFilter,
            requireSameTail: requireSameTail,
            enableSpanFilter: enableSpanFilter,
            spanMin: spanMin,
            spanMax: spanMax,
            enableRepeatFilter: enableRepeatFilter,
            allowedRepeatCounts: allowedRepeatCounts,
            enableExcludeHistory: enableExcludeHistory,
            wheelMode: wheelMode,
            kl8PlayType: playType,
            digit3PlayType: digit3PlayType
        )
    }

    /// 等价于 Kotlin 的 `copy(digit3PlayType = playType)`。
    func settingDigit3PlayType(_ playType: Digit3PlayType) -> ShrinkFilterConfig {
        ShrinkFilterConfig(
            enableSumFilter: enableSumFilter,
            sumMin: sumMin,
            sumMax: sumMax,
            enableOddEvenFilter: enableOddEvenFilter,
            allowedOddCounts: allowedOddCounts,
            enableConsecutiveFilter: enableConsecutiveFilter,
            allowedConsecutiveCounts: allowedConsecutiveCounts,
            enableSameTailFilter: enableSameTailFilter,
            requireSameTail: requireSameTail,
            enableSpanFilter: enableSpanFilter,
            spanMin: spanMin,
            spanMax: spanMax,
            enableRepeatFilter: enableRepeatFilter,
            allowedRepeatCounts: allowedRepeatCounts,
            enableExcludeHistory: enableExcludeHistory,
            wheelMode: wheelMode,
            kl8PlayType: kl8PlayType,
            digit3PlayType: playType
        )
    }
}
