import Foundation

public struct AiWindowOptions: Equatable {
    public let enabled: Bool
    public let periods: Int
    public let strategy: WindowStrategy

    public init(enabled: Bool = true, periods: Int = 50, strategy: WindowStrategy = .BALANCED) {
        self.enabled = enabled
        self.periods = periods
        self.strategy = strategy
    }
}

public struct AiWindowContext: Equatable {
    public let stats: WindowFrequencyStats
    public let strategy: WindowStrategy

    public init(stats: WindowFrequencyStats, strategy: WindowStrategy) {
        self.stats = stats
        self.strategy = strategy
    }
}

public struct AiRecommendationRequest: Equatable {
    public let config: AiConfig
    public let lotteryType: LotteryType
    public let analysis: IssueAnalysis
    public let targetNextIssue: String
    public let mode: AiAnalysisMode
    public let userSelection: Set<Int>
    public let topOtherBalls: [Pair<Int, Int>]
    public let topOtherBlues: [Pair<Int, Int>]
    public let otherBets: [[Int]]
    public let otherCompleteBets: [Pair<[Int], [Int]>]
    public let betCount: Int
    public let kl8PlayType: Kl8PlayType
    public let digit3PlayType: Digit3PlayType
    public let windowContext: AiWindowContext?
    public let preparedPrompt: AiPromptContent?
    public let memoryContext: LearningContext?
    public let selectionContext: CandidateSelectionContext?

    public init(
        config: AiConfig,
        lotteryType: LotteryType,
        analysis: IssueAnalysis,
        targetNextIssue: String,
        mode: AiAnalysisMode,
        userSelection: Set<Int>,
        topOtherBalls: [Pair<Int, Int>] = [],
        topOtherBlues: [Pair<Int, Int>] = [],
        otherBets: [[Int]] = [],
        otherCompleteBets: [Pair<[Int], [Int]>] = [],
        betCount: Int = 3,
        kl8PlayType: Kl8PlayType = .XUAN_TEN,
        digit3PlayType: Digit3PlayType = .DIRECT,
        windowContext: AiWindowContext? = nil,
        preparedPrompt: AiPromptContent? = nil,
        memoryContext: LearningContext? = nil,
        selectionContext: CandidateSelectionContext? = nil
    ) {
        self.config = config
        self.lotteryType = lotteryType
        self.analysis = analysis
        self.targetNextIssue = targetNextIssue
        self.mode = mode
        self.userSelection = userSelection
        self.topOtherBalls = topOtherBalls
        self.topOtherBlues = topOtherBlues
        self.otherBets = otherBets
        self.otherCompleteBets = otherCompleteBets
        self.betCount = betCount
        self.kl8PlayType = kl8PlayType
        self.digit3PlayType = digit3PlayType
        self.windowContext = windowContext
        self.preparedPrompt = preparedPrompt
        self.memoryContext = memoryContext
        self.selectionContext = selectionContext
    }
}

/// AI 推荐客户端。Kotlin 的 `suspend fun ...: Result<T>` 映射为 `async throws`。
public protocol AiRecommendationClient {
    func generateRecommendation(request: AiRecommendationRequest) async throws -> AiRecommendationResult
}

/// 支持的 AI 平台预设
public enum AiProvider: String, CaseIterable {
    case DEEPSEEK = "DEEPSEEK"
    case SILICONFLOW = "SILICONFLOW"
    case QWEN = "QWEN"
    case TELEAI = "TELEAI"
    case OPENAI = "OPENAI"
    case CUSTOM = "CUSTOM"

    private struct Spec {
        let title: String
        let defaultBaseUrl: String
        let defaultModel: String
        let note: String
    }

