import Foundation

/// 全量同步未完成：已入库条数与跳过条数必须可见，绝不能伪装成同步成功。
public struct SyncFailure: Error, LocalizedError {
    public let message: String
    public let underlying: Error?

    public init(message: String, underlying: Error? = nil) {
        self.message = message
        self.underlying = underlying
    }

    public var errorDescription: String? { message }
}

/// 官方开奖数据同步。只依赖 `HttpClient` 协议与写入闭包，不直接接触数据库与 URLSession。
public final class LotterySyncService {
    public typealias RecordWriter = (LotteryType, [LotteryRecord]) throws -> Int

    private let writeRecords: RecordWriter
    private let http: HttpClient

    public init(writeRecords: @escaping RecordWriter, http: HttpClient) {
        self.writeRecords = writeRecords
        self.http = http
    }

    public func syncLatest(type: LotteryType) async throws -> SyncReport {
        try Task.checkCancellation()
        let page = try await fetchPage(type: type, page: 1, size: 30)
        try Task.checkCancellation()
        let count = try writeRecords(type, page.records)
        logInvalid(type, 1, page)
        return SyncReport(updatedCount: count, invalidCount: page.invalidCount)
    }

    public func syncAllHistory(
        type: LotteryType,
        onProgress: ((Int, Int) -> Void)? = nil
    ) async throws -> SyncReport {
        var count = 0
        var invalid = 0
        let pageSize = type == .SSQ ? 30 : 100
        var seen = Set<String>()
        do {
            for number in 1...1000 {
                try Task.checkCancellation()
                let page = try await fetchPage(type: type, page: number, size: pageSize)
                try requireRule(
                    page.rawCount == 0 || seen.insert(page.signature).inserted,
                    "数据源返回重复页，已停止同步"
                )
                try requireRule(
                    page.rawCount > 0 || !page.hasMore(page: number, pageSize: pageSize),
                    "分页信息与空页不一致"
                )
                try Task.checkCancellation()
                count += try writeRecords(type, page.records)
                invalid += page.invalidCount
                logInvalid(type, number, page)
                onProgress?(number, count)
                if !page.hasMore(page: number, pageSize: pageSize) {
                    return SyncReport(updatedCount: count, invalidCount: invalid)
                }
            }
            throw RuleViolation("同步超过安全页数，未确认历史数据完整性")
        } catch let error as CancellationError {
            throw error
        } catch {
            throw SyncFailure(
                message: "全量同步未完成，已入库 \(count) 条，跳过 \(invalid) 条异常记录：\(error.localizedDescription)",
                underlying: error
            )
        }
    }

    private func fetchPage(type: LotteryType, page: Int, size: Int) async throws -> LotteryPage {
        let url: String
        if let gameNo = type.sportteryGameNo {
            url = "https://webapi.sporttery.cn/gateway/lottery/getHistoryPageListV1.qry"
                + "?gameNo=\(gameNo)&provinceId=0&pageSize=\(size)&isVerify=1&pageNo=\(page)"
        } else {
            url = "https://www.cwl.gov.cn/cwl_admin/front/cwlkj/search/kjxx/findDrawNotice"
                + "?name=\(type.code)&pageNo=\(page)&pageSize=\(size)&systemType=PC"
        }
        let request = HttpRequest.get(
            url,
            headers: [
                HttpHeader(name: "User-Agent", value: "Mozilla/5.0"),
                HttpHeader(
                    name: "Referer",
                    value: type.isSportteryApi ? "https://www.lottery.gov.cn/" : "https://www.cwl.gov.cn/"
                )
            ],
            timeout: 30
        )
        let response = try await http.send(request)
        try requireRule((200...299).contains(response.statusCode), "HTTP \(response.statusCode)")
        try requireRule(!response.body.isBlankText, "数据源返回空正文，无法确认同步完整性")
        return try LotteryPageParser.parse(type: type, text: response.body)
    }

    private func logInvalid(_ type: LotteryType, _ page: Int, _ result: LotteryPage) {
        if result.invalidCount > 0 {
            AppLogger.w(
                "LotterySyncService",
                "\(type.title) 第 \(page) 页跳过 \(result.invalidCount)/\(result.rawCount) 条异常记录"
            )
        }
    }
}
