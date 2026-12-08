import XCTest
@testable import LotteryDB
import LotteryCore

final class MemoryArchiveStoreTests: XCTestCase {

    func testSnapshotsAreDeduplicatedAndSecretNeverEntersAnyArchivedField() throws {
        let sql = try TestSupport.archiveOnlyDatabase()
        let store = SqlMemoryArchiveStore(sql)
        let first = try store.saveCollection(TestSupport.collection(), at: 1)
        XCTAssertEqual(first, try store.saveCollection(TestSupport.collection(), at: 2))
        XCTAssertEqual(TestSupport.collection().groups, try store.collection(first)?.groups)
        XCTAssertEqual(1, try store.overview(.SSQ).recentBatches.first?.count)

        try store.begin(try TestSupport.runStart())
        XCTAssertEqual("1", try sql.query("SELECT COUNT(*) AS n FROM collected_batches").first?["n"])

        var contents: [String] = []
        for table in ["ai_request_archive", "ai_archive_payload", "collected_batches"] {
            for row in try sql.query("SELECT * FROM \(table)") {
                contents.append(contentsOf: row.values.compactMap { $0 })
            }
        }
        let joined = contents.joined()
        XCTAssertFalse(joined.contains("SECRET_DO_NOT_PERSIST"))
        XCTAssertFalse(joined.contains("apiKey"))
        XCTAssertFalse(joined.contains("Authorization"))
        XCTAssertEqual("PENDING", try sql.query("SELECT status FROM ai_request_archive").first?["status"])
    }

    func testRawRejectedAndAcceptedAreOneLinkedTrackAndCompletionIsIdempotent() throws {
        let sql = try TestSupport.archiveOnlyDatabase()
        let store = SqlMemoryArchiveStore(sql)
        try store.begin(try TestSupport.runStart())
        let first = try store.complete("run", TestSupport.aiResult(), at: 200)
        XCTAssertEqual(first, try store.complete("run", TestSupport.aiResult(), at: 300))
        XCTAssertEqual(1, first.count)
        XCTAssertEqual("2", try sql.query("SELECT COUNT(*) AS n FROM recommendation_entries").first?["n"])
        XCTAssertEqual("1", try sql.query("SELECT COUNT(*) AS n FROM accepted_ai_entries").first?["n"])
        XCTAssertEqual("PARTIAL", try sql.query("SELECT status FROM ai_request_archive").first?["status"])

        try store.finish("run", status: .FAILED, at: 400, category: "late")
        XCTAssertEqual("PARTIAL", try sql.query("SELECT status FROM ai_request_archive").first?["status"])
        XCTAssertEqual(2, try store.detail("run")?.entries.count)
    }

    func testUserEditsAreNewRowsAndNeverDowngradeOrOverwriteTheOriginal() throws {
        let sql = try TestSupport.archiveOnlyDatabase()
        var drawn = false
        let store = SqlMemoryArchiveStore(sql, knownDraw: { _, _ in drawn })
        try store.begin(try TestSupport.runStart())
        let parent = try store.complete("run", TestSupport.aiResult(), at: 200).first!
        drawn = true
        let finalId = try store.confirm(
            PredictionRecord(
                lotteryType: .SSQ,
                targetIssue: "2026002",
                redBalls: Array(1...6),
                blueBalls: [2],
                strategy: "final",
                createdAt: "2026-01-01",
                kind: .SINGLE,
                createdAtEpoch: 400,
                archiveParentEntryId: parent,
                archiveEditedAtEpoch: 350
            )
        )
        let original = try sql.query("SELECT * FROM recommendation_entries WHERE id=?", [.text(parent)]).first!
        let edited = try sql.query("SELECT * FROM recommendation_entries WHERE id=?", [.text(finalId)]).first!
        XCTAssertEqual("[1]", original["blue_json"])
        XCTAssertEqual("[2]", edited["blue_json"])
        XCTAssertEqual("INSUFFICIENT_TIMING_EVIDENCE", original["timing_status"])
        XCTAssertEqual("POST_DRAW", edited["timing_status"])
        XCTAssertEqual(parent, edited["parent_entry_id"])
        XCTAssertEqual("350", edited["edited_at_epoch"])
    }

    func testFailedBeginRollsBackCollectionAndRunTogether() throws {
        let sql = try TestSupport.archiveOnlyDatabase()
        try sql.execute("""
        CREATE TRIGGER reject_payload BEFORE INSERT ON ai_archive_payload
        BEGIN SELECT RAISE(ABORT,'disk simulation'); END
        """)
        XCTAssertThrowsError(try SqlMemoryArchiveStore(sql).begin(try TestSupport.runStart()))
        for table in ["collected_batches", "ai_request_archive"] {
            XCTAssertEqual("0", try sql.query("SELECT COUNT(*) AS n FROM \(table)").first?["n"])
        }
    }

