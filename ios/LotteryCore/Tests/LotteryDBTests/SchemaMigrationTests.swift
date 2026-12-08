import XCTest
@testable import LotteryDB
import LotteryCore

/// 幂等迁移对拍：使用 Android 端 V3 归档结构夹具验证补表、补列与事务回滚。
final class SchemaMigrationTests: XCTestCase {

    /// Android `android/app/src/test/resources/memory-archive-v3.sql` 的同内容副本。
    private let v3Fixture = """
    CREATE TABLE IF NOT EXISTS collected_batches (
                id TEXT PRIMARY KEY, lottery_type TEXT NOT NULL, target_issue TEXT NOT NULL,
                origin TEXT NOT NULL, source_label TEXT NOT NULL, created_at_epoch INTEGER NOT NULL,
                snapshot_hash TEXT NOT NULL, parser_version TEXT NOT NULL, raw_text TEXT,
                groups_json TEXT NOT NULL, declared_kind TEXT NOT NULL, play_type TEXT,
                timing_status TEXT NOT NULL, timing_evidence TEXT NOT NULL,
                UNIQUE(lottery_type,target_issue,origin,snapshot_hash));

    CREATE TABLE IF NOT EXISTS ai_request_archive (
                id TEXT PRIMARY KEY, session_id TEXT NOT NULL, lottery_type TEXT NOT NULL,
                target_issue TEXT NOT NULL, origin TEXT NOT NULL, status TEXT NOT NULL,
                timing_status TEXT NOT NULL, timing_evidence TEXT NOT NULL,
                created_at_epoch INTEGER NOT NULL, response_at_epoch INTEGER, updated_at_epoch INTEGER NOT NULL,
                provider_name TEXT NOT NULL, endpoint_host TEXT NOT NULL, model_name TEXT NOT NULL,
                temperature REAL NOT NULL, requested_count INTEGER NOT NULL, parsed_count INTEGER NOT NULL DEFAULT 0,
                accepted_count INTEGER NOT NULL DEFAULT 0, collection_batch_id TEXT,
                facts_json TEXT NOT NULL, prompt_version TEXT NOT NULL, rule_version TEXT NOT NULL,
                rejection_json TEXT NOT NULL DEFAULT '{}', finish_reason TEXT, failure_category TEXT);

    CREATE TABLE IF NOT EXISTS ai_archive_payload (
                run_id TEXT PRIMARY KEY, raw_prompt TEXT, raw_response TEXT,
                prompt_truncated INTEGER NOT NULL DEFAULT 0, response_truncated INTEGER NOT NULL DEFAULT 0,
                FOREIGN KEY(run_id) REFERENCES ai_request_archive(id));

    CREATE TABLE IF NOT EXISTS recommendation_entries (
                id TEXT PRIMARY KEY, run_id TEXT, parent_entry_id TEXT, collection_batch_id TEXT,
                lottery_type TEXT NOT NULL, target_issue TEXT NOT NULL, stage TEXT NOT NULL,
                origin TEXT NOT NULL, ordinal INTEGER NOT NULL, accepted_index INTEGER,
                red_json TEXT, blue_json TEXT, kind TEXT NOT NULL, play_type TEXT, blue_source TEXT,
                rejection_reason TEXT, raw_line TEXT, timing_status TEXT NOT NULL, timing_evidence TEXT NOT NULL,
                created_at_epoch INTEGER NOT NULL, response_at_epoch INTEGER, edited_at_epoch INTEGER,
                confirmed_at_epoch INTEGER, prediction_id INTEGER UNIQUE,
                FOREIGN KEY(run_id) REFERENCES ai_request_archive(id),
                FOREIGN KEY(parent_entry_id) REFERENCES recommendation_entries(id),
                FOREIGN KEY(collection_batch_id) REFERENCES collected_batches(id));

    CREATE UNIQUE INDEX IF NOT EXISTS idx_archive_run_ordinal ON recommendation_entries(run_id,ordinal) WHERE stage='AI_ORIGINAL';

    CREATE INDEX IF NOT EXISTS idx_archive_type_time ON ai_request_archive(lottery_type,created_at_epoch DESC);

    CREATE INDEX IF NOT EXISTS idx_archive_entry_target ON recommendation_entries(lottery_type,target_issue,stage);

    CREATE INDEX IF NOT EXISTS idx_archive_batch_target ON collected_batches(lottery_type,target_issue);

    CREATE VIEW IF NOT EXISTS accepted_ai_entries AS SELECT * FROM recommendation_entries
                WHERE stage='AI_ORIGINAL' AND accepted_index IS NOT NULL AND rejection_reason IS NULL
    """

