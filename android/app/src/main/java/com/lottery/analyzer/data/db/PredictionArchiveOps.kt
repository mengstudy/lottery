package com.lottery.analyzer.data.db

import com.lottery.analyzer.data.model.Digit3PlayType
import com.lottery.analyzer.data.model.LotteryType
import com.lottery.analyzer.data.model.PredictionRecord

/**
 * 预测记录与记忆归档库的联动操作（删除联动清理、同期号码判重）
 */
object PredictionArchiveOps {

    /**
     * 校验同一彩种与目标期号下是否已存在相同号码组合（忽略已隔离记录）。
     * 若存在重复，抛出 IllegalArgumentException 阻止写入。
     */
    fun assertNoDuplicate(sql: ArchiveSql, record: PredictionRecord) {
        val keepOrder = record.lotteryType.keepRedOrder && record.digit3PlayType?.isOrderInsensitive != true
        val targetReds = if (keepOrder) record.redBalls else record.redBalls.sorted()
        val targetBlues = record.blueBalls.sorted()
        val targetRedDans = record.redDanBalls.sorted()
        val targetBlueDans = record.blueDanBalls.sorted()
        val targetPlay = record.kl8PlayType?.name
        val targetDigit3Play = record.digit3PlayType?.name

        val existing = sql.query(
            "SELECT red_balls, blue_balls, kl8_play_type, digit3_play_type, red_dan_balls, blue_dan_balls, is_dlt_addition FROM user_predictions WHERE quarantined = 0 AND lottery_type = ? AND target_issue = ?",
            listOf(record.lotteryType.name, record.targetIssue)
        )
        val duplicated = existing.any { row ->
            val rawReds = parseBalls(row["red_balls"])
            val reds = if (keepOrder) rawReds else rawReds.sorted()
            val blues = parseBalls(row["blue_balls"]).sorted()
            val redDans = parseBalls(row["red_dan_balls"]).sorted()
            val blueDans = parseBalls(row["blue_dan_balls"]).sorted()
            val play = row["kl8_play_type"]
            val digit3Play = row["digit3_play_type"]
            val addFlag = (row["is_dlt_addition"]?.toIntOrNull() ?: 0) == 1
            reds == targetReds && blues == targetBlues && redDans == targetRedDans &&
                blueDans == targetBlueDans && play == targetPlay &&
                digit3Play == targetDigit3Play && addFlag == record.isDltAddition
        }
        if (duplicated) {
            throw IllegalArgumentException("第 ${record.targetIssue} 期已存在相同号码方案，请勿重复保存")
        }
    }

    /**
     * 删除单条预测记录，并联动清理其关联的 USER_FINAL 归档条目与结算记录
     * （保留 AI_ORIGINAL 与 LOCAL_CANDIDATE 推演快照不受影响）
     */
    fun deletePrediction(sql: ArchiveSql, id: Long): Boolean {
        val row = sql.query(
            "SELECT id, archive_entry_id FROM user_predictions WHERE id = ?",
            listOf(id)
        ).firstOrNull() ?: return false

        val entryIds = linkedSetOf<String>()
        row["archive_entry_id"]?.takeIf { it.isNotBlank() }?.let { entryIds.add(it) }
        runCatching {
            sql.query(
                "SELECT id FROM recommendation_entries WHERE stage = 'USER_FINAL' AND prediction_id = ?",
                listOf(id)
            ).mapNotNull { it["id"] }.forEach { entryIds.add(it) }
        }

        cleanupUserFinalEntries(sql, entryIds)
        sql.execute("DELETE FROM user_predictions WHERE id = ?", listOf(id))
        return true
    }

    /**
     * 清空指定彩种（或全部）预测记录，并联动清理其关联的 USER_FINAL 归档条目与结算记录
     */
    fun clearPredictions(sql: ArchiveSql, type: LotteryType?): Boolean {
        val rows = if (type != null) {
            sql.query(
                "SELECT id, archive_entry_id FROM user_predictions WHERE lottery_type = ?",
                listOf(type.name)
            )
        } else {
            sql.query("SELECT id, archive_entry_id FROM user_predictions")
        }

        val entryIds = linkedSetOf<String>()
        val predictionIds = mutableListOf<Long>()
        for (row in rows) {
            row["id"]?.toLongOrNull()?.let { predictionIds.add(it) }
            row["archive_entry_id"]?.takeIf { it.isNotBlank() }?.let { entryIds.add(it) }
        }

        if (predictionIds.isNotEmpty()) {
            runCatching {
                val placeholders = predictionIds.joinToString(",") { "?" }
                sql.query(
                    "SELECT id FROM recommendation_entries WHERE stage = 'USER_FINAL' AND prediction_id IN ($placeholders)",
                    predictionIds
                ).mapNotNull { it["id"] }.forEach { entryIds.add(it) }
            }
        }

        cleanupUserFinalEntries(sql, entryIds)
        if (type != null) {
            sql.execute("DELETE FROM user_predictions WHERE lottery_type = ?", listOf(type.name))
        } else {
            sql.execute("DELETE FROM user_predictions")
        }
        return true
    }

    private fun cleanupUserFinalEntries(sql: ArchiveSql, entryIds: Set<String>) {
        if (entryIds.isEmpty()) return
        for (entryId in entryIds) {
            runCatching {
                sql.execute("DELETE FROM archive_evaluations WHERE subject_id = ?", listOf(entryId))
                sql.execute(
                    "DELETE FROM recommendation_entries WHERE id = ? AND stage = 'USER_FINAL'",
                    listOf(entryId)
                )
            }
        }
    }

    private fun parseBalls(raw: String?): List<Int> {
        if (raw.isNullOrBlank()) return emptyList()
        return raw.split(",").mapNotNull { it.trim().toIntOrNull() }
    }
}
