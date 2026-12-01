package com.lottery.analyzer.data.engine

import com.lottery.analyzer.data.ai.AiAnalysisFactsBuilder
import com.lottery.analyzer.data.model.AiWindowOptions
import com.lottery.analyzer.data.model.BlueSource
import com.lottery.analyzer.data.model.LotteryRecord
import com.lottery.analyzer.data.model.LotteryType
import com.lottery.analyzer.data.model.PredictionDraft
import com.lottery.analyzer.data.model.PredictionKind
import com.lottery.analyzer.data.model.PredictionRecord
import com.lottery.analyzer.data.model.PredictionRules
import com.lottery.analyzer.data.model.ShrinkFilterConfig
import com.lottery.analyzer.data.sync.LotteryPageParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 排列3 与 排列5 核心逻辑集成测试：体彩接口解析、直选/组选/一等奖核验、AI事实准备与工具箱引擎。
 */
class Pl3Pl5IntegrationTest {

    @Test
    fun parseSportteryPl3AndPl5ResponsesPreserveOrderAndDuplicates() {
        val pl3Json = """
            {
              "success": true,
              "value": {
                "pages": 78,
                "list": [
                  {"lotteryDrawNum": "26320", "lotteryDrawTime": "2026-11-30", "lotteryDrawResult": "9 5 7"},
                  {"lotteryDrawNum": "26318", "lotteryDrawTime": "2026-11-28", "lotteryDrawResult": "2 2 0"}
                ]
              }
            }
        """.trimIndent()
        val pl3Page = LotteryPageParser.parse(LotteryType.PL3, pl3Json)
        assertEquals(2, pl3Page.records.size)
        assertEquals(listOf(9, 5, 7), pl3Page.records[0].redBalls)
        assertEquals(listOf(2, 2, 0), pl3Page.records[1].redBalls)

        val pl5Json = """
            {
              "success": true,
              "value": {
                "pages": 78,
                "list": [
                  {"lotteryDrawNum": "26320", "lotteryDrawTime": "2026-11-30", "lotteryDrawResult": "9 5 7 0 2"},
                  {"lotteryDrawNum": "26319", "lotteryDrawTime": "2026-11-29", "lotteryDrawResult": "9 7 2 7 7"}
                ]
              }
            }
        """.trimIndent()
        val pl5Page = LotteryPageParser.parse(LotteryType.PL5, pl5Json)
        assertEquals(2, pl5Page.records.size)
        assertEquals(listOf(9, 5, 7, 0, 2), pl5Page.records[0].redBalls)
        assertEquals(listOf(9, 7, 2, 7, 7), pl5Page.records[1].redBalls)
    }

    @Test
    fun verifyPredictionMatchesOfficialRulesForPl3AndPl5() {
        val pl3Draw = LotteryRecord("26320", "2026-11-30", listOf(9, 5, 7))
        val pl3Direct = PredictionRecord(
            lotteryType = LotteryType.PL3, targetIssue = "26320",
            redBalls = listOf(9, 5, 7), strategy = "test", createdAt = "", kind = PredictionKind.SINGLE
        )
        assertTrue(LotteryAnalysisEngine.verifyPrediction(pl3Direct, pl3Draw).resultSummary.contains("直选全中"))
        assertTrue(LotteryAnalysisEngine.verifyPrediction(pl3Direct.copy(redBalls = listOf(5, 7, 9)), pl3Draw).resultSummary.contains("组选6"))

        val pl5Draw = LotteryRecord("26320", "2026-11-30", listOf(9, 5, 7, 0, 2))
        val pl5Direct = PredictionRecord(
            lotteryType = LotteryType.PL5, targetIssue = "26320",
            redBalls = listOf(9, 5, 7, 0, 2), strategy = "test", createdAt = "", kind = PredictionKind.SINGLE
        )
        val pl5Win = LotteryAnalysisEngine.verifyPrediction(pl5Direct, pl5Draw)
        assertTrue(pl5Win.isWon)
        assertTrue(pl5Win.resultSummary.contains("10万元"))

        val pl5Miss = LotteryAnalysisEngine.verifyPrediction(pl5Direct.copy(redBalls = listOf(9, 5, 7, 2, 0)), pl5Draw)
        assertFalse(pl5Miss.isWon)
        assertTrue(pl5Miss.resultSummary.contains("按位命中 3 个"))
    }

    @Test
    fun parserAiFactsTrendAndShrinkSupportPl3AndPl5() {
        PredictionRules.validate(PredictionDraft(LotteryType.PL5, listOf(9, 7, 2, 7, 7), emptyList(), "test", PredictionKind.SINGLE, null, BlueSource.NONE))

        val pl3Parsed = CollectedNumbersParser.parse("957\n2 2 0", LotteryType.PL3)
        assertEquals(listOf(9, 5, 7), pl3Parsed.parsedBets[0])
        assertEquals(listOf(2, 2, 0), pl3Parsed.parsedBets[1])

        val pl5Parsed = CollectedNumbersParser.parse("95702\n9 7 2 7 7", LotteryType.PL5)
        assertEquals(listOf(9, 5, 7, 0, 2), pl5Parsed.parsedBets[0])
        assertEquals(listOf(9, 7, 2, 7, 7), pl5Parsed.parsedBets[1])

        val pl5Records = listOf(
            LotteryRecord("26320", "2026-11-30", listOf(9, 5, 7, 0, 2)),
            LotteryRecord("26319", "2026-11-29", listOf(9, 7, 2, 7, 7))
        )
        val facts = AiAnalysisFactsBuilder.prepare(LotteryType.PL5, pl5Records, "26321", AiWindowOptions(enabled = true))
        assertEquals("26320", facts.analysis.issue)
        assertEquals(listOf(9, 5, 7, 0, 2), facts.analysis.redBalls)
        assertNull(facts.windowContext)

        val missing = LotteryAnalysisEngine.calculateAllMissingStats(pl5Records.reversed(), LotteryType.PL5)
        val trend = TrendMatrixEngine.buildTrendMatrix(pl5Records.reversed(), missing, LotteryType.PL5)
        assertEquals(10, trend.redSummaries.size)

        val shrink = LotteryShrinkEngine.executeShrink(listOf(0, 1, 2, 5, 7, 9), LotteryType.PL5, ShrinkFilterConfig())
        assertEquals(6, shrink.originalTotalBets)
    }
}
