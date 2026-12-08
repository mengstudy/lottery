import XCTest
@testable import LotteryCore

/// 对应 android/app/src/test/java/com/lottery/analyzer/data/sync/LotterySyncServiceTest.kt。
/// HTTP 传输通过 `HttpClient` 协议注入，因此不需要真实网络与 OkHttp 拦截器。
final class SyncTests: XCTestCase {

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

    private func row(_ issue: Int, valid: Bool = true) -> JSONValue {
        .object(JSONObject([
            ("code", .string(String(issue))),
            ("date", .string("2026-11-01")),
            ("red", .string(valid ? "01,02,03,04,05,06" : "01,02")),
            ("blue", .string("01"))
        ]))
    }

    private func body(_ rows: [JSONValue], pageCount: Int? = nil) -> String {
        var object = JSONObject([("result", .array(rows))])
        if let pageCount { object["pageCount"] = .integer(Int64(pageCount)) }
        return JSONWriter.string(from: .object(object))
    }

    func testInvalidRowDoesNotTerminateFullPage() async throws {
        var written = 0
        let client = StubHttpClient { request in
            let isFirst = request.url.contains("pageNo=1")
            let rows = isFirst
                ? (1...29).map { self.row($0) } + [self.row(30, valid: false)]
                : [self.row(31)]
            return HttpResponse(statusCode: 200, body: self.body(rows))
        }
        let service = LotterySyncService(
            writeRecords: { _, records in
                written += records.count
                return records.count
            },
            http: client
        )
        let report = try await service.syncAllHistory(type: .SSQ)
        XCTAssertEqual(2, client.requests.count)
        XCTAssertEqual(30, written)
        XCTAssertEqual(1, report.invalidCount)
    }

    func testMissingArrayIsFailureRatherThanSuccessfulEndOfHistory() async {
        let client = StubHttpClient { _ in
            HttpResponse(statusCode: 200, body: "{\"message\":\"rate limited\"}")
        }
        let service = LotterySyncService(writeRecords: { _, records in records.count }, http: client)
        do {
            _ = try await service.syncAllHistory(type: .SSQ)
            XCTFail("缺少记录数组时必须失败，不能当作历史已同步完整")
        } catch let failure as SyncFailure {
            XCTAssertTrue(failure.message.contains("全量同步未完成"))
        } catch {
            XCTFail("预期 SyncFailure，实际：\(error)")
        }
    }

    func testMalformedIndividualRowIsCountedAndMetadataKeepsPagination() throws {
        let text = JSONWriter.string(from: .object(JSONObject([
            ("result", .array([
                row(1),
                .object(JSONObject([("code", .string("2"))]))
            ])),
            ("pageCount", .integer(2))
        ])))
        let page = try LotteryPageParser.parse(type: .SSQ, text: text)
        XCTAssertEqual(2, page.rawCount)
        XCTAssertEqual(1, page.invalidCount)
        XCTAssertTrue(page.hasMore(page: 1, pageSize: 30))
    }

    func testRepeatingPageFailsInsteadOfClaimingCompleteHistory() async {
        let text = body((1...30).map { row($0) })
        let client = StubHttpClient { _ in HttpResponse(statusCode: 200, body: text) }
        let service = LotterySyncService(writeRecords: { _, records in records.count }, http: client)
        do {
            _ = try await service.syncAllHistory(type: .SSQ)
            XCTFail("重复页必须失败，不能宣称历史已完整")
        } catch let failure as SyncFailure {
            XCTAssertTrue(failure.message.contains("全量同步未完成"))
        } catch {
            XCTFail("预期 SyncFailure，实际：\(error)")
        }
    }
}
