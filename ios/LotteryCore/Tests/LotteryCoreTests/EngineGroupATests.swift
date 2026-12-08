import XCTest
@testable import LotteryCore

/// 对应 android/app/src/test/java/com/lottery/analyzer/data/engine/ 下与
/// WindowStrategyEngine / LotteryAnalysisEngine / LotteryBetGenerator / CollectedNumbersParser 相关的单测。
/// 未移植的用例（依赖其它引擎或同步解析层）在对应位置写明原因。
final class EngineGroupATests: XCTestCase {

    // MARK: - 公共构造

    private func record(
        _ issue: String,
        reds: [Int] = [1, 2, 3, 29, 32, 33],
        blues: [Int] = [1]
    ) -> LotteryRecord {
        LotteryRecord(issue: issue, drawDate: "2026-01-01", redBalls: reds, blueBalls: blues)
    }

    private func prediction(
        type: LotteryType = .FC3D,
        targetIssue: String,
        reds: [Int],
        blues: [Int] = [],
        kind: PredictionKind = .SINGLE,
        play: Digit3PlayType? = nil,
        redDan: [Int] = [],
        blueDan: [Int] = [],
        isDltAddition: Bool = false
    ) -> PredictionRecord {
        PredictionRecord(
            lotteryType: type,
            targetIssue: targetIssue,
            redBalls: reds,
            blueBalls: blues,
            strategy: "test",
            createdAt: "",
            kind: kind,
            digit3PlayType: play,
            redDanBalls: redDan,
            blueDanBalls: blueDan,
            isDltAddition: isDltAddition
        )
    }

    private func expectIllegal(_ block: () throws -> Void) {
        XCTAssertThrowsError(try block())
    }

    // MARK: - WindowStrategyEngineTest

    func testWindowUsesLatestNumericIssuesDeduplicatesAndIncludesZeroFrequency() throws {
        let old = record("99999")
        let latest = record("100001", reds: [4, 5, 6, 7, 8, 9], blues: [2])
        let invalid = record("100002", reds: [0, 1, 2, 3, 4, 5])
        let stats = try WindowStrategyEngine.analyze(
            type: .SSQ,
            records: [old, invalid, latest, latest],
            periods: 1
        )
        XCTAssertEqual(1, stats.sampleCount)
        XCTAssertEqual("100001", stats.lastIssue)
        XCTAssertEqual(2, stats.excludedCount)
        XCTAssertEqual(33, stats.redFrequency.count)
        XCTAssertEqual(0, stats.redFrequency[33])
        XCTAssertEqual(6, stats.redFrequency.values.reduce(0, +))
        XCTAssertEqual(1, stats.blueFrequency.values.reduce(0, +))
        XCTAssertEqual(1, stats.ranked(cold: true).first)
    }

    func testShortWindowAndBoundaryHistogramAreAccurate() throws {
        let stats = try WindowStrategyEngine.analyze(
            type: .SSQ,
            records: [record("2026001")],
            periods: 50
        )
        XCTAssertEqual(50, stats.requestedPeriods)
        XCTAssertEqual(1, stats.sampleCount)
        XCTAssertEqual(OrderedMap([(81, 1)]), stats.sumHistogram)
        XCTAssertEqual(100.0, stats.sumMean)
        XCTAssertEqual(100.0, stats.sumMedian)
        XCTAssertEqual(0.0, stats.sumStdDev)
        XCTAssertEqual(OrderedMap([(4, 1)]), stats.oddHistogram)
        XCTAssertEqual(OrderedMap([(3, 1)]), stats.consecutiveHistogram)
    }

    func testKnownSumSampleStatistics() throws {
        let stats = try WindowStrategyEngine.analyze(
            type: .SSQ,
            records: [
                record("2026001", reds: Array(1...6)),
                record("2026002", reds: Array(2...7))
            ],
            periods: 2
        )
        XCTAssertEqual(24.0, stats.sumMean)
        XCTAssertEqual(24.0, stats.sumMedian)
        XCTAssertEqual(18.0.squareRoot(), stats.sumStdDev, accuracy: 0.000001)
    }

