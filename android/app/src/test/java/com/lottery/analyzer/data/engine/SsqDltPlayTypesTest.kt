package com.lottery.analyzer.data.engine

import com.lottery.analyzer.data.model.BlueSource
import com.lottery.analyzer.data.model.LotteryRecord
import com.lottery.analyzer.data.model.LotteryType
import com.lottery.analyzer.data.model.PredictionDraft
import com.lottery.analyzer.data.model.PredictionKind
import com.lottery.analyzer.data.model.PredictionRecord
import com.lottery.analyzer.data.model.PredictionRules
import com.lottery.analyzer.data.sync.LotteryPageParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SsqDltPlayTypesTest {

    private val ssqDraw = LotteryRecord(
        issue = "2026050",
        drawDate = "2026-05-01",
        redBalls = listOf(1, 5, 10, 15, 20, 25),
        blueBalls = listOf(8)
    )

    private val dltDraw = LotteryRecord(
        issue = "2026050",
        drawDate = "2026-05-01",
        redBalls = listOf(2, 8, 15, 22, 31),
        blueBalls = listOf(3, 9)
    )

    @Test
    fun ssqFuyunPrizeDependsOnActualDrawFlagAndApiFields() {
        val pred = PredictionRecord(
            lotteryType = LotteryType.SSQ,
            targetIssue = "2026050",
            redBalls = listOf(1, 5, 10, 2, 3, 4),
            blueBalls = listOf(12),
            strategy = "test",
            createdAt = "",
            kind = PredictionKind.SINGLE
        )
        // 默认未开启福运奖时，3+0 判为未中奖
        val closedResult = LotteryAnalysisEngine.verifyPrediction(pred, ssqDraw.copy(hasFuyunPrize = false))
        assertFalse(closedResult.isWon)
        assertTrue(closedResult.resultSummary.contains("未中奖"))

        // 当期开启福运奖时，3+0 判为福运奖
        val openResult = LotteryAnalysisEngine.verifyPrediction(pred, ssqDraw.copy(hasFuyunPrize = true))
        assertTrue(openResult.isWon)
        assertTrue(openResult.resultSummary.contains("福运奖"))

        // 校验 API JSON 的 fyjCount / fyjMoney 解析规律（含 "0" / "-" 防误判边界）
        val json = """
            {
              "result": [
                {"code":"2026024","date":"2026-03-05(四)","red":"01,02,13,21,23,29","blue":"14","fyjCount":"7168466","fyjMoney":"5"},
                {"code":"2026138","date":"2026-12-01(二)","red":"02,14,19,21,24,27","blue":"10","fyjCount":"","fyjMoney":""},
                {"code":"2026139","date":"2026-12-03(四)","red":"03,11,16,22,25,31","blue":"08","fyjCount":"0","fyjMoney":"-"}
              ]
            }
        """.trimIndent()
        val parsed = LotteryPageParser.parse(LotteryType.SSQ, json)
        assertEquals(3, parsed.records.size)
        assertTrue(parsed.records[0].hasFuyunPrize)
        assertFalse(parsed.records[1].hasFuyunPrize)
        assertFalse(parsed.records[2].hasFuyunPrize)
    }

    @Test
    fun ssqCompoundCountsAndPrizesAreExact() {
        // 7红+2蓝 = C(7,6)*C(2,1) = 14注；命中6红+1蓝
        // 含开奖6红+开奖1蓝：一等奖 = C(6,6)*C(1,0)*C(1,1) = 1注
        // 含开奖6红+非开奖1蓝：二等奖 = 1注
        // 含开奖5红+非开奖1红+开奖1蓝：三等奖 = C(6,5)*C(1,1)*1 = 6注
        // 含开奖5红+非开奖1红+非开奖1蓝：四等奖 = 6注
        assertEquals(14L, PredictionRules.countBets(LotteryType.SSQ, emptyList(), listOf(1, 5, 10, 15, 20, 25, 30), emptyList(), listOf(8, 12)))
        val pred = PredictionRecord(
            lotteryType = LotteryType.SSQ,
            targetIssue = "2026050",
            redBalls = listOf(1, 5, 10, 15, 20, 25, 30),
            blueBalls = listOf(8, 12),
            strategy = "复式",
            createdAt = "",
            kind = PredictionKind.COMPOUND
        )
        val result = LotteryAnalysisEngine.verifyPrediction(pred, ssqDraw)
        assertTrue(result.isWon)
        assertTrue(result.resultSummary.contains("共14注"))
        assertTrue(result.resultSummary.contains("一等奖×1注"))
        assertTrue(result.resultSummary.contains("二等奖×1注"))
        assertTrue(result.resultSummary.contains("三等奖×6注"))
        assertTrue(result.resultSummary.contains("四等奖×6注"))
        val p1 = result.resultSummary.indexOf("一等奖×1注")
        val p2 = result.resultSummary.indexOf("二等奖×1注")
        val p3 = result.resultSummary.indexOf("三等奖×6注")
        val p4 = result.resultSummary.indexOf("四等奖×6注")
        assertTrue(p1 in 0 until p2 && p2 < p3 && p3 < p4)
    }

    @Test
    fun ssqDanTuoValidationAndVerification() {
        // 合法：2红胆 + 6红拖（胆+拖=8>=7），1蓝球 -> C(6, 4) = 15注
        val validDraft = PredictionDraft(
            lotteryType = LotteryType.SSQ,
            redBalls = listOf(10, 15, 20, 25, 30, 31),
            blueBalls = listOf(8),
            strategy = "胆拖",
            kind = PredictionKind.DAN_TUO,
            kl8PlayType = null,
            blueSource = BlueSource.PROVIDED,
            redDanBalls = listOf(1, 5)
        )
        PredictionRules.validate(validDraft)
        assertEquals(15L, PredictionRules.countBets(LotteryType.SSQ, validDraft.redDanBalls, validDraft.redBalls, emptyList(), validDraft.blueBalls))

        // 非法：红胆和红拖重复
        val overlapDraft = validDraft.copy(redDanBalls = listOf(1, 10))
        assertTrue(runCatching { PredictionRules.validate(overlapDraft) }.isFailure)

        // 核验中奖
        val record = PredictionRecord(
            lotteryType = LotteryType.SSQ,
            targetIssue = "2026050",
            redBalls = validDraft.redBalls,
            blueBalls = validDraft.blueBalls,
            strategy = "胆拖",
            createdAt = "",
            kind = PredictionKind.DAN_TUO,
            redDanBalls = validDraft.redDanBalls
        )
        val res = LotteryAnalysisEngine.verifyPrediction(record, ssqDraw)
        assertTrue(res.isWon)
        assertTrue(res.resultSummary.contains("共15注"))
        assertTrue(res.resultSummary.contains("一等奖×1注"))
    }

    @Test
    fun dltSevenPrizeTiersAndAdditionTagWorkCorrectly() {
        val cases = listOf(
            // 5+2 -> 一等奖
            Triple(listOf(2, 8, 15, 22, 31), listOf(3, 9), "一等奖"),
            // 5+1 -> 二等奖
            Triple(listOf(2, 8, 15, 22, 31), listOf(3, 12), "二等奖"),
            // 5+0 -> 三等奖
            Triple(listOf(2, 8, 15, 22, 31), listOf(1, 12), "三等奖"),
            // 4+2 -> 三等奖
            Triple(listOf(2, 8, 15, 22, 35), listOf(3, 9), "三等奖"),
            // 4+1 -> 四等奖
            Triple(listOf(2, 8, 15, 22, 35), listOf(3, 12), "四等奖"),
            // 3+2 -> 五等奖
            Triple(listOf(2, 8, 15, 34, 35), listOf(3, 9), "五等奖"),
            // 4+0 -> 五等奖
            Triple(listOf(2, 8, 15, 22, 35), listOf(1, 12), "五等奖"),
            // 3+1 -> 六等奖
            Triple(listOf(2, 8, 15, 34, 35), listOf(3, 12), "六等奖"),
            // 2+2 -> 六等奖
            Triple(listOf(2, 8, 33, 34, 35), listOf(3, 9), "六等奖"),
            // 3+0 -> 七等奖
            Triple(listOf(2, 8, 15, 34, 35), listOf(1, 12), "七等奖"),
            // 0+2 -> 七等奖
            Triple(listOf(1, 3, 4, 5, 6), listOf(3, 9), "七等奖")
        )
        cases.forEach { (reds, blues, expectedTier) ->
            val pred = PredictionRecord(
                lotteryType = LotteryType.DLT,
                targetIssue = "2026050",
                redBalls = reds,
                blueBalls = blues,
                strategy = "dlt",
                createdAt = "",
                kind = PredictionKind.SINGLE,
                isDltAddition = true
            )
            val result = LotteryAnalysisEngine.verifyPrediction(pred, dltDraw)
            assertTrue("Expected $expectedTier in ${result.resultSummary}", result.isWon && result.resultSummary.contains(expectedTier))
            if (expectedTier == "一等奖" || expectedTier == "二等奖") {
                assertTrue("Expected [追加] in ${result.resultSummary}", result.resultSummary.contains("[追加]"))
            } else {
                assertFalse("Fixed tier $expectedTier should not show [追加]: ${result.resultSummary}", result.resultSummary.contains("[追加]"))
            }
        }

        // 1+1 不中奖
        val losePred = PredictionRecord(
            lotteryType = LotteryType.DLT,
            targetIssue = "2026050",
            redBalls = listOf(2, 3, 4, 5, 6),
            blueBalls = listOf(3, 12),
            strategy = "dlt",
            createdAt = "",
            kind = PredictionKind.SINGLE,
            isDltAddition = true
        )
        val loseRes = LotteryAnalysisEngine.verifyPrediction(losePred, dltDraw)
        assertFalse(loseRes.isWon)
        assertTrue(loseRes.resultSummary.contains("未中奖"))
    }

    @Test
    fun dltDanTuoDualZoneValidationAndVerification() {
        // 前区：2胆 + 4拖 = C(4,3)=4；后区：1胆 + 2拖 = C(2,1)=2；总注数 = 8注
        val draft = PredictionDraft(
            lotteryType = LotteryType.DLT,
            redBalls = listOf(15, 22, 31, 35),
            blueBalls = listOf(9, 12),
            strategy = "双区胆拖追加",
            kind = PredictionKind.DAN_TUO,
            kl8PlayType = null,
            blueSource = BlueSource.PROVIDED,
            redDanBalls = listOf(2, 8),
            blueDanBalls = listOf(3),
            isDltAddition = true
        )
        PredictionRules.validate(draft)
        assertEquals(8L, PredictionRules.countBets(LotteryType.DLT, draft.redDanBalls, draft.redBalls, draft.blueDanBalls, draft.blueBalls))

        // 非法：后区 1 胆只配 1 拖
        assertTrue(runCatching { PredictionRules.validate(draft.copy(blueBalls = listOf(9))) }.isFailure)

        val record = PredictionRecord(
            lotteryType = LotteryType.DLT,
            targetIssue = "2026050",
            redBalls = draft.redBalls,
            blueBalls = draft.blueBalls,
            strategy = draft.strategy,
            createdAt = "",
            kind = PredictionKind.DAN_TUO,
            redDanBalls = draft.redDanBalls,
            blueDanBalls = draft.blueDanBalls,
            isDltAddition = true
        )
        val res = LotteryAnalysisEngine.verifyPrediction(record, dltDraw)
        assertTrue(res.isWon)
        assertTrue(res.resultSummary.contains("[追加]"))
        assertTrue(res.resultSummary.contains("共8注"))
        assertTrue(res.resultSummary.contains("一等奖×1注"))
    }
}
