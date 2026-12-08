import XCTest
@testable import LotteryDB
import LotteryCore

/// 归档状态机回归：先落归档再发请求；任何失败都要留下可归因的终态，且绝不自动重发。
final class ArchivedAiRecommendationClientTests: XCTestCase {

    private final class StubClient: AiRecommendationClient {
        private let handler: (AiRecommendationRequest) async throws -> AiRecommendationResult
        private(set) var calls = 0
        private(set) var lastRequest: AiRecommendationRequest?

        init(handler: @escaping (AiRecommendationRequest) async throws -> AiRecommendationResult) {
            self.handler = handler
        }

        func generateRecommendation(request: AiRecommendationRequest) async throws -> AiRecommendationResult {
            calls += 1
            lastRequest = request
            return try await handler(request)
        }
    }

    private func request(baseUrl: String? = nil) throws -> AiRecommendationRequest {
        let base = try TestSupport.request()
        guard let baseUrl else { return base }
        return AiRecommendationRequest(
            config: AiConfig(
                provider: base.config.provider,
                baseUrl: baseUrl,
                apiKey: base.config.apiKey,
                modelName: base.config.modelName,
                temperature: base.config.temperature
            ),
            lotteryType: base.lotteryType,
            analysis: base.analysis,
            targetNextIssue: base.targetNextIssue,
            mode: base.mode,
            userSelection: base.userSelection,
            betCount: base.betCount,
            windowContext: base.windowContext
        )
    }

    private func runRow(_ sql: SQLiteConnection) throws -> SQLiteRow? {
        try sql.query("SELECT status,failure_category FROM ai_request_archive").first
    }

    func testSuccessfulRunArchivesPromptAndCompletesWithIds() async throws {
        let sql = try TestSupport.archiveOnlyDatabase()
        let store = SqlMemoryArchiveStore(sql)
        let delegate = StubClient { _ in TestSupport.aiResult() }
        let client = ArchivedAiRecommendationClient(
            delegate: delegate,
            archive: store,
            sessionId: "session",
            now: { 100 }
        )
        let result = try await client.generate(request: try request(), collection: TestSupport.collection())
        XCTAssertNotNil(result.archiveRunId)
        XCTAssertEqual(1, result.archiveEntryIds.count)
        XCTAssertEqual(1, delegate.calls)
        // 归档与发送必须使用同一份提示词。
        XCTAssertNotNil(delegate.lastRequest?.preparedPrompt)
        let row = try runRow(sql)
        XCTAssertEqual("PARTIAL", row?["status"])
        XCTAssertNil(row?["failure_category"])

        var contents: [String] = []
        for table in ["ai_request_archive", "ai_archive_payload", "collected_batches"] {
            for item in try sql.query("SELECT * FROM \(table)") {
                contents.append(contentsOf: item.values.compactMap { $0 })
            }
        }
        let joined = contents.joined()
        XCTAssertFalse(joined.contains("SECRET_DO_NOT_PERSIST"))
        XCTAssertFalse(joined.contains("Authorization"))
    }

    func testDelegateHttpFailureIsAttributedAndRethrownAsIs() async throws {
        let sql = try TestSupport.archiveOnlyDatabase()
        let store = SqlMemoryArchiveStore(sql)
        let delegate = StubClient { _ in throw AiHttpFailure(statusCode: 500, "boom") }
        let client = ArchivedAiRecommendationClient(
            delegate: delegate,
            archive: store,
            sessionId: "session",
            now: { 100 }
        )
        do {
            _ = try await client.generate(request: try request(), collection: nil)
            XCTFail("远端失败必须上抛")
        } catch let failure as AiHttpFailure {
            XCTAssertEqual(500, failure.statusCode)
        } catch {
            XCTFail("预期 AiHttpFailure 原样上抛，实际：\(error)")
        }
        let row = try runRow(sql)
        XCTAssertEqual("FAILED", row?["status"])
        XCTAssertEqual("HTTP_500", row?["failure_category"])
    }

