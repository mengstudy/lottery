package com.lottery.analyzer.ui.viewmodel

import android.app.Application
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.viewModelScope
import com.lottery.analyzer.data.db.AiSettingsStore
import com.lottery.analyzer.data.db.MemoryArchiveStore
import com.lottery.analyzer.data.engine.LotteryAnalysisEngine
import com.lottery.analyzer.data.model.*
import com.lottery.analyzer.data.repository.*
import com.lottery.analyzer.data.sync.SyncReport
import kotlinx.coroutines.*
import kotlinx.coroutines.test.*
import org.junit.Assert.*
import org.junit.After
import org.junit.Before
import org.junit.Test
import java.time.LocalDate

@OptIn(ExperimentalCoroutinesApi::class)
class LotteryViewModelTest {
    private val dispatcher=StandardTestDispatcher()
    private val models=mutableListOf<LotteryViewModel>()
    @Before fun setup(){Dispatchers.setMain(dispatcher)}
    @After fun cleanup(){models.forEach{it.viewModelScope.cancel()};Dispatchers.resetMain()}
    private fun model(repo:FakeRepository=FakeRepository(),handle:SavedStateHandle=SavedStateHandle(),client:AiRecommendationClient?=null,archive:MemoryArchiveStore=FakeArchiveStore()):LotteryViewModel =
        LotteryViewModel(Application(),handle,repo,object:AiSettingsStore {
            override fun getAiConfig()=AiConfig(apiKey="offline-test")
            override fun saveAiConfig(config:AiConfig){}
            override fun selectProviderPreset(provider:AiProvider)=AiConfig(provider=provider)
        },dispatcher,dispatcher,client,archive).also{models.add(it)}

    @Test fun collectionOnlyArchivesOnExplicitActionAndRetainsTheOriginalSnapshot()=runTest {
        val archive=FakeArchiveStore();val vm=model(archive=archive);advanceUntilIdle()
        vm.updateCollectedBallsText("01 02 03 04 05 06 + 01");advanceUntilIdle()
        assertTrue(archive.collections.isEmpty())
        vm.saveCollectedBatch("2026124",ArchiveOrigin.REALTIME_RECOMMEND,"source");advanceUntilIdle()
        assertEquals(1,archive.collections.size)
        val snapshot=archive.collections.single()
        vm.updateCollectedBallsText("07 08 09 10 11 12 + 02");advanceUntilIdle()
        assertEquals("01 02 03 04 05 06 + 01",snapshot.rawText)
        assertEquals((1..6).toList(),snapshot.groups.single().first)
        assertEquals(1,archive.collections.size)
    }

    @Test fun memoryAndCandidateOptionsPersistAndFrozenSelectionReachesClient()=runTest {
        var captured:AiRecommendationRequest?=null
        val client=object:AiRecommendationClient {
            override suspend fun generateRecommendation(request:AiRecommendationRequest):Result<AiRecommendationResult> {
                captured=request;return Result.failure(Exception("offline"))
            }
        }
        val handle=SavedStateHandle();val vm=model(handle=handle,client=client);advanceUntilIdle()
        val options=AiMemoryOptions(enabled=true,twoStage=true,adaptive=false,historyPeriods=60,candidateCount=12)
        vm.updateAiMemoryOptions(options);vm.runAiAnalysis(AiAnalysisMode.FULL_RECOMMEND);advanceUntilIdle()
        assertEquals(60,captured!!.memoryContext!!.historyPeriods)
        assertEquals(12,captured!!.selectionContext!!.candidates.size)
        assertNotNull(captured!!.preparedPrompt)
        val restored=model(handle=handle);advanceUntilIdle();assertEquals(options,restored.uiState.value.aiMemoryOptions)
        captured=null
        vm.updateAiMemoryOptions(options.copy(enabled=false,twoStage=false));vm.runAiAnalysis(AiAnalysisMode.FULL_RECOMMEND);advanceUntilIdle()
        assertNotNull(captured);assertNull(captured!!.memoryContext);assertNull(captured!!.selectionContext)
    }