    func testEveryStrategyHonorsLotteryAndRequestedFormatAndProducesUniqueGroups() throws {
        for type in [LotteryType.SSQ, .DLT] {
            let stats = try WindowStrategyEngine.analyze(
                type: type,
                records: [record("2026001", reds: Array(1...type.redCount), blues: Array(1...type.blueCount))],
                periods: 30
            )
            for strategy in WindowStrategy.allCases {
                for (reds, blues) in [(type.redCount, type.blueCount), (7, 2), (6, 2), (16, 6)] {
                    let output = try WindowStrategyEngine.generate(
                        stats: stats,
                        strategy: strategy,
                        redCount: reds,
                        blueCount: blues,
                        count: 10,
                        seed: 123
                    )
                    XCTAssertEqual(10, output.bets.count)
                    XCTAssertEqual(10, Set(output.bets.map { Pair($0.redBalls, $0.blueBalls) }).count)
                    XCTAssertEqual(stats, output.stats)
                    for bet in output.bets {
                        XCTAssertEqual(reds, bet.redBalls.count)
                        XCTAssertEqual(blues, bet.blueBalls.count)
                        XCTAssertNoThrow(
                            try PredictionRules.validate(
                                PredictionDraft(
                                    lotteryType: type,
                                    redBalls: bet.redBalls,
                                    blueBalls: bet.blueBalls,
                                    strategy: "test",
                                    kind: PredictionRules.classify(type, bet.redBalls, bet.blueBalls),
                                    kl8PlayType: nil,
                                    blueSource: .GENERATED_CONFIRMED
                                )
                            )
                        )
                        if strategy == .CONSECUTIVE {
                            var hasConsecutive = false
                            for index in 0..<(bet.redBalls.count - 1)
                            where bet.redBalls[index + 1] == bet.redBalls[index] + 1 {
                                hasConsecutive = true
                            }
                            XCTAssertTrue(hasConsecutive)
                        }
                        if strategy == .SEGMENT {
                            let counts = (0...2).map { zone in
                                bet.redBalls.filter { ($0 - 1) * 3 / type.maxRedNumber == zone }.count
                            }
                            XCTAssertTrue(counts.max()! - counts.min()! <= 1)
                        }
                    }
                    XCTAssertEqual(
                        output,
                        try WindowStrategyEngine.generate(
                            stats: stats,
                            strategy: strategy,
                            redCount: reds,
                            blueCount: blues,
                            count: 10,
                            seed: 123
                        )
                    )
                }
            }
        }
    }

    func testGenerationKeepsWindowAndProvenance() throws {
        let stats = try WindowStrategyEngine.analyze(
            type: .SSQ,
            records: (1...12).map { record("20260" + NumberFormat.pad($0, width: 2)) },
            periods: 3
        )
        let output = try WindowStrategyEngine.generate(
            stats: stats,
            strategy: .HOT,
            redCount: 6,
            blueCount: 1,
            count: 1,
            seed: -99
        )
        XCTAssertEqual(3, output.stats.sampleCount)
        XCTAssertEqual(18, output.stats.redFrequency.values.reduce(0, +))
        XCTAssertTrue(output.description(index: 0).contains("2026010-2026012"))
        XCTAssertTrue(output.description(index: 0).contains("seed=-99"))
        XCTAssertEqual(1, try output.combinationsPerGroup)
    }

    func testCompoundCountUsesBothZonesAndDoesNotEnumerate() throws {
        XCTAssertEqual(14, try WindowStrategyEngine.combinationCount(type: .SSQ, reds: 7, blues: 2))
        XCTAssertEqual(2, try WindowStrategyEngine.combinationCount(type: .SSQ, reds: 6, blues: 2))
        XCTAssertEqual(21, try WindowStrategyEngine.combinationCount(type: .DLT, reds: 7, blues: 2))
        XCTAssertEqual(6, try WindowStrategyEngine.combinationCount(type: .DLT, reds: 6, blues: 2))
        XCTAssertEqual(36, try WindowStrategyEngine.combinationCount(type: .DLT, reds: 6, blues: 4))
    }

    func testConflictingIssueFailsRatherThanSilentlyChoosingOne() {
        expectIllegal {
            _ = try WindowStrategyEngine.analyze(
                type: .SSQ,
                records: [record("2026001"), record("2026001", reds: Array(1...6))],
                periods: 30
            )
        }
    }

    func testEmptyInvalidUnsupportedAndOutOfBoundsInputsFailClearly() throws {
        expectIllegal { _ = try WindowStrategyEngine.analyze(type: .SSQ, records: [], periods: 30) }
        expectIllegal { _ = try WindowStrategyEngine.analyze(type: .SSQ, records: [record("2026001")], periods: 0) }
        expectIllegal { _ = try WindowStrategyEngine.analyze(type: .KL8, records: [], periods: 30) }
        expectIllegal {
            _ = try WindowStrategyEngine.analyze(
                type: .SSQ,
                records: [record("2026001", reds: [1, 1, 2, 3, 4, 5]), record("bad")],
                periods: 30
            )
        }
        let stats = try WindowStrategyEngine.analyze(type: .SSQ, records: [record("2026001")], periods: 30)
        expectIllegal {
            _ = try WindowStrategyEngine.generate(
                stats: stats, strategy: .HOT, redCount: 5, blueCount: 1, count: 1, seed: 1
            )
        }
        expectIllegal {
            _ = try WindowStrategyEngine.generate(
                stats: stats, strategy: .HOT, redCount: 6, blueCount: 1, count: 21, seed: 1
            )
        }
        expectIllegal { _ = try WindowStrategyEngine.combinationCount(type: .SSQ, reds: 6, blues: 0) }
    }