    func testStartupOnlyInterruptsOtherSessionsAndNeverResends() throws {
        let sql = try TestSupport.archiveOnlyDatabase()
        let store = SqlMemoryArchiveStore(sql)
        try store.begin(try TestSupport.runStart(id: "old", session: "old-session"))
        try store.begin(try TestSupport.runStart(id: "current", session: "new-session"))
        try store.recoverInterrupted(sessionId: "new-session", at: 300)
        XCTAssertEqual("INTERRUPTED", try sql.query("SELECT status FROM ai_request_archive WHERE id='old'").first?["status"])
        XCTAssertEqual("PENDING", try sql.query("SELECT status FROM ai_request_archive WHERE id='current'").first?["status"])
    }

    func testPayloadCleanupKeepsPendingAndSuccessfulUnsettledFactsAndEntries() throws {
        let sql = try TestSupport.archiveOnlyDatabase()
        let store = SqlMemoryArchiveStore(sql)
        try store.begin(try TestSupport.runStart(id: "pending"))
        try store.begin(try TestSupport.runStart(id: "failed"))
        try store.begin(try TestSupport.runStart(id: "done"))
        try store.finish("failed", status: .FAILED, at: 200, category: "test")
        try store.complete("done", TestSupport.aiResult(), at: 200)
        try store.prunePayloads(keep: 0)
        let remaining = Set(try sql.query("SELECT run_id FROM ai_archive_payload").compactMap { $0["run_id"] })
        XCTAssertEqual(Set(["pending", "done"]), remaining)
        XCTAssertEqual("3", try sql.query("SELECT COUNT(*) AS n FROM ai_request_archive").first?["n"])
        XCTAssertEqual("2", try sql.query("SELECT COUNT(*) AS n FROM recommendation_entries").first?["n"])
    }

    func testReviewAggregatesAllStagesAndComputesEditHitDeltas() throws {
        let sql = try TestSupport.database()
        let draws = [
            "2026001": LotteryRecord(issue: "2026001", drawDate: "2026-01-01", redBalls: Array(1...6), blueBalls: [1]),
            "2026002": LotteryRecord(issue: "2026002", drawDate: "2026-01-04", redBalls: [1, 2, 3, 4, 5, 10], blueBalls: [7])
        ]
        let store = SqlMemoryArchiveStore(
            sql,
            drawLookup: TestSupport.drawsLookup(draws),
            knownDraw: { _, issue in draws[issue] != nil }
        )
        try store.begin(try TestSupport.runStart(id: "run-1", session: "sess-1"))
        let accepted = try store.complete("run-1", TestSupport.aiResult(), at: 200)
        XCTAssertEqual(1, accepted.count)
        try store.confirm(
            PredictionRecord(
                lotteryType: .SSQ,
                targetIssue: "2026002",
                redBalls: [1, 2, 3, 4, 5, 10],
                blueBalls: [7],
                strategy: "AI精选微调",
                createdAt: "",
                kind: .SINGLE,
                blueSource: .PROVIDED,
                createdAtEpoch: 300,
                archiveParentEntryId: accepted.first,
                archiveEditedAtEpoch: 280
            )
        )
        try store.settle(.SSQ)

        let options = try store.reviewOptions(.SSQ)
        XCTAssertEqual(1, options.count)
        XCTAssertEqual("2026002", options.first?.issue)
        XCTAssertEqual(true, options.first?.hasDraw)
        XCTAssertEqual(true, options.first?.hasCollection)
        XCTAssertEqual(true, options.first?.hasAiRun)
        XCTAssertEqual(true, options.first?.hasUserFinal)

        let detail = try store.issueReview(.SSQ, issue: "2026002")
        XCTAssertNotNil(detail.drawRecord)
        XCTAssertEqual(1, detail.collectedItems.count)
        XCTAssertEqual(2, detail.aiOriginalItems.count)
        XCTAssertEqual(1, detail.userFinalItems.count)
        XCTAssertEqual(1, detail.editComparisons.count)
        XCTAssertEqual([10], detail.editComparisons.first?.addedReds)
        XCTAssertEqual([6], detail.editComparisons.first?.removedReds)
        XCTAssertEqual([7], detail.editComparisons.first?.addedBlues)
        XCTAssertEqual([1], detail.editComparisons.first?.removedBlues)
        XCTAssertEqual(1, detail.editComparisons.first?.redHitDelta)
        XCTAssertEqual(1, detail.editComparisons.first?.blueHitDelta)
    }

