import XCTest
@testable import LotteryCore

/// 对应 android/app/src/test/java/com/lottery/analyzer/data/ai/ 下的 AiBetGuardrailsTest 与 AiAnalysisFactsTest，
/// 并补齐提示词、候选选择解析与 AI 服务层（假 HttpClient）的回归断言。
final class AiTests: XCTestCase {

    // MARK: - 夹具

    private final class StubHttpClient: HttpClient {
        private let handler: (HttpRequest) throws -> HttpResponse
        private(set) var requests: [HttpRequest] = []

        init(handler: @escaping (HttpRequest) throws -> HttpResponse) {
            self.handler = handler
        }

        func send(_ request: HttpRequest) async throws -> HttpResponse {
            requests.append(request)
            return try handler(request)
        }
    }

    private func balls(_ count: Int) -> [Int] {
        count >= 1 ? Array(1...count) : []
    }

    private func request(
        type: LotteryType = .SSQ,
        strategy: WindowStrategy? = nil,
        count: Int = 5,
        mode: AiAnalysisMode = .FULL_RECOMMEND,
        others: [[Int]] = [],
        play: Kl8PlayType = .XUAN_TEN,
        config: AiConfig = AiConfig()
    ) throws -> AiRecommendationRequest {
        let draw = LotteryRecord(
            issue: "2026001",
            drawDate: "2026-01-01",
            redBalls: balls(type.redCount),
            blueBalls: balls(type.blueCount)
        )
        let facts = try AiAnalysisFactsBuilder.prepare(
            type: type,
            records: [draw],
            targetIssue: "2026002",
            options: AiWindowOptions(enabled: strategy != nil, strategy: strategy ?? .BALANCED)
        )
        return AiRecommendationRequest(
            config: config,
            lotteryType: type,
            analysis: facts.analysis,
            targetNextIssue: "2026002",
            mode: mode,
            userSelection: [],
            otherBets: others,
            betCount: count,
            kl8PlayType: play,
            windowContext: facts.windowContext
        )
    }

    private func candidate(_ id: String, _ strategy: String, reds: [Int], blues: [Int], zones: [Int]) -> LocalCandidate {
        LocalCandidate(
            id: id,
            strategy: strategy,
            reds: reds,
            blues: blues,
            sum: reds.reduce(0, +),
            odd: reds.filter { $0 % 2 != 0 }.count,
            zones: zones,
            consecutive: 5,
            heartOverlap: 0,
            minOtherOverlap: 1,
            maxOtherOverlap: 2
        )
    }

    private func selectionRequest(count: Int = 2) throws -> AiRecommendationRequest {
        let draw = LotteryRecord(issue: "2026001", drawDate: "2026-01-01", redBalls: Array(1...6), blueBalls: [1])
        let facts = try AiAnalysisFactsBuilder.prepare(
            type: .SSQ,
            records: [draw],
            targetIssue: "2026002",
            options: AiWindowOptions(enabled: false)
        )
        let candidates = [
            candidate("C1", "BALANCED", reds: Array(1...6), blues: [1], zones: [2, 2, 2]),
            candidate("C2", "HOT", reds: Array(7...12), blues: [2], zones: [0, 4, 2])
        ]
        return AiRecommendationRequest(
            config: AiConfig(apiKey: "test-key"),
            lotteryType: .SSQ,
            analysis: facts.analysis,
            targetNextIssue: "2026002",
            mode: .FULL_RECOMMEND,
            userSelection: [],
            betCount: count,
            selectionContext: CandidateSelectionContext(seed: 7, candidates: candidates, baselineOrder: ["C1", "C2"])
        )
    }

    // MARK: - AiBetGuardrailsTest

    func testInvalidTokensAreRejectedRatherThanRemovedOrDeduplicated() throws {
        let text = """
        【推荐第1注】红球: 01 02 03 04 05 06 99 + 蓝球: 01
        【推荐第2注】红球: 01 02 03 04 05 06 06 + 蓝球: 01
        【推荐第3注】红球: 01 02 03 04 05 06 + 蓝球: 01 01
        【推荐第4注】红球: 01 02 03 04 05 06 -1 + 蓝球: 01
        【推荐第5注】红球: 01 02 03 04 05 06.5 + 蓝球: 01
        【推荐第6注】红球: 01 02 03 04 05 06 + 蓝球: 01
        """
        let result = try AiBetGuardrails.parse(text, try request())
        XCTAssertEqual(6, result.parsedCount)
        XCTAssertEqual(1, result.bets.count)
        XCTAssertEqual(1, result.rejectionReasons["号码越界"])
        XCTAssertEqual(2, result.rejectionReasons["注内号码重复"])
        XCTAssertEqual(2, result.rejectionReasons["包含非整数或多余文本"])
    }