    func testStatisticsAndGenerationCooperateWithCancellation() throws {
        let cancelled: CancellationCheck = { throw OperationCancelled() }
        XCTAssertThrowsError(
            try WindowStrategyEngine.analyze(
                type: .SSQ, records: [record("2026001")], periods: 30, checkCancelled: cancelled
            )
        ) { error in
            XCTAssertTrue(error is OperationCancelled)
        }
        let stats = try WindowStrategyEngine.analyze(type: .SSQ, records: [record("2026001")], periods: 30)
        XCTAssertThrowsError(
            try WindowStrategyEngine.generate(
                stats: stats, strategy: .HOT, redCount: 6, blueCount: 1, count: 5, seed: 1,
                checkCancelled: cancelled
            )
        ) { error in
            XCTAssertTrue(error is OperationCancelled)
        }
    }

    // MARK: - LotteryBetGeneratorTest

    func testGeneratedSingleBetsAreLegalForEachTypeEvenWithoutAnalysis() {
        for type in LotteryType.allCases {
            for _ in 0..<100 {
                let bet = LotteryBetGenerator.generate(type: type, analysis: nil)
                XCTAssertEqual(type == .KL8 ? 10 : type.redCount, bet.redBalls.count)
                if !type.allowDuplicateRed {
                    XCTAssertEqual(bet.redBalls.count, Set(bet.redBalls).count)
                }
                XCTAssertTrue(bet.redBalls.allSatisfy { type.redRange.contains($0) })
                XCTAssertEqual(type.blueCount, bet.blueBalls.count)
                XCTAssertEqual(bet.blueBalls.count, Set(bet.blueBalls).count)
            }
        }
    }

    func testMismatchedAnalysisCannotLeakNumbersIntoAnotherLottery() {
        let analysis = LotteryAnalysisEngine.analyze(
            record: LotteryRecord(issue: "1", drawDate: "2026-01-01", redBalls: Array(61...80)),
            missingStat: nil,
            type: .KL8
        )
        for _ in 0..<50 {
            XCTAssertTrue(
                LotteryBetGenerator.generate(type: .SSQ, analysis: analysis)
                    .redBalls.allSatisfy { (1...33).contains($0) }
            )
        }
    }

    // MARK: - CollectedNumbersParser

    /// 来自 RecommendationLearningTest.collectorRejectsAmbiguousRowsWithoutSilentlyRepairingThem
    func testCollectorRejectsAmbiguousRowsWithoutSilentlyRepairingThem() throws {
        for text in ["0102030 + 01", "01 01 02 + 01", "01 99 + 01", "01 -2 + 01", "01 2.5 + 01", "01 + 01 + 02"] {
            let result = try CollectedNumbersParser.parse(text: text, type: .SSQ)
            XCTAssertEqual(1, result.rejectedRows, text)
            XCTAssertTrue(result.parsedCompleteBets.isEmpty, text)
            XCTAssertNotNil(CollectionInputPolicy.error(text, result), text)
        }
        XCTAssertEqual(1, try CollectedNumbersParser.parse(text: "01 02 + 03", type: .KL8).rejectedRows)
        let valid = try CollectedNumbersParser.parse(
            text: "010203040506 + 01\n红球: 07 08 09 10 11 12 蓝球: 02",
            type: .SSQ
        )
        XCTAssertEqual(0, valid.rejectedRows)
        XCTAssertEqual(2, valid.validGroupsCount)
    }

    /// 来自 Fc3dIntegrationTest.predictionRulesCollectedParserTrendAndShrinkWorkForFc3d（解析部分）
    func testFc3dCollectedParserKeepsOrderAndDuplicates() throws {
        let parsed = try CollectedNumbersParser.parse(text: "370\n2 2 6", type: .FC3D)
        XCTAssertEqual(2, parsed.validGroupsCount)
        XCTAssertEqual([3, 7, 0], parsed.parsedBets[0])
        XCTAssertEqual([2, 2, 6], parsed.parsedBets[1])
    }

    /// 来自 Pl3Pl5IntegrationTest.parserAiFactsTrendAndShrinkSupportPl3AndPl5（解析部分）
    func testPl3AndPl5CollectedParserKeepsOrderAndDuplicates() throws {
        let pl3Parsed = try CollectedNumbersParser.parse(text: "957\n2 2 0", type: .PL3)
        XCTAssertEqual([9, 5, 7], pl3Parsed.parsedBets[0])
        XCTAssertEqual([2, 2, 0], pl3Parsed.parsedBets[1])

        let pl5Parsed = try CollectedNumbersParser.parse(text: "95702\n9 7 2 7 7", type: .PL5)
        XCTAssertEqual([9, 5, 7, 0, 2], pl5Parsed.parsedBets[0])
        XCTAssertEqual([9, 7, 2, 7, 7], pl5Parsed.parsedBets[1])
    }

    // MARK: - LotteryAnalysisEngine

