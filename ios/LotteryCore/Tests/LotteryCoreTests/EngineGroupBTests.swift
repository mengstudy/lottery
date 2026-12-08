import XCTest
@testable import LotteryCore

/// 对应 android/app/src/test/java/com/lottery/analyzer/data/engine/ 下与「引擎组 B」相关的用例：
/// CandidatePoolEngine / CandidateRules / LotteryShrinkEngine / TrendMatrixEngine / ArchiveEvaluationEngine。
/// 依赖其它代理负责的引擎（LotteryAnalysisEngine、LotteryBetGenerator、CollectedNumbersParser、
/// LotteryPageParser、AiPromptBuilder、AiCandidateSelectionParser、ArchivePayloadCodec）的断言未移植，原因见各处注释。
final class EngineGroupBTests: XCTestCase {

    // MARK: - EngineRegressionTest

    func testImpossibleFiltersDoNotFallBackToUnfilteredBets() throws {
        let result = try LotteryShrinkEngine.executeShrink(
            selectedBalls: Array(1...7),
            type: .SSQ,
            config: ShrinkFilterConfig(
                enableSumFilter: true,
                sumMin: 100,
                sumMax: 120,
                enableExcludeHistory: false,
                wheelMode: .WHEEL_MATCH_MINUS_1
            )
        )
        XCTAssertTrue(result.filteredBets.isEmpty)
        XCTAssertNotNil(result.warningMessage)
    }

    func testIncompleteWheelCannotClaimStrictGuarantee() throws {
        let result = try LotteryShrinkEngine.executeShrink(
            selectedBalls: Array(1...8),
            type: .SSQ,
            config: ShrinkFilterConfig(
                enableSumFilter: true,
                sumMin: 21,
                sumMax: 21,
                enableExcludeHistory: false,
                wheelMode: .WHEEL_MATCH_MINUS_1
            )
        )
        XCTAssertFalse(result.isStrictGuaranteed)
        XCTAssertNotNil(result.warningMessage)
    }

    func testOversizedPoolIsRejectedBeforeCombinatorialExpansion() throws {
        let result = try LotteryShrinkEngine.executeShrink(
            selectedBalls: Array(1...33),
            type: .SSQ,
            config: ShrinkFilterConfig()
        )
        XCTAssertTrue(result.filteredBets.isEmpty)
        XCTAssertNotNil(result.warningMessage)
    }

    func testKl8TenNumberPoolStillExpandsTo1001LegalBets() throws {
        let result = try LotteryShrinkEngine.executeShrink(
            selectedBalls: Array(1...14),
            type: .KL8,
            config: ShrinkFilterConfig(enableExcludeHistory: false)
        )
        XCTAssertEqual(1001, result.filteredCount)
        XCTAssertTrue(result.filteredBets.allSatisfy { $0.count == 10 })
    }

    func testCancellationProbeAbortsRatherThanReturningPartialGuaranteedResult() {
        var probes = 0
        XCTAssertThrowsError(
            try LotteryShrinkEngine.executeShrink(
                selectedBalls: Array(1...16),
                type: .SSQ,
                config: ShrinkFilterConfig()
            ) {
                probes += 1
                if probes == 2 { throw OperationCancelled() }
            }
        )
    }

    /// Android 用例还切换了 JVM 默认 Locale(GERMANY) 验证逗号小数不影响统计；
    /// iOS 侧格式统一走 `NumberFormat.fixed`（POSIX locale），不存在该平台差异，故只保留统计断言。
    func testTrendIncludesCurrentMissing() {
        let records = [
            LotteryRecord(issue: "1", drawDate: "2026-01-01", redBalls: [1, 3, 4, 5, 6, 7], blueBalls: [1]),
            LotteryRecord(issue: "2", drawDate: "2026-01-02", redBalls: [2, 3, 4, 5, 6, 7], blueBalls: [2])
        ]
        let matrix = TrendMatrixEngine.buildTrendMatrix(
            ascRecords: records,
            missingMap: missingStats(records, .SSQ),
            type: .SSQ
        )
        let stat = matrix.redSummaries.first { $0.number == 1 }
        XCTAssertEqual(1, stat?.currentMissing)
        XCTAssertEqual(1, stat?.maxMissing)
    }

