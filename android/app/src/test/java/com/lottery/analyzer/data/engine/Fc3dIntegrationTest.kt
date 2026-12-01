package com.lottery.analyzer.data.engine

import com.lottery.analyzer.data.ai.AiAnalysisFactsBuilder
import com.lottery.analyzer.data.model.AiWindowOptions
import com.lottery.analyzer.data.model.LotteryRecord
import com.lottery.analyzer.data.model.LotteryType
import com.lottery.analyzer.data.model.PredictionDraft
import com.lottery.analyzer.data.model.PredictionKind
import com.lottery.analyzer.data.model.PredictionRecord
import com.lottery.analyzer.data.model.PredictionRules
import com.lottery.analyzer.data.model.ShrinkFilterConfig
import com.lottery.analyzer.data.model.BlueSource
import com.lottery.analyzer.data.sync.LotteryPageParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 福彩3D 核心逻辑集成测试：解析、遗漏统计、直选/组选兑奖、收集解析、趋势图与缩水。
 */
class Fc3dIntegrationTest {

    @Test
    fun parseFc3dDrawNoticePreservesOrderAndAllowsDuplicatesAndZero() {
        val json = """
            {
              "state": 0,
              "message": "查询成功",
              "pageNum": 1,
              "result": [
                {"name": "3D", "code": "2026320", "date": "2026-11-30(一)", "red": "3,7,0", "blue": ""},
                {"name": "3D", "code": "2026318", "date": "2026-11-28(六)", "red": "2,2,6", "blue": ""}
              ]
            }
        """.trimIndent()

        val page = LotteryPageParser.parse(LotteryType.FC3D, json)
        assertEquals(2, page.records.size)
        assertEquals(0, page.invalidCount)
        assertEquals(listOf(3, 7, 0), page.records[0].redBalls)
        assertEquals(listOf(2, 2, 6), page.records[1].redBalls)
        assertTrue(page.records[0].blueBalls.isEmpty())
    }

    @Test
    fun missingStatsAndAnalysisCoverZeroToNine() {
        val recordsAsc = listOf(
            LotteryRecord("2026318", "2026-11-28", listOf(2, 2, 6)),
            LotteryRecord("2026319", "2026-11-29", listOf(5, 6, 7)),
            LotteryRecord("2026320", "2026-11-30", listOf(3, 7, 0))
        )
        val missingMap = LotteryAnalysisEngine.calculateAllMissingStats(recordsAsc, LotteryType.FC3D)
        val latestStat = missingMap.getValue("2026320")
        assertEquals((0..9).toSet(), latestStat.redMissing.keys)
        // 2026319 开出了 5,6,7，因此在 2026320 开奖前这几个号码遗漏为 0，2 已遗漏 1 期
        assertEquals(0, latestStat.redMissing[5])
        assertEquals(1, latestStat.redMissing[2])

        val analysis = LotteryAnalysisEngine.analyze(recordsAsc.last(), latestStat, LotteryType.FC3D)
        assertEquals(listOf(3, 7, 0), analysis.redBalls)
        assertEquals(10, analysis.sumValue)
        assertEquals(7, analysis.spanValue)
        assertEquals("2:1", analysis.oddEvenRatio)
        assertEquals("1:1:1", analysis.zoneRatio)
    }