    /// 来自 Fc3dIntegrationTest.missingStatsAndAnalysisCoverZeroToNine
    func testMissingStatsAndAnalysisCoverZeroToNine() throws {
        let recordsAsc = [
            LotteryRecord(issue: "2026318", drawDate: "2026-11-28", redBalls: [2, 2, 6]),
            LotteryRecord(issue: "2026319", drawDate: "2026-11-29", redBalls: [5, 6, 7]),
            LotteryRecord(issue: "2026320", drawDate: "2026-11-30", redBalls: [3, 7, 0])
        ]
        let missingMap = LotteryAnalysisEngine.calculateAllMissingStats(ascRecords: recordsAsc, type: .FC3D)
        let latestStat = try XCTUnwrap(missingMap["2026320"])
        XCTAssertEqual(Set(0...9), Set(latestStat.redMissing.keys))
        // 2026319 开出了 5,6,7，因此在 2026320 开奖前这几个号码遗漏为 0，2 已遗漏 1 期
        XCTAssertEqual(0, latestStat.redMissing[5])
        XCTAssertEqual(1, latestStat.redMissing[2])

        let analysis = LotteryAnalysisEngine.analyze(
            record: recordsAsc[2],
            missingStat: latestStat,
            type: .FC3D
        )
        XCTAssertEqual([3, 7, 0], analysis.redBalls)
        XCTAssertEqual(10, analysis.sumValue)
        XCTAssertEqual(7, analysis.spanValue)
        XCTAssertEqual("2:1", analysis.oddEvenRatio)
        XCTAssertEqual("1:1:1", analysis.zoneRatio)
    }

    /// 来自 Fc3dIntegrationTest.verifyPredictionSupportsDirectGroup3AndGroup6
    func testVerifyPredictionSupportsDirectGroup3AndGroup6() {
        let drawGroup6 = LotteryRecord(issue: "2026320", drawDate: "2026-11-30", redBalls: [3, 7, 0])
        let drawGroup3 = LotteryRecord(issue: "2026318", drawDate: "2026-11-28", redBalls: [2, 2, 6])

        let directHit = prediction(targetIssue: "2026320", reds: [3, 7, 0])
        let directResult = LotteryAnalysisEngine.verifyPrediction(prediction: directHit, actualDraw: drawGroup6)
        XCTAssertTrue(directResult.isWon)
        XCTAssertTrue(directResult.resultSummary.contains("直选全中"))

        let group6Hit = prediction(targetIssue: "2026320", reds: [0, 3, 7])
        let group6Result = LotteryAnalysisEngine.verifyPrediction(prediction: group6Hit, actualDraw: drawGroup6)
        XCTAssertTrue(group6Result.isWon)
        XCTAssertTrue(group6Result.resultSummary.contains("组选6"))

        let group3Hit = prediction(targetIssue: "2026318", reds: [2, 6, 2])
        let group3Result = LotteryAnalysisEngine.verifyPrediction(prediction: group3Hit, actualDraw: drawGroup3)
        XCTAssertTrue(group3Result.isWon)
        XCTAssertTrue(group3Result.resultSummary.contains("组选3"))

        let miss = prediction(targetIssue: "2026320", reds: [1, 4, 9])
        let missResult = LotteryAnalysisEngine.verifyPrediction(prediction: miss, actualDraw: drawGroup6)
        XCTAssertFalse(missResult.isWon)
        XCTAssertTrue(missResult.resultSummary.contains("未中奖"))
    }

    /// 来自 Fc3dIntegrationTest.digit3PlayTypeEnforcesStrictRulesVerificationGenerationAndCandidates
    /// （CandidatePoolEngine 相关断言未移植：该引擎不在本组移植范围内）
    func testDigit3PlayTypeEnforcesStrictRulesVerificationAndGeneration() {
        let drawGroup6 = LotteryRecord(issue: "2026320", drawDate: "2026-11-30", redBalls: [3, 7, 0])
        let drawGroup3 = LotteryRecord(issue: "2026318", drawDate: "2026-11-28", redBalls: [2, 2, 6])

        // 直选未按位命中时，即使数字集合相同也应判未中奖
        let directWrongOrder = prediction(targetIssue: "2026320", reds: [0, 3, 7], play: .DIRECT)
        let directRes = LotteryAnalysisEngine.verifyPrediction(prediction: directWrongOrder, actualDraw: drawGroup6)
        XCTAssertFalse(directRes.isWon)
        XCTAssertTrue(directRes.resultSummary.contains("直选未中奖"))

        // 组选3 与 组选6 严格判奖
        let g3Win = prediction(targetIssue: "2026318", reds: [2, 6, 2], play: .GROUP_3)
        XCTAssertTrue(LotteryAnalysisEngine.verifyPrediction(prediction: g3Win, actualDraw: drawGroup3).isWon)
        XCTAssertFalse(LotteryAnalysisEngine.verifyPrediction(prediction: g3Win, actualDraw: drawGroup6).isWon)

        let g6Win = prediction(targetIssue: "2026320", reds: [0, 3, 7], play: .GROUP_6)
        XCTAssertTrue(LotteryAnalysisEngine.verifyPrediction(prediction: g6Win, actualDraw: drawGroup6).isWon)
        XCTAssertFalse(LotteryAnalysisEngine.verifyPrediction(prediction: g6Win, actualDraw: drawGroup3).isWon)

        // 形态校验拦截
        XCTAssertThrowsError(
            try PredictionRules.validate(
                PredictionDraft(
                    lotteryType: .PL3, redBalls: [1, 2, 3], blueBalls: [], strategy: "test",
                    kind: .SINGLE, kl8PlayType: nil, blueSource: .NONE, digit3PlayType: .GROUP_3
                )
            )
        )
        XCTAssertThrowsError(
            try PredictionRules.validate(
                PredictionDraft(
                    lotteryType: .PL3, redBalls: [2, 2, 6], blueBalls: [], strategy: "test",
                    kind: .SINGLE, kl8PlayType: nil, blueSource: .NONE, digit3PlayType: .GROUP_6
                )
            )
        )

        // 选号形态验证
        for _ in 0..<20 {
            let g3Bet = LotteryBetGenerator.generate(type: .FC3D, analysis: nil, digit3PlayType: .GROUP_3)
            XCTAssertEqual(2, Set(g3Bet.redBalls).count)
            let g6Bet = LotteryBetGenerator.generate(type: .PL3, analysis: nil, digit3PlayType: .GROUP_6)
            XCTAssertEqual(3, Set(g6Bet.redBalls).count)
        }
    }