    private var spec: Spec {
        switch self {
        case .DEEPSEEK:
            return Spec(
                title: "DeepSeek (深度求索)",
                defaultBaseUrl: "https://api.deepseek.com/v1",
                defaultModel: "deepseek-chat",
                note: "性价比与推理能力极强，推荐使用"
            )
        case .SILICONFLOW:
            return Spec(
                title: "硅基流动 (SiliconFlow)",
                defaultBaseUrl: "https://api.siliconflow.cn/v1",
                defaultModel: "deepseek-ai/DeepSeek-V3",
                note: "支持主流高并发开箱即用"
            )
        case .QWEN:
            return Spec(
                title: "阿里通义千问 (DashScope)",
                defaultBaseUrl: "https://dashscope.aliyuncs.com/compatible-mode/v1",
                defaultModel: "qwen-plus",
                note: "阿里云通义千问兼容接口"
            )
        case .TELEAI:
            return Spec(
                title: "中国电信星辰 (TeleAI)",
                defaultBaseUrl: "https://api-maas.teleai.com.cn/v1",
                defaultModel: "Xing4.1-Preview",
                note: "天翼AI开放平台星辰大模型，兼容 OpenAI 规范"
            )
        case .OPENAI:
            return Spec(
                title: "OpenAI 官方",
                defaultBaseUrl: "https://api.openai.com/v1",
                defaultModel: "gpt-4o-mini",
                note: "官方 OpenAI 接口 (需要外网环境)"
            )
        case .CUSTOM:
            return Spec(
                title: "自定义 (OpenAI 协议)",
                defaultBaseUrl: "https://api.openai.com/v1",
                defaultModel: "gpt-3.5-turbo",
                note: "任意兼容 OpenAI 规范的第三方中转 API"
            )
        }
    }

    public var title: String { spec.title }
    public var defaultBaseUrl: String { spec.defaultBaseUrl }
    public var defaultModel: String { spec.defaultModel }
    public var note: String { spec.note }
}

/// AI 参数配置
public struct AiConfig: Equatable {
    public let provider: AiProvider
    public let baseUrl: String
    public let apiKey: String
    public let modelName: String
    public let temperature: Float

    public init(
        provider: AiProvider = .DEEPSEEK,
        baseUrl: String = AiProvider.DEEPSEEK.defaultBaseUrl,
        apiKey: String = "",
        modelName: String = AiProvider.DEEPSEEK.defaultModel,
        temperature: Float = 0.7
    ) {
        self.provider = provider
        self.baseUrl = baseUrl
        self.apiKey = apiKey
        self.modelName = modelName
        self.temperature = temperature
    }
}

/// 模型管理列表中的单条模型档案（不含明文 API Key）
public struct AiModelProfile: Equatable {
    public let id: String
    public let alias: String
    public let provider: AiProvider
    public let baseUrl: String
    public let modelName: String
    public let temperature: Float
    public let hasApiKey: Bool
    public let updatedAtEpoch: Int64

    public init(
        id: String,
        alias: String,
        provider: AiProvider,
        baseUrl: String,
        modelName: String,
        temperature: Float = 0.7,
        hasApiKey: Bool = false,
        updatedAtEpoch: Int64 = 0
    ) {
        self.id = id
        self.alias = alias
        self.provider = provider
        self.baseUrl = baseUrl
        self.modelName = modelName
        self.temperature = temperature
        self.hasApiKey = hasApiKey
        self.updatedAtEpoch = updatedAtEpoch
    }
}

/// 模型管理列表整体状态（含默认主模型与备用模型指针）
public struct AiModelRegistryState: Equatable {
    public let profiles: [AiModelProfile]
    public let defaultProfileId: String?
    public let backupProfileId: String?

    public init(
        profiles: [AiModelProfile] = [],
        defaultProfileId: String? = nil,
        backupProfileId: String? = nil
    ) {
        self.profiles = profiles
        self.defaultProfileId = defaultProfileId
        self.backupProfileId = backupProfileId
    }

    public var defaultProfile: AiModelProfile? {
        profiles.first { $0.id == defaultProfileId }
    }

    public var backupProfile: AiModelProfile? {
        profiles.first { $0.id == backupProfileId && $0.id != defaultProfileId }
    }
}

/// AI 分析推荐模式
public enum AiAnalysisMode: String, CaseIterable {
    case FULL_RECOMMEND = "FULL_RECOMMEND"
    case HEART_FUSION = "HEART_FUSION"
    case DIAGNOSE_SELECTION = "DIAGNOSE_SELECTION"

