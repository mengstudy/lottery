package com.lottery.analyzer.ui.viewmodel

import android.app.Application
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.SavedStateHandle
import com.lottery.analyzer.data.model.*
import com.lottery.analyzer.data.update.AppUpdateCheckResult
import com.lottery.analyzer.data.update.AppUpdateChecker
import com.lottery.analyzer.data.db.AiSettingsStore
import com.lottery.analyzer.data.repository.LotteryRepositoryContract
import java.time.Instant
import androidx.lifecycle.viewModelScope
import com.lottery.analyzer.data.ai.AiLotteryService
import com.lottery.analyzer.data.ai.AiAnalysisFactsBuilder
import com.lottery.analyzer.data.ai.ArchivedAiRecommendationClient
import com.lottery.analyzer.data.db.MemoryArchiveStore
import com.lottery.analyzer.data.db.AndroidMemoryArchiveStore
import com.lottery.analyzer.data.db.ArchiveProcessSession
import com.lottery.analyzer.data.engine.WindowStrategy
import com.lottery.analyzer.data.engine.CandidatePoolEngine
import com.lottery.analyzer.data.db.AiConfigPreferences
import com.lottery.analyzer.data.model.AiAnalysisMode
import com.lottery.analyzer.data.model.AiConfig
import com.lottery.analyzer.data.model.AiProvider
import com.lottery.analyzer.data.model.AiRecommendationResult
import com.lottery.analyzer.data.model.FrequencyAnalysisResult
import com.lottery.analyzer.data.model.HeartBallLevelDistribution
import com.lottery.analyzer.data.model.IssueAnalysis
import com.lottery.analyzer.data.model.LotteryRecord
import com.lottery.analyzer.data.model.Kl8PlayType
import com.lottery.analyzer.data.model.LotteryType
import com.lottery.analyzer.data.model.PredictionRecord
import com.lottery.analyzer.data.model.PredictionVerificationResult
import com.lottery.analyzer.data.model.ShrinkFilterConfig
import com.lottery.analyzer.data.model.ShrinkResult
import com.lottery.analyzer.data.model.TrendMatrixData
import com.lottery.analyzer.data.model.WheelGuaranteeMode
import com.lottery.analyzer.data.repository.LotteryRepository
import com.lottery.analyzer.util.AppLogger
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import com.lottery.analyzer.data.model.NextIssuePolicy
import java.util.Locale

data class LotteryUiState(
    val currentType: LotteryType = LotteryType.SSQ,
    val recordsDesc: List<LotteryRecord> = emptyList(),
    val currentIssue: String = "",
    val analysis: IssueAnalysis? = null,
    val isLoading: Boolean = false,
    val isSyncing: Boolean = false,
    val isSyncingAll: Boolean = false,
    val syncAllProgress: String? = null,
    val errorMessage: String? = null,
    val syncMessage: String? = null,
    // 心水红球与他人频次比对状态
    val myHeartBalls: Set<Int> = emptySet(),
    val collectedBallsText: String = "",
    val isParsingCollectedText: Boolean = false,
    val frequencyResult: FrequencyAnalysisResult = FrequencyAnalysisResult(0, emptyMap(), emptyList()),
    val heartBallDistributions: List<HeartBallLevelDistribution> = emptyList(),
    // 预测与选号策略记录状态
    val nextIssueTarget: String = "",
    val predictionRecords: List<PredictionVerificationResult> = emptyList(),
    val predictionTotalCount: Int = 0,
    val predictionCurrentPage: Int = 0,
    val predictionPageSize: Int = 10,
    val predictionFeedback: String? = null,
    val predictionFeedbackId: Long = 0,
    val syncMessageId: Long = 0,
    val pendingPredictions: List<PredictionDraft> = emptyList(),
    val pendingEditedAtEpoch: Long? = null,
    val pendingTargetIssue: String = "",
    val isSavingPrediction: Boolean = false,
    val predictionSaveError: String? = null,
    // AI 大模型状态
    val aiConfig: AiConfig = AiConfig(),
    val modelRegistry: AiModelRegistryState = AiModelRegistryState(),
    val backupAiConfig: AiConfig? = null,
    val aiFailoverNotice: String? = null,
    val isAiLoading: Boolean = false,
    val aiResult: AiRecommendationResult? = null,
    val aiWindowOptions: AiWindowOptions = AiWindowOptions(),
    val aiMemoryOptions: AiMemoryOptions = AiMemoryOptions(),
    val performanceReport: PerformanceReport = PerformanceReport(),
    val settlementResult: SettlementResult = SettlementResult(),
    val isSettlingArchive: Boolean = false,
    val memoryArchive: MemoryArchiveOverview = MemoryArchiveOverview(),
    val memoryArchiveError: String? = null,
    val memoryArchiveDetail: ArchiveRunDetail? = null,
    val memoryCollectionDetail: ArchiveCollectionDetail? = null,
    val aiError: String? = null,
    val aiTestMessage: String? = null,
    val showAiSettingsDialog: Boolean = false,
    val showLogDialog: Boolean = false,
    // 关于与版本更新状态
    val showAboutDialog: Boolean = false,
    val isCheckingUpdate: Boolean = false,
    val updateCheckResult: AppUpdateCheckResult? = null,
    // 缩水与旋转矩阵状态
    val kl8PlayType: Kl8PlayType = Kl8PlayType.XUAN_TEN,
    val digit3PlayType: Digit3PlayType = Digit3PlayType.DIRECT,
    val shrinkSelectedBalls: Set<Int> = emptySet(),
    val shrinkConfig: ShrinkFilterConfig = ShrinkFilterConfig(),
    val shrinkResult: ShrinkResult? = null,
    val isShrinking: Boolean = false,
    // 全景网格走势图状态
    val trendMatrixLimit: Int = 30,
    val trendDescOrder: Boolean = false,
    val trendMatrixData: TrendMatrixData? = null,
    val isTrendLoading: Boolean = false,
    // 逐期开奖复盘状态 (v1.0.8)
    val showIssueReviewDialog: Boolean = false,
    val isReviewLoading: Boolean = false,
    val reviewOptions: List<IssueReviewOption> = emptyList(),
    val selectedReviewIssue: String? = null,
    val issueReviewDetail: IssueReviewDetail? = null,
    val issueReviewError: String? = null,
    val dashboardIssueReview: IssueReviewDetail? = null,
    // 数据备份与迁移状态
    val isBackupBusy: Boolean = false,
    val pendingBackupSummary: ArchiveBackupSummary? = null,
    val pendingBackupRawJson: String? = null,
    val backupMessage: String? = null,
    val backupError: String? = null
)