    func testDeduplicatesGroupsAndCapsRequestedCountWithVisibleReasons() throws {
        let text = """
        【推荐第1注】红球: 01 02 03 04 05 06 + 蓝球: 01
        【推荐第2注】红球: 06 05 04 03 02 01 + 蓝球: 01
        【推荐第3注】红球: 02 03 04 05 06 07 + 蓝球: 02
        """
        let result = try AiBetGuardrails.parse(text, try request(count: 1))
        XCTAssertEqual(3, result.parsedCount)
        XCTAssertEqual(1, result.bets.count)
        XCTAssertEqual(1, result.rejectionReasons["推荐组重复"])
        XCTAssertEqual(1, result.rejectionReasons["超过请求注数"])
        XCTAssertEqual(2, result.rejectionReasons.count)
    }

    func testPlainFallbackDoesNotRescueMalformedTaggedOutputOrMineProse() throws {
        let input = try request()
        let malformed = "【推荐第1注】红球: 01 02 03 04 05 06 99 + 蓝球: 01\n01 02 03 04 05 06 + 01"
        XCTAssertTrue(try AiBetGuardrails.parse(malformed, input).bets.isEmpty)
        XCTAssertTrue(try AiBetGuardrails.parse("和值建议 01 02 03 04 05 06 + 01", input).bets.isEmpty)
        XCTAssertTrue(try AiBetGuardrails.parse("01,02,03,04,05,06 + 01", input).bets.isEmpty)
        XCTAssertTrue(try AiBetGuardrails.parse("01 02 03 04 05 06 + 01 + 02", input).bets.isEmpty)
    }

    func testSegmentAndConsecutiveConstraintsAreHardButHotColdArePreferences() throws {
        let unbalanced = "【推荐第1注】红球: 01 03 05 07 09 11 + 蓝球: 01"
        XCTAssertEqual(1, try AiBetGuardrails.parse(unbalanced, try request(strategy: .HOT)).bets.count)
        XCTAssertEqual(1, try AiBetGuardrails.parse(unbalanced, try request(strategy: .COLD)).bets.count)
        XCTAssertTrue(try AiBetGuardrails.parse(unbalanced, try request(strategy: .SEGMENT)).bets.isEmpty)
        XCTAssertTrue(try AiBetGuardrails.parse(unbalanced, try request(strategy: .CONSECUTIVE)).bets.isEmpty)
        let balanced = "【推荐第1注】红球: 01 02 12 13 23 24 + 蓝球: 01"
        XCTAssertEqual(1, try AiBetGuardrails.parse(balanced, try request(strategy: .SEGMENT)).bets.count)
        XCTAssertEqual(1, try AiBetGuardrails.parse(balanced, try request(strategy: .CONSECUTIVE)).bets.count)
        let dlt = "【推荐第1注】红球: 01 02 13 14 25 + 蓝球: 01 02"
        XCTAssertEqual(
            1,
            try AiBetGuardrails.parse(dlt, try request(type: .DLT, strategy: .SEGMENT)).bets.count
        )
    }

    func testHeartFusionOverlapStillAppliesAlongsideWindowStrategy() throws {
        let input = try request(
            strategy: .CONSECUTIVE,
            mode: .HEART_FUSION,
            others: [Array(1...6)]
        )
        let text = """
        【推荐第1注】红球: 01 02 03 04 05 06 + 蓝球: 01
        【推荐第2注】红球: 01 02 12 13 23 24 + 蓝球: 01
        """
        let result = try AiBetGuardrails.parse(text, input)
        XCTAssertEqual(1, result.bets.count)
        XCTAssertEqual(1, result.rejectionReasons["不满足他人号码重叠约束"])
    }

    func testKl8RequiresSelectedPlayAndRejectsDuplicateAndBlueBalls() throws {
        let input = try request(type: .KL8, play: .XUAN_TWO)
        let text = """
        【推荐第1注】红球: 01 80
        【推荐第2注】红球: 01 01 80
        【推荐第3注】红球: 01 80 + 蓝球: 01
        【推荐第4注】红球: 01 02 03
        """
        let result = try AiBetGuardrails.parse(text, input)
        XCTAssertEqual([Pair([1, 80], [])], result.bets)
        XCTAssertEqual(3, result.rejectionReasons.values.reduce(0, +))
    }