    // MARK: - Fc3dIntegrationTest（仅引擎组 B 断言）

    /// 原用例还覆盖 PredictionRules.validate / CollectedNumbersParser / LotteryAnalysisEngine.analyze /
    /// LotteryBetGenerator.generate，均由其它代理移植，这里只保留走势与缩水断言。
    func testFc3dTrendAndShrink() throws {
        let recordsAsc = [
            LotteryRecord(issue: "2026319", drawDate: "2026-11-29", redBalls: [5, 6, 7]),
            LotteryRecord(issue: "2026320", drawDate: "2026-11-30", redBalls: [3, 7, 0])
        ]
        let trend = TrendMatrixEngine.buildTrendMatrix(
            ascRecords: recordsAsc,
            missingMap: missingStats(recordsAsc, .FC3D),
            type: .FC3D
        )
        XCTAssertEqual(10, trend.redSummaries.count)
        XCTAssertEqual(0, trend.redSummaries.first?.number)
        XCTAssertEqual(9, trend.redSummaries.last?.number)

        let shrink = try LotteryShrinkEngine.executeShrink(
            selectedBalls: [0, 1, 2, 3, 4],
            type: .FC3D,
            config: ShrinkFilterConfig()
        )
        XCTAssertEqual(10, shrink.originalTotalBets)
        XCTAssertTrue(shrink.filteredCount > 0)
    }

    /// 原用例还覆盖 verifyPrediction / PredictionRules.validate / LotteryBetGenerator，这里只保留缩水与候选池形态断言。
    func testDigit3GroupShapesInShrinkAndCandidatePool() throws {
        let group3Shrink = try LotteryShrinkEngine.executeShrink(
            selectedBalls: [1, 2],
            type: .FC3D,
            config: ShrinkFilterConfig(digit3PlayType: .GROUP_3)
        )
        XCTAssertEqual(2, group3Shrink.originalTotalBets)

        let analysis = makeAnalysis(type: .FC3D, reds: [3, 7, 0], blues: [])
        let requestGroup3 = AiRecommendationRequest(
            config: AiConfig(),
            lotteryType: .FC3D,
            analysis: analysis,
            targetNextIssue: "2026321",
            mode: .FULL_RECOMMEND,
            userSelection: [],
            betCount: 3,
            digit3PlayType: .GROUP_3
        )
        let poolGroup3 = try CandidatePoolEngine.generate(r: requestGroup3, limit: 12, seed: 42)
        XCTAssertTrue(poolGroup3.candidates.allSatisfy { Set($0.reds).count == 2 })

        let requestGroup6 = AiRecommendationRequest(
            config: AiConfig(),
            lotteryType: .FC3D,
            analysis: analysis,
            targetNextIssue: "2026321",
            mode: .FULL_RECOMMEND,
            userSelection: [],
            betCount: 3,
            digit3PlayType: .GROUP_6
        )
        let poolGroup6 = try CandidatePoolEngine.generate(r: requestGroup6, limit: 12, seed: 42)
        XCTAssertTrue(poolGroup6.candidates.allSatisfy { Set($0.reds).count == 3 })
    }

    /// 原用例还覆盖 15 种玩法的兑奖与单注生成，这里只保留「每种玩法候选池都非空」的断言。
    func testEveryFc3dPlayTypeProducesCandidates() throws {
        let analysis = makeAnalysis(type: .FC3D, reds: [3, 7, 0], blues: [])
        for play in Digit3PlayType.availableFor(.FC3D) {
            let request = AiRecommendationRequest(
                config: AiConfig(),
                lotteryType: .FC3D,
                analysis: analysis,
                targetNextIssue: "2026321",
                mode: .FULL_RECOMMEND,
                userSelection: [],
                betCount: 3,
                digit3PlayType: play
            )
            let pool = try CandidatePoolEngine.generate(r: request, limit: 12, seed: 42)
            XCTAssertFalse(pool.candidates.isEmpty, "Empty candidate pool for \(play.rawValue)")
        }
    }

    // MARK: - Pl3Pl5IntegrationTest（仅引擎组 B 断言）

