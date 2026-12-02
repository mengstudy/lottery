package com.lottery.analyzer.data.engine

import com.lottery.analyzer.data.ai.AiAnalysisFactsBuilder
import com.lottery.analyzer.data.model.AiAnalysisMode
import com.lottery.analyzer.data.model.AiConfig
import com.lottery.analyzer.data.model.AiRecommendationRequest
import com.lottery.analyzer.data.model.AiWindowOptions
import com.lottery.analyzer.data.model.Digit3PlayType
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

    @Test
    fun digit3PlayTypeEnforcesStrictRulesVerificationGenerationAndCandidates() {
        val drawGroup6 = LotteryRecord("2026320", "2026-11-30", listOf(3, 7, 0))
        val drawGroup3 = LotteryRecord("2026318", "2026-11-28", listOf(2, 2, 6))

        // 直选未按位命中时，即使数字集合相同也应判未中奖
        val directWrongOrder = PredictionRecord(
            lotteryType = LotteryType.FC3D,
            targetIssue = "2026320",
            redBalls = listOf(0, 3, 7),
            strategy = "test",
            createdAt = "",
            kind = PredictionKind.SINGLE,
            digit3PlayType = Digit3PlayType.DIRECT
        )
        val directRes = LotteryAnalysisEngine.verifyPrediction(directWrongOrder, drawGroup6)
        assertFalse(directRes.isWon)
        assertTrue(directRes.resultSummary.contains("直选未中奖"))

        // 组选3 与 组选6 严格判奖
        val g3Win = directWrongOrder.copy(targetIssue = "2026318", redBalls = listOf(2, 6, 2), digit3PlayType = Digit3PlayType.GROUP_3)
        assertTrue(LotteryAnalysisEngine.verifyPrediction(g3Win, drawGroup3).isWon)
        assertFalse(LotteryAnalysisEngine.verifyPrediction(g3Win, drawGroup6).isWon)

        val g6Win = directWrongOrder.copy(digit3PlayType = Digit3PlayType.GROUP_6)
        assertTrue(LotteryAnalysisEngine.verifyPrediction(g6Win, drawGroup6).isWon)
        assertFalse(LotteryAnalysisEngine.verifyPrediction(g6Win, drawGroup3).isWon)

        // 形态校验拦截
        assertTrue(runCatching {
            PredictionRules.validate(PredictionDraft(LotteryType.PL3, listOf(1, 2, 3), emptyList(), "test", PredictionKind.SINGLE, null, BlueSource.NONE, digit3PlayType = Digit3PlayType.GROUP_3))
        }.isFailure)
        assertTrue(runCatching {
            PredictionRules.validate(PredictionDraft(LotteryType.PL3, listOf(2, 2, 6), emptyList(), "test", PredictionKind.SINGLE, null, BlueSource.NONE, digit3PlayType = Digit3PlayType.GROUP_6))
        }.isFailure)

        // 选号与缩水形态验证
        repeat(20) {
            val g3Bet = LotteryBetGenerator.generate(LotteryType.FC3D, null, Digit3PlayType.GROUP_3)
            assertEquals(2, g3Bet.redBalls.distinct().size)
            val g6Bet = LotteryBetGenerator.generate(LotteryType.PL3, null, Digit3PlayType.GROUP_6)
            assertEquals(3, g6Bet.redBalls.distinct().size)
        }
        val g3Shrink = LotteryShrinkEngine.executeShrink(listOf(1, 2), LotteryType.FC3D, ShrinkFilterConfig(digit3PlayType = Digit3PlayType.GROUP_3))
        assertEquals(2, g3Shrink.originalTotalBets)

        // AI 候选池形态约束验证
        val analysis = LotteryAnalysisEngine.analyze(drawGroup6, null, LotteryType.FC3D)
        val reqG3 = AiRecommendationRequest(AiConfig(), LotteryType.FC3D, analysis, "2026321", AiAnalysisMode.FULL_RECOMMEND, emptySet(), betCount = 3, digit3PlayType = Digit3PlayType.GROUP_3)
        val poolG3 = CandidatePoolEngine.generate(reqG3, 12, 42L)
        assertTrue(poolG3.candidates.all { it.reds.distinct().size == 2 })

        val reqG6 = reqG3.copy(digit3PlayType = Digit3PlayType.GROUP_6)
        val poolG6 = CandidatePoolEngine.generate(reqG6, 12, 42L)
        assertTrue(poolG6.candidates.all { it.reds.distinct().size == 3 })
    }

    @Test
    fun allFc3dExtendedPlayTypesVerifyGenerateAndValidateCorrectly() {
        val draw370 = LotteryRecord("2026320", "2026-11-30", listOf(3, 7, 0)) // 和10, 组六
        val draw226 = LotteryRecord("2026318", "2026-11-28", listOf(2, 2, 6)) // 和10, 组三, 全偶
        val draw888 = LotteryRecord("2026310", "2026-11-20", listOf(8, 8, 8)) // 和24(大), 豹子, 全偶
        val draw456 = LotteryRecord("2026311", "2026-11-21", listOf(4, 5, 6)) // 拖拉机

        fun verify(play: Digit3PlayType, reds: List<Int>, draw: LotteryRecord) =
            LotteryAnalysisEngine.verifyPrediction(
                PredictionRecord(lotteryType = LotteryType.FC3D, targetIssue = draw.issue, redBalls = reds, strategy = "t", createdAt = "", kind = PredictionKind.SINGLE, digit3PlayType = play),
                draw
            )

        // 通选
        assertTrue(verify(Digit3PlayType.TONG_XUAN, listOf(3, 7, 0), draw370).resultSummary.contains("470元"))
        assertTrue(verify(Digit3PlayType.TONG_XUAN, listOf(3, 7, 9), draw370).resultSummary.contains("21元"))
        assertFalse(verify(Digit3PlayType.TONG_XUAN, listOf(3, 9, 9), draw370).isWon)

        // 和数
        assertTrue(verify(Digit3PlayType.SUM, listOf(10), draw370).resultSummary.contains("16元"))
        assertTrue(verify(Digit3PlayType.SUM, listOf(24), draw888).resultSummary.contains("104元"))
        assertFalse(verify(Digit3PlayType.SUM, listOf(11), draw370).isWon)

        // 包选3 / 包选6
        assertTrue(verify(Digit3PlayType.BAO_XUAN_3, listOf(2, 2, 6), draw226).resultSummary.contains("693元"))
        assertTrue(verify(Digit3PlayType.BAO_XUAN_3, listOf(2, 6, 2), draw226).resultSummary.contains("173元"))
        assertTrue(verify(Digit3PlayType.BAO_XUAN_6, listOf(3, 7, 0), draw370).resultSummary.contains("606元"))
        assertTrue(verify(Digit3PlayType.BAO_XUAN_6, listOf(0, 3, 7), draw370).resultSummary.contains("86元"))

        // 1D / 猜1D / 2D / 猜2D
        assertTrue(verify(Digit3PlayType.ONE_D, listOf(-1, 7, -1), draw370).resultSummary.contains("10元"))
        assertFalse(verify(Digit3PlayType.ONE_D, listOf(7, -1, -1), draw370).isWon)
        assertTrue(verify(Digit3PlayType.GUESS_1D, listOf(2), draw226).resultSummary.contains("12元"))
        assertTrue(verify(Digit3PlayType.GUESS_1D, listOf(8), draw888).resultSummary.contains("230元"))
        assertTrue(verify(Digit3PlayType.TWO_D, listOf(3, -1, 0), draw370).resultSummary.contains("104元"))
        assertTrue(verify(Digit3PlayType.GUESS_2D, listOf(2, 2), draw226).resultSummary.contains("37元"))
        assertTrue(verify(Digit3PlayType.GUESS_2D, listOf(0, 7), draw370).resultSummary.contains("19元"))

        // 猜大小 / 猜三同 / 拖拉机 / 猜奇偶
        assertTrue(verify(Digit3PlayType.GUESS_BIG_SMALL, listOf(1), draw888).resultSummary.contains("6元"))
        assertFalse(verify(Digit3PlayType.GUESS_BIG_SMALL, listOf(1), draw370).isWon)
        assertTrue(verify(Digit3PlayType.GUESS_THREE_SAME, listOf(1), draw888).resultSummary.contains("104元"))
        assertTrue(verify(Digit3PlayType.TRACTOR, listOf(1), draw456).resultSummary.contains("65元"))
        assertFalse(verify(Digit3PlayType.TRACTOR, listOf(1), draw370).isWon)
        assertTrue(verify(Digit3PlayType.GUESS_ODD_EVEN, listOf(0), draw226).resultSummary.contains("8元"))
        assertFalse(verify(Digit3PlayType.GUESS_ODD_EVEN, listOf(1), draw226).isWon)

        // 全 15 种玩法均可生成合法单注、通过规则校验且 CandidatePoolEngine 可正常产出候选
        val analysis = LotteryAnalysisEngine.analyze(draw370, null, LotteryType.FC3D)
        for (play in Digit3PlayType.availableFor(LotteryType.FC3D)) {
            val bet = LotteryBetGenerator.generate(LotteryType.FC3D, analysis, play)
            assertTrue("Generated bet invalid for $play", play.matchesShape(bet.redBalls))
            PredictionRules.validate(PredictionDraft(LotteryType.FC3D, bet.redBalls, emptyList(), "test", PredictionKind.SINGLE, null, BlueSource.NONE, digit3PlayType = play))
            val req = AiRecommendationRequest(AiConfig(), LotteryType.FC3D, analysis, "2026321", AiAnalysisMode.FULL_RECOMMEND, emptySet(), betCount = 3, digit3PlayType = play)
            val pool = CandidatePoolEngine.generate(req, 12, 42L)
            assertTrue("Empty candidate pool for $play", pool.candidates.isNotEmpty())
        }

        // 3D 单注即使指定了 digit3PlayType 也不允许携带胆码或大乐透追加标记
        val invalidDan = PredictionDraft(LotteryType.FC3D, listOf(3, 7, 0), emptyList(), "test", PredictionKind.SINGLE, null, BlueSource.NONE, digit3PlayType = Digit3PlayType.DIRECT, redDanBalls = listOf(1))
        assertTrue(runCatching { PredictionRules.validate(invalidDan) }.isFailure)
        val invalidAdd = PredictionDraft(LotteryType.FC3D, listOf(3, 7, 0), emptyList(), "test", PredictionKind.SINGLE, null, BlueSource.NONE, digit3PlayType = Digit3PlayType.DIRECT, isDltAddition = true)
        assertTrue(runCatching { PredictionRules.validate(invalidAdd) }.isFailure)
    }
}