    func testAllInvalidOutputRetainsDiagnosticsAndCancellationPropagates() throws {
        let input = try request()
        let result = try AiBetGuardrails.parse("【推荐第1注】红球: 99 + 蓝球: 01", input)
        XCTAssertTrue(result.bets.isEmpty)
        XCTAssertEqual(1, result.parsedCount)
        let cancelling: CancellationCheck = { throw OperationCancelled() }
        XCTAssertThrowsError(
            try AiBetGuardrails.parse("anything", input, checkCancelled: cancelling)
        ) { error in
            XCTAssertTrue(error is OperationCancelled)
        }
    }

    // MARK: - AiAnalysisFactsTest

    private let records = [
        LotteryRecord(issue: "2026001", drawDate: "2026-01-01", redBalls: Array(1...6), blueBalls: [1]),
        LotteryRecord(issue: "2026002", drawDate: "2026-01-03", redBalls: Array(7...12), blueBalls: [2]),
        LotteryRecord(issue: "2026003", drawDate: "2026-01-05", redBalls: Array(20...25), blueBalls: [3])
    ]

    func testHistoricalCutoffExcludesAllFutureDrawsAndMatchesOmissionSnapshot() throws {
        let facts = try AiAnalysisFactsBuilder.prepare(
            type: .SSQ,
            records: Array(records.reversed()),
            targetIssue: "2026003",
            options: AiWindowOptions(periods: 50),
            cutoffIssue: "2026002"
        )
        let stats = try XCTUnwrap(facts.windowContext?.stats)
        XCTAssertEqual("2026002", stats.lastIssue)
        XCTAssertEqual(2, stats.sampleCount)
        XCTAssertEqual(0, stats.redFrequency[20])
        XCTAssertEqual(0, stats.blueFrequency[3])
        let expected = LotteryAnalysisEngine.analyze(
            record: records[1],
            missingStat: LotteryAnalysisEngine.calculateAllMissingStats(
                ascRecords: Array(records.prefix(2)),
                type: .SSQ
            )["2026002"],
            type: .SSQ
        )
        XCTAssertEqual(expected, facts.analysis)
    }

    func testTargetCannotBeAtOrBeforeStatisticalCutoff() throws {
        for target in ["2026001", "2026003"] {
            XCTAssertThrowsError(
                try AiAnalysisFactsBuilder.prepare(
                    type: .SSQ,
                    records: records,
                    targetIssue: target,
                    options: AiWindowOptions()
                )
            )
        }
    }

    func testLatestAnalysisAndWindowAlwaysShareSameCutoff() throws {
        let facts = try AiAnalysisFactsBuilder.prepare(
            type: .SSQ,
            records: records,
            targetIssue: "2026004",
            options: AiWindowOptions(periods: 1)
        )
        let stats = try XCTUnwrap(facts.windowContext?.stats)
        XCTAssertEqual(facts.analysis.issue, stats.lastIssue)
        XCTAssertEqual(1, stats.sampleCount)
        XCTAssertEqual(6, stats.redFrequency.values.reduce(0, +))
    }

    func testDisabledWindowAndKl8NeverInvokeUnsupportedWindowEngine() throws {
        XCTAssertNil(
            try AiAnalysisFactsBuilder.prepare(
                type: .SSQ,
                records: records,
                targetIssue: "2026004",
                options: AiWindowOptions(enabled: false)
            ).windowContext
        )
        let draw = LotteryRecord(issue: "2026001", drawDate: "2026-01-01", redBalls: Array(1...20))
        XCTAssertNil(
            try AiAnalysisFactsBuilder.prepare(
                type: .KL8,
                records: [draw],
                targetIssue: "2026002",
                options: AiWindowOptions()
            ).windowContext
        )
    }

    func testCompactPromptIncludesZeroCountsSourcesAndExactHardConstraint() throws {
        let facts = try AiAnalysisFactsBuilder.prepare(
            type: .SSQ,
            records: records,
            targetIssue: "2026004",
            options: AiWindowOptions(strategy: .SEGMENT)
        )
        let prompt = AiWindowPrompt.build(try XCTUnwrap(facts.windowContext))
        XCTAssertTrue(prompt.contains("非他人购买频次，非当前遗漏"))
        XCTAssertTrue(prompt.contains("33:0"))
        XCTAssertTrue(prompt.contains("1~11、12~22、23~33"))
        XCTAssertTrue(prompt.contains("有效=3期"))
        XCTAssertLessThan(prompt.utf16.count, 2000)
    }