    @Test fun invalidCollectorRowsBlockArchiveAndModelRatherThanUsingValidSubset()=runTest {
        var calls=0
        val client=object:AiRecommendationClient {override suspend fun generateRecommendation(request:AiRecommendationRequest):Result<AiRecommendationResult>{calls++;return Result.failure(Exception("unexpected"))}}
        val archive=FakeArchiveStore();val vm=model(client=client,archive=archive);advanceUntilIdle()
        vm.updateCollectedBallsText("01 02 03 04 05 06 + 01\n01 99 + 01");advanceUntilIdle()
        assertEquals(1,vm.uiState.value.frequencyResult.validGroupsCount)
        assertEquals(1,vm.uiState.value.frequencyResult.rejectedRows)
        vm.runAiAnalysis(AiAnalysisMode.FULL_RECOMMEND);advanceUntilIdle()
        vm.saveCollectedBatch("2026124",ArchiveOrigin.REALTIME_RECOMMEND,"");advanceUntilIdle()
        assertEquals(0,calls);assertTrue(archive.collections.isEmpty())
        assertTrue(vm.uiState.value.aiError!!.contains("未通过校验"))
    }

    @Test fun oversizedDraftClearsOldStatsStopsParsingAndBlocksNewAiOrManualConfirmation()=runTest {
        var calls=0
        val client=object:AiRecommendationClient {override suspend fun generateRecommendation(request:AiRecommendationRequest):Result<AiRecommendationResult> {calls++;return Result.failure(Exception("not expected"))}}
        val repo=FakeRepository();val archive=FakeArchiveStore();val handle=SavedStateHandle()
        val vm=model(repo,handle,client,archive);advanceUntilIdle()
        val valid="01 02 03 04 05 06 + 01"
        vm.updateCollectedBallsText(valid);advanceUntilIdle();assertEquals(1,vm.uiState.value.frequencyResult.validGroupsCount)
        vm.updateCollectedBallsText(valid.padEnd(CollectionInputPolicy.MAX_CHARS+1,' '));advanceUntilIdle()
        assertFalse(vm.uiState.value.isParsingCollectedText)
        assertEquals(0,vm.uiState.value.frequencyResult.validGroupsCount)
        assertEquals(valid,handle.get<String>("collected"))
        vm.runAiAnalysis(AiAnalysisMode.FULL_RECOMMEND);advanceUntilIdle()
        assertEquals(0,calls);assertTrue(vm.uiState.value.aiError!!.contains("20000"))
        vm.saveCollectedBatch("2026124",ArchiveOrigin.REALTIME_RECOMMEND,"");advanceUntilIdle()
        assertTrue(archive.collections.isEmpty())
        vm.savePredictionRecord((1..6).toList(),listOf(1),"manual")
        vm.confirmPendingPredictions("2026124");advanceUntilIdle()
        assertTrue(repo.saved.isEmpty());assertTrue(vm.uiState.value.predictionSaveError!!.contains("20000"))
        vm.updateCollectedBallsText(valid);advanceUntilIdle();vm.confirmPendingPredictions("2026124");advanceUntilIdle()
        assertEquals(1,repo.saved.size)
    }