    private struct Spec {
        let title: String
        let desc: String
    }

    private var spec: Spec {
        switch self {
        case .FULL_RECOMMEND:
            return Spec(
                title: "全盘遗漏综合推演",
                desc: "结合最新形态指标、0~9+遗漏层级与冷热号，由AI自主推演出推荐方案"
            )
        case .HEART_FUSION:
            return Spec(
                title: "心水与他人频次融合推演",
                desc: "以心水为核心，融入他人热号并严格防撞号（与他人重复度限制 1~4 码）"
            )
        case .DIAGNOSE_SELECTION:
            return Spec(
                title: "自选方案 AI 诊断与评估",
                desc: "对您当前自选的心水号码进行和值、奇偶及遗漏层级健康度诊断，并给出微调优化建议"
            )
        }
    }

    public var title: String { spec.title }
    public var desc: String { spec.desc }
}

/// AI 返回的推荐结果
public struct AiRecommendationResult: Equatable {
    public let mode: AiAnalysisMode
    public let targetIssue: String
    public let rawResponse: String
    public let analysisText: String
    /// (红球, 蓝球)
    public let recommendedBets: [Pair<[Int], [Int]>]
    public let strategySummary: String
    public let lotteryType: LotteryType
    public let kl8PlayType: Kl8PlayType?
    public let digit3PlayType: Digit3PlayType?
    public let requestedCount: Int
    public let parsedCount: Int
    public let rejectionReasons: OrderedMap<String, Int>
    public let windowContext: AiWindowContext?
    public let baseIssue: String
    public let providerName: String
    public let modelName: String
    public let candidateAudit: [ArchivedCandidate]
    public let finishReason: String?
    public let archiveRunId: String?
    public let archiveEntryIds: [String]
    public let responseReceivedAtEpoch: Int64?
    public let memoryContext: LearningContext?
    public let selectionContext: CandidateSelectionContext?
    public let failoverNote: String?

    public init(
        mode: AiAnalysisMode,
        targetIssue: String = "",
        rawResponse: String,
        analysisText: String,
        recommendedBets: [Pair<[Int], [Int]>],
        strategySummary: String,
        lotteryType: LotteryType = .SSQ,
        kl8PlayType: Kl8PlayType? = nil,
        digit3PlayType: Digit3PlayType? = nil,
        requestedCount: Int = 0,
        parsedCount: Int = 0,
        rejectionReasons: OrderedMap<String, Int> = OrderedMap(),
        windowContext: AiWindowContext? = nil,
        baseIssue: String = "",
        providerName: String = "",
        modelName: String = "",
        candidateAudit: [ArchivedCandidate] = [],
        finishReason: String? = nil,
        archiveRunId: String? = nil,
        archiveEntryIds: [String] = [],
        responseReceivedAtEpoch: Int64? = nil,
        memoryContext: LearningContext? = nil,
        selectionContext: CandidateSelectionContext? = nil,
        failoverNote: String? = nil
    ) {
        self.mode = mode
        self.targetIssue = targetIssue
        self.rawResponse = rawResponse
        self.analysisText = analysisText
        self.recommendedBets = recommendedBets
        self.strategySummary = strategySummary
        self.lotteryType = lotteryType
        self.kl8PlayType = kl8PlayType
        self.digit3PlayType = digit3PlayType
        self.requestedCount = requestedCount
        self.parsedCount = parsedCount
        self.rejectionReasons = rejectionReasons
        self.windowContext = windowContext
        self.baseIssue = baseIssue
        self.providerName = providerName
        self.modelName = modelName
        self.candidateAudit = candidateAudit
        self.finishReason = finishReason
        self.archiveRunId = archiveRunId
        self.archiveEntryIds = archiveEntryIds
        self.responseReceivedAtEpoch = responseReceivedAtEpoch
        self.memoryContext = memoryContext
        self.selectionContext = selectionContext
        self.failoverNote = failoverNote
    }
}