    /// 原用例还覆盖 LotteryPageParser / CollectedNumbersParser / AiAnalysisFactsBuilder / verifyPrediction。
    func testPl5TrendAndShrink() throws {
        let pl5Records = [
            LotteryRecord(issue: "26320", drawDate: "2026-11-30", redBalls: [9, 5, 7, 0, 2]),
            LotteryRecord(issue: "26319", drawDate: "2026-11-29", redBalls: [9, 7, 2, 7, 7])
        ]
        let ascRecords = Array(pl5Records.reversed())
        let trend = TrendMatrixEngine.buildTrendMatrix(
            ascRecords: ascRecords,
            missingMap: missingStats(ascRecords, .PL5),
            type: .PL5
        )
        XCTAssertEqual(10, trend.redSummaries.count)

        let shrink = try LotteryShrinkEngine.executeShrink(
            selectedBalls: [0, 1, 2, 5, 7, 9],
            type: .PL5,
            config: ShrinkFilterConfig()
        )
        XCTAssertEqual(6, shrink.originalTotalBets)
    }

    // MARK: - RecommendationLearningTest（仅引擎组 B 断言）

    func testCandidateReplayAndFeaturesAcrossEveryLotteryAndKl8Play() throws {
        var inputs = [request(), request(type: .DLT)]
        inputs += Kl8PlayType.allCases.map { request(type: .KL8, play: $0) }
        for input in inputs {
            let pool = try CandidatePoolEngine.generate(r: input, limit: 16, seed: 42)
            let replay = try CandidatePoolEngine.generate(r: input, limit: 16, seed: 42)
            XCTAssertEqual(pool, replay)
            XCTAssertEqual(16, pool.candidates.count)
            XCTAssertEqual(Set(pool.candidates.map { $0.id }), Set(pool.baselineOrder))
            XCTAssertEqual(16, Set(pool.candidates.map { Pair($0.reds, $0.blues) }).count)
            let rules = CandidateRules.from(r: input)
            for candidate in pool.candidates {
                XCTAssertNil(rules.rejection(reds: candidate.reds, blues: candidate.blues))
                XCTAssertEqual(candidate.reds.reduce(0, +), candidate.sum)
                XCTAssertEqual(candidate.reds.filter { $0 % 2 == 1 }.count, candidate.odd)
                XCTAssertEqual(candidate.reds.count, candidate.zones.reduce(0, +))
                XCTAssertEqual(
                    zip(candidate.reds, candidate.reds.dropFirst()).filter { pair in pair.1 == pair.0 + 1 }.count,
                    candidate.consecutive
                )
                XCTAssertEqual(
                    candidate.reds.filter { input.userSelection.contains($0) }.count,
                    candidate.heartOverlap
                )
            }
        }
    }

    func testSharedHardRulesApplyToAllLocalCandidates() throws {
        for type in [LotteryType.SSQ, LotteryType.DLT] {
            for strategy in [WindowStrategy.SEGMENT, WindowStrategy.CONSECUTIVE] {
                let input = request(
                    type: type,
                    strategy: strategy,
                    mode: .HEART_FUSION,
                    otherBets: [Array(1...10)]
                )
                let pool = try CandidatePoolEngine.generate(r: input, limit: 16, seed: 21)
                let rules = CandidateRules.from(r: input)
                for candidate in pool.candidates {
                    XCTAssertNil(rules.rejection(reds: candidate.reds, blues: candidate.blues))
                }
            }
        }
    }

    func testImpossibleFusionStopsAndCancellationPropagates() {
        let impossible = request(
            type: .KL8,
            play: .XUAN_ONE,
            mode: .HEART_FUSION,
            otherBets: [[1], [2]]
        )
        XCTAssertThrowsError(try CandidatePoolEngine.generate(r: impossible, limit: 16, seed: 1))
        XCTAssertThrowsError(
            try CandidatePoolEngine.generate(r: request(), limit: 16, seed: 1) {
                throw OperationCancelled()
            }
        )
    }