    @Test fun aiUsesLatestRetainedFactsAndPersistsOriginalModelAndWindow()=runTest {
        val repo=FakeRepository()
        var captured:AiRecommendationRequest?=null
        val client=object:AiRecommendationClient {
            override suspend fun generateRecommendation(request:AiRecommendationRequest):Result<AiRecommendationResult> {
                captured=request
                return Result.success(AiRecommendationResult(request.mode,request.targetNextIssue,"offline","offline",
                    listOf((1..6).toList() to listOf(1)),"offline",request.lotteryType,
                    requestedCount=request.betCount,parsedCount=1,windowContext=request.windowContext,
                    baseIssue=request.analysis.issue,providerName="captured-provider",modelName="snapshot-model"))
            }
        }
        val vm=model(repo,client=client);advanceUntilIdle()
        vm.updateAiWindowOptions(AiWindowOptions(periods=100))
        vm.runAiAnalysis(AiAnalysisMode.FULL_RECOMMEND,3);advanceUntilIdle()
        assertEquals("2026123",captured!!.analysis.issue)
        assertEquals(100,captured!!.windowContext!!.stats.requestedPeriods)
        assertEquals(1,captured!!.windowContext!!.stats.sampleCount)
        vm.saveAiBetToPrediction(0)
        val draft=vm.uiState.value.pendingPredictions.single()
        assertTrue(draft.strategy.contains("captured-provider/snapshot-model"))
        assertTrue(draft.strategy.contains("100期(实1)"))
        assertEquals(PredictionKind.SINGLE,draft.kind)
        assertTrue(repo.saved.isEmpty())
        assertNotNull(draft.archiveParentEntryId)
        vm.updateCollectedBallsText("x".repeat(CollectionInputPolicy.MAX_CHARS+1));advanceUntilIdle()
        vm.markPendingPredictionEdited();vm.confirmPendingPredictions("2026124",listOf(2));advanceUntilIdle()
        assertEquals(draft.archiveParentEntryId,repo.saved.single().archiveParentEntryId)
        assertNotNull(repo.saved.single().archiveEditedAtEpoch)
        assertNull(repo.saved.single().collectionSnapshot)
    }

    @Test fun singleAndBulkAiSaveKeepTheResultTargetIssueInPendingState()=runTest {
        val target = "26148"
        val client = object : AiRecommendationClient {
            override suspend fun generateRecommendation(request: AiRecommendationRequest): Result<AiRecommendationResult> =
                Result.success(AiRecommendationResult(
                    mode = request.mode, targetIssue = target, rawResponse = "ok", analysisText = "ok",
                    recommendedBets = listOf((1..6).toList() to listOf(1), (7..12).toList() to listOf(2)),
                    strategySummary = "test", lotteryType = request.lotteryType, requestedCount = 2, parsedCount = 2
                ))
        }
        val vm = model(client = client); advanceUntilIdle()
        vm.runAiAnalysis(AiAnalysisMode.FULL_RECOMMEND, 2); advanceUntilIdle()
        assertEquals(target, vm.uiState.value.aiResult?.targetIssue)

        vm.saveAiBetToPrediction(0)
        assertEquals(target, vm.uiState.value.pendingTargetIssue)
        vm.updatePendingTargetIssue("26149")
        assertEquals("26149", vm.uiState.value.pendingTargetIssue)
        vm.dismissPendingPredictions()

        vm.saveAllAiBetsToPrediction()
        assertEquals(target, vm.uiState.value.pendingTargetIssue)
    }

    @Test fun changedAiWindowCancelsAndRejectsLateResponseAndRestoresSettings()=runTest {
        val gate=CompletableDeferred<Unit>()
        var captured:AiRecommendationRequest?=null
        val client=object:AiRecommendationClient {
            override suspend fun generateRecommendation(request:AiRecommendationRequest):Result<AiRecommendationResult> {
                captured=request
                withContext(NonCancellable){gate.await()}
                return Result.success(AiRecommendationResult(request.mode,request.targetNextIssue,"late","late",emptyList(),"late"))
            }
        }
        val handle=SavedStateHandle()
        val vm=model(handle=handle,client=client);advanceUntilIdle()
        vm.runAiAnalysis(AiAnalysisMode.FULL_RECOMMEND);runCurrent()
        assertNotNull(captured);assertTrue(vm.uiState.value.isAiLoading)
        vm.updateAiWindowOptions(AiWindowOptions(periods=30,strategy=com.lottery.analyzer.data.engine.WindowStrategy.CONSECUTIVE))
        gate.complete(Unit);advanceUntilIdle()
        assertNull(vm.uiState.value.aiResult);assertFalse(vm.uiState.value.isAiLoading)
        val restored=model(handle=handle);advanceUntilIdle()
        assertEquals(vm.uiState.value.aiWindowOptions,restored.uiState.value.aiWindowOptions)
    }