    /// 来自 Fc3dIntegrationTest.allFc3dExtendedPlayTypesVerifyGenerateAndValidateCorrectly
    /// （CandidatePoolEngine 相关断言未移植：该引擎不在本组移植范围内）
    func testAllFc3dExtendedPlayTypesVerifyGenerateAndValidateCorrectly() throws {
        let draw370 = LotteryRecord(issue: "2026320", drawDate: "2026-11-30", redBalls: [3, 7, 0]) // 和10, 组六
        let draw226 = LotteryRecord(issue: "2026318", drawDate: "2026-11-28", redBalls: [2, 2, 6]) // 和10, 组三, 全偶
        let draw888 = LotteryRecord(issue: "2026310", drawDate: "2026-11-20", redBalls: [8, 8, 8]) // 和24(大), 豹子, 全偶
        let draw456 = LotteryRecord(issue: "2026311", drawDate: "2026-11-21", redBalls: [4, 5, 6]) // 拖拉机

        func verify(_ play: Digit3PlayType, _ reds: [Int], _ draw: LotteryRecord) -> PredictionVerificationResult {
            LotteryAnalysisEngine.verifyPrediction(
                prediction: prediction(targetIssue: draw.issue, reds: reds, play: play),
                actualDraw: draw
            )
        }

        // 通选
        XCTAssertTrue(verify(.TONG_XUAN, [3, 7, 0], draw370).resultSummary.contains("470元"))
        XCTAssertTrue(verify(.TONG_XUAN, [3, 7, 9], draw370).resultSummary.contains("21元"))
        XCTAssertFalse(verify(.TONG_XUAN, [3, 9, 9], draw370).isWon)

        // 和数
        XCTAssertTrue(verify(.SUM, [10], draw370).resultSummary.contains("16元"))
        XCTAssertTrue(verify(.SUM, [24], draw888).resultSummary.contains("104元"))
        XCTAssertFalse(verify(.SUM, [11], draw370).isWon)

        // 包选3 / 包选6
        XCTAssertTrue(verify(.BAO_XUAN_3, [2, 2, 6], draw226).resultSummary.contains("693元"))
        XCTAssertTrue(verify(.BAO_XUAN_3, [2, 6, 2], draw226).resultSummary.contains("173元"))
        XCTAssertTrue(verify(.BAO_XUAN_6, [3, 7, 0], draw370).resultSummary.contains("606元"))
        XCTAssertTrue(verify(.BAO_XUAN_6, [0, 3, 7], draw370).resultSummary.contains("86元"))

        // 1D / 猜1D / 2D / 猜2D
        XCTAssertTrue(verify(.ONE_D, [-1, 7, -1], draw370).resultSummary.contains("10元"))
        XCTAssertFalse(verify(.ONE_D, [7, -1, -1], draw370).isWon)
        XCTAssertTrue(verify(.GUESS_1D, [2], draw226).resultSummary.contains("12元"))
        XCTAssertTrue(verify(.GUESS_1D, [8], draw888).resultSummary.contains("230元"))
        XCTAssertTrue(verify(.TWO_D, [3, -1, 0], draw370).resultSummary.contains("104元"))
        XCTAssertTrue(verify(.GUESS_2D, [2, 2], draw226).resultSummary.contains("37元"))
        XCTAssertTrue(verify(.GUESS_2D, [0, 7], draw370).resultSummary.contains("19元"))

        // 猜大小 / 猜三同 / 拖拉机 / 猜奇偶
        XCTAssertTrue(verify(.GUESS_BIG_SMALL, [1], draw888).resultSummary.contains("6元"))
        XCTAssertFalse(verify(.GUESS_BIG_SMALL, [1], draw370).isWon)
        XCTAssertTrue(verify(.GUESS_THREE_SAME, [1], draw888).resultSummary.contains("104元"))
        XCTAssertTrue(verify(.TRACTOR, [1], draw456).resultSummary.contains("65元"))
        XCTAssertFalse(verify(.TRACTOR, [1], draw370).isWon)
        XCTAssertTrue(verify(.GUESS_ODD_EVEN, [0], draw226).resultSummary.contains("8元"))
        XCTAssertFalse(verify(.GUESS_ODD_EVEN, [1], draw226).isWon)

        // 全 15 种玩法均可生成合法单注并通过规则校验
        let analysis = LotteryAnalysisEngine.analyze(record: draw370, missingStat: nil, type: .FC3D)
        for play in Digit3PlayType.availableFor(.FC3D) {
            let bet = LotteryBetGenerator.generate(type: .FC3D, analysis: analysis, digit3PlayType: play)
            XCTAssertTrue(play.matchesShape(reds: bet.redBalls), "Generated bet invalid for \(play.rawValue)")
            XCTAssertNoThrow(
                try PredictionRules.validate(
                    PredictionDraft(
                        lotteryType: .FC3D, redBalls: bet.redBalls, blueBalls: [], strategy: "test",
                        kind: .SINGLE, kl8PlayType: nil, blueSource: .NONE, digit3PlayType: play
                    )
                )
            )
        }

        // 3D 单注即使指定了 digit3PlayType 也不允许携带胆码或大乐透追加标记
        let invalidDan = PredictionDraft(
            lotteryType: .FC3D, redBalls: [3, 7, 0], blueBalls: [], strategy: "test",
            kind: .SINGLE, kl8PlayType: nil, blueSource: .NONE, digit3PlayType: .DIRECT, redDanBalls: [1]
        )
        XCTAssertThrowsError(try PredictionRules.validate(invalidDan))
        let invalidAdd = PredictionDraft(
            lotteryType: .FC3D, redBalls: [3, 7, 0], blueBalls: [], strategy: "test",
            kind: .SINGLE, kl8PlayType: nil, blueSource: .NONE, digit3PlayType: .DIRECT, isDltAddition: true
        )
        XCTAssertThrowsError(try PredictionRules.validate(invalidAdd))
    }

