import XCTest
@testable import LotteryDB
import LotteryCore

final class PredictionArchiveOpsTests: XCTestCase {

    private func database() throws -> SQLiteConnection {
        try TestSupport.database()
    }

    func testAssertNoDuplicateBlocksSameIssueAndBallsEvenUnsorted() throws {
        let sql = try database()
        try sql.execute("""
        INSERT INTO user_predictions(id, lottery_type, target_issue, red_balls, blue_balls, strategy, created_at)
        VALUES (1, 'SSQ', '2026002', '6,5,4,3,2,1', '1', 'same', '2026-01-01')
        """)
        XCTAssertThrowsError(
            try PredictionArchiveOps.assertNoDuplicate(
                sql,
                PredictionRecord(
                    lotteryType: .SSQ,
                    targetIssue: "2026002",
                    redBalls: [1, 2, 3, 4, 5, 6],
                    blueBalls: [1],
                    strategy: "dup",
                    createdAt: "2026-01-01"
                )
            )
        )
        try PredictionArchiveOps.assertNoDuplicate(
            sql,
            PredictionRecord(
                lotteryType: .SSQ,
                targetIssue: "2026003",
                redBalls: [1, 2, 3, 4, 5, 6],
                blueBalls: [1],
                strategy: "ok",
                createdAt: "2026-01-01"
            )
        )
    }

    func testAssertNoDuplicateIgnoresQuarantinedRows() throws {
        let sql = try database()
        try sql.execute("""
        INSERT INTO user_predictions(id, lottery_type, target_issue, red_balls, blue_balls, strategy, created_at, quarantined)
        VALUES (1, 'SSQ', '2026002', '1,2,3,4,5,6', '1', 'broken', '2026-01-01', 1)
        """)
        try PredictionArchiveOps.assertNoDuplicate(
            sql,
            PredictionRecord(
                lotteryType: .SSQ,
                targetIssue: "2026002",
                redBalls: [1, 2, 3, 4, 5, 6],
                blueBalls: [1],
                strategy: "ok",
                createdAt: "2026-01-01"
            )
        )
    }

    func testDeletePredictionRemovesOnlyUserFinalArchiveAndKeepsAiOriginal() throws {
        let sql = try database()
        try sql.execute("""
        INSERT INTO ai_request_archive(id, session_id, lottery_type, target_issue, origin, status, timing_status,
        timing_evidence, created_at_epoch, updated_at_epoch, provider_name, endpoint_host, model_name, temperature,
        requested_count, facts_json, prompt_version, rule_version)
        VALUES ('run-1','s','SSQ','2026002','REALTIME_RECOMMEND','COMPLETED','CONFIRMED_PRE_DRAW','NO_TRUSTED_DRAW_TIME',
        100,200,'p','h','m',0.0,1,'{}','AIv2','guardrails-v2')
        """)
        try sql.execute("""
        INSERT INTO recommendation_entries(id, run_id, lottery_type, target_issue, stage, origin, ordinal, accepted_index,
        red_json, blue_json, kind, blue_source, timing_status, timing_evidence, created_at_epoch)
        VALUES ('ai-1','run-1','SSQ','2026002','AI_ORIGINAL','REALTIME_RECOMMEND',1,0,'[1,2,3,4,5,6]','[1]','SINGLE','PROVIDED',
        'CONFIRMED_PRE_DRAW','NO_TRUSTED_DRAW_TIME',100)
        """)
        try sql.execute("""
        INSERT INTO recommendation_entries(id, run_id, parent_entry_id, lottery_type, target_issue, stage, origin, ordinal,
        red_json, blue_json, kind, blue_source, timing_status, timing_evidence, created_at_epoch, prediction_id)
        VALUES ('final-1','run-1','ai-1','SSQ','2026002','USER_FINAL','REALTIME_RECOMMEND',0,'[1,2,3,4,5,6]','[1]','SINGLE','PROVIDED',
        'CONFIRMED_PRE_DRAW','NO_TRUSTED_DRAW_TIME',200,7)
        """)
        try sql.execute("""
        INSERT INTO archive_evaluations(subject_id, lottery_type, issue, draw_revision, rule_version, track, kind,
        red_count, blue_count, timing_status, origin, red_hits, blue_hits, expected_red, expected_blue, random_red,
        random_blue, constrained_samples, prospective, accepted, numbers_hash, evaluated_at_epoch)
        VALUES ('final-1','SSQ','2026002','rev','eval-v1','USER_FINAL','SINGLE',6,1,'CONFIRMED_PRE_DRAW',
        'REALTIME_RECOMMEND',1,1,1.0,1.0,1.0,1.0,64,1,1,'h',300)
        """)
        try sql.execute("""
        INSERT INTO user_predictions(id, lottery_type, target_issue, red_balls, blue_balls, strategy, created_at, archive_entry_id)
        VALUES (7,'SSQ','2026002','1,2,3,4,5,6','1','s','2026-01-01','final-1')
        """)

        let store = SqlMemoryArchiveStore(sql, drawLookup: TestSupport.drawsLookup([:]), knownDraw: { _, _ in true })
        XCTAssertTrue(try store.reviewOptions(.SSQ).first?.hasUserFinal == true)

        XCTAssertTrue(try PredictionArchiveOps.deletePrediction(sql, 7))
        XCTAssertEqual("0", try sql.query("SELECT COUNT(*) AS n FROM user_predictions").first?["n"])
        XCTAssertEqual("0", try sql.query("SELECT COUNT(*) AS n FROM archive_evaluations").first?["n"])
        XCTAssertEqual("1", try sql.query("SELECT COUNT(*) AS n FROM recommendation_entries").first?["n"])
        XCTAssertEqual("ai-1", try sql.query("SELECT id FROM recommendation_entries").first?["id"])
        XCTAssertFalse(try store.reviewOptions(.SSQ).first?.hasUserFinal == true)
    }