    @Test fun kl8RequestHasNoWindowFactsEvenWhenWindowSettingIsEnabled()=runTest {
        var captured:AiRecommendationRequest?=null
        val client=object:AiRecommendationClient {
            override suspend fun generateRecommendation(request:AiRecommendationRequest):Result<AiRecommendationResult> {
                captured=request;return Result.failure(IllegalStateException("offline"))
            }
        }
        val vm=model(client=client);advanceUntilIdle();vm.switchLotteryType(LotteryType.KL8);advanceUntilIdle()
        vm.runAiAnalysis(AiAnalysisMode.FULL_RECOMMEND);advanceUntilIdle()
        assertEquals(LotteryType.KL8,captured!!.lotteryType);assertNull(captured!!.windowContext)
        assertFalse(vm.uiState.value.isAiLoading)
    }

    @Test fun clearedInputCannotBeRestoredByOldParser()=runTest {
        val vm=model();advanceUntilIdle()
        vm.updateCollectedBallsText("01020304 05 06 + 0510 12 16");vm.clearCollectedBalls();advanceUntilIdle()
        assertEquals("",vm.uiState.value.collectedBallsText);assertEquals(0,vm.uiState.value.frequencyResult.validGroupsCount)
        vm.updateCollectedBallsText("01020304 05 06 + 0510 12 16");advanceUntilIdle()
        assertEquals((1..6).toList(),vm.uiState.value.frequencyResult.parsedBets.single())
    }
    @Test fun progressFromOldSyncCannotTouchNewTypeOrSelection()=runTest {
        val repo=FakeRepository();val vm=model(repo);advanceUntilIdle()
        repo.syncGate=CompletableDeferred();vm.syncAllHistoryData();runCurrent()
        val old=repo.progress!!
        vm.switchLotteryType(LotteryType.DLT);advanceUntilIdle();vm.toggleHeartBall(35)
        withContext(Dispatchers.Default){old(99,999)}
        assertEquals(setOf(35),vm.uiState.value.myHeartBalls);assertNull(vm.uiState.value.syncAllProgress)
    }
    @Test fun currentSyncProgressPreservesUserSelection()=runTest {
        val repo=FakeRepository();val vm=model(repo);advanceUntilIdle()
        repo.syncGate=CompletableDeferred();vm.syncAllHistoryData();runCurrent();vm.toggleHeartBall(33)
        withContext(Dispatchers.Default){repo.progress!!(2,60)}
        assertEquals(setOf(33),vm.uiState.value.myHeartBalls);assertTrue(vm.uiState.value.syncAllProgress!!.contains("60"))
        repo.syncGate!!.complete(Unit);advanceUntilIdle();assertFalse(vm.uiState.value.isSyncingAll)
    }
    @Test fun trendFailureClearsBusyAndSurfacesError()=runTest {
        val repo=FakeRepository();repo.failTrend=true;val vm=model(repo);advanceUntilIdle()
        vm.loadTrendMatrixData();advanceUntilIdle()
        assertFalse(vm.uiState.value.isTrendLoading);assertTrue(vm.uiState.value.errorMessage!!.contains("走势"))
    }
    @Test fun saveRequiresConfirmationAndFailureDoesNotReportSuccess()=runTest {
        val repo=FakeRepository();val vm=model(repo);advanceUntilIdle()
        vm.savePredictionRecord(listOf(1,2),strategy="reference",kind=PredictionKind.REFERENCE)
        assertTrue(repo.saved.isEmpty());assertTrue(vm.uiState.value.pendingPredictions.isNotEmpty())
        repo.failSave=true;vm.confirmPendingPredictions("2026124");advanceUntilIdle()
        assertTrue(repo.saved.isEmpty());assertNotNull(vm.uiState.value.predictionSaveError);assertFalse(vm.uiState.value.isSavingPrediction)
        repo.failSave=false;vm.confirmPendingPredictions("2026124");advanceUntilIdle()
        assertEquals(PredictionKind.REFERENCE,repo.saved.single().kind);assertTrue(repo.saved.single().blueBalls.isEmpty())
        assertTrue(repo.saved.single().createdAtEpoch>0);assertTrue(vm.uiState.value.pendingPredictions.isEmpty())
    }
    @Test fun repeatedFeedbackHasDifferentIdentityAndCanBeConsumed()=runTest {
        val vm=model();advanceUntilIdle()
        vm.deletePredictionRecord(99);advanceUntilIdle();val first=vm.uiState.value.predictionFeedbackId
        vm.consumePredictionFeedback(first);assertNull(vm.uiState.value.predictionFeedback)
        vm.deletePredictionRecord(99);advanceUntilIdle()
        assertTrue(vm.uiState.value.predictionFeedbackId>first);assertNotNull(vm.uiState.value.predictionFeedback)
        vm.consumePredictionFeedback(first);assertNotNull(vm.uiState.value.predictionFeedback)
    }
    @Test fun savedBusinessInputIsRestoredWithoutPersistingApiKey()=runTest {
        val handle=SavedStateHandle(mapOf("type" to "KL8","hearts" to intArrayOf(1,80),"collected" to "010203","play" to "XUAN_THREE"))
        val vm=model(handle=handle);advanceUntilIdle()
        assertEquals(LotteryType.KL8,vm.uiState.value.currentType);assertEquals(setOf(1,80),vm.uiState.value.myHeartBalls)
        assertEquals(Kl8PlayType.XUAN_THREE,vm.uiState.value.kl8PlayType);assertEquals("010203",vm.uiState.value.collectedBallsText)
        assertFalse(handle.keys().any{it.contains("key",ignoreCase=true)})
    }
    @Test fun aiCannotUseOldFrequencyWhileNewInputIsParsing()=runTest {
        val vm=model();advanceUntilIdle();vm.updateCollectedBallsText("010203040506 + 01")
        vm.runAiAnalysis(AiAnalysisMode.HEART_FUSION)
        assertFalse(vm.uiState.value.isAiLoading);assertTrue(vm.uiState.value.aiError!!.contains("解析"))
        advanceUntilIdle()
    }