    /// 来自 Pl3Pl5IntegrationTest.verifyPredictionMatchesOfficialRulesForPl3AndPl5
    func testVerifyPredictionMatchesOfficialRulesForPl3AndPl5() {
        let pl3Draw = LotteryRecord(issue: "26320", drawDate: "2026-11-30", redBalls: [9, 5, 7])
        let pl3Direct = prediction(type: .PL3, targetIssue: "26320", reds: [9, 5, 7])
        XCTAssertTrue(
            LotteryAnalysisEngine.verifyPrediction(prediction: pl3Direct, actualDraw: pl3Draw)
                .resultSummary.contains("直选全中")
        )
        XCTAssertTrue(
            LotteryAnalysisEngine.verifyPrediction(
                prediction: prediction(type: .PL3, targetIssue: "26320", reds: [5, 7, 9]),
                actualDraw: pl3Draw
            ).resultSummary.contains("组选6")
        )

        let pl5Draw = LotteryRecord(issue: "26320", drawDate: "2026-11-30", redBalls: [9, 5, 7, 0, 2])
        let pl5Direct = prediction(type: .PL5, targetIssue: "26320", reds: [9, 5, 7, 0, 2])
        let pl5Win = LotteryAnalysisEngine.verifyPrediction(prediction: pl5Direct, actualDraw: pl5Draw)
        XCTAssertTrue(pl5Win.isWon)
        XCTAssertTrue(pl5Win.resultSummary.contains("10万元"))

        let pl5Miss = LotteryAnalysisEngine.verifyPrediction(
            prediction: prediction(type: .PL5, targetIssue: "26320", reds: [9, 5, 7, 2, 0]),
            actualDraw: pl5Draw
        )
        XCTAssertFalse(pl5Miss.isWon)
        XCTAssertTrue(pl5Miss.resultSummary.contains("按位命中 3 个"))
    }