    func testTransportFailureIsAttributedThroughUnderlyingChain() async throws {
        let sql = try TestSupport.archiveOnlyDatabase()
        let store = SqlMemoryArchiveStore(sql)
        let delegate = StubClient { _ in
            throw AiServiceFailure("推演超时", underlying: HttpTransportError(kind: .timeout))
        }
        let client = ArchivedAiRecommendationClient(
            delegate: delegate,
            archive: store,
            sessionId: "session",
            now: { 100 }
        )
        do {
            _ = try await client.generate(request: try request(), collection: nil)
            XCTFail("传输失败必须上抛")
        } catch let failure as AiServiceFailure {
            XCTAssertTrue(failure.message.contains("推演超时"))
        } catch {
            XCTFail("预期 AiServiceFailure 原样上抛，实际：\(error)")
        }
        let row = try runRow(sql)
        XCTAssertEqual("FAILED", row?["status"])
        XCTAssertEqual("NETWORK_TIMEOUT", row?["failure_category"])
    }

    func testCancellationFromDelegateMarksRemoteUnknown() async throws {
        let sql = try TestSupport.archiveOnlyDatabase()
        let store = SqlMemoryArchiveStore(sql)
        let delegate = StubClient { _ in throw CancellationError() }
        let client = ArchivedAiRecommendationClient(
            delegate: delegate,
            archive: store,
            sessionId: "session",
            now: { 100 }
        )
        do {
            _ = try await client.generate(request: try request(), collection: nil)
            XCTFail("取消必须上抛")
        } catch is CancellationError {
            // 预期
        } catch {
            XCTFail("预期 CancellationError，实际：\(error)")
        }
        let row = try runRow(sql)
        XCTAssertEqual("CANCELLED", row?["status"])
        XCTAssertEqual("LOCAL_CANCEL_REMOTE_UNKNOWN", row?["failure_category"])
    }

    func testArchiveFinalizeFailureDoesNotResendAndReportsArchiveMessage() async throws {
        let sql = try TestSupport.archiveOnlyDatabase()
        let store = SqlMemoryArchiveStore(sql)
        let mismatched = AiRecommendationResult(
            mode: .FULL_RECOMMEND,
            targetIssue: "2026003",
            rawResponse: "raw",
            analysisText: "raw",
            recommendedBets: [],
            strategySummary: "s",
            lotteryType: .SSQ,
            requestedCount: 2,
            parsedCount: 0
        )
        let delegate = StubClient { _ in mismatched }
        let client = ArchivedAiRecommendationClient(
            delegate: delegate,
            archive: store,
            sessionId: "session",
            now: { 100 }
        )
        do {
            _ = try await client.generate(request: try request(), collection: nil)
            XCTFail("归档收尾失败必须上抛")
        } catch let failure as AiServiceFailure {
            XCTAssertTrue(failure.message.contains("不会自动重发"))
        } catch {
            XCTFail("预期 AiServiceFailure，实际：\(error)")
        }
        XCTAssertEqual(1, delegate.calls)
        let row = try runRow(sql)
        XCTAssertEqual("FAILED", row?["status"])
        XCTAssertEqual("ARCHIVE_FINALIZE_FAILED_RESPONSE_RECEIVED", row?["failure_category"])
    }

    func testInvalidEndpointIsRejectedBeforeAnyArchiveRow() async throws {
        let sql = try TestSupport.archiveOnlyDatabase()
        let store = SqlMemoryArchiveStore(sql)
        let delegate = StubClient { _ in TestSupport.aiResult() }
        let client = ArchivedAiRecommendationClient(
            delegate: delegate,
            archive: store,
            sessionId: "session",
            now: { 100 }
        )
        do {
            _ = try await client.generate(
                request: try request(baseUrl: "https://user:pw@example.com/v1"),
                collection: nil
            )
            XCTFail("非法接口地址必须失败")
        } catch let failure as RuleViolation {
            XCTAssertTrue(failure.message.contains("AI接口地址无效"))
        } catch {
            XCTFail("预期 RuleViolation，实际：\(error)")
        }
        XCTAssertEqual(0, delegate.calls)
        XCTAssertEqual("0", try sql.query("SELECT COUNT(*) AS n FROM ai_request_archive").first?["n"])
    }
}