    @Test fun delayedCredentialReadDoesNotResetNewUserInput()=runTest {
        val entered=java.util.concurrent.CountDownLatch(1)
        val release=java.util.concurrent.CountDownLatch(1)
        val finished=java.util.concurrent.CountDownLatch(1)
        val store=object:AiSettingsStore {
            override fun getAiConfig():AiConfig {entered.countDown();check(release.await(3,java.util.concurrent.TimeUnit.SECONDS));finished.countDown();return AiConfig(apiKey="ready")}
            override fun saveAiConfig(config:AiConfig){}
            override fun selectProviderPreset(provider:AiProvider)=AiConfig(provider=provider)
        }
        val vm=LotteryViewModel(Application(),SavedStateHandle(),FakeRepository(),store,Dispatchers.IO,dispatcher).also{models.add(it)}
        runCurrent()
        withContext(Dispatchers.IO){assertTrue(entered.await(3,java.util.concurrent.TimeUnit.SECONDS))}
        vm.toggleHeartBall(33)
        release.countDown()
        withContext(Dispatchers.IO){assertTrue(finished.await(3,java.util.concurrent.TimeUnit.SECONDS))}
        advanceUntilIdle()
        assertEquals(setOf(33),vm.uiState.value.myHeartBalls)
        assertNotNull(LotteryViewModel::class.java.getConstructor(Application::class.java,SavedStateHandle::class.java))
    }