    /// 来自 SsqDltPlayTypesTest.ssqFuyunPrizeDependsOnActualDrawFlagAndApiFields
    /// （LotteryPageParser 的 fyjCount/fyjMoney 解析断言未移植：同步解析层不在本组范围内）
    func testSsqFuyunPrizeDependsOnActualDrawFlag() {
        let pred = prediction(
            type: .SSQ, targetIssue: "2026050",
            reds: [1, 5, 10, 2, 3, 4], blues: [12]
        )
        // 默认未开启福运奖时，3+0 判为未中奖
        let closedResult = LotteryAnalysisEngine.verifyPrediction(
            prediction: pred,
            actualDraw: LotteryRecord(
                issue: "2026050", drawDate: "2026-05-01",
                redBalls: [1, 5, 10, 15, 20, 25], blueBalls: [8], hasFuyunPrize: false
            )
        )
        XCTAssertFalse(closedResult.isWon)
        XCTAssertTrue(closedResult.resultSummary.contains("未中奖"))

        // 当期开启福运奖时，3+0 判为福运奖
        let openResult = LotteryAnalysisEngine.verifyPrediction(
            prediction: pred,
            actualDraw: LotteryRecord(
                issue: "2026050", drawDate: "2026-05-01",
                redBalls: [1, 5, 10, 15, 20, 25], blueBalls: [8], hasFuyunPrize: true
            )
        )
        XCTAssertTrue(openResult.isWon)
        XCTAssertTrue(openResult.resultSummary.contains("福运奖"))
    }

    /// 来自 SsqDltPlayTypesTest.ssqCompoundCountsAndPrizesAreExact
    func testSsqCompoundCountsAndPrizesAreExact() {
        // 7红+2蓝 = C(7,6)*C(2,1) = 14注；命中6红+1蓝
        XCTAssertEqual(
            14,
            PredictionRules.countBets(
                type: .SSQ, redDans: [], redTuos: [1, 5, 10, 15, 20, 25, 30],
                blueDans: [], blueTuos: [8, 12]
            )
        )
        let pred = prediction(
            type: .SSQ, targetIssue: "2026050",
            reds: [1, 5, 10, 15, 20, 25, 30], blues: [8, 12], kind: .COMPOUND
        )
        let result = LotteryAnalysisEngine.verifyPrediction(
            prediction: pred,
            actualDraw: LotteryRecord(
                issue: "2026050", drawDate: "2026-05-01",
                redBalls: [1, 5, 10, 15, 20, 25], blueBalls: [8]
            )
        )
        XCTAssertTrue(result.isWon)
        XCTAssertTrue(result.resultSummary.contains("共14注"))
        XCTAssertTrue(result.resultSummary.contains("一等奖×1注"))
        XCTAssertTrue(result.resultSummary.contains("二等奖×1注"))
        XCTAssertTrue(result.resultSummary.contains("三等奖×6注"))
        XCTAssertTrue(result.resultSummary.contains("四等奖×6注"))
        let p1 = result.resultSummary.range(of: "一等奖×1注")!.lowerBound
        let p2 = result.resultSummary.range(of: "二等奖×1注")!.lowerBound
        let p3 = result.resultSummary.range(of: "三等奖×6注")!.lowerBound
        let p4 = result.resultSummary.range(of: "四等奖×6注")!.lowerBound
        XCTAssertTrue(p1 < p2 && p2 < p3 && p3 < p4)
    }

    /// 来自 SsqDltPlayTypesTest.ssqDanTuoValidationAndVerification
    func testSsqDanTuoValidationAndVerification() throws {
        // 合法：2红胆 + 6红拖（胆+拖=8>=7），1蓝球 -> C(6, 4) = 15注
        let validDraft = PredictionDraft(
            lotteryType: .SSQ,
            redBalls: [10, 15, 20, 25, 30, 31],
            blueBalls: [8],
            strategy: "胆拖",
            kind: .DAN_TUO,
            kl8PlayType: nil,
            blueSource: .PROVIDED,
            redDanBalls: [1, 5]
        )
        XCTAssertNoThrow(try PredictionRules.validate(validDraft))
        XCTAssertEqual(
            15,
            PredictionRules.countBets(
                type: .SSQ, redDans: validDraft.redDanBalls, redTuos: validDraft.redBalls,
                blueDans: [], blueTuos: validDraft.blueBalls
            )
        )

        // 非法：红胆和红拖重复
        let overlapDraft = PredictionDraft(
            lotteryType: .SSQ,
            redBalls: validDraft.redBalls,
            blueBalls: validDraft.blueBalls,
            strategy: validDraft.strategy,
            kind: .DAN_TUO,
            kl8PlayType: nil,
            blueSource: .PROVIDED,
            redDanBalls: [1, 10]
        )
        XCTAssertThrowsError(try PredictionRules.validate(overlapDraft))

        // 核验中奖
        let record = prediction(
            type: .SSQ, targetIssue: "2026050",
            reds: validDraft.redBalls, blues: validDraft.blueBalls,
            kind: .DAN_TUO, redDan: validDraft.redDanBalls
        )
        let res = LotteryAnalysisEngine.verifyPrediction(
            prediction: record,
            actualDraw: LotteryRecord(
                issue: "2026050", drawDate: "2026-05-01",
                redBalls: [1, 5, 10, 15, 20, 25], blueBalls: [8]
            )
        )
        XCTAssertTrue(res.isWon)
        XCTAssertTrue(res.resultSummary.contains("共15注"))
        XCTAssertTrue(res.resultSummary.contains("一等奖×1注"))
    }