class LotteryViewModel @JvmOverloads constructor(
    application: Application,
    private val savedStateHandle: SavedStateHandle = SavedStateHandle(),
    private val repository: LotteryRepositoryContract = LotteryRepository(application),
    private val aiConfigPreferences: AiSettingsStore = AiConfigPreferences(application),
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val computeDispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val recommendationClient: AiRecommendationClient? = null,
    private val archiveStore: MemoryArchiveStore = AndroidMemoryArchiveStore(application),
    private val updateChecker: AppUpdateChecker = AppUpdateChecker()
) : AndroidViewModel(application) {

    private val aiService = AiLotteryService()
    private val _uiState = MutableStateFlow(LotteryUiState())
    val uiState: StateFlow<LotteryUiState> = _uiState.asStateFlow()
    private var switchJob: Job? = null
    private var syncJob: Job? = null
    private var shrinkJob: Job? = null
    private var aiJob: Job? = null
    private var aiTestJob: Job? = null
    private var aiGeneration = 0
    private var trendJob: Job? = null
    private var issueJob: Job? = null
    private var predictionJob: Job? = null
    private val configMutex = Mutex()
    private var configGeneration = 0
    private var switchGeneration = 0
    private var feedbackGeneration = 0L
    private var messageGeneration = 0L
    private var syncGeneration = 0
    private var trendGeneration = 0
    private var shrinkGeneration = 0
    private var parseJob: Job? = null
    private var textParsingGeneration = 0
    private var archiveRefreshGeneration = 0
    private var archiveRefreshJob: Job? = null
    private var archiveDetailGeneration = 0
    private var archiveDetailJob: Job? = null
    private var reviewGeneration = 0
    private var reviewJob: Job? = null
    private var dashboardReviewGeneration = 0
    private var dashboardReviewJob: Job? = null

    private data class RestoredInput(val hearts: Set<Int>, val shrink: Set<Int>, val text: String, val play: Kl8PlayType, val digit3Play: Digit3PlayType)

    init {
        _uiState.value = _uiState.value.copy(aiMemoryOptions = AiMemoryOptions(
            enabled=savedStateHandle.get<Boolean>("memoryEnabled")?:true,
            twoStage=savedStateHandle.get<Boolean>("twoStage")?:true,
            adaptive=savedStateHandle.get<Boolean>("adaptive")?:true,
            historyPeriods=(savedStateHandle.get<Int>("memoryPeriods")?:30).coerceIn(1,200),
            candidateCount=(savedStateHandle.get<Int>("candidateCount")?:16).coerceIn(12,20)))
        _uiState.value = _uiState.value.copy(aiWindowOptions = AiWindowOptions(
            enabled = savedStateHandle.get<Boolean>("aiWindowEnabled") ?: true,
            periods = (savedStateHandle.get<Int>("aiWindowPeriods") ?: 50).coerceIn(1, 1000),
            strategy = runCatching { WindowStrategy.valueOf(savedStateHandle.get<String>("aiWindowStrategy") ?: "BALANCED") }.getOrDefault(WindowStrategy.BALANCED)
        ))
        val restoredType = runCatching { LotteryType.valueOf(savedStateHandle.get<String>("type") ?: "SSQ") }.getOrDefault(LotteryType.SSQ)
        val restoredHearts = savedStateHandle.get<IntArray>("hearts")?.toSet().orEmpty()
        val restoredText = savedStateHandle.get<String>("collected").orEmpty()
        val restoredShrink = savedStateHandle.get<IntArray>("shrink")?.toSet().orEmpty()
        val restoredPlay = runCatching { Kl8PlayType.valueOf(savedStateHandle.get<String>("play") ?: "XUAN_TEN") }.getOrDefault(Kl8PlayType.XUAN_TEN)
        val restoredDigit3Play = runCatching { Digit3PlayType.valueOf(savedStateHandle.get<String>("digit3Play") ?: "DIRECT") }.getOrDefault(Digit3PlayType.DIRECT)
        viewModelScope.launch {
            try {
                val (config, registry, backup) = configMutex.withLock {
                    withContext(ioDispatcher) {
                        Triple(
                            aiConfigPreferences.getAiConfig(),
                            aiConfigPreferences.getModelRegistry(),
                            aiConfigPreferences.getBackupAiConfig()
                        )
                    }
                }
                if (configGeneration == 0) {
                    _uiState.value = _uiState.value.copy(
                        aiConfig = config,
                        modelRegistry = registry,
                        backupAiConfig = backup
                    )
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (configGeneration == 0) _uiState.value = _uiState.value.copy(aiError = "AI配置读取失败，请重新配置：${e.message}")
            }
        }
        switchLotteryType(restoredType, RestoredInput(restoredHearts, restoredShrink, restoredText, restoredPlay, restoredDigit3Play))
        if (savedStateHandle.get<Boolean>("reviewOpen") == true) {
            openIssueReview(savedStateHandle.get<String>("reviewIssue"))
        }
    }

    /**
     * 推算下一期期号（基于当前数据库最新期）
     */
    private fun computeNextIssue(latestIssue: String): String {
        if (latestIssue.isBlank()) return ""
        return NextIssuePolicy.suggest(_uiState.value.recordsDesc.firstOrNull { it.issue == latestIssue })
    }

    /**
     * 切换彩种
     */
    fun switchLotteryType(type: LotteryType) = switchLotteryType(type, null)

    private fun switchLotteryType(type: LotteryType, restored: RestoredInput?) {
        archiveRefreshGeneration++
        archiveDetailGeneration++
        archiveRefreshJob?.cancel()
        archiveDetailJob?.cancel()
        switchGeneration++
        savedStateHandle["type"] = type.name
        savedStateHandle["hearts"] = intArrayOf()
        savedStateHandle["shrink"] = intArrayOf()
        savedStateHandle["collected"] = ""
        aiGeneration++
        aiTestJob?.cancel()
        syncGeneration++
        trendGeneration++
        shrinkGeneration++
        textParsingGeneration++
        parseJob?.cancel()
        switchJob?.cancel()
        syncJob?.cancel()
        shrinkJob?.cancel()
        aiJob?.cancel()
        trendJob?.cancel()
        issueJob?.cancel()
        predictionJob?.cancel()
        reviewJob?.cancel()
        dashboardReviewJob?.cancel()
        if (restored == null) {
            savedStateHandle["reviewOpen"] = false
            savedStateHandle["reviewIssue"] = null
        }
        switchJob = viewModelScope.launch {
            _uiState.value = _uiState.value.copy(
                currentType = type,
                digit3PlayType = if (type.isDigit3Type && _uiState.value.digit3PlayType !in Digit3PlayType.availableFor(type)) Digit3PlayType.DIRECT else _uiState.value.digit3PlayType,
                memoryArchive = MemoryArchiveOverview(), memoryArchiveDetail = null, memoryCollectionDetail = null, memoryArchiveError = null,
                performanceReport = PerformanceReport(), settlementResult = SettlementResult(), isSettlingArchive = false,
                showIssueReviewDialog = false, isReviewLoading = false, reviewOptions = emptyList(),
                selectedReviewIssue = null, issueReviewDetail = null, issueReviewError = null, dashboardIssueReview = null,
                isLoading = true,
                errorMessage = null,
                myHeartBalls = emptySet(),
                heartBallDistributions = emptyList(),
                analysis = null,
                recordsDesc = emptyList(),
                currentIssue = "",
                nextIssueTarget = "",
                predictionFeedback = null,
                pendingPredictions = emptyList(), pendingEditedAtEpoch = null, pendingTargetIssue = "", predictionSaveError = null,
                isSavingPrediction = false,
                predictionRecords = emptyList(),
                predictionTotalCount = 0,
                predictionCurrentPage = 0,
                isParsingCollectedText = false,
                collectedBallsText = "",
                frequencyResult = FrequencyAnalysisResult(
                    validGroupsCount = 0,
                    frequencyMap = emptyMap(),
                    sortedByFreq = emptyList(),
                    parsedBets = emptyList(),
                    blueFrequencyMap = emptyMap(),
                    sortedBluesByFreq = emptyList(),
                    parsedCompleteBets = emptyList()
                ),
                shrinkSelectedBalls = emptySet(),
                shrinkResult = null,
                isShrinking = false,
                aiResult = null,
                aiError = null,
                isAiLoading = false,
                isSyncing = false,
                isSyncingAll = false,
                syncAllProgress = null,
                syncMessage = null,
                trendMatrixData = null,
                isTrendLoading = false
            )
            if (restored != null) {
                setHeartBalls(restored.hearts.filter { it in type.redRange }.toSet())
                setShrinkBalls(restored.shrink.filter { it in type.redRange }.toSet())
                setKl8PlayType(restored.play)
                setDigit3PlayType(restored.digit3Play)
                updateCollectedBallsText(restored.text)
            }
            try {
                val records = repository.getRecordsDesc(type)
                // 彩种异步一致性守卫：若彩种已被再次切换，终止过时赋值
                if (_uiState.value.currentType != type) return@launch

                val firstIssue = records.firstOrNull()?.issue ?: ""
                val analysis = if (firstIssue.isNotEmpty()) {
                    repository.getAnalysisForIssue(type, firstIssue)
                } else null

                val nextIssue = NextIssuePolicy.suggest(records.firstOrNull())

                _uiState.value = _uiState.value.copy(
                    currentType = type,
                    recordsDesc = records,
                    currentIssue = firstIssue,
                    analysis = analysis,
                    nextIssueTarget = nextIssue,
                    isLoading = false
                )
                if (firstIssue.isNotEmpty()) {
                    loadDashboardReview(type, firstIssue)
                }
                recalcHeartDistributions()
                loadPredictions()

                // 若初次启动检测到本地记录为空，自动拉取网络最新数据
                if (records.isEmpty()) {
                    syncLatestData()
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (_uiState.value.currentType != type) return@launch
                _uiState.value = _uiState.value.copy(
                    isLoading = false,
                    errorMessage = "加载数据失败: ${e.message}"
                )
            }
        }
    }

    /**
     * 选择指定期号查看分析看板
     */
    fun selectIssue(issue: String) {
        val type = _uiState.value.currentType
        issueJob?.cancel()
        issueJob = viewModelScope.launch {
            _uiState.value = _uiState.value.copy(isLoading = true, errorMessage = null)
            try {
                val analysis = repository.getAnalysisForIssue(type, issue)
                if (_uiState.value.currentType != type) return@launch
                _uiState.value = _uiState.value.copy(
                    currentIssue = issue,
                    analysis = analysis,
                    isLoading = false,
                    errorMessage = null
                )
                recalcHeartDistributions()
                loadDashboardReview(type, issue)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (_uiState.value.currentType != type) return@launch
                _uiState.value = _uiState.value.copy(
                    isLoading = false,
                    errorMessage = "分析期号失败: ${e.message}"
                )
            }
        }
    }

    /**
     * 上一期（历史更早的一期）
     */
    fun gotoPrevIssue() {
        val records = _uiState.value.recordsDesc
        val current = _uiState.value.currentIssue
        val currentIndex = records.indexOfFirst { it.issue == current }
        if (currentIndex in 0 until records.size - 1) {
            val prevIssue = records[currentIndex + 1].issue
            selectIssue(prevIssue)
        }
    }

    /**
     * 下一期（历史更晚/更新的一期）
     */
    fun gotoNextIssue() {
        val records = _uiState.value.recordsDesc
        val current = _uiState.value.currentIssue
        val currentIndex = records.indexOfFirst { it.issue == current }
        if (currentIndex > 0) {
            val nextIssue = records[currentIndex - 1].issue
            selectIssue(nextIssue)
        }
    }

    /**
     * 切换心水红球选择状态
     */
    fun toggleHeartBall(num: Int) {
        val current = _uiState.value.myHeartBalls.toMutableSet()
        if (num in current) {
            current.remove(num)
        } else {
            current.add(num)
        }
        savedStateHandle["hearts"] = current.toIntArray()
        _uiState.value = _uiState.value.copy(myHeartBalls = current)
        recalcHeartDistributions()
    }

    /**
     * 批量设置心水红球
     */
    fun setHeartBalls(balls: Set<Int>) {
        savedStateHandle["hearts"] = balls.toIntArray()
        _uiState.value = _uiState.value.copy(myHeartBalls = balls)
        recalcHeartDistributions()
    }

    /**
     * 清空心水红球
     */
    fun clearHeartBalls() {
        savedStateHandle["hearts"] = intArrayOf()
        _uiState.value = _uiState.value.copy(myHeartBalls = emptySet(), heartBallDistributions = emptyList())
    }

    /**
     * 更新他人购买号码文本并进行频次解析与注数提取 (支持1行1注)
     */
    fun updateCollectedBallsText(text: String) {
        if (CollectionInputPolicy.error(text) == null) savedStateHandle["collected"] = text
        val currentType = _uiState.value.currentType
        val currentGen = ++textParsingGeneration
        parseJob?.cancel()

        if (CollectionInputPolicy.error(text) != null) {
            // Keep the editable draft, but do not parse or reuse results from an older valid input.
            _uiState.value = _uiState.value.copy(collectedBallsText = text, isParsingCollectedText = false,
                frequencyResult = FrequencyAnalysisResult(0, emptyMap(), emptyList()))
            return
        }

        if (text.isBlank()) {
            _uiState.value = _uiState.value.copy(
                collectedBallsText = "",
                isParsingCollectedText = false,
                frequencyResult = FrequencyAnalysisResult(
                    validGroupsCount = 0,
                    frequencyMap = emptyMap(),
                    sortedByFreq = emptyList(),
                    parsedBets = emptyList(),
                    blueFrequencyMap = emptyMap(),
                    sortedBluesByFreq = emptyList(),
                    parsedCompleteBets = emptyList()
                )
            )
            return
        }

        // 主线程即时回显文本与加载指示器
        _uiState.value = _uiState.value.copy(
            collectedBallsText = text,
            isParsingCollectedText = true
        )

        parseJob = viewModelScope.launch(computeDispatcher) {
            delay(200) // 200ms 防抖
            ensureActive()

            val parseResult = com.lottery.analyzer.data.engine.CollectedNumbersParser.parse(text,currentType){ensureActive()}

            // 核心修复 (P2-1)：后台计算完毕后切回主线程校验代数并更新，杜绝竞态覆盖清空
            withContext(Dispatchers.Main.immediate) {
                if (currentGen == textParsingGeneration && _uiState.value.currentType == currentType) {
                    _uiState.value = _uiState.value.copy(
                        isParsingCollectedText = false,
                        frequencyResult = parseResult
                    )
                }
            }
        }
    }

    /**
     * 清空他人购买号码
     */
    fun clearCollectedBalls() {
        savedStateHandle["collected"] = ""
        textParsingGeneration++
        parseJob?.cancel()
        _uiState.value = _uiState.value.copy(
            collectedBallsText = "",
            isParsingCollectedText = false,
            frequencyResult = FrequencyAnalysisResult(
                validGroupsCount = 0,
                frequencyMap = emptyMap(),
                sortedByFreq = emptyList(),
                parsedBets = emptyList(),
                blueFrequencyMap = emptyMap(),
                sortedBluesByFreq = emptyList(),
                parsedCompleteBets = emptyList()
            )
        )
    }

    /**
     * 重新计算心水红球在下一期遗漏层级上的分布
     */
    private fun recalcHeartDistributions() {
        val analysis = _uiState.value.analysis ?: return
        val heartBalls = _uiState.value.myHeartBalls
        if (heartBalls.isEmpty()) {
            _uiState.value = _uiState.value.copy(heartBallDistributions = emptyList())
            return
        }

        val distributions = mutableListOf<HeartBallLevelDistribution>()
        for (level in analysis.nextSimulatedGroups) {
            val matched = level.allNumbers.filter { it in heartBalls }
            if (matched.isNotEmpty()) {
                distributions.add(HeartBallLevelDistribution(level.level, matched.sorted()))
            }
        }
        _uiState.value = _uiState.value.copy(heartBallDistributions = distributions)
    }

    /**
     * 加载当前彩种已保存的预测记录并完成自动比对验证
     */
    fun loadPredictions(page: Int = _uiState.value.predictionCurrentPage) {
        val targetType = _uiState.value.currentType
        val pageSize = _uiState.value.predictionPageSize
        predictionJob?.cancel()
        predictionJob = viewModelScope.launch {
            try {
                val result = repository.getVerifiedPredictionsPaged(targetType, page, pageSize)
                if (_uiState.value.currentType != targetType) return@launch
                _uiState.value = _uiState.value.copy(
                    predictionRecords = result.records,
                    predictionTotalCount = result.totalCount,
                    predictionCurrentPage = result.validPage
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                AppLogger.e("LotteryViewModel", "加载预测记录失败: ${e.message}", e)
            }
        }
    }

    /**
     * 保存一条新的预测与选号策略记录（期号默认为预测下一期）
     */
    fun savePredictionRecord(
        redBalls: List<Int>, blueBalls: List<Int> = emptyList(), strategy: String,
        targetIssue: String = "", kind: PredictionKind? = null,
        playType: Kl8PlayType? = null, blueSource: BlueSource = BlueSource.PROVIDED,
        archiveParentEntryId: String? = null,
        digit3PlayType: Digit3PlayType? = null,
        redDanBalls: List<Int> = emptyList(),
        blueDanBalls: List<Int> = emptyList(),
        isDltAddition: Boolean = false
    ) {
        val type = _uiState.value.currentType
        val sortedRedDan = redDanBalls.distinct().sorted()
        val sortedBlueDan = blueDanBalls.distinct().sorted()
        val resolvedKind = kind ?: if (sortedRedDan.isNotEmpty() || sortedBlueDan.isNotEmpty()) {
            PredictionKind.DAN_TUO
        } else {
            PredictionRules.classify(type, redBalls, blueBalls)
        }
        val resolvedAddition = isDltAddition && type == LotteryType.DLT
        val resolvedDigit3 = if (type.isDigit3Type && resolvedKind == PredictionKind.SINGLE) {
            digit3PlayType ?: _uiState.value.digit3PlayType
        } else null
        val keepOrder = type.keepRedOrder && resolvedDigit3?.isOrderInsensitive != true
        val draft = PredictionDraft(type, if (keepOrder) redBalls else redBalls.sorted(), blueBalls.sorted(), strategy,
            resolvedKind,
            playType ?: if (resolvedKind == PredictionKind.SINGLE) PredictionRules.inferPlay(type, redBalls) else null,
            if (blueBalls.isEmpty() && sortedBlueDan.isEmpty()) BlueSource.NONE else blueSource,
            archiveParentEntryId, resolvedDigit3,
            redDanBalls = sortedRedDan,
            blueDanBalls = sortedBlueDan,
            isDltAddition = resolvedAddition)
        try { PredictionRules.validate(draft) }
        catch (e: Exception) { feedback(e.message ?: "号码无效"); return }
        if (_uiState.value.isSavingPrediction) return
        val alreadyQueued = _uiState.value.pendingPredictions.any {
            it.lotteryType == draft.lotteryType &&
                it.redBalls == draft.redBalls &&
                it.blueBalls == draft.blueBalls &&
                it.redDanBalls == draft.redDanBalls &&
                it.blueDanBalls == draft.blueDanBalls &&
                it.isDltAddition == draft.isDltAddition &&
                it.kl8PlayType == draft.kl8PlayType &&
                it.digit3PlayType == draft.digit3PlayType
        }
        if (alreadyQueued) {
            feedback("该组号码已在待保存列表中")
            return
        }
        _uiState.value = _uiState.value.copy(
            pendingPredictions = _uiState.value.pendingPredictions + draft,
            pendingTargetIssue = targetIssue.ifBlank { _uiState.value.nextIssueTarget }, predictionSaveError = null, pendingEditedAtEpoch = null
        )
    }

    fun dismissPendingPredictions() {
        if (!_uiState.value.isSavingPrediction) {
            _uiState.value = _uiState.value.copy(pendingPredictions = emptyList(), predictionSaveError = null)
        }
    }

    fun updatePendingTargetIssue(value: String) {
        if (value.length > 12 || value.any { it !in '0'..'9' }) return
        _uiState.value = _uiState.value.copy(
            pendingTargetIssue = value,
            pendingEditedAtEpoch = System.currentTimeMillis(),
            predictionSaveError = null
        )
    }

    fun confirmPendingPredictions(targetIssue: String, blueOverride: List<Int>? = null) {
        if (_uiState.value.isSavingPrediction) return
        val pending = _uiState.value.pendingPredictions
        if (pending.isEmpty()) return
        if (pending.any { it.archiveParentEntryId == null }) {
            CollectionInputPolicy.error(_uiState.value.collectedBallsText,_uiState.value.frequencyResult)?.let {
                _uiState.value = _uiState.value.copy(predictionSaveError = it)
                return
            }
        }
        val type = _uiState.value.currentType
        val generation = switchGeneration
        val records = try {
            PredictionRules.validateTarget(targetIssue.trim())
            val time = Instant.now()
            pending.map { original ->
                val draft = if (pending.size == 1 && blueOverride != null) original.copy(blueBalls = blueOverride.sorted(),
                    blueSource = if (blueOverride.sorted() == original.blueBalls) original.blueSource else BlueSource.PROVIDED) else original
                require(draft.lotteryType == type) { "彩种已改变，请重新选择方案" }
                PredictionRules.validate(draft)
                PredictionRecord(lotteryType = type, targetIssue = targetIssue.trim(), redBalls = draft.redBalls,
                    blueBalls = draft.blueBalls, strategy = draft.strategy, createdAt = time.toString(),
                    kind = draft.kind, kl8PlayType = draft.kl8PlayType, blueSource = draft.blueSource,
                    createdAtEpoch = time.toEpochMilli(), archiveParentEntryId = original.archiveParentEntryId,
                    collectionSnapshot = if (original.archiveParentEntryId == null) collectionSnapshot(_uiState.value, targetIssue.trim()) else null,
                    archiveEditedAtEpoch = _uiState.value.pendingEditedAtEpoch,
                    digit3PlayType = draft.digit3PlayType,
                    redDanBalls = draft.redDanBalls,
                    blueDanBalls = draft.blueDanBalls,
                    isDltAddition = draft.isDltAddition)
            }.also { list ->
                val distinctCount = list.map {
                    val keep = it.lotteryType.keepRedOrder && it.digit3PlayType?.isOrderInsensitive != true
                    listOf(it.lotteryType.name, it.targetIssue, if (keep) it.redBalls else it.redBalls.sorted(), it.blueBalls.sorted(), it.redDanBalls.sorted(), it.blueDanBalls.sorted(), it.isDltAddition, it.kl8PlayType?.name, it.digit3PlayType?.name)
                }.toSet().size
                require(distinctCount == list.size) { "待保存方案中存在重复的号码组合" }
            }
        } catch (e: Exception) {
            _uiState.value = _uiState.value.copy(predictionSaveError = e.message ?: "方案无效")
            return
        }
        viewModelScope.launch {
            _uiState.value = _uiState.value.copy(isSavingPrediction = true, predictionSaveError = null)
            try {
                val count = repository.savePredictions(records)
                check(count == records.size) { "方案未全部保存" }
                if (_uiState.value.currentType == type && generation == switchGeneration) {
                    _uiState.value = _uiState.value.copy(pendingPredictions = emptyList())
                    loadPredictions(0)
                    refreshMemoryArchive()
                    feedback("已保存 $count 条第 ${targetIssue.trim()} 期方案")
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (_uiState.value.currentType == type && generation == switchGeneration) _uiState.value = _uiState.value.copy(predictionSaveError = "保存失败：${e.message}")
            } finally {
                if (_uiState.value.currentType == type && generation == switchGeneration) _uiState.value = _uiState.value.copy(isSavingPrediction = false)
            }
        }
    }

    fun deletePredictionRecord(id: Long) {
        val type = _uiState.value.currentType
        viewModelScope.launch {
            try {
                check(repository.deletePrediction(id)) { "记录不存在或已被删除" }
                if (_uiState.value.currentType == type) {
                    loadPredictions()
                    refreshMemoryArchive()
                    loadDashboardReview(type, _uiState.value.currentIssue)
                    feedback("已删除预测记录")
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { if (_uiState.value.currentType == type) feedback("删除失败：${e.message}") }
        }
    }

    fun clearPredictionRecords() {
        val type = _uiState.value.currentType
        viewModelScope.launch {
            try {
                check(repository.clearPredictions(type)) { "清空失败" }
                if (_uiState.value.currentType == type) {
                    loadPredictions(0)
                    refreshMemoryArchive()
                    loadDashboardReview(type, _uiState.value.currentIssue)
                    feedback("已清空预测记录")
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { if (_uiState.value.currentType == type) feedback("清空失败：${e.message}") }
        }
    }

    private fun feedback(message: String) {
        _uiState.value = _uiState.value.copy(predictionFeedback = message, predictionFeedbackId = ++feedbackGeneration)
    }

    fun consumePredictionFeedback(id: Long) {
        if (_uiState.value.predictionFeedbackId == id) _uiState.value = _uiState.value.copy(predictionFeedback = null)
    }

    fun consumeSyncMessage(id: Long) {
        if (_uiState.value.syncMessageId == id) _uiState.value = _uiState.value.copy(syncMessage = null)
    }

    /**
     * 联网同步最新开奖数据（同步完成后自动重算预测比对）
     */
    fun syncLatestData() = launchSync(fullHistory = false)

    fun syncAllHistoryData() = launchSync(fullHistory = true)

    /**
     * 一键更新所有彩种最新开奖数据（最近 30 期）
     */
    fun syncAllTypesLatestData() {
        val generation = ++syncGeneration
        syncJob?.cancel()
        syncJob = viewModelScope.launch {
            _uiState.value = _uiState.value.copy(
                isSyncing = true,
                isSyncingAll = false,
                syncAllProgress = null,
                syncMessage = null
            )
            try {
                val allTypes = LotteryType.values()
                val summaryParts = mutableListOf<String>()
                for (targetType in allTypes) {
                    ensureActive()
                    val result = repository.syncLatestData(targetType)
                    val settleError = if (result.isSuccess) {
                        withContext(ioDispatcher) {
                            val context = coroutineContext
                            try {
                                archiveStore.settle(targetType) { context.ensureActive() }
                                null
                            } catch (e: CancellationException) {
                                throw e
                            } catch (e: Exception) {
                                AppLogger.w("LotteryViewModel", "全彩种同步后结算失败: ${targetType.title}", e)
                                e
                            }
                        }
                    } else null
                    val part = result.fold(
                        onSuccess = { report ->
                            val notes = buildList {
                                if (report.invalidCount > 0) add("${report.invalidCount}条异常")
                                if (settleError != null) add("结算失败")
                            }
                            val suffix = if (notes.isNotEmpty()) "(${notes.joinToString(",")})" else ""
                            "${targetType.title}+${report.updatedCount}$suffix"
                        },
                        onFailure = { "${targetType.title}失败" }
                    )
                    summaryParts.add(part)
                }

                if (generation != syncGeneration) return@launch
                val activeType = _uiState.value.currentType
                val records = repository.getRecordsDesc(activeType)
                val first = records.firstOrNull()
                val analysis = first?.let { repository.getAnalysisForIssue(activeType, it.issue) }

                _uiState.value = _uiState.value.copy(
                    recordsDesc = records,
                    currentIssue = first?.issue.orEmpty(),
                    analysis = analysis,
                    nextIssueTarget = NextIssuePolicy.suggest(first),
                    syncMessage = "全彩种同步完成：${summaryParts.joinToString("，")}",
                    syncMessageId = ++messageGeneration
                )
                recalcHeartDistributions()
                loadPredictions()
                refreshMemoryArchive()
                loadDashboardReview(activeType, first?.issue.orEmpty())
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (generation == syncGeneration) {
                    _uiState.value = _uiState.value.copy(
                        syncMessage = "全彩种同步失败：${e.message ?: "数据读取异常"}",
                        syncMessageId = ++messageGeneration
                    )
                }
            } finally {
                if (generation == syncGeneration) {
                    _uiState.value = _uiState.value.copy(
                        isSyncing = false,
                        isSyncingAll = false,
                        syncAllProgress = null
                    )
                }
            }
        }
    }

    private fun launchSync(fullHistory: Boolean) {
        val type = _uiState.value.currentType
        val generation = ++syncGeneration
        syncJob?.cancel()
        syncJob = viewModelScope.launch {
            _uiState.value = _uiState.value.copy(
                isSyncing = !fullHistory, isSyncingAll = fullHistory,
                syncAllProgress = if (fullHistory) "正在连接数据源…" else null, syncMessage = null
            )
            try {
                val result = if (fullHistory) repository.syncAllHistoryData(type) { page, count ->
                    withContext(Dispatchers.Main.immediate) {
                        if (generation == syncGeneration && _uiState.value.currentType == type) {
                            _uiState.value = _uiState.value.copy(syncAllProgress = "正在拉取第 $page 页，已入库 $count 条")
                        }
                    }
                } else repository.syncLatestData(type)
                val records = repository.getRecordsDesc(type)
                val first = records.firstOrNull()
                val analysis = first?.let { repository.getAnalysisForIssue(type, it.issue) }
                if (generation != syncGeneration || _uiState.value.currentType != type) return@launch
                val message = result.fold(
                    onSuccess = { report ->
                        "同步结束，更新 ${report.updatedCount} 条" +
                            if (report.invalidCount > 0) "；${report.invalidCount} 条异常记录未导入，请查看日志" else ""
                    },
                    onFailure = { "同步未完成：${it.message ?: "数据源异常"}" }
                )
                _uiState.value = _uiState.value.copy(
                    recordsDesc = records, currentIssue = first?.issue.orEmpty(), analysis = analysis,
                    nextIssueTarget = NextIssuePolicy.suggest(first), syncMessage = message, syncMessageId = ++messageGeneration
                )
                recalcHeartDistributions()
                loadPredictions()
                refreshMemoryArchive()
                if (fullHistory) loadTrendMatrixData()
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (generation == syncGeneration && _uiState.value.currentType == type) {
                    _uiState.value = _uiState.value.copy(syncMessage = "同步失败：${e.message ?: "数据读取异常"}", syncMessageId = ++messageGeneration)
                }
            } finally {
                if (generation == syncGeneration) {
                    _uiState.value = _uiState.value.copy(isSyncing = false, isSyncingAll = false, syncAllProgress = null)
                }
            }
        }
    }

    /**
     * 获取指定球号的走势
     */
    suspend fun getNumberTrend(number: Int, isBlue: Boolean = false): List<Pair<String, Int>> {
        return try { repository.getNumberTrend(_uiState.value.currentType, number, isBlue) }
        catch (e: CancellationException) { throw e }
        catch (e: Exception) {
            _uiState.value = _uiState.value.copy(errorMessage = "号码走势加载失败：${e.message}")
            emptyList()
        }
    }

    // ==================== AI 大模型功能控制 ====================
    /**
     * 显示/关闭 AI 配置弹窗
     */
    fun setAiSettingsDialogVisible(visible: Boolean) {
        _uiState.value = _uiState.value.copy(
            showAiSettingsDialog = visible,
            aiTestMessage = null
        )
    }

    /**
     * 显示/关闭 日志查看弹窗
     */
    fun setLogDialogVisible(visible: Boolean) {
        _uiState.value = _uiState.value.copy(showLogDialog = visible)
    }

    /**
     * 显示/关闭 关于与更新弹窗
     */
    fun setAboutDialogVisible(visible: Boolean) {
        _uiState.value = _uiState.value.copy(showAboutDialog = visible)
    }

    /**
     * 读取当前安装包的版本名称与版本号
     */
    fun getAppVersionInfo(): Pair<String, Long> {
        val app = getApplication<Application>()
        return try {
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                app.packageManager.getPackageInfo(
                    app.packageName,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                @Suppress("DEPRECATION")
                app.packageManager.getPackageInfo(app.packageName, 0)
            }
            val name = info.versionName ?: "1.0.0"
            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
            name to code
        } catch (_: Exception) {
            "1.0.0" to 1L
        }
    }

    /**
     * 检查 GitHub Releases 是否有新版本
     */
    fun checkForUpdates() {
        if (_uiState.value.isCheckingUpdate) return
        val (currentVersion, _) = getAppVersionInfo()
        _uiState.value = _uiState.value.copy(
            isCheckingUpdate = true,
            updateCheckResult = null
        )
        viewModelScope.launch {
            val result = withContext(ioDispatcher) {
                updateChecker.checkForUpdate(currentVersion)
            }
            _uiState.value = _uiState.value.copy(
                isCheckingUpdate = false,
                updateCheckResult = result
            )
        }
    }

    /**
     * 更新 AI 配置
     */
    fun updateAiConfig(config: AiConfig) {
        val generation = ++configGeneration
        clearAiResult()
        viewModelScope.launch {
            try {
                val (registry, backup) = configMutex.withLock {
                    withContext(ioDispatcher) {
                        aiConfigPreferences.saveAiConfig(config)
                        aiConfigPreferences.getModelRegistry() to aiConfigPreferences.getBackupAiConfig()
                    }
                }
                if (generation == configGeneration) {
                    _uiState.value = _uiState.value.copy(
                        aiConfig = config,
                        modelRegistry = registry,
                        backupAiConfig = backup,
                        aiError = null
                    )
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { if (generation == configGeneration) _uiState.value = _uiState.value.copy(aiError = "配置保存失败：${e.message}", showAiSettingsDialog = true) }
        }
    }

    fun upsertModelProfile(
        profile: AiModelProfile,
        apiKey: String?,
        setAsDefault: Boolean = false,
        setAsBackup: Boolean = false
    ) {
        val generation = ++configGeneration
        clearAiResult()
        viewModelScope.launch {
            try {
                val (registry, defConfig, backup) = configMutex.withLock {
                    withContext(ioDispatcher) {
                        val next = aiConfigPreferences.upsertModelProfile(profile, apiKey, setAsDefault, setAsBackup)
                        Triple(next, aiConfigPreferences.getAiConfig(), aiConfigPreferences.getBackupAiConfig())
                    }
                }
                if (generation == configGeneration) {
                    _uiState.value = _uiState.value.copy(
                        modelRegistry = registry,
                        aiConfig = defConfig,
                        backupAiConfig = backup,
                        aiError = null
                    )
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (generation == configGeneration) {
                    _uiState.value = _uiState.value.copy(aiError = "模型保存失败：${e.message}")
                }
            }
        }
    }

    fun deleteModelProfile(profileId: String) {
        val generation = ++configGeneration
        clearAiResult()
        viewModelScope.launch {
            try {
                val (registry, defConfig, backup) = configMutex.withLock {
                    withContext(ioDispatcher) {
                        val next = aiConfigPreferences.deleteModelProfile(profileId)
                        Triple(next, aiConfigPreferences.getAiConfig(), aiConfigPreferences.getBackupAiConfig())
                    }
                }
                if (generation == configGeneration) {
                    _uiState.value = _uiState.value.copy(
                        modelRegistry = registry,
                        aiConfig = defConfig,
                        backupAiConfig = backup,
                        aiError = null
                    )
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (generation == configGeneration) {
                    _uiState.value = _uiState.value.copy(aiError = "删除模型失败：${e.message}")
                }
            }
        }
    }

    fun setDefaultModelProfile(profileId: String) {
        val generation = ++configGeneration
        clearAiResult()
        viewModelScope.launch {
            try {
                val (registry, defConfig, backup) = configMutex.withLock {
                    withContext(ioDispatcher) {
                        val next = aiConfigPreferences.setDefaultModelProfile(profileId)
                        Triple(next, aiConfigPreferences.getAiConfig(), aiConfigPreferences.getBackupAiConfig())
                    }
                }
                if (generation == configGeneration) {
                    _uiState.value = _uiState.value.copy(
                        modelRegistry = registry,
                        aiConfig = defConfig,
                        backupAiConfig = backup,
                        aiError = null
                    )
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (generation == configGeneration) {
                    _uiState.value = _uiState.value.copy(aiError = "设置默认模型失败：${e.message}")
                }
            }
        }
    }

    fun setBackupModelProfile(profileId: String?) {
        val generation = ++configGeneration
        viewModelScope.launch {
            try {
                val (registry, backup) = configMutex.withLock {
                    withContext(ioDispatcher) {
                        val next = aiConfigPreferences.setBackupModelProfile(profileId)
                        next to aiConfigPreferences.getBackupAiConfig()
                    }
                }
                if (generation == configGeneration) {
                    _uiState.value = _uiState.value.copy(
                        modelRegistry = registry,
                        backupAiConfig = backup,
                        aiError = null
                    )
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (generation == configGeneration) {
                    _uiState.value = _uiState.value.copy(aiError = "设置备用模型失败：${e.message}")
                }
            }
        }
    }

    suspend fun loadConfigForProfile(profileId: String): AiConfig? {
        return configMutex.withLock {
            withContext(ioDispatcher) { aiConfigPreferences.getConfigForProfile(profileId) }
        }
    }

    fun testModelProfileConnection(profileId: String) {
        viewModelScope.launch {
            val config = loadConfigForProfile(profileId)
            if (config == null) {
                _uiState.value = _uiState.value.copy(aiTestMessage = "❌ 未找到该模型配置")
                return@launch
            }
            testAiConnection(config)
        }
    }

    fun selectAiProviderPreset(provider: AiProvider) {
        val generation = ++configGeneration
        clearAiResult()
        viewModelScope.launch {
            try {
                val config = configMutex.withLock { withContext(ioDispatcher) { aiConfigPreferences.selectProviderPreset(provider) } }
                if (generation == configGeneration) _uiState.value = _uiState.value.copy(aiConfig = config)
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { if (generation == configGeneration) _uiState.value = _uiState.value.copy(aiError = "平台切换失败：${e.message}") }
        }
    }

    /**
     * 测试 AI API 连通性
     */
    fun testAiConnection(config: AiConfig = _uiState.value.aiConfig) {
        val generation = ++aiGeneration
        aiTestJob?.cancel()
        aiJob?.cancel()
        aiTestJob = viewModelScope.launch {
            _uiState.value = _uiState.value.copy(isAiLoading = true, aiTestMessage = null, aiError = null)
            try {
                val result = aiService.testConnection(config)
                if (generation == aiGeneration) _uiState.value = _uiState.value.copy(
                    aiTestMessage = result.fold({ "✅ 连接成功：$it" }, { "❌ 连接失败：${it.message}" })
                )
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (generation == aiGeneration) _uiState.value = _uiState.value.copy(aiTestMessage = "❌ 连接失败：${e.message}")
            } finally {
                if (generation == aiGeneration) _uiState.value = _uiState.value.copy(isAiLoading = false)
            }
        }
    }

    /**
     * 发起 AI 选号推演或诊断
     */
    /**
     * 设置快乐8所选玩法 (选一 至 选十)
     */
    fun setKl8PlayType(playType: Kl8PlayType) {
        if(playType!=_uiState.value.kl8PlayType) clearAiResult()
        savedStateHandle["play"] = playType.name
        _uiState.value = _uiState.value.copy(
            kl8PlayType = playType,
            shrinkConfig = _uiState.value.shrinkConfig.copy(kl8PlayType = playType)
        )
    }

    /**
     * 设置福彩3D / 排列3 玩法 (直选 / 组选3 / 组选6)
     */
    fun setDigit3PlayType(playType: Digit3PlayType) {
        if (playType != _uiState.value.digit3PlayType) clearAiResult()
        savedStateHandle["digit3Play"] = playType.name
        _uiState.value = _uiState.value.copy(
            digit3PlayType = playType,
            shrinkConfig = _uiState.value.shrinkConfig.copy(digit3PlayType = playType)
        )
    }

    fun updateAiWindowOptions(options: AiWindowOptions) {
        if (options.periods !in 1..1000) return
        clearAiResult()
        savedStateHandle["aiWindowEnabled"] = options.enabled
        savedStateHandle["aiWindowPeriods"] = options.periods
        savedStateHandle["aiWindowStrategy"] = options.strategy.name
        _uiState.value = _uiState.value.copy(aiWindowOptions = options)
    }

    fun runAiAnalysis(mode: AiAnalysisMode, betCount: Int = 3) {
        val state = _uiState.value
        CollectionInputPolicy.error(state.collectedBallsText,state.frequencyResult)?.let {
            _uiState.value = state.copy(aiError = it)
            return
        }
        if (state.isParsingCollectedText) {
            _uiState.value = state.copy(aiError = "他人号码正在解析，请稍后再发起推荐")
            return
        }
        if (state.recordsDesc.isEmpty() || state.isLoading) {
            _uiState.value = state.copy(aiError = "尚未加载到当前彩种分析数据")
            return
        }
        if (betCount !in 1..20) {
            _uiState.value = state.copy(aiError = "推荐注数须为1~20")
            return
        }
        if (state.aiConfig.apiKey.isBlank()) {
            _uiState.value = state.copy(showAiSettingsDialog = true, aiError = "请先配置 AI API Key")
            return
        }
        val generation = ++aiGeneration
        aiTestJob?.cancel()
        aiJob?.cancel()
        aiJob = viewModelScope.launch {
            _uiState.value = _uiState.value.copy(isAiLoading = true, aiError = null, aiResult = null, aiFailoverNotice = null)
            try {
                val facts = withContext(computeDispatcher) {
                    val context = coroutineContext
                    AiAnalysisFactsBuilder.prepare(state.currentType, state.recordsDesc, state.nextIssueTarget, state.aiWindowOptions) { context.ensureActive() }
                }
                ensureActive()
                val baseRequest = AiRecommendationRequest(
                    config = state.aiConfig, lotteryType = state.currentType, analysis = facts.analysis,
                    targetNextIssue = state.nextIssueTarget, mode = mode, userSelection = state.myHeartBalls,
                    topOtherBalls = state.frequencyResult.sortedByFreq, topOtherBlues = state.frequencyResult.sortedBluesByFreq,
                    otherBets = state.frequencyResult.parsedBets, otherCompleteBets = state.frequencyResult.parsedCompleteBets,
                    betCount = betCount, kl8PlayType = state.kl8PlayType, digit3PlayType = state.digit3PlayType, windowContext = facts.windowContext
                )
                val memory=if(state.aiMemoryOptions.enabled) withContext(ioDispatcher) {
                    val context=coroutineContext
                    archiveStore.settle(state.currentType){context.ensureActive()}
                    archiveStore.learning(baseRequest,state.aiMemoryOptions)
                } else null
                val contextual=baseRequest.copy(memoryContext=memory)
                val localReference = if (mode == AiAnalysisMode.LOCAL_RECOMMEND_FUSION) withContext(computeDispatcher) {
                    val context=coroutineContext
                    CandidatePoolEngine.generate(contextual,state.aiMemoryOptions.candidateCount,kotlin.random.Random.nextLong()){context.ensureActive()}
                } else null
                val selection=if(state.aiMemoryOptions.twoStage && mode != AiAnalysisMode.LOCAL_RECOMMEND_FUSION) withContext(computeDispatcher) {
                    val context=coroutineContext
                    CandidatePoolEngine.generate(contextual,state.aiMemoryOptions.candidateCount,kotlin.random.Random.nextLong()){context.ensureActive()}
                } else null
                val request=contextual.copy(selectionContext=selection,localReferenceContext=localReference)
                val archived = ArchivedAiRecommendationClient(recommendationClient ?: aiService, archiveStore,
                    ArchiveProcessSession.id, ioDispatcher)
                val snapshot = collectionSnapshot(state, state.nextIssueTarget)
                val primaryResult = archived.generate(request, snapshot)

                if (generation != aiGeneration || _uiState.value.currentType != state.currentType) return@launch

                val primaryErr = primaryResult.exceptionOrNull()
                val backupCfg = state.backupAiConfig?.takeIf { it.apiKey.isNotBlank() }
                if (primaryResult.isFailure && shouldFailoverToBackup(primaryErr) && backupCfg != null) {
                    val backupLabel = state.modelRegistry.backupProfile?.alias ?: backupCfg.modelName
                    val primaryLabel = state.modelRegistry.defaultProfile?.alias ?: state.aiConfig.modelName
                    _uiState.value = _uiState.value.copy(
                        aiFailoverNotice = "主模型 [$primaryLabel] 遇故障（超时/限流/服务端异常），正切换备用模型 [$backupLabel] 重试…"
                    )
                    val backupResult = archived.generate(request.copy(config = backupCfg), snapshot)
                    if (generation != aiGeneration || _uiState.value.currentType != state.currentType) return@launch
                    if (backupResult.isSuccess) {
                        val finalRes = backupResult.getOrThrow().copy(
                            failoverNote = "主模型 ($primaryLabel) 异常，已自动由备用模型 ($backupLabel) 接管完成"
                        )
                        _uiState.value = _uiState.value.copy(aiResult = finalRes, aiError = null, aiFailoverNotice = null)
                    } else {
                        val backupMsg = backupResult.exceptionOrNull()?.message ?: "未知异常"
                        _uiState.value = _uiState.value.copy(
                            aiResult = null,
                            aiError = "主模型失败（${primaryErr?.message}）；切换备用模型 [$backupLabel] 仍失败：$backupMsg",
                            aiFailoverNotice = null
                        )
                    }
                } else {
                    _uiState.value = _uiState.value.copy(
                        aiResult = primaryResult.getOrNull(),
                        aiError = primaryErr?.message,
                        aiFailoverNotice = null
                    )
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (generation == aiGeneration) _uiState.value = _uiState.value.copy(aiError = e.message ?: "AI推演失败", aiFailoverNotice = null)
            } finally {
                refreshMemoryArchive()
                if (generation == aiGeneration) _uiState.value = _uiState.value.copy(isAiLoading = false, aiFailoverNotice = null)
            }
        }
    }

    /**
     * 仅在主模型遇到网络超时、429限流或5xx服务端故障时允许自动切换备用模型
     */
    private fun shouldFailoverToBackup(error: Throwable?): Boolean {
        var cause = error
        repeat(8) {
            when (cause) {
                is java.net.SocketTimeoutException -> return true
                is com.lottery.analyzer.data.ai.AiHttpFailure -> {
                    val code = (cause as com.lottery.analyzer.data.ai.AiHttpFailure).statusCode
                    if (code == 429 || code in 500..599) return true
                }
            }
            cause = cause?.cause
        }
        return false
    }

    /**
     * 将 AI 推荐的指定注数号码保存为下期预测记录
     */
    fun saveAiBetToPrediction(betIndex: Int) {
        val result = _uiState.value.aiResult ?: return
        if (result.lotteryType != _uiState.value.currentType) return
        if (betIndex in result.recommendedBets.indices) {
            val (reds, blues) = result.recommendedBets[betIndex]
            val playSuffix = when {
                result.lotteryType == LotteryType.KL8 && result.kl8PlayType != null -> "-${result.kl8PlayType.title}"
                result.lotteryType.isDigit3Type && result.digit3PlayType != null -> "-${result.digit3PlayType.title}"
                else -> ""
            }
            val provenance = result.windowContext?.let {
                "频次v1/${it.strategy.title}/${it.stats.requestedPeriods}期(实${it.stats.sampleCount})/${it.stats.firstIssue}-${it.stats.lastIssue}"
            } ?: "未启用历史频次/截止${result.baseIssue}"
            val aiVersion=when {
                result.selectionContext != null -> "AIv3"
                result.localReferenceContext != null -> "AIv4"
                else -> "AIv2"
            }
            val strategy = "$aiVersion[${result.providerName}/${result.modelName}]-${result.mode.title}${playSuffix}/$provenance#${betIndex + 1}"
            val target = result.targetIssue.ifBlank { _uiState.value.nextIssueTarget }
            savePredictionRecord(
                redBalls = reds,
                blueBalls = blues,
                strategy = strategy,
                targetIssue = target, kind = PredictionKind.SINGLE, playType = result.kl8PlayType,
                archiveParentEntryId = result.archiveEntryIds.getOrNull(betIndex),
                digit3PlayType = result.digit3PlayType
            )
        }
    }

    /**
     * 将 AI 推荐的所有注数方案一键保存为下期预测记录
     */
    fun saveAllAiBetsToPrediction() {
        val result = _uiState.value.aiResult ?: return
        if (result.lotteryType != _uiState.value.currentType) return
        if (result.recommendedBets.isEmpty()) return
        val type = _uiState.value.currentType
        val target = result.targetIssue.ifBlank { _uiState.value.nextIssueTarget }
        val playSuffix = when {
            result.lotteryType == LotteryType.KL8 && result.kl8PlayType != null -> "-${result.kl8PlayType.title}"
            result.lotteryType.isDigit3Type && result.digit3PlayType != null -> "-${result.digit3PlayType.title}"
            else -> ""
        }
        val provenance = result.windowContext?.let {
            "频次v1/${it.strategy.title}/${it.stats.requestedPeriods}期(实${it.stats.sampleCount})/${it.stats.firstIssue}-${it.stats.lastIssue}"
        } ?: "未启用历史频次/截止${result.baseIssue}"
        val aiVersion = when {
            result.selectionContext != null -> "AIv3"
            result.localReferenceContext != null -> "AIv4"
            else -> "AIv2"
        }

        val keepOrder = type.keepRedOrder &&
            result.digit3PlayType?.isOrderInsensitive != true
        val drafts = mutableListOf<PredictionDraft>()
        result.recommendedBets.forEachIndexed { betIndex, (reds, blues) ->
            val strategy = "$aiVersion[${result.providerName}/${result.modelName}]-${result.mode.title}${playSuffix}/$provenance#${betIndex + 1}"
            val draft = PredictionDraft(
                lotteryType = type,
                redBalls = if (keepOrder) reds else reds.sorted(),
                blueBalls = blues.sorted(),
                strategy = strategy,
                kind = PredictionKind.SINGLE,
                kl8PlayType = result.kl8PlayType ?: PredictionRules.inferPlay(type, reds),
                blueSource = if (blues.isEmpty()) BlueSource.NONE else BlueSource.PROVIDED,
                archiveParentEntryId = result.archiveEntryIds.getOrNull(betIndex),
                digit3PlayType = if (type.isDigit3Type) (result.digit3PlayType ?: _uiState.value.digit3PlayType) else null
            )
            try {
                PredictionRules.validate(draft)
                drafts.add(draft)
            } catch (_: Exception) {}
        }
        if (drafts.isEmpty()) {
            feedback("未找到有效的推荐号码")
            return
        }
        if (_uiState.value.isSavingPrediction) return
        _uiState.value = _uiState.value.copy(
            pendingPredictions = _uiState.value.pendingPredictions + drafts,
            pendingTargetIssue = target,
            predictionSaveError = null,
            pendingEditedAtEpoch = null
        )
    }

    /**
     * 将缩水过滤生成的方案批量保存为下期预测记录
     */
    fun saveAllShrinkBetsToPrediction(bets: List<List<Int>>) {
        if (bets.isEmpty()) return
        val type = _uiState.value.currentType
        val playSuffix = when {
            type == LotteryType.KL8 -> "[${_uiState.value.shrinkConfig.kl8PlayType.title}]"
            type.isDigit3Type -> "[${_uiState.value.shrinkConfig.digit3PlayType.title}]"
            else -> ""
        }
        val strategyPrefix = "复式缩水$playSuffix[" + _uiState.value.shrinkConfig.wheelMode.title + "]"

        val digit3Play = if (type.isDigit3Type) _uiState.value.shrinkConfig.digit3PlayType else null
        val keepOrder = type.keepRedOrder && digit3Play?.isOrderInsensitive != true
        val drafts = mutableListOf<PredictionDraft>()
        bets.forEachIndexed { index, reds ->
            val blueList = when (type) {
                LotteryType.SSQ -> listOf((1..16).random())
                LotteryType.DLT -> (1..12).shuffled().take(2).sorted()
                LotteryType.KL8, LotteryType.FC3D, LotteryType.PL3, LotteryType.PL5 -> emptyList()
            }
            val strategy = "$strategyPrefix#${index + 1}"
            val draft = PredictionDraft(
                lotteryType = type,
                redBalls = if (keepOrder) reds else reds.sorted(),
                blueBalls = blueList,
                strategy = strategy,
                kind = PredictionKind.SINGLE,
                kl8PlayType = if (type == LotteryType.KL8) _uiState.value.shrinkConfig.kl8PlayType else null,
                blueSource = if (blueList.isEmpty()) BlueSource.NONE else BlueSource.GENERATED_CONFIRMED,
                digit3PlayType = digit3Play
            )
            try {
                PredictionRules.validate(draft)
                drafts.add(draft)
            } catch (_: Exception) {}
        }
        if (drafts.isEmpty()) {
            feedback("未找到有效的缩水注数")
            return
        }
        if (_uiState.value.isSavingPrediction) return
        _uiState.value = _uiState.value.copy(
            pendingPredictions = _uiState.value.pendingPredictions + drafts,
            pendingTargetIssue = _uiState.value.nextIssueTarget,
            predictionSaveError = null,
            pendingEditedAtEpoch = null
        )
    }

    /**
     * 将 AI 推荐的红球一键设置为心水红球
     */
    fun applyAiBetToHeartBalls(betIndex: Int) {
        val result = _uiState.value.aiResult ?: return
        if (result.lotteryType != _uiState.value.currentType) return
        if (betIndex in result.recommendedBets.indices) {
            val (reds, _) = result.recommendedBets[betIndex]
            setHeartBalls(reds.toSet())
        }
    }

    /**
     * 清除当前 AI 结果
     */
    fun clearAiResult() {
        aiGeneration++
        aiJob?.cancel()
        aiTestJob?.cancel()
        _uiState.value = _uiState.value.copy(aiResult = null, aiError = null, isAiLoading = false)
    }

    private fun collectionSnapshot(state: LotteryUiState, target: String): CollectionSnapshot? {
        if (state.collectedBallsText.isBlank() && state.frequencyResult.parsedCompleteBets.isEmpty()) return null
        return CollectionSnapshot(state.currentType, target, state.collectedBallsText,
            state.frequencyResult.parsedCompleteBets.map { it.first.toList() to it.second.toList() }, parserVersion=state.frequencyResult.parserVersion)
    }

    fun saveCollectedBatch(targetIssue: String, origin: ArchiveOrigin, source: String) {
        val state = _uiState.value
        CollectionInputPolicy.error(state.collectedBallsText,state.frequencyResult)?.let { feedback(it); return }
        if (state.isParsingCollectedText) { feedback("号码正在解析，请稍后归档"); return }
        val snapshot = collectionSnapshot(state, targetIssue.trim())
        if (snapshot == null || snapshot.groups.isEmpty()) { feedback("请先输入并解析收集号码"); return }
        try { PredictionRules.validateTarget(targetIssue.trim()) }
        catch (e: Exception) { feedback(e.message ?: "期号无效"); return }
        viewModelScope.launch {
            try {
                withContext(ioDispatcher) { archiveStore.saveCollection(snapshot.copy(origin = origin, sourceLabel = source.trim().ifBlank { "手工收集" }), System.currentTimeMillis()) }
                if (_uiState.value.currentType == state.currentType) { feedback("收集批次已归档（相同内容自动去重）"); refreshMemoryArchive() }
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { if (_uiState.value.currentType == state.currentType) feedback("归档失败，请检查期号、文本长度及存储") }
        }
    }

    fun refreshMemoryArchive() {
        val type = _uiState.value.currentType
        val generation = ++archiveRefreshGeneration
        val periods=_uiState.value.aiMemoryOptions.historyPeriods
        archiveRefreshJob?.cancel()
        archiveRefreshJob = viewModelScope.launch {
            _uiState.value=_uiState.value.copy(isSettlingArchive=true)
            try {
                val archiveData = withContext(ioDispatcher) {
                    val context=coroutineContext
                    val result=archiveStore.settle(type){context.ensureActive()}
                    Triple(archiveStore.overview(type),archiveStore.performance(type,periods),result)
                }
                if (generation == archiveRefreshGeneration && _uiState.value.currentType == type) {
                    _uiState.value = _uiState.value.copy(memoryArchive = archiveData.first, performanceReport=archiveData.second,
                        settlementResult=archiveData.third, memoryArchiveError = null)
                    val curIssue = _uiState.value.currentIssue
                    if (curIssue.isNotBlank()) loadDashboardReview(type, curIssue)
                }
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) {
                if (generation == archiveRefreshGeneration && _uiState.value.currentType == type) {
                    _uiState.value = _uiState.value.copy(memoryArchive = MemoryArchiveOverview(), performanceReport = PerformanceReport(), memoryArchiveError = "归档结算或读取失败，请检查存储后刷新")
                }
            } finally {
                if(generation==archiveRefreshGeneration&&_uiState.value.currentType==type)_uiState.value=_uiState.value.copy(isSettlingArchive=false)
            }
        }
    }

    fun updateAiMemoryOptions(options:AiMemoryOptions) {
        if(options.historyPeriods !in 1..200||options.candidateCount !in 12..20)return
        clearAiResult()
        savedStateHandle["memoryEnabled"]=options.enabled;savedStateHandle["twoStage"]=options.twoStage
        savedStateHandle["adaptive"]=options.adaptive;savedStateHandle["memoryPeriods"]=options.historyPeriods
        savedStateHandle["candidateCount"]=options.candidateCount
        _uiState.value=_uiState.value.copy(aiMemoryOptions=options)
        refreshMemoryArchive()
    }

    fun showMemoryArchiveRun(id: String?) {
        val generation = ++archiveDetailGeneration
        archiveDetailJob?.cancel()
        _uiState.value = _uiState.value.copy(memoryArchiveDetail = null, memoryCollectionDetail = null)
        if (id == null) return
        val type = _uiState.value.currentType
        archiveDetailJob = viewModelScope.launch {
            try {
                val detail = withContext(ioDispatcher) { archiveStore.detail(id) }
                if (generation == archiveDetailGeneration && _uiState.value.currentType == type) _uiState.value = _uiState.value.copy(memoryArchiveDetail = detail)
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { feedback("归档详情读取失败") }
        }
    }

    fun markPendingPredictionEdited() {
        if (!_uiState.value.isSavingPrediction) _uiState.value = _uiState.value.copy(pendingEditedAtEpoch = System.currentTimeMillis())
    }

    fun showMemoryCollection(id: String) {
        showMemoryArchiveRun(null)
        val generation = archiveDetailGeneration
        val type = _uiState.value.currentType
        archiveDetailJob = viewModelScope.launch {
            try {
                val detail = withContext(ioDispatcher) { archiveStore.collection(id) }
                if (generation == archiveDetailGeneration && _uiState.value.currentType == type) _uiState.value = _uiState.value.copy(memoryCollectionDetail = detail)
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { feedback("收集批次读取失败") }
        }
    }

    // ==================== 逐期开奖复盘控制 (v1.0.8) ====================
    fun openIssueReview(initialIssue: String? = null) {
        val type = _uiState.value.currentType
        val generation = ++reviewGeneration
        reviewJob?.cancel()
        savedStateHandle["reviewOpen"] = true
        if (initialIssue != null) savedStateHandle["reviewIssue"] = initialIssue
        _uiState.value = _uiState.value.copy(
            showIssueReviewDialog = true,
            isReviewLoading = true,
            issueReviewError = null
        )
        reviewJob = viewModelScope.launch {
            try {
                val (options, targetIssue, detail) = withContext(ioDispatcher) {
                    val context = coroutineContext
                    // 确保最新开奖已同步结算
                    archiveStore.settle(type) { context.ensureActive() }
                    val opts = archiveStore.reviewOptions(type, 50)
                    val chosen = initialIssue?.takeIf { target -> opts.any { it.issue == target } }
                        ?: opts.firstOrNull { it.hasDraw }?.issue
                        ?: opts.firstOrNull()?.issue
                    val reviewDetail = chosen?.let { archiveStore.issueReview(type, it) }
                    Triple(opts, chosen, reviewDetail)
                }
                if (generation == reviewGeneration && _uiState.value.currentType == type) {
                    savedStateHandle["reviewIssue"] = targetIssue
                    _uiState.value = _uiState.value.copy(
                        reviewOptions = options,
                        selectedReviewIssue = targetIssue,
                        issueReviewDetail = detail,
                        isReviewLoading = false,
                        issueReviewError = null
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                if (generation == reviewGeneration && _uiState.value.currentType == type) {
                    _uiState.value = _uiState.value.copy(
                        isReviewLoading = false,
                        issueReviewError = "复盘数据加载失败，请检查存储后重试"
                    )
                }
            }
        }
    }

    fun selectReviewIssue(issue: String) {
        val type = _uiState.value.currentType
        val generation = ++reviewGeneration
        reviewJob?.cancel()
        savedStateHandle["reviewIssue"] = issue
        _uiState.value = _uiState.value.copy(
            selectedReviewIssue = issue,
            isReviewLoading = true,
            issueReviewError = null
        )
        reviewJob = viewModelScope.launch {
            try {
                val detail = withContext(ioDispatcher) {
                    val context = coroutineContext
                    archiveStore.settle(type) { context.ensureActive() }
                    archiveStore.issueReview(type, issue)
                }
                if (generation == reviewGeneration && _uiState.value.currentType == type) {
                    _uiState.value = _uiState.value.copy(
                        issueReviewDetail = detail,
                        isReviewLoading = false,
                        issueReviewError = null
                    )
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                if (generation == reviewGeneration && _uiState.value.currentType == type) {
                    _uiState.value = _uiState.value.copy(
                        isReviewLoading = false,
                        issueReviewError = "第 $issue 期复盘详情读取失败"
                    )
                }
            }
        }
    }

    fun closeIssueReview() {
        reviewGeneration++
        reviewJob?.cancel()
        savedStateHandle["reviewOpen"] = false
        _uiState.value = _uiState.value.copy(
            showIssueReviewDialog = false,
            isReviewLoading = false,
            issueReviewError = null
        )
    }

    private fun loadDashboardReview(type: LotteryType, issue: String) {
        if (issue.isBlank()) return
        val generation = ++dashboardReviewGeneration
        dashboardReviewJob?.cancel()
        dashboardReviewJob = viewModelScope.launch {
            try {
                val detail = withContext(ioDispatcher) {
                    archiveStore.issueReview(type, issue)
                }
                if (generation == dashboardReviewGeneration &&
                    _uiState.value.currentType == type &&
                    _uiState.value.currentIssue == issue
                ) {
                    _uiState.value = _uiState.value.copy(dashboardIssueReview = detail)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // 看板复盘摘要加载失败不影响主看板展示
            }
        }
    }

    // ==================== 复式缩水与旋转矩阵控制 ====================
    fun toggleShrinkBall(ball: Int) {
        val current = _uiState.value.shrinkSelectedBalls.toMutableSet()
        if (ball in current) current.remove(ball) else current.add(ball)
        savedStateHandle["shrink"] = current.toIntArray()
        _uiState.value = _uiState.value.copy(shrinkSelectedBalls = current)
    }

    fun setShrinkBalls(balls: Set<Int>) {
        savedStateHandle["shrink"] = balls.toIntArray()
        _uiState.value = _uiState.value.copy(shrinkSelectedBalls = balls)
    }

    fun clearShrinkBalls() {
        savedStateHandle["shrink"] = intArrayOf()
        _uiState.value = _uiState.value.copy(
            shrinkSelectedBalls = emptySet(),
            shrinkResult = null
        )
    }

    fun importHeartToShrink() {
        val hearts = _uiState.value.myHeartBalls
        setShrinkBalls(hearts)
    }

    fun updateShrinkConfig(config: ShrinkFilterConfig) {
        _uiState.value = _uiState.value.copy(shrinkConfig = config)
    }

    fun runShrinkCalculation() {
        val selected = _uiState.value.shrinkSelectedBalls.toList()
        val type = _uiState.value.currentType
        val config = _uiState.value.shrinkConfig
        val minCount = when {
            type == LotteryType.KL8 -> config.kl8PlayType.pickCount
            type.isDigit3Type && config.digit3PlayType == Digit3PlayType.GROUP_3 -> 2
            else -> type.redCount
        }
        val titleText = when {
            type == LotteryType.KL8 -> "快乐8[${config.kl8PlayType.title}]"
            type.isDigit3Type -> "${type.title}[${config.digit3PlayType.title}]"
            else -> type.title
        }
        val maxCount = when {
            type == LotteryType.KL8 -> 14
            type.isDigitType -> 10
            else -> 16
        }
        if (selected.size < minCount) {
            _uiState.value = _uiState.value.copy(
                errorMessage = "选号池号码不足：" + titleText + "至少需要选择 " + minCount + " 个红球"
            )
            return
        }
        if (selected.size > maxCount) {
            _uiState.value = _uiState.value.copy(
                errorMessage = "选号池超出上限：" + titleText + "最多支持选择 " + maxCount + " 个红球，以防内存溢出"
            )
            return
        }

        val targetType = type
        val currentGen = ++shrinkGeneration
        shrinkJob?.cancel()
        shrinkJob = viewModelScope.launch {
            _uiState.value = _uiState.value.copy(isShrinking = true, errorMessage = null)
            try {
                val result = repository.executeShrink(targetType, selected, config)
                // 核心修复 (P2-3)：校验当前任务版本与彩种，旧任务结果直接废弃
                if (currentGen != shrinkGeneration || _uiState.value.currentType != targetType) return@launch

                _uiState.value = _uiState.value.copy(
                    shrinkResult = result
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (currentGen == shrinkGeneration && _uiState.value.currentType == targetType) {
                    _uiState.value = _uiState.value.copy(errorMessage = "缩水计算失败: ${e.message}")
                }
            } finally {
                // 核心修复 (P2-3)：严格校验 currentGen == shrinkGeneration，旧任务退出绝不冲掉新任务的 isShrinking
                if (currentGen == shrinkGeneration) {
                    _uiState.value = _uiState.value.copy(isShrinking = false)
                }
            }
        }
    }

    fun saveShrinkBetToPrediction(reds: List<Int>) {
        val type = _uiState.value.currentType
        val blueList = when (type) {
            LotteryType.SSQ -> listOf((1..16).random())
            LotteryType.DLT -> (1..12).shuffled().take(2).sorted()
            LotteryType.KL8, LotteryType.FC3D, LotteryType.PL3, LotteryType.PL5 -> emptyList()
        }
        val playSuffix = when {
            type == LotteryType.KL8 -> "[${_uiState.value.shrinkConfig.kl8PlayType.title}]"
            type.isDigit3Type -> "[${_uiState.value.shrinkConfig.digit3PlayType.title}]"
            else -> ""
        }
        val strategy = "复式缩水$playSuffix[" + _uiState.value.shrinkConfig.wheelMode.title + "]"
        savePredictionRecord(redBalls = reds, blueBalls = blueList, strategy = strategy,
            kind = PredictionKind.SINGLE, playType = if (type == LotteryType.KL8) _uiState.value.shrinkConfig.kl8PlayType else null,
            blueSource = if (blueList.isEmpty()) BlueSource.NONE else BlueSource.GENERATED_CONFIRMED,
            digit3PlayType = if (type.isDigit3Type) _uiState.value.shrinkConfig.digit3PlayType else null)
    }

    // ==================== 全景网格走势图控制 ====================
    fun loadTrendMatrixData() {
        val type = _uiState.value.currentType
        val limit = _uiState.value.trendMatrixLimit
        val desc = _uiState.value.trendDescOrder
        val generation = ++trendGeneration
        trendJob?.cancel()
        trendJob = viewModelScope.launch {
            _uiState.value = _uiState.value.copy(isTrendLoading = true)
            try {
                val data = repository.getTrendMatrixData(type, limit, desc)
                if (generation == trendGeneration && _uiState.value.currentType == type) {
                    _uiState.value = _uiState.value.copy(trendMatrixData = data)
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (generation == trendGeneration && _uiState.value.currentType == type) {
                    _uiState.value = _uiState.value.copy(errorMessage = "走势加载失败：${e.message}")
                }
            } finally {
                if (generation == trendGeneration) _uiState.value = _uiState.value.copy(isTrendLoading = false)
            }
        }
    }

    fun setTrendLimit(limit: Int) {
        if (_uiState.value.trendMatrixLimit == limit) return
        _uiState.value = _uiState.value.copy(trendMatrixLimit = limit)
        loadTrendMatrixData()
    }

    fun toggleTrendOrder() {
        val newDesc = !_uiState.value.trendDescOrder
        _uiState.value = _uiState.value.copy(trendDescOrder = newDesc)
        loadTrendMatrixData()
    }

    // ==================== 数据备份与迁移控制 ====================
    fun exportArchiveBackupToUri(uri: Uri) {
        if (_uiState.value.isBackupBusy) return
        _uiState.value = _uiState.value.copy(isBackupBusy = true, backupError = null, backupMessage = null)
        viewModelScope.launch {
            try {
                val json = withContext(ioDispatcher) {
                    val data = archiveStore.exportBackupJson(System.currentTimeMillis())
                    val out = getApplication<Application>().contentResolver.openOutputStream(uri)
                        ?: throw IllegalStateException("无法打开目标写入文件")
                    out.bufferedWriter(Charsets.UTF_8).use { it.write(data) }
                    data
                }
                val summary = archiveStore.inspectBackup(json)
                _uiState.value = _uiState.value.copy(
                    isBackupBusy = false,
                    backupMessage = "导出成功（不含 API Key）：共 ${summary.predictionCount} 条预测、${summary.collectionBatchCount} 批收集、${summary.aiRunCount} 次推演"
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _uiState.value = _uiState.value.copy(
                    isBackupBusy = false,
                    backupError = "备份导出失败：${e.message ?: "存储异常"}"
                )
            }
        }
    }

    fun prepareBackupRestoreFromUri(uri: Uri) {
        if (_uiState.value.isBackupBusy) return
        _uiState.value = _uiState.value.copy(isBackupBusy = true, backupError = null, backupMessage = null)
        viewModelScope.launch {
            try {
                val (rawJson, summary) = withContext(ioDispatcher) {
                    val input = getApplication<Application>().contentResolver.openInputStream(uri)
                        ?: throw IllegalStateException("无法读取所选文件")
                    val text = input.bufferedReader(Charsets.UTF_8).use { it.readText() }
                    text to archiveStore.inspectBackup(text)
                }
                _uiState.value = _uiState.value.copy(
                    isBackupBusy = false,
                    pendingBackupSummary = summary,
                    pendingBackupRawJson = rawJson
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _uiState.value = _uiState.value.copy(
                    isBackupBusy = false,
                    backupError = "备份文件校验失败：${e.message ?: "格式无效"}"
                )
            }
        }
    }

    fun confirmBackupRestore() {
        val rawJson = _uiState.value.pendingBackupRawJson ?: return
        if (_uiState.value.isBackupBusy) return
        _uiState.value = _uiState.value.copy(isBackupBusy = true, backupError = null)
        viewModelScope.launch {
            try {
                val result = withContext(ioDispatcher) {
                    archiveStore.restoreBackupJson(rawJson)
                }
                _uiState.value = _uiState.value.copy(
                    isBackupBusy = false,
                    pendingBackupSummary = null,
                    pendingBackupRawJson = null,
                    backupMessage = "恢复完成：已还原 ${result.predictionCount} 条预测、${result.collectionBatchCount} 批收集、${result.aiRunCount} 次推演（API Key 需在设置中单独配置）"
                )
                // 刷新全部业务数据并按当前开奖重结算
                loadPredictions(page = 0)
                refreshMemoryArchive()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _uiState.value = _uiState.value.copy(
                    isBackupBusy = false,
                    backupError = "恢复失败（已自动回滚原数据）：${e.message ?: "写入异常"}"
                )
            }
        }
    }

    fun dismissBackupRestore() {
        _uiState.value = _uiState.value.copy(
            pendingBackupSummary = null,
            pendingBackupRawJson = null,
            backupError = null,
            backupMessage = null
        )
    }
}