    @Test fun consecutiveConfigurationSavesRemainOrderedInStorageAndUi()=runTest {
        val read=java.util.concurrent.CountDownLatch(1)
        val first=java.util.concurrent.CountDownLatch(1)
        val release=java.util.concurrent.CountDownLatch(1)
        val second=java.util.concurrent.CountDownLatch(1)
        val written=java.util.Collections.synchronizedList(mutableListOf<String>())
        val store=object:AiSettingsStore {
            override fun getAiConfig():AiConfig {read.countDown();return AiConfig()}
            override fun saveAiConfig(config:AiConfig){
                if(config.modelName=="first"){first.countDown();check(release.await(3,java.util.concurrent.TimeUnit.SECONDS))}
                written.add(config.modelName)
                if(config.modelName=="second")second.countDown()
            }
            override fun selectProviderPreset(provider:AiProvider)=AiConfig(provider=provider)
        }
        val vm=LotteryViewModel(Application(),SavedStateHandle(),FakeRepository(),store,Dispatchers.IO,dispatcher).also{models.add(it)}
        runCurrent();withContext(Dispatchers.IO){assertTrue(read.await(3,java.util.concurrent.TimeUnit.SECONDS))};advanceUntilIdle()
        vm.updateAiConfig(AiConfig(modelName="first"));runCurrent()
        withContext(Dispatchers.IO){assertTrue(first.await(3,java.util.concurrent.TimeUnit.SECONDS))}
        vm.updateAiConfig(AiConfig(modelName="second"));runCurrent()
        withContext(Dispatchers.IO){assertFalse(second.await(100,java.util.concurrent.TimeUnit.MILLISECONDS))}
        release.countDown()
        withContext(Dispatchers.IO){assertTrue(second.await(3,java.util.concurrent.TimeUnit.SECONDS))}
        advanceUntilIdle()
        assertEquals(listOf("first","second"),written);assertEquals("second",vm.uiState.value.aiConfig.modelName)
    }

    @Test fun syncAllTypesLatestDataUpdatesAllTypesAndContinuesOnSingleFailure()=runTest {
        val repo = FakeRepository().apply {
            syncHandler = { type ->
                when (type) {
                    LotteryType.SSQ -> Result.success(SyncReport(2))
                    LotteryType.DLT -> Result.failure(IllegalStateException("timeout"))
                    LotteryType.KL8 -> Result.success(SyncReport(1))
                    else -> Result.success(SyncReport(0))
                }
            }
        }
        val vm = model(repo = repo); advanceUntilIdle()
        vm.syncAllTypesLatestData(); advanceUntilIdle()

        assertEquals(LotteryType.values().toList(), repo.syncedLatestTypes)
        assertFalse(vm.uiState.value.isSyncing)
        val msg = vm.uiState.value.syncMessage.orEmpty()
        assertTrue(msg.contains("双色球+2"))
        assertTrue(msg.contains("大乐透失败"))
        assertTrue(msg.contains("快乐8+1"))
    }

    @Test fun syncAllTypesLatestDataReportsSettlementFailureInSummary()=runTest {
        val repo = FakeRepository().apply {
            syncHandler = { type ->
                when (type) {
                    LotteryType.SSQ -> Result.success(SyncReport(2))
                    LotteryType.KL8 -> Result.success(SyncReport(1))
                    else -> Result.success(SyncReport(0))
                }
            }
        }
        val archive = FakeArchiveStore().apply {
            settleHandler = { type ->
                if (type == LotteryType.KL8) error("db locked")
                SettlementResult()
            }
        }
        val vm = model(repo = repo, archive = archive); advanceUntilIdle()
        vm.syncAllTypesLatestData(); advanceUntilIdle()

        val msg = vm.uiState.value.syncMessage.orEmpty()
        assertTrue(msg.contains("双色球+2"))
        assertTrue(msg.contains("快乐8+1(结算失败)"))
    }