    // MARK: - 提示词

    func testFullModePromptKeepsReasoningInstructionAndSystemTail() throws {
        let prompt = AiPromptBuilder.build(try request(count: 3, others: [Array(1...6)]))
        XCTAssertTrue(prompt.system.hasPrefix("你是帮助整理彩票开奖统计和选号偏好的分析助手。"))
        XCTAssertTrue(prompt.system.contains("8. 请勿进行冗长的逐一验算思考"))
        XCTAssertTrue(prompt.user.contains("【彩种】: 双色球 (6红球 + 1蓝球)"))
        XCTAssertTrue(prompt.user.contains("【分析基准期】: 第 2026001 期 (开奖日: 2026-01-01)"))
        XCTAssertTrue(prompt.user.contains("【工具箱他人收集号码池 (共1注，1行1注)】:"))
        XCTAssertTrue(prompt.user.contains("【本次任务模式】: 全盘遗漏综合推演"))
        XCTAssertTrue(prompt.user.contains("请在 200 字内简述推演思路"))
    }

    func testSelectionPromptListsLocalCandidatesAndForbidsRewritingNumbers() throws {
        let prompt = AiPromptBuilder.build(try selectionRequest(count: 2))
        XCTAssertEqual(
            "你是候选编号选择器。只能从给定候选中选择编号，不得生成新号码或修改候选。禁止长篇推理过程、禁止穷举多组组合，遵守用户硬约束并只能引用提供的统计，直接单轮扫描指标并只输出纯JSON，不使用Markdown，不声称提高中奖概率。",
            prompt.system
        )
        XCTAssertTrue(prompt.user.contains("【本地候选：只能选编号，不能改写号码】"))
        XCTAssertTrue(prompt.user.contains("[C1] 1 2 3 4 5 6 + 1"))
        XCTAssertTrue(prompt.user.contains("[C1] BALANCED 和21 奇3:3 区2:2:2 连5 心水重0 他人重1~2"))
        XCTAssertTrue(prompt.user.contains("请选择2个不同编号，仅返回JSON"))
        XCTAssertFalse(prompt.user.contains("请在 200 字内简述推演思路"))
    }

    // MARK: - 候选选择解析

    func testCandidateSelectionAcceptsFencedJsonAndRejectsUnknownIds() throws {
        let content = "```json\n{\"candidate_ids\":[\"C1\",\"C2\",\"C9\"],\"explanation\":\"依据\",\"strategy_summary\":\"偏好\"}\n```"
        let result = try AiCandidateSelectionParser.parse(content, try selectionRequest(count: 2))
        XCTAssertEqual(2, result.validation.bets.count)
        XCTAssertEqual(3, result.validation.parsedCount)
        XCTAssertEqual(1, result.validation.rejectionReasons["候选编号不存在"])
        XCTAssertEqual("依据", result.explanation)
        XCTAssertEqual("偏好", result.summary)
    }

    func testCandidateSelectionRejectsMalformedJson() throws {
        let result = try AiCandidateSelectionParser.parse("这不是JSON", try selectionRequest())
        XCTAssertTrue(result.validation.bets.isEmpty)
        XCTAssertEqual(1, result.validation.rejectionReasons["未返回有效的候选编号JSON"])
        XCTAssertEqual("响应格式不符合候选选择要求", result.explanation)
        XCTAssertEqual("候选选择未通过", result.summary)
    }

    // MARK: - AiLotteryService

    private func completionBody(_ content: String, finishReason: String = "stop") -> String {
        JSONWriter.string(from: .object(JSONObject([
            ("choices", .array([
                .object(JSONObject([
                    ("message", .object(JSONObject([("content", .string(content))]))),
                    ("finish_reason", .string(finishReason))
                ]))
            ]))
        ])))
    }