    /// 来自 SsqDltPlayTypesTest.dltSevenPrizeTiersAndAdditionTagWorkCorrectly
    func testDltSevenPrizeTiersAndAdditionTagWorkCorrectly() {
        let cases: [(reds: [Int], blues: [Int], tier: String)] = [
            ([2, 8, 15, 22, 31], [3, 9], "一等奖"),
            ([2, 8, 15, 22, 31], [3, 12], "二等奖"),
            ([2, 8, 15, 22, 31], [1, 12], "三等奖"),
            ([2, 8, 15, 22, 35], [3, 9], "三等奖"),
            ([2, 8, 15, 22, 35], [3, 12], "四等奖"),
            ([2, 8, 15, 34, 35], [3, 9], "五等奖"),
            ([2, 8, 15, 22, 35], [1, 12], "五等奖"),
            ([2, 8, 15, 34, 35], [3, 12], "六等奖"),
            ([2, 8, 33, 34, 35], [3, 9], "六等奖"),
            ([2, 8, 15, 34, 35], [1, 12], "七等奖"),
            ([1, 3, 4, 5, 6], [3, 9], "七等奖")
        ]
        let dltDraw = LotteryRecord(
            issue: "2026050", drawDate: "2026-05-01",
            redBalls: [2, 8, 15, 22, 31], blueBalls: [3, 9]
        )
        for item in cases {
            let pred = prediction(
                type: .DLT, targetIssue: "2026050",
                reds: item.reds, blues: item.blues, isDltAddition: true
            )
            let result = LotteryAnalysisEngine.verifyPrediction(prediction: pred, actualDraw: dltDraw)
            XCTAssertTrue(
                result.isWon && result.resultSummary.contains(item.tier),
                "Expected \(item.tier) in \(result.resultSummary)"
            )
            if item.tier == "一等奖" || item.tier == "二等奖" {
                XCTAssertTrue(
                    result.resultSummary.contains("[追加]"),
                    "Expected [追加] in \(result.resultSummary)"
                )
            } else {
                XCTAssertFalse(
                    result.resultSummary.contains("[追加]"),
                    "Fixed tier \(item.tier) should not show [追加]: \(result.resultSummary)"
                )
            }
        }

        // 1+1 不中奖
        let losePred = prediction(
            type: .DLT, targetIssue: "2026050",
            reds: [2, 3, 4, 5, 6], blues: [3, 12], isDltAddition: true
        )
        let loseRes = LotteryAnalysisEngine.verifyPrediction(prediction: losePred, actualDraw: dltDraw)
        XCTAssertFalse(loseRes.isWon)
        XCTAssertTrue(loseRes.resultSummary.contains("未中奖"))
    }

    /// 来自 SsqDltPlayTypesTest.dltDanTuoDualZoneValidationAndVerification
    func testDltDanTuoDualZoneValidationAndVerification() throws {
        // 前区：2胆 + 4拖 = C(4,3)=4；后区：1胆 + 2拖 = C(2,1)=2；总注数 = 8注
        let draft = PredictionDraft(
            lotteryType: .DLT,
            redBalls: [15, 22, 31, 35],
            blueBalls: [9, 12],
            strategy: "双区胆拖追加",
            kind: .DAN_TUO,
            kl8PlayType: nil,
            blueSource: .PROVIDED,
            redDanBalls: [2, 8],
            blueDanBalls: [3],
            isDltAddition: true
        )
        XCTAssertNoThrow(try PredictionRules.validate(draft))
        XCTAssertEqual(
            8,
            PredictionRules.countBets(
                type: .DLT, redDans: draft.redDanBalls, redTuos: draft.redBalls,
                blueDans: draft.blueDanBalls, blueTuos: draft.blueBalls
            )
        )

        // 非法：后区 1 胆只配 1 拖
        let invalidDraft = PredictionDraft(
            lotteryType: .DLT,
            redBalls: draft.redBalls,
            blueBalls: [9],
            strategy: draft.strategy,
            kind: .DAN_TUO,
            kl8PlayType: nil,
            blueSource: .PROVIDED,
            redDanBalls: draft.redDanBalls,
            blueDanBalls: draft.blueDanBalls,
            isDltAddition: true
        )
        XCTAssertThrowsError(try PredictionRules.validate(invalidDraft))

        let record = prediction(
            type: .DLT, targetIssue: "2026050",
            reds: draft.redBalls, blues: draft.blueBalls,
            kind: .DAN_TUO, redDan: draft.redDanBalls, blueDan: draft.blueDanBalls,
            isDltAddition: true
        )
        let res = LotteryAnalysisEngine.verifyPrediction(
            prediction: record,
            actualDraw: LotteryRecord(
                issue: "2026050", drawDate: "2026-05-01",
                redBalls: [2, 8, 15, 22, 31], blueBalls: [3, 9]
            )
        )
        XCTAssertTrue(res.isWon)
        XCTAssertTrue(res.resultSummary.contains("[追加]"))
        XCTAssertTrue(res.resultSummary.contains("共8注"))
        XCTAssertTrue(res.resultSummary.contains("一等奖×1注"))
    }
}