    func testBaselineIsReproducibleAndImpossibleConstraintsHaveNoSubstitutedResult() throws {
        let input = request()
        let draw = LotteryRecord(
            issue: "2026002",
            drawDate: "2026-01-02",
            redBalls: Array(1...6),
            blueBalls: [1]
        )
        let rules = CandidateRules.from(r: input)
        let firstBaseline = try ArchiveEvaluationEngine.baseline(
            rules: rules,
            seed: 15,
            draw: draw,
            constrained: false
        )
        let secondBaseline = try ArchiveEvaluationEngine.baseline(
            rules: rules,
            seed: 15,
            draw: draw,
            constrained: false
        )
        XCTAssertEqual(firstBaseline, secondBaseline)

        let impossible = CandidateRules(
            type: rules.type,
            redCount: rules.redCount,
            blueCount: rules.blueCount,
            hardStrategy: rules.hardStrategy,
            fusion: true,
            otherPools: [[]],
            digit3PlayType: rules.digit3PlayType
        )
        let result = try ArchiveEvaluationEngine.baseline(
            rules: impossible,
            seed: 15,
            draw: draw,
            constrained: true
        )
        XCTAssertEqual(0, result.samples)
        XCTAssertNil(result.red)
        XCTAssertNil(result.blue)

        let complement = LotteryRecord(
            issue: "2026002",
            drawDate: "2026-01-02",
            redBalls: Array(7...33),
            blueBalls: Array(2...16)
        )
        let a = try ArchiveEvaluationEngine.baseline(rules: rules, seed: 15, draw: draw, constrained: false)
        let b = try ArchiveEvaluationEngine.baseline(rules: rules, seed: 15, draw: complement, constrained: false)
        XCTAssertEqual(6.0, (a.red ?? 0) + (b.red ?? 0), accuracy: 1e-9)
        XCTAssertEqual(1.0, (a.blue ?? 0) + (b.blue ?? 0), accuracy: 1e-9)
    }

    func testControlledWeightsRequirePeriodsAndPreserveFloorAndStepBound() {
        let names = WindowStrategy.allCases.map { $0.rawValue }
        let equal = AdaptivePolicyEngine.uniform(families: names)
        XCTAssertEqual(
            equal,
            AdaptivePolicyEngine.proposed(
                scores: [names[0]: Array(repeating: 2.0, count: 29)],
                families: names
            )
        )

        var scores: [String: [Double]] = [:]
        for name in names {
            scores[name] = Array(repeating: name == names[0] ? 2.0 : -1.0, count: 100)
        }
        let target = AdaptivePolicyEngine.proposed(scores: scores, families: names)
        let next = AdaptivePolicyEngine.bounded(previous: equal, target: target)
        XCTAssertEqual(1.0, next.values.reduce(0.0, +), accuracy: 1e-9)
        for (name, value) in next {
            XCTAssertGreaterThanOrEqual(value, 0.1)
            XCTAssertLessThanOrEqual(abs(value - (equal[name] ?? 0)), 0.05000001)
        }
        XCTAssertGreaterThan(next[names[0]] ?? 0, equal[names[0]] ?? 0)
    }

    /// 原用例还断言提示词阶梯文案（AiPromptBuilder），这里只保留候选池重叠档位多样性断言。
    func testFusionBucketDiversity() throws {
        let input = request(mode: .HEART_FUSION, betCount: 5, otherBets: [Array(1...6)])
        let pool = try CandidatePoolEngine.generate(r: input, limit: 16, seed: 42)
        let overlaps = Set(pool.candidates.map { $0.maxOtherOverlap })
        XCTAssertGreaterThanOrEqual(overlaps.count, 2, "重叠档位多样性需至少覆盖2个以上等级: \(overlaps)")
    }

    // MARK: - Helpers

    /// 等价于 Android `LotteryAnalysisEngine.calculateAllMissingStats`（由其它代理移植）：
    /// 每期取开奖前的遗漏快照，命中归零、未命中 +1。
    private func missingStats(_ ascRecords: [LotteryRecord], _ type: LotteryType) -> [String: MissingStat] {
        var redCounter: [Int: Int] = [:]
        for number in type.redRange { redCounter[number] = 0 }
        var blueCounter: [Int: Int] = [:]
        if type.maxBlueNumber >= 1 {
            for number in 1...type.maxBlueNumber { blueCounter[number] = 0 }
        }
        let blueKeys = blueCounter.keys.sorted()

        var result: [String: MissingStat] = [:]
        for record in ascRecords {
            var redMissing = OrderedMap<Int, Int>()
            for number in type.redRange { redMissing[number] = redCounter[number] ?? 0 }
            var blueMissing = OrderedMap<Int, Int>()
            for number in blueKeys { blueMissing[number] = blueCounter[number] ?? 0 }
            result[record.issue] = MissingStat(
                issue: record.issue,
                redMissing: redMissing,
                blueMissing: blueMissing
            )

            let drawnRed = Set(record.redBalls)
            for number in type.redRange {
                redCounter[number] = drawnRed.contains(number) ? 0 : (redCounter[number] ?? 0) + 1
            }
            let drawnBlue = Set(record.blueBalls)
            for number in blueKeys {
                blueCounter[number] = drawnBlue.contains(number) ? 0 : (blueCounter[number] ?? 0) + 1
            }
        }
        return result
    }

