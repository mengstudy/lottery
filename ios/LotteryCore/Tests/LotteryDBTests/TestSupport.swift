import Foundation
import XCTest
@testable import LotteryDB
import LotteryCore

/// 数据层测试共用夹具：内存库、归档请求与 AI 返回结果。
enum TestSupport {

    /// 只建归档相关表（不含 user_predictions）。
    static func archiveOnlyDatabase() throws -> SQLiteConnection {
        let connection = try SQLiteConnection(path: ":memory:")
        try connection.execute("PRAGMA foreign_keys=ON")
        for statement in MemoryArchiveSchema.statements { try connection.execute(statement) }
        return connection
    }

    /// 归档表 + 预测表（备份、复盘、联动删除测试需要）。
    static func database() throws -> SQLiteConnection {
        let connection = try archiveOnlyDatabase()
        try connection.execute("""
        CREATE TABLE IF NOT EXISTS user_predictions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            lottery_type TEXT NOT NULL,
            target_issue TEXT NOT NULL,
            red_balls TEXT NOT NULL,
            blue_balls TEXT NOT NULL,
            strategy TEXT NOT NULL,
            created_at TEXT NOT NULL,
            note TEXT DEFAULT '',
            prediction_kind TEXT DEFAULT 'LEGACY_UNCONFIRMED',
            kl8_play_type TEXT,
            blue_source TEXT DEFAULT 'NONE',
            created_at_epoch INTEGER DEFAULT 0,
            quarantined INTEGER DEFAULT 0,
            archive_entry_id TEXT
        )
        """)
        return connection
    }

    static func draw(issue: String = "2026002", reds: [Int] = Array(1...6)) -> LotteryRecord {
        LotteryRecord(issue: issue, drawDate: "2026-01-02", redBalls: reds, blueBalls: [1])
    }

    static func request() throws -> AiRecommendationRequest {
        let base = draw(issue: "2026001")
        let stats = try WindowStrategyEngine.analyze(type: .SSQ, records: [base], periods: 50)
        let analysis = LotteryAnalysisEngine.analyze(record: base, missingStat: nil, type: .SSQ)
        return AiRecommendationRequest(
            config: AiConfig(apiKey: "SECRET_DO_NOT_PERSIST", baseUrl: "https://example.com/v1"),
            lotteryType: .SSQ,
            analysis: analysis,
            targetNextIssue: "2026002",
            mode: .FULL_RECOMMEND,
            userSelection: [],
            betCount: 2,
            windowContext: AiWindowContext(stats: stats, strategy: .BALANCED)
        )
    }

    static func collection() -> CollectionSnapshot {
        CollectionSnapshot(
            lotteryType: .SSQ,
            targetIssue: "2026002",
            rawText: "01 02 03 04 05 06 + 01",
            groups: [Pair(Array(1...6), [1])]
        )
    }

    static func runStart(id: String = "run", session: String = "session", collection: CollectionSnapshot? = nil) throws -> ArchiveRunStart {
        let r = try request()
        return ArchiveRunStart(
            id: id,
            sessionId: session,
            lotteryType: r.lotteryType,
            targetIssue: r.targetNextIssue,
            createdAt: 100,
            provider: "provider",
            endpointHost: "example.com",
            model: r.config.modelName,
            temperature: r.config.temperature,
            facts: SafeAiArchiveFacts.from(r),
            prompt: AiPromptContent(system: "system", user: "user"),
            collection: collection ?? TestSupport.collection()
        )
    }

    /// 1 注采纳 + 1 注越界拒收；采纳数小于请求数，因此归档状态应为 PARTIAL。
    static func aiResult() -> AiRecommendationResult {
        let raw = "【推荐第1注】红球: 01 02 03 04 05 06 + 蓝球: 01\n【推荐第2注】红球: 01 02 03 04 05 99 + 蓝球: 01"
        let audit = [
            ArchivedCandidate(ordinal: 1, rawLine: "line1", reds: Array(1...6), blues: [1], acceptedIndex: 0),
            ArchivedCandidate(ordinal: 2, rawLine: "line2", reds: [1, 2, 3, 4, 5, 99], blues: [1], rejection: "号码越界")
        ]
        return AiRecommendationResult(
            mode: .FULL_RECOMMEND,
            targetIssue: "2026002",
            rawResponse: raw,
            analysisText: raw,
            recommendedBets: [Pair(Array(1...6), [1])],
            strategySummary: "test",
            lotteryType: .SSQ,
            requestedCount: 2,
            parsedCount: 2,
            rejectionReasons: OrderedMap([("号码越界", 1)]),
            candidateAudit: audit
        )
    }

    static func drawsLookup(_ draws: [String: LotteryRecord]) -> (LotteryType, [String]) -> [String: LotteryRecord] {
        { _, issues in
            var result: [String: LotteryRecord] = [:]
            for issue in issues {
                if let draw = draws[issue] { result[issue] = draw }
            }
            return result
        }
    }
}
