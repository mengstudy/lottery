package com.lottery.analyzer.data.model

import com.lottery.analyzer.data.engine.WindowFrequencyStats
import com.lottery.analyzer.data.engine.WindowStrategy

data class AiWindowOptions(val enabled: Boolean = true, val periods: Int = 50, val strategy: WindowStrategy = WindowStrategy.BALANCED)
data class AiWindowContext(val stats: WindowFrequencyStats, val strategy: WindowStrategy)

data class AiRecommendationRequest(
    val config: AiConfig,
    val lotteryType: LotteryType,
    val analysis: IssueAnalysis,
    val targetNextIssue: String,
    val mode: AiAnalysisMode,
    val userSelection: Set<Int>,
    val topOtherBalls: List<Pair<Int, Int>> = emptyList(),
    val topOtherBlues: List<Pair<Int, Int>> = emptyList(),
    val otherBets: List<List<Int>> = emptyList(),
    val otherCompleteBets: List<Pair<List<Int>, List<Int>>> = emptyList(),
    val betCount: Int = 3,
    val kl8PlayType: Kl8PlayType = Kl8PlayType.XUAN_TEN,
    val digit3PlayType: Digit3PlayType = Digit3PlayType.DIRECT,
    val windowContext: AiWindowContext? = null,
    val preparedPrompt: AiPromptContent? = null,
    val memoryContext: LearningContext? = null,
    val selectionContext: CandidateSelectionContext? = null,
    /** Local candidates supplied as references while AI remains free to remix numbers. */
    val localReferenceContext: CandidateSelectionContext? = null
)

interface AiRecommendationClient {
    suspend fun generateRecommendation(request: AiRecommendationRequest): Result<AiRecommendationResult>
}

/**
 * 支持的 AI 平台预设
 */
enum class AiProvider(
    val title: String,
    val defaultBaseUrl: String,
    val defaultModel: String,
    val note: String
) {
    DEEPSEEK(
        title = "DeepSeek (深度求索)",
        defaultBaseUrl = "https://api.deepseek.com/v1",
        defaultModel = "deepseek-chat",
        note = "性价比与推理能力极强，推荐使用"
    ),
    SILICONFLOW(
        title = "硅基流动 (SiliconFlow)",
        defaultBaseUrl = "https://api.siliconflow.cn/v1",
        defaultModel = "deepseek-ai/DeepSeek-V3",
        note = "支持主流高并发开箱即用"
    ),
    QWEN(
        title = "阿里通义千问 (DashScope)",
        defaultBaseUrl = "https://dashscope.aliyuncs.com/compatible-mode/v1",
        defaultModel = "qwen-plus",
        note = "阿里云通义千问兼容接口"
    ),
    TELEAI(
        title = "中国电信星辰 (TeleAI)",
        defaultBaseUrl = "https://api-maas.teleai.com.cn/v1",
        defaultModel = "Xing4.1-Preview",
        note = "天翼AI开放平台星辰大模型，兼容 OpenAI 规范"
    ),
    OPENAI(
        title = "OpenAI 官方",
        defaultBaseUrl = "https://api.openai.com/v1",
        defaultModel = "gpt-4o-mini",
        note = "官方 OpenAI 接口 (需要外网环境)"
    ),
    CUSTOM(
        title = "自定义 (OpenAI 协议)",
        defaultBaseUrl = "https://api.openai.com/v1",
        defaultModel = "gpt-3.5-turbo",
        note = "任意兼容 OpenAI 规范的第三方中转 API"
    )
}

/**
 * AI 参数配置
 */
data class AiConfig(
    val provider: AiProvider = AiProvider.DEEPSEEK,
    val baseUrl: String = AiProvider.DEEPSEEK.defaultBaseUrl,
    val apiKey: String = "",
    val modelName: String = AiProvider.DEEPSEEK.defaultModel,
    val temperature: Float = 0.7f
)

/**
 * 模型管理列表中的单条模型档案（不含明文 API Key）
 */
data class AiModelProfile(
    val id: String,
    val alias: String,
    val provider: AiProvider,
    val baseUrl: String,
    val modelName: String,
    val temperature: Float = 0.7f,
    val hasApiKey: Boolean = false,
    val updatedAtEpoch: Long = 0L
)

/**
 * 模型管理列表整体状态（含默认主模型与备用模型指针）
 */
data class AiModelRegistryState(
    val profiles: List<AiModelProfile> = emptyList(),
    val defaultProfileId: String? = null,
    val backupProfileId: String? = null
) {
    val defaultProfile: AiModelProfile?
        get() = profiles.firstOrNull { it.id == defaultProfileId }
    val backupProfile: AiModelProfile?
        get() = profiles.firstOrNull { it.id == backupProfileId && it.id != defaultProfileId }
}

/**
 * AI 分析推荐模式
 */
enum class AiAnalysisMode(val title: String, val desc: String) {
    FULL_RECOMMEND(
        title = "全盘遗漏综合推演",
        desc = "结合最新形态指标、0~9+遗漏层级与冷热号，由AI自主推演出推荐方案"
    ),
    HEART_FUSION(
        title = "心水与他人频次融合推演",
        desc = "以心水为核心，融入他人热号并严格防撞号（与他人重复度限制 1~4 码）"
    ),
    DIAGNOSE_SELECTION(
        title = "自选方案 AI 诊断与评估",
        desc = "对您当前自选的心水号码进行和值、奇偶及遗漏层级健康度诊断，并给出微调优化建议"
    ),
    LOCAL_RECOMMEND_FUSION(
        title = "本地推荐 + 心水/他人频次融合",
        desc = "本地生成参考组合，AI结合心水与他人号码频次重新组合；结果由本地规则校验"
    )
}

/**
 * AI 返回的推荐结果
 */
data class AiRecommendationResult(
    val mode: AiAnalysisMode,
    val targetIssue: String = "",
    val rawResponse: String,
    val analysisText: String,
    val recommendedBets: List<Pair<List<Int>, List<Int>>>, // (红球, 蓝球)
    val strategySummary: String,
    val lotteryType: LotteryType = LotteryType.SSQ,
    val kl8PlayType: Kl8PlayType? = null,
    val digit3PlayType: Digit3PlayType? = null,
    val requestedCount: Int = 0,
    val parsedCount: Int = 0,
    val rejectionReasons: Map<String, Int> = emptyMap(),
    val windowContext: AiWindowContext? = null,
    val baseIssue: String = "",
    val providerName: String = "",
    val modelName: String = "",
    val candidateAudit: List<ArchivedCandidate> = emptyList(),
    val finishReason: String? = null,
    val archiveRunId: String? = null,
    val archiveEntryIds: List<String> = emptyList(),
    val responseReceivedAtEpoch: Long? = null,
    val memoryContext: LearningContext? = null,
    val selectionContext: CandidateSelectionContext? = null,
    val localReferenceContext: CandidateSelectionContext? = null,
    val failoverNote: String? = null
)