    private class FakeArchiveStore:MemoryArchiveStore {
        var settleHandler: (LotteryType) -> SettlementResult = { SettlementResult() }
        override fun settle(type:LotteryType,check:()->Unit)=settleHandler(type)
        override fun performance(type:LotteryType,periods:Int,cutoffIssue:String?)=PerformanceReport()
        override fun learning(request:AiRecommendationRequest,options:AiMemoryOptions)=LearningContext(request.analysis.issue,options.historyPeriods,0,0,0,0,0,"",emptyMap(),"","INSUFFICIENT_DATA","","")
        val collections=mutableListOf<CollectionSnapshot>()
        override fun begin(start:ArchiveRunStart){}
        override fun complete(id:String,result:AiRecommendationResult,at:Long)=result.recommendedBets.indices.map{"$id:$it"}
        override fun finish(id:String,status:ArchiveRunStatus,at:Long,category:String){}
        override fun saveCollection(snapshot:CollectionSnapshot,at:Long):String {collections+=snapshot;return "batch"}
        override fun recoverInterrupted(sessionId:String,at:Long){}
        override fun overview(type:LotteryType)=MemoryArchiveOverview()
        override fun detail(id:String):ArchiveRunDetail?=null
        override fun collection(id:String):ArchiveCollectionDetail?=null
        override fun reviewOptions(type:LotteryType,limit:Int):List<IssueReviewOption> = emptyList()
        override fun issueReview(type:LotteryType,issue:String) = IssueReviewDetail(type,issue,null,null,emptyList(),emptyList(),emptyList(),emptyList(),emptyList())
        override fun exportBackupJson(nowEpoch:Long) = "{}"
        override fun inspectBackup(jsonText:String) = ArchiveBackupSummary("lottery-archive-backup",1,4,0L,0,0,0,0)
        override fun restoreBackupJson(jsonText:String) = ArchiveBackupRestoreResult(0,0,0,0)
    }

    private class FakeRepository:LotteryRepositoryContract {
        var failTrend=false;var failSave=false
        var progress:(suspend(Int,Int)->Unit)?=null;var syncGate:CompletableDeferred<Unit>?=null
        val syncedLatestTypes = mutableListOf<LotteryType>()
        var syncHandler: (LotteryType) -> Result<SyncReport> = { Result.success(SyncReport(0)) }
        val saved=mutableListOf<PredictionRecord>()
        override suspend fun getRecordsDesc(type:LotteryType)=listOf(LotteryRecord("2026123",LocalDate.now().toString(),(1..type.redCount).toList(),(1..type.blueCount).toList()))
        override suspend fun getAnalysisForIssue(type:LotteryType,issue:String)=LotteryAnalysisEngine.analyze(getRecordsDesc(type).single(),null,type)
        override suspend fun getNumberTrend(type:LotteryType,number:Int,isBlue:Boolean,limit:Int)=emptyList<Pair<String,Int>>()
        override suspend fun syncLatestData(type:LotteryType): Result<SyncReport> { syncedLatestTypes += type; return syncHandler(type) }
        override suspend fun syncAllHistoryData(type:LotteryType,onProgress:(suspend(Int,Int)->Unit)?):Result<SyncReport> {progress=onProgress;syncGate?.await();return Result.success(SyncReport(0))}
        override suspend fun savePredictions(records:List<PredictionRecord>):Int {if(failSave)error("disk failure");saved.addAll(records);return records.size}
        override suspend fun deletePrediction(id:Long)=false
        override suspend fun clearPredictions(type:LotteryType?)=true
        override suspend fun getVerifiedPredictionsPaged(type:LotteryType?,page:Int,pageSize:Int)=PagedPredictionsResult(0,0,emptyList())
        override suspend fun executeShrink(type:LotteryType,selectedBalls:List<Int>,config:ShrinkFilterConfig)=ShrinkResult(selectedBalls,0,emptyList(),0,0f,0,0,0)
        override suspend fun getTrendMatrixData(type:LotteryType,limit:Int,descOrder:Boolean):TrendMatrixData {if(failTrend)error("bad database");return TrendMatrixData(type,emptyList(),emptyList(),emptyList())}
    }
}