    private func makeAnalysis(type: LotteryType, reds: [Int], blues: [Int]) -> IssueAnalysis {
        IssueAnalysis(
            lotteryType: type,
            issue: "2026001",
            drawDate: "2026-01-01",
            redBalls: reds,
            blueBalls: blues,
            oddEvenRatio: "0:0",
            zoneRatio: "0:0:0",
            sumValue: reds.reduce(0, +),
            spanValue: (reds.max() ?? 0) - (reds.min() ?? 0),
            consecutivePairs: [],
            sameTailPairs: OrderedMap(),
            redMissingValues: [],
            blueMissingValues: [],
            maxRedMissing: 0,
            missingSum: 0,
            currentDrawnGroups: OrderedMap(),
            allMissingGroups: [],
            nextSimulatedGroups: [],
            hotNumbers: [],
            warmNumbers: [],
            coldNumbers: []
        )
    }

    private func makeStats(type: LotteryType) -> WindowFrequencyStats {
        var redFrequency = OrderedMap<Int, Int>()
        for number in type.redRange { redFrequency[number] = 0 }
        var blueFrequency = OrderedMap<Int, Int>()
        if type.maxBlueNumber >= 1 {
            for number in 1...type.maxBlueNumber { blueFrequency[number] = 0 }
        }
        return WindowFrequencyStats(
            type: type,
            requestedPeriods: 50,
            sampleCount: 1,
            firstIssue: "2026001",
            lastIssue: "2026001",
            excludedCount: 0,
            redFrequency: redFrequency,
            blueFrequency: blueFrequency,
            sumMean: 0,
            sumMedian: 0,
            sumStdDev: 0,
            sumHistogram: OrderedMap(),
            oddHistogram: OrderedMap(),
            consecutiveHistogram: OrderedMap()
        )
    }

    /// 等价于 Android 用例里的 `request(...)`：Android 通过 AiAnalysisFactsBuilder.prepare 得到分析结果，
    /// iOS 侧该构建器由其它代理移植，这里用同样形态的手工分析对象代替。
    private func request(
        type: LotteryType = .SSQ,
        play: Kl8PlayType = .XUAN_TEN,
        strategy: WindowStrategy? = nil,
        mode: AiAnalysisMode = .FULL_RECOMMEND,
        betCount: Int = 3,
        digit3PlayType: Digit3PlayType = .DIRECT,
        otherBets: [[Int]] = [],
        otherCompleteBets: [Pair<[Int], [Int]>] = [],
        topOtherBlues: [Pair<Int, Int>] = []
    ) -> AiRecommendationRequest {
        let reds = Array(1...type.redCount)
        let blues: [Int] = type.blueCount >= 1 ? Array(1...type.blueCount) : []
        let windowContext: AiWindowContext?
        if let strategy {
            windowContext = AiWindowContext(stats: makeStats(type: type), strategy: strategy)
        } else {
            windowContext = nil
        }
        return AiRecommendationRequest(
            config: AiConfig(),
            lotteryType: type,
            analysis: makeAnalysis(type: type, reds: reds, blues: blues),
            targetNextIssue: "2026002",
            mode: mode,
            userSelection: [1, 2],
            topOtherBalls: [],
            topOtherBlues: topOtherBlues,
            otherBets: otherBets,
            otherCompleteBets: otherCompleteBets,
            betCount: betCount,
            kl8PlayType: play,
            digit3PlayType: digit3PlayType,
            windowContext: windowContext
        )
    }
}