    func testClearPredictionsKeepsAiOriginalEntriesForThatIssue() throws {
        let sql = try database()
        try sql.execute("""
        INSERT INTO ai_request_archive(id, session_id, lottery_type, target_issue, origin, status, timing_status,
        timing_evidence, created_at_epoch, updated_at_epoch, provider_name, endpoint_host, model_name, temperature,
        requested_count, facts_json, prompt_version, rule_version)
        VALUES ('run-1','s','SSQ','2026002','REALTIME_RECOMMEND','COMPLETED','CONFIRMED_PRE_DRAW','NO_TRUSTED_DRAW_TIME',
        100,200,'p','h','m',0.0,1,'{}','AIv2','guardrails-v2')
        """)
        try sql.execute("""
        INSERT INTO recommendation_entries(id, run_id, lottery_type, target_issue, stage, origin, ordinal, accepted_index,
        red_json, blue_json, kind, blue_source, timing_status, timing_evidence, created_at_epoch)
        VALUES ('ai-1','run-1','SSQ','2026002','AI_ORIGINAL','REALTIME_RECOMMEND',1,0,'[1,2,3,4,5,6]','[1]','SINGLE','PROVIDED',
        'CONFIRMED_PRE_DRAW','NO_TRUSTED_DRAW_TIME',100)
        """)
        try sql.execute("""
        INSERT INTO recommendation_entries(id, run_id, parent_entry_id, lottery_type, target_issue, stage, origin, ordinal,
        red_json, blue_json, kind, blue_source, timing_status, timing_evidence, created_at_epoch, prediction_id)
        VALUES ('final-1','run-1','ai-1','SSQ','2026002','USER_FINAL','REALTIME_RECOMMEND',0,'[1,2,3,4,5,6]','[1]','SINGLE','PROVIDED',
        'CONFIRMED_PRE_DRAW','NO_TRUSTED_DRAW_TIME',200,7)
        """)
        try sql.execute("""
        INSERT INTO user_predictions(id, lottery_type, target_issue, red_balls, blue_balls, strategy, created_at, archive_entry_id)
        VALUES (7,'SSQ','2026002','1,2,3,4,5,6','1','s','2026-01-01','final-1')
        """)

        XCTAssertTrue(try PredictionArchiveOps.clearPredictions(sql, .SSQ))
        XCTAssertEqual("0", try sql.query("SELECT COUNT(*) AS n FROM user_predictions").first?["n"])
        XCTAssertEqual("1", try sql.query("SELECT COUNT(*) AS n FROM recommendation_entries").first?["n"])
        XCTAssertEqual("ai-1", try sql.query("SELECT id FROM recommendation_entries").first?["id"])
    }
}