    func testExportAndRestoreRoundTripToFreshDatabase() throws {
        let draws = [
            "2026001": LotteryRecord(issue: "2026001", drawDate: "2026-01-01", redBalls: Array(1...6), blueBalls: [1]),
            "2026002": LotteryRecord(issue: "2026002", drawDate: "2026-01-04", redBalls: [1, 2, 3, 4, 5, 10], blueBalls: [7])
        ]
        let sourceSql = try TestSupport.database()
        let sourceStore = SqlMemoryArchiveStore(
            sourceSql,
            drawLookup: TestSupport.drawsLookup(draws),
            knownDraw: { _, issue in draws[issue] != nil }
        )
        try sourceStore.begin(try TestSupport.runStart(id: "run-1", session: "sess-1"))
        let accepted = try sourceStore.complete("run-1", TestSupport.aiResult(), at: 200)
        let entryId = try sourceStore.confirm(
            PredictionRecord(
                lotteryType: .SSQ,
                targetIssue: "2026002",
                redBalls: [1, 2, 3, 4, 5, 10],
                blueBalls: [7],
                strategy: "改号保存",
                createdAt: "2026-01-04 10:00",
                kind: .SINGLE,
                blueSource: .PROVIDED,
                createdAtEpoch: 300,
                archiveParentEntryId: accepted.first,
                archiveEditedAtEpoch: 290
            )
        )
        try sourceSql.execute("""
        INSERT INTO user_predictions(id, lottery_type, target_issue, red_balls, blue_balls, strategy, created_at,
        prediction_kind, blue_source, created_at_epoch, quarantined, archive_entry_id)
        VALUES (42, 'SSQ', '2026002', '1,2,3,4,5,10', '7', '改号保存', '2026-01-04 10:00', 'SINGLE', 'PROVIDED', 300, 0, ?)
        """, [.text(entryId)])
        try sourceStore.settle(.SSQ)
        let json = try sourceStore.exportBackupJson(nowEpoch: 1_732_500_000_000)
        XCTAssertFalse(json.contains("SECRET_DO_NOT_PERSIST"))
        XCTAssertFalse(json.contains("Authorization"))

        let targetSql = try TestSupport.database()
        let targetStore = SqlMemoryArchiveStore(
            targetSql,
            drawLookup: TestSupport.drawsLookup(draws),
            knownDraw: { _, issue in draws[issue] != nil }
        )
        let summary = try targetStore.inspectBackup(json)
        XCTAssertEqual(1, summary.predictionCount)
        XCTAssertEqual(1, summary.collectionBatchCount)
        XCTAssertEqual(1, summary.aiRunCount)
        XCTAssertTrue(summary.excludesCredentials)

        let restored = try targetStore.restoreBackupJson(json)
        XCTAssertEqual(1, restored.predictionCount)

        let review = try targetStore.issueReview(.SSQ, issue: "2026002")
        XCTAssertEqual(1, review.collectedItems.count)
        XCTAssertEqual(2, review.aiOriginalItems.count)
        XCTAssertEqual(1, review.userFinalItems.count)
        XCTAssertEqual(1, review.editComparisons.count)
        XCTAssertEqual(1, review.editComparisons.first?.redHitDelta)

        try targetSql.execute("""
        INSERT INTO user_predictions(lottery_type, target_issue, red_balls, blue_balls, strategy, created_at)
        VALUES ('SSQ','2026003','1,2,3,4,5,6','1','新记录','2026-01-07')
        """)
        XCTAssertEqual("43", try targetSql.query("SELECT MAX(id) AS m FROM user_predictions").first?["m"])
    }

    func testInvalidOrIncompatibleBackupRollsBackWithoutLosingExistingData() throws {
        let sql = try TestSupport.database()
        try sql.execute("""
        INSERT INTO user_predictions(id, lottery_type, target_issue, red_balls, blue_balls, strategy, created_at)
        VALUES (1, 'SSQ', '2026001', '1,2,3,4,5,6', '1', '已有记录', '2026-01-01')
        """)
        let store = SqlMemoryArchiveStore(sql)

        let higherVersion = """
        {"format":"lottery-archive-backup","backup_version":99,"db_schema_version":4,"exported_at_epoch":1,
        "tables":{"user_predictions":[],"collected_batches":[],"ai_request_archive":[]}}
        """
        XCTAssertThrowsError(try store.restoreBackupJson(higherVersion))

        let brokenChain = """
        {"format":"lottery-archive-backup","backup_version":1,"db_schema_version":4,"exported_at_epoch":1,"tables":{
        "collected_batches":[],
        "ai_request_archive":[],
        "recommendation_entries":[{"id":"child-1","parent_entry_id":"missing-parent","lottery_type":"SSQ",
        "target_issue":"2026001","stage":"USER_FINAL","origin":"REALTIME_RECOMMEND","ordinal":0,"kind":"SINGLE",
        "timing_status":"POST_DRAW","timing_evidence":"LOCAL_DRAW_PRESENT","created_at_epoch":10}],
        "user_predictions":[]}}
        """
        XCTAssertThrowsError(try store.restoreBackupJson(brokenChain))

        XCTAssertEqual("1", try sql.query("SELECT COUNT(*) AS n FROM user_predictions").first?["n"])
    }
}