    func testNormalizeEndpointUrlKeepsCompatiblePaths() {
        let service = AiLotteryService(http: StubHttpClient { _ in HttpResponse(statusCode: 200, body: "{}") })
        XCTAssertEqual(
            "https://api.deepseek.com/v1/chat/completions",
            service.normalizeEndpointUrl("https://api.deepseek.com/v1")
        )
        XCTAssertEqual(
            "https://api.deepseek.com/v1/chat/completions",
            service.normalizeEndpointUrl("https://api.deepseek.com/v1/")
        )
        XCTAssertEqual(
            "https://example.com/v1/chat/completions",
            service.normalizeEndpointUrl("https://example.com/v1/chat/completions")
        )
        XCTAssertEqual(
            "https://example.com/v1/chat/completions",
            service.normalizeEndpointUrl("https://example.com")
        )
    }

    func testRecommendationIsValidatedAndRecordedWithFinishReason() async throws {
        let raw = "【推荐第1注】红球: 01 02 03 04 05 06 + 蓝球: 01\n【策略总结】: 心水为胆"
        let client = StubHttpClient { _ in HttpResponse(statusCode: 200, body: self.completionBody(raw)) }
        let service = AiLotteryService(http: client, now: { 1234 })
        let input = try request(
            strategy: .BALANCED,
            count: 3,
            config: AiConfig(apiKey: "test-key", baseUrl: "https://example.com/v1")
        )
        let result = try await service.generateRecommendation(request: input)
        XCTAssertEqual([Pair([1, 2, 3, 4, 5, 6], [1])], result.recommendedBets)
        XCTAssertEqual(1, result.parsedCount)
        XCTAssertEqual("心水为胆", result.strategySummary)
        XCTAssertEqual("stop", result.finishReason)
        XCTAssertEqual(1234, result.responseReceivedAtEpoch)
        XCTAssertEqual("2026001", result.baseIssue)
        let sent = try XCTUnwrap(client.requests.first)
        XCTAssertEqual("POST", sent.method)
        XCTAssertEqual("https://example.com/v1/chat/completions", sent.url)
        XCTAssertEqual("Bearer test-key", sent.header("Authorization"))
        XCTAssertTrue(sent.body?.contains("\"max_tokens\":8192") == true)
    }

    func testHttpFailureKeepsStatusCodeForArchiveAttribution() async throws {
        let client = StubHttpClient { _ in
            HttpResponse(statusCode: 401, body: "{\"error\":{\"message\":\"invalid api key\"}}")
        }
        let service = AiLotteryService(http: client, now: { 1 })
        let input = try request(count: 3, config: AiConfig(apiKey: "test-key", baseUrl: "https://example.com/v1"))
        do {
            _ = try await service.generateRecommendation(request: input)
            XCTFail("非 2xx 必须失败")
        } catch let failure as AiHttpFailure {
            XCTAssertEqual(401, failure.statusCode)
            XCTAssertEqual("HTTP 401: invalid api key", failure.message)
        } catch {
            XCTFail("预期 AiHttpFailure，实际：\(error)")
        }
    }

    func testTransportTimeoutMapsToFriendlyMessageAndKeepsUnderlyingError() async throws {
        let client = StubHttpClient { _ in throw HttpTransportError(kind: .timeout, detail: "timeout") }
        let service = AiLotteryService(http: client, now: { 1 })
        let input = try request(count: 3, config: AiConfig(apiKey: "test-key", baseUrl: "https://example.com/v1"))
        do {
            _ = try await service.generateRecommendation(request: input)
            XCTFail("传输失败必须失败")
        } catch let failure as AiServiceFailure {
            XCTAssertTrue(failure.message.contains("推演超时"))
            XCTAssertTrue(failure.underlying is HttpTransportError)
        } catch {
            XCTFail("预期 AiServiceFailure，实际：\(error)")
        }
    }

    func testTestConnectionReturnsReplyAndRejectsBlankKey() async throws {
        let client = StubHttpClient { _ in
            HttpResponse(statusCode: 200, body: self.completionBody("OK"))
        }
        let service = AiLotteryService(http: client, now: { 1 })
        let reply = try await service.testConnection(
            AiConfig(apiKey: "test-key", baseUrl: "https://example.com/v1")
        )
        XCTAssertEqual("OK", reply)
        do {
            _ = try await service.testConnection(AiConfig(apiKey: "", baseUrl: "https://example.com/v1"))
            XCTFail("空 API Key 必须失败")
        } catch let failure as RuleViolation {
            XCTAssertEqual("API Key 不能为空，请先填写", failure.message)
        } catch {
            XCTFail("预期 RuleViolation，实际：\(error)")
        }
    }
}