    private struct MigrationInterrupted: Error {}

    private func inMemory() throws -> SQLiteConnection {
        let connection = try SQLiteConnection(path: ":memory:")
        try connection.execute("PRAGMA foreign_keys=ON")
        return connection
    }

    private func applyV3Fixture(_ sql: SQLiteConnection) throws {
        for statement in v3Fixture.split(separator: ";").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        where !statement.isEmpty {
            try sql.execute(statement)
        }
    }

    func testV3ToV4PreservesArchivesAndSeedsAreNotInventedForLegacyRows() throws {
        let sql = try inMemory()
        try applyV3Fixture(sql)
        try sql.execute("PRAGMA user_version=3")
        try sql.execute("""
        INSERT INTO collected_batches(id,lottery_type,target_issue,origin,source_label,created_at_epoch,snapshot_hash,
        parser_version,raw_text,groups_json,declared_kind,timing_status,timing_evidence)
        VALUES('old-batch','SSQ','2026001','REALTIME_RECOMMEND','old',1,'hash','collected-v1','original',
        '[{"first":[1,2],"second":[3]}]','REFERENCE','INSUFFICIENT_TIMING_EVIDENCE','old')
        """)
        let before = try sql.query("SELECT * FROM collected_batches").first!

        func upgrade() throws {
            try sql.transaction {
                for statement in MemoryArchiveSchema.statements { try sql.execute(statement) }
                for table in MemoryArchiveSchema.tables {
                    let columns = try sql.tableColumns(table)
                    for statement in MemoryArchiveSchema.upgrades(table: table, columns: columns) {
                        try sql.execute(statement)
                    }
                }
                try sql.setUserVersion(Int32(PredictionSchema.VERSION))
            }
        }
        try upgrade()
        try upgrade()

        let after = try sql.query("SELECT * FROM collected_batches").first!
        XCTAssertEqual(before, after.filterKeys(Set(before.keys)))
        XCTAssertNil(after["baseline_seed"])
        XCTAssertNil(after["evaluation_protocol"])
        XCTAssertEqual(String(PredictionSchema.VERSION), try sql.query("PRAGMA user_version").first?["user_version"])
        XCTAssertTrue(try sql.query("SELECT * FROM archive_evaluations").isEmpty)

        let version = Int(try sql.query("SELECT version FROM archive_source_versions").first?["version"] ?? "0")!
        try sql.execute("UPDATE collected_batches SET evaluation_protocol='eval-v1'")
        XCTAssertEqual(
            version + 1,
            Int(try sql.query("SELECT version FROM archive_source_versions").first?["version"] ?? "0")
        )
        let store = SqlMemoryArchiveStore(sql)
        XCTAssertEqual([Pair([1, 2], [3])], try store.collection("old-batch")?.groups)
    }

    func testFailedV4MigrationRollsBackNewTablesColumnsAndVersion() throws {
        let sql = try inMemory()
        try applyV3Fixture(sql)
        try sql.execute("PRAGMA user_version=3")
        XCTAssertThrowsError(
            try sql.transaction {
                for statement in MemoryArchiveSchema.statements { try sql.execute(statement) }
                let columns = try sql.tableColumns("collected_batches")
                for statement in MemoryArchiveSchema.upgrades(table: "collected_batches", columns: columns) {
                    try sql.execute(statement)
                }
                throw MigrationInterrupted()
            }
        )
        XCTAssertEqual("3", try sql.query("PRAGMA user_version").first?["user_version"])
        XCTAssertFalse(try sql.tableColumns("collected_batches").contains("baseline_seed"))
        XCTAssertTrue(try sql.query("SELECT name FROM sqlite_master WHERE name='archive_evaluations'").isEmpty)
    }