    @Test
    fun verifyPredictionSupportsDirectGroup3AndGroup6() {
        val drawGroup6 = LotteryRecord("2026320", "2026-11-30", listOf(3, 7, 0))
        val drawGroup3 = LotteryRecord("2026318", "2026-11-28", listOf(2, 2, 6))

        val directHit = PredictionRecord(
            lotteryType = LotteryType.FC3D,
            targetIssue = "2026320",
            redBalls = listOf(3, 7, 0),
            strategy = "test",
            createdAt = "",
            kind = PredictionKind.SINGLE
        )
        val directResult = LotteryAnalysisEngine.verifyPrediction(directHit, drawGroup6)
        assertTrue(directResult.isWon)
        assertTrue(directResult.resultSummary.contains("直选全中"))

        val group6Hit = directHit.copy(redBalls = listOf(0, 3, 7))
        val group6Result = LotteryAnalysisEngine.verifyPrediction(group6Hit, drawGroup6)
        assertTrue(group6Result.isWon)
        assertTrue(group6Result.resultSummary.contains("组选6"))

        val group3Hit = directHit.copy(targetIssue = "2026318", redBalls = listOf(2, 6, 2))
        val group3Result = LotteryAnalysisEngine.verifyPrediction(group3Hit, drawGroup3)
        assertTrue(group3Result.isWon)
        assertTrue(group3Result.resultSummary.contains("组选3"))

        val miss = directHit.copy(redBalls = listOf(1, 4, 9))
        val missResult = LotteryAnalysisEngine.verifyPrediction(miss, drawGroup6)
        assertFalse(missResult.isWon)
        assertTrue(missResult.resultSummary.contains("未中奖"))
    }

    @Test
    fun predictionRulesCollectedParserTrendAndShrinkWorkForFc3d() {
        val draft = PredictionDraft(
            lotteryType = LotteryType.FC3D,
            redBalls = listOf(2, 2, 6),
            blueBalls = emptyList(),
            strategy = "test",
            kind = PredictionKind.SINGLE,
            kl8PlayType = null,
            blueSource = BlueSource.NONE
        )
        PredictionRules.validate(draft)

        val parsed = CollectedNumbersParser.parse("370\n2 2 6", LotteryType.FC3D)
        assertEquals(2, parsed.validGroupsCount)
        assertEquals(listOf(3, 7, 0), parsed.parsedBets[0])
        assertEquals(listOf(2, 2, 6), parsed.parsedBets[1])

        val recordsAsc = listOf(
            LotteryRecord("2026319", "2026-11-29", listOf(5, 6, 7)),
            LotteryRecord("2026320", "2026-11-30", listOf(3, 7, 0))
        )
        val missingMap = LotteryAnalysisEngine.calculateAllMissingStats(recordsAsc, LotteryType.FC3D)
        val trend = TrendMatrixEngine.buildTrendMatrix(recordsAsc, missingMap, LotteryType.FC3D)
        assertEquals(10, trend.redSummaries.size)
        assertEquals(0, trend.redSummaries.first().number)
        assertEquals(9, trend.redSummaries.last().number)

        val shrink = LotteryShrinkEngine.executeShrink(listOf(0, 1, 2, 3, 4), LotteryType.FC3D, ShrinkFilterConfig())
        assertEquals(10, shrink.originalTotalBets)
        assertTrue(shrink.filteredCount > 0)

        val analysis = LotteryAnalysisEngine.analyze(recordsAsc.last(), missingMap["2026320"], LotteryType.FC3D)
        val bet = LotteryBetGenerator.generate(LotteryType.FC3D, analysis)
        assertEquals(3, bet.redBalls.size)
        assertTrue(bet.redBalls.all { it in 0..9 })
        assertTrue(bet.blueBalls.isEmpty())
    }

    @Test
    fun aiAnalysisFactsPrepareSkipsWindowStrategyForFc3dAndAcceptsDuplicatesAndZero() {
        val records = listOf(
            LotteryRecord("2026320", "2026-11-30", listOf(3, 7, 0)),
            LotteryRecord("2026318", "2026-11-28", listOf(2, 2, 6))
        )
        val facts = AiAnalysisFactsBuilder.prepare(
            type = LotteryType.FC3D,
            records = records,
            targetIssue = "2026321",
            options = AiWindowOptions(enabled = true, periods = 50)
        )
        assertEquals("2026320", facts.analysis.issue)
        assertEquals(listOf(3, 7, 0), facts.analysis.redBalls)
        assertEquals(null, facts.windowContext)
    }
}
