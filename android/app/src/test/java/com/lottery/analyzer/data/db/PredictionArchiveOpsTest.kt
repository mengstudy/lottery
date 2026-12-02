package com.lottery.analyzer.data.db

import com.lottery.analyzer.data.model.BlueSource
import com.lottery.analyzer.data.model.LotteryType
import com.lottery.analyzer.data.model.PredictionKind
import com.lottery.analyzer.data.model.PredictionRecord
import java.sql.DriverManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PredictionArchiveOpsTest {

    private fun createInMemoryDb(): Pair<java.sql.Connection, MemoryArchiveStoreTest.JdbcSql> {
        Class.forName("org.sqlite.JDBC")
        val conn = DriverManager.getConnection("jdbc:sqlite::memory:")
        val sql = MemoryArchiveStoreTest.JdbcSql(conn)
        sql.execute(
            """
            CREATE TABLE user_predictions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                lottery_type TEXT NOT NULL,
                target_issue TEXT NOT NULL,
                red_balls TEXT NOT NULL,
                blue_balls TEXT NOT NULL,
                strategy TEXT NOT NULL,
                created_at TEXT NOT NULL,
                note TEXT
            )
            """.trimIndent()
        )
        PredictionSchema.upgrades(setOf("id", "lottery_type", "target_issue", "red_balls", "blue_balls", "strategy", "created_at", "note"))
            .forEach { sql.execute(it) }
        MemoryArchiveSchema.statements.forEach { sql.execute(it) }
        return conn to sql
    }

    @Test
    fun assertNoDuplicate_blocksSameIssueAndBallsEvenUnsorted() {
        val (conn, sql) = createInMemoryDb()
        conn.use {
            sql.execute(
                """
                INSERT INTO user_predictions(id, lottery_type, target_issue, red_balls, blue_balls, strategy, created_at, prediction_kind, blue_source, created_at_epoch, quarantined)
                VALUES(1, 'SSQ', '2026050', '1,5,12,18,24,33', '7', 'AI推荐', '2026-12-01T10:00:00Z', 'SINGLE', 'PROVIDED', 1000, 0)
                """.trimIndent()
            )
            val duplicate = PredictionRecord(
                lotteryType = LotteryType.SSQ,
                targetIssue = "2026050",
                redBalls = listOf(33, 1, 24, 5, 18, 12),
                blueBalls = listOf(7),
                strategy = "手动保存",
                createdAt = "2026-12-01T11:00:00Z",
                kind = PredictionKind.SINGLE,
                blueSource = BlueSource.PROVIDED
            )
            val failed = runCatching { PredictionArchiveOps.assertNoDuplicate(sql, duplicate) }.exceptionOrNull()
            assertTrue(failed is IllegalArgumentException)
            assertTrue(failed?.message?.contains("2026050") == true)

            // 不同期号应允许保存
            val nextIssue = duplicate.copy(targetIssue = "2026051")
            PredictionArchiveOps.assertNoDuplicate(sql, nextIssue)
        }
    }

    @Test
    fun assertNoDuplicate_ignoresQuarantinedRows() {
        val (conn, sql) = createInMemoryDb()
        conn.use {
            sql.execute(
                """
                INSERT INTO user_predictions(id, lottery_type, target_issue, red_balls, blue_balls, strategy, created_at, prediction_kind, blue_source, created_at_epoch, quarantined)
                VALUES(1, 'SSQ', '2026050', '1,2,3,4,5,6', '8', '损坏记录', '2026-12-01T10:00:00Z', 'SINGLE', 'PROVIDED', 1000, 1)
                """.trimIndent()
            )
            val record = PredictionRecord(
                lotteryType = LotteryType.SSQ,
                targetIssue = "2026050",
                redBalls = listOf(1, 2, 3, 4, 5, 6),
                blueBalls = listOf(8),
                strategy = "手动保存",
                createdAt = "2026-12-01T11:00:00Z",
                kind = PredictionKind.SINGLE,
                blueSource = BlueSource.PROVIDED
            )
            PredictionArchiveOps.assertNoDuplicate(sql, record)
        }
    }

    @Test
    fun deletePrediction_removesUserFinalArchiveAndEvaluationWhileKeepingAiOriginal() {
        val (conn, sql) = createInMemoryDb()
        conn.use {
            sql.execute(
                """
                INSERT INTO recommendation_entries(id, lottery_type, target_issue, stage, origin, ordinal, red_json, blue_json, kind, timing_status, timing_evidence, created_at_epoch)
                VALUES('ai-1', 'SSQ', '2026050', 'AI_ORIGINAL', 'REALTIME_RECOMMEND', 0, '[1,2,3,4,5,6]', '[7]', 'SINGLE', 'PROSPECTIVE', 'ok', 1000)
                """.trimIndent()
            )
            sql.execute(
                """
                INSERT INTO recommendation_entries(id, parent_entry_id, lottery_type, target_issue, stage, origin, ordinal, red_json, blue_json, kind, timing_status, timing_evidence, created_at_epoch, prediction_id)
                VALUES('final-1', 'ai-1', 'SSQ', '2026050', 'USER_FINAL', 'REALTIME_RECOMMEND', 0, '[1,2,3,4,5,6]', '[7]', 'SINGLE', 'PROSPECTIVE', 'ok', 1001, 10)
                """.trimIndent()
            )
            sql.execute(
                """
                INSERT INTO archive_evaluations(subject_id, lottery_type, issue, draw_revision, rule_version, track, kind, red_count, blue_count, timing_status, origin, red_hits, blue_hits, expected_red, expected_blue, random_red, random_blue, constrained_samples, prospective, accepted, numbers_hash, evaluated_at_epoch)
                VALUES('final-1', 'SSQ', '2026050', 'rev-1', 'rule-1', 'USER_FINAL', 'SINGLE', 6, 1, 'PROSPECTIVE', 'REALTIME_RECOMMEND', 2, 0, 1.0, 0.1, 1.0, 0.1, 0, 1, 1, 'hash1', 1002)
                """.trimIndent()
            )
            sql.execute(
                """
                INSERT INTO user_predictions(id, lottery_type, target_issue, red_balls, blue_balls, strategy, created_at, prediction_kind, blue_source, created_at_epoch, quarantined, archive_entry_id)
                VALUES(10, 'SSQ', '2026050', '1,2,3,4,5,6', '7', 'AI推荐', '2026-12-01T10:00:00Z', 'SINGLE', 'PROVIDED', 1001, 0, 'final-1')
                """.trimIndent()
            )

            assertTrue(PredictionArchiveOps.deletePrediction(sql, 10L))
            assertFalse(PredictionArchiveOps.deletePrediction(sql, 10L))

            assertTrue(sql.query("SELECT * FROM user_predictions WHERE id = 10").isEmpty())
            assertTrue(sql.query("SELECT * FROM recommendation_entries WHERE id = 'final-1'").isEmpty())
            assertTrue(sql.query("SELECT * FROM archive_evaluations WHERE subject_id = 'final-1'").isEmpty())
            // AI_ORIGINAL 快照仍完整保留
            assertEquals(1, sql.query("SELECT * FROM recommendation_entries WHERE id = 'ai-1'").size)

            val review = ArchiveReviewStore(sql) { _, _ -> emptyMap() }.issueReview(LotteryType.SSQ, "2026050")
            assertTrue(review.userFinalItems.isEmpty())
            assertEquals(1, review.aiOriginalItems.size)
        }
    }

    @Test
    fun clearPredictions_clearsOnlyTargetLotteryTypeAndLinkedUserFinalEntries() {
        val (conn, sql) = createInMemoryDb()
        conn.use {
            sql.execute(
                """
                INSERT INTO recommendation_entries(id, lottery_type, target_issue, stage, origin, ordinal, red_json, blue_json, kind, timing_status, timing_evidence, created_at_epoch, prediction_id)
                VALUES
                ('final-ssq', 'SSQ', '2026050', 'USER_FINAL', 'REALTIME_RECOMMEND', 0, '[1,2,3,4,5,6]', '[7]', 'SINGLE', 'PROSPECTIVE', 'ok', 1001, 1),
                ('final-dlt', 'DLT', '2026050', 'USER_FINAL', 'REALTIME_RECOMMEND', 0, '[1,2,3,4,5]', '[1,2]', 'SINGLE', 'PROSPECTIVE', 'ok', 1002, 2)
                """.trimIndent()
            )
            sql.execute(
                """
                INSERT INTO user_predictions(id, lottery_type, target_issue, red_balls, blue_balls, strategy, created_at, prediction_kind, blue_source, created_at_epoch, quarantined, archive_entry_id)
                VALUES
                (1, 'SSQ', '2026050', '1,2,3,4,5,6', '7', '双色球方案', '2026-12-01T10:00:00Z', 'SINGLE', 'PROVIDED', 1001, 0, 'final-ssq'),
                (2, 'DLT', '2026050', '1,2,3,4,5', '1,2', '大乐透方案', '2026-12-01T10:00:00Z', 'SINGLE', 'PROVIDED', 1002, 0, 'final-dlt')
                """.trimIndent()
            )

            assertTrue(PredictionArchiveOps.clearPredictions(sql, LotteryType.SSQ))
            assertTrue(sql.query("SELECT * FROM user_predictions WHERE lottery_type = 'SSQ'").isEmpty())
            assertTrue(sql.query("SELECT * FROM recommendation_entries WHERE id = 'final-ssq'").isEmpty())
            assertEquals(1, sql.query("SELECT * FROM user_predictions WHERE lottery_type = 'DLT'").size)
            assertEquals(1, sql.query("SELECT * FROM recommendation_entries WHERE id = 'final-dlt'").size)
        }
    }
}