    func testV2ToV3PreservesEveryOldColumnIdAndLegacyFlag() throws {
        let sql = try inMemory()
        try sql.execute("""
        CREATE TABLE user_predictions(id INTEGER PRIMARY KEY AUTOINCREMENT, lottery_type TEXT, target_issue TEXT,
        red_balls TEXT, blue_balls TEXT, strategy TEXT, created_at TEXT, note TEXT)
        """)
        for addition in PredictionSchema.additions where addition.name != "archive_entry_id" {
            try sql.execute("ALTER TABLE user_predictions ADD COLUMN \(addition.name) \(addition.definition)")
        }
        try sql.execute("""
        INSERT INTO user_predictions(id,lottery_type,target_issue,red_balls,blue_balls,strategy,created_at,note,prediction_kind)
        VALUES(7,'KL8','2026001','1,2,3','','old strategy','12-31 23:00','keep note','LEGACY_UNCONFIRMED')
        """)
        try sql.execute("""
        INSERT INTO user_predictions(id,lottery_type,target_issue,red_balls,blue_balls,strategy,created_at,note,prediction_kind,blue_source,created_at_epoch)
        VALUES(91,'SSQ','2026002','1,2,3,4,5,6','1','new strategy','2026-01-01T00:00:00Z','keep other','SINGLE','PROVIDED',123456)
        """)
        try sql.execute("PRAGMA user_version=2")

        let before = try sql.query("SELECT * FROM user_predictions ORDER BY id")
        let oldColumns = try sql.tableColumns("user_predictions")
        try sql.transaction {
            for statement in PredictionSchema.upgrades(existingColumns: oldColumns) { try sql.execute(statement) }
            for statement in MemoryArchiveSchema.statements { try sql.execute(statement) }
            try sql.execute(PredictionSchema.QUARANTINE_INVALID_TYPES)
            try sql.setUserVersion(3)
        }
        let after = try sql.query("SELECT * FROM user_predictions ORDER BY id")
        XCTAssertEqual(before, after.map { $0.filterKeys(oldColumns) })
        XCTAssertTrue(after.allSatisfy { $0["archive_entry_id"] == nil })
        XCTAssertEqual("91", try sql.query("SELECT seq FROM sqlite_sequence WHERE name='user_predictions'").first?["seq"])
        XCTAssertEqual("3", try sql.query("PRAGMA user_version").first?["user_version"])
        XCTAssertEqual("0", try sql.query("SELECT COUNT(*) AS n FROM ai_request_archive").first?["n"])
    }

    func testLegacyMigrationPreservesRowsAndDoesNotInventPlayOrYear() throws {
        let sql = try inMemory()
        try sql.execute("""
        CREATE TABLE user_predictions(id INTEGER PRIMARY KEY, lottery_type TEXT, target_issue TEXT, red_balls TEXT,
        blue_balls TEXT, strategy TEXT, created_at TEXT, note TEXT)
        """)
        try sql.execute("INSERT INTO user_predictions VALUES(1,'KL8','2026001','1,2,3','','old strategy','12-31 23:00','old note')")
        try sql.execute("INSERT INTO user_predictions VALUES(2,'BROKEN','2026001','1','','old','01-01 00:00','')")

        let oldColumns = try sql.tableColumns("user_predictions")
        for statement in PredictionSchema.upgrades(existingColumns: oldColumns) { try sql.execute(statement) }
        try sql.execute(PredictionSchema.QUARANTINE_INVALID_TYPES)

        let row = try sql.query("SELECT * FROM user_predictions WHERE id=1").first!
        XCTAssertEqual("old strategy", row["strategy"])
        XCTAssertEqual("12-31 23:00", row["created_at"])
        XCTAssertEqual("LEGACY_UNCONFIRMED", row["prediction_kind"])
        XCTAssertNil(row["kl8_play_type"])
        XCTAssertEqual("0", row["created_at_epoch"])
        XCTAssertEqual("1", try sql.query("SELECT quarantined FROM user_predictions WHERE id=2").first?["quarantined"])
        XCTAssertTrue(
            PredictionSchema.upgrades(
                existingColumns: oldColumns.union(Set(PredictionSchema.additions.map { $0.name }))
            ).isEmpty
        )
    }
}
