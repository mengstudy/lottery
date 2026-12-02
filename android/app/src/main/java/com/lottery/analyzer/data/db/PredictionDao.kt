package com.lottery.analyzer.data.db

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import com.lottery.analyzer.data.model.LotteryType
import com.lottery.analyzer.data.model.*
import com.lottery.analyzer.util.AppLogger

/**
 * 用户预测与实战选号数据访问对象
 * 统一接入全局应用级共享 DatabaseHelper 单例池，懒加载初始化，杜绝在主线程冷启动建库
 */
class PredictionDao(private val context: Context) {
    private fun getDb(): SQLiteDatabase {
        return DatabaseHelper.getDatabase(context.applicationContext, "user_predictions.db")
    }

    /**
     * 插入一条新的预测选号记录
     */
    fun insert(record: PredictionRecord): Long {
        PredictionRules.validate(record)
        val keepOrder = record.lotteryType.keepRedOrder && record.digit3PlayType?.isOrderInsensitive != true
        val normalized = record.copy(
            redBalls = if (keepOrder) record.redBalls else record.redBalls.sorted(),
            blueBalls = record.blueBalls.sorted(),
            redDanBalls = record.redDanBalls.sorted(),
            blueDanBalls = record.blueDanBalls.sorted()
        )
        val db = getDb()
        return AndroidArchiveSql(db).transaction {
            val sql = AndroidArchiveSql(db)
            PredictionArchiveOps.assertNoDuplicate(sql, normalized)
            val archive = AndroidMemoryArchiveStore(context).forDatabase(db)
            val entryId = archive.confirm(normalized)
            val cv = ContentValues().apply {
                put("lottery_type", normalized.lotteryType.name)
                put("target_issue", normalized.targetIssue)
                put("red_balls", normalized.redBalls.joinToString(","))
                put("blue_balls", normalized.blueBalls.joinToString(","))
                put("strategy", normalized.strategy)
                put("created_at", normalized.createdAt)
                put("note", normalized.note)
                put("prediction_kind", normalized.kind.name)
                put("kl8_play_type", normalized.kl8PlayType?.name)
                put("blue_source", normalized.blueSource.name)
                put("created_at_epoch", normalized.createdAtEpoch)
                put("archive_entry_id", entryId)
                put("digit3_play_type", normalized.digit3PlayType?.name)
                put("red_dan_balls", normalized.redDanBalls.joinToString(","))
                put("blue_dan_balls", normalized.blueDanBalls.joinToString(","))
                put("is_dlt_addition", if (normalized.isDltAddition) 1 else 0)
            }
            val id = db.insertOrThrow("user_predictions", null, cv)
            db.execSQL("UPDATE recommendation_entries SET prediction_id=? WHERE id=?", arrayOf(id, entryId))
            id
        }
    }

    /**
     * 批量插入预测选号记录（全量事务）
     */
    fun insertAll(records: List<PredictionRecord>): Int {
        require(records.isNotEmpty()) { "没有待保存方案" }
        val db = getDb()
        db.beginTransaction()
        try {
            records.forEach { insert(it) }
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
        return records.size
    }

    fun delete(id: Long): Boolean {
        val sql = AndroidArchiveSql(getDb())
        return sql.transaction {
            PredictionArchiveOps.deletePrediction(sql, id)
        }
    }

    /**
     * 清空指定彩种的所有记录，若 type 为 null 则清空全部
     */
    fun clear(type: LotteryType? = null): Boolean {
        val sql = AndroidArchiveSql(getDb())
        return sql.transaction {
            PredictionArchiveOps.clearPredictions(sql, type)
        }
    }

    /**
     * 获取指定彩种的记录总数
     */
    fun getCount(type: LotteryType? = null): Int {
        val selection = "quarantined = 0" + if (type != null) " AND lottery_type = ?" else ""
        val selectionArgs = if (type != null) arrayOf(type.name) else null
        val cursor = getDb().rawQuery(
            "SELECT COUNT(*) FROM user_predictions WHERE $selection",
            selectionArgs
        )
        cursor.use {
            if (it.moveToFirst()) {
                return it.getInt(0)
            }
        }
        return 0
    }

    /**
     * 分页查询预测记录（按 id 倒序），用于有限预览与懒加载
     */
    fun getPaged(type: LotteryType? = null, limit: Int = 20, offset: Int = 0): List<PredictionRecord> {
        val selection = "quarantined = 0" + if (type != null) " AND lottery_type = ?" else ""
        val selectionArgs = if (type != null) arrayOf(type.name) else null
        val cursor = getDb().query(
            "user_predictions",
            null,
            selection,
            selectionArgs,
            null,
            null,
            "id DESC",
            "$offset, $limit"
        )
        val list = mutableListOf<PredictionRecord>()
        cursor.use {
            while (it.moveToNext()) {
                try { list.add(parseRecord(it)) }
                catch (e: Exception) {
                    val id = it.getLong(it.getColumnIndexOrThrow("id"))
                    getDb().update("user_predictions", ContentValues().apply { put("quarantined", 1) }, "id = ?", arrayOf(id.toString()))
                    AppLogger.w("PredictionDao", "已隔离损坏记录 id=$id", e)
                }
            }
        }
        return list
    }

    /**
     * 查询记录（按 id 倒序）
     */
    fun getAll(type: LotteryType? = null): List<PredictionRecord> {
        val selection = "quarantined = 0" + if (type != null) " AND lottery_type = ?" else ""
        val selectionArgs = if (type != null) arrayOf(type.name) else null
        val cursor = getDb().query(
            "user_predictions",
            null,
            selection,
            selectionArgs,
            null,
            null,
            "id DESC"
        )
        val list = mutableListOf<PredictionRecord>()
        cursor.use {
            while (it.moveToNext()) {
                try { list.add(parseRecord(it)) }
                catch (e: Exception) {
                    val id = it.getLong(it.getColumnIndexOrThrow("id"))
                    getDb().update("user_predictions", ContentValues().apply { put("quarantined", 1) }, "id = ?", arrayOf(id.toString()))
                    AppLogger.w("PredictionDao", "已隔离损坏记录 id=$id", e)
                }
            }
        }
        return list
    }

    private fun parseRecord(cursor: Cursor): PredictionRecord {
        val id = cursor.getLong(cursor.getColumnIndexOrThrow("id"))
        val typeStr = cursor.getString(cursor.getColumnIndexOrThrow("lottery_type"))
        val lotteryType = try {
            LotteryType.valueOf(typeStr)
        } catch (e: Exception) {
            throw IllegalArgumentException("未知彩种：$typeStr", e)
        }
        val targetIssue = cursor.getString(cursor.getColumnIndexOrThrow("target_issue"))
        val redStr = cursor.getString(cursor.getColumnIndexOrThrow("red_balls"))
        val blueStr = cursor.getString(cursor.getColumnIndexOrThrow("blue_balls"))
        val strategy = cursor.getString(cursor.getColumnIndexOrThrow("strategy"))
        val createdAt = cursor.getString(cursor.getColumnIndexOrThrow("created_at"))
        val note = cursor.getString(cursor.getColumnIndexOrThrow("note")) ?: ""
        val redBalls = redStr.split(",").map { it.trim().toInt() }
        val blueBalls = if (blueStr.isBlank()) emptyList() else blueStr.split(",").map { it.trim().toInt() }
        val digit3Play = cursor.getColumnIndex("digit3_play_type").takeIf { it >= 0 }?.let { idx ->
            cursor.getString(idx)?.let { runCatching { Digit3PlayType.valueOf(it) }.getOrNull() }
        }
        val redDanBalls = cursor.getColumnIndex("red_dan_balls").takeIf { it >= 0 }?.let { idx ->
            cursor.getString(idx)?.takeIf { it.isNotBlank() }?.split(",")?.map { it.trim().toInt() }
        }.orEmpty()
        val blueDanBalls = cursor.getColumnIndex("blue_dan_balls").takeIf { it >= 0 }?.let { idx ->
            cursor.getString(idx)?.takeIf { it.isNotBlank() }?.split(",")?.map { it.trim().toInt() }
        }.orEmpty()
        val isDltAddition = cursor.getColumnIndex("is_dlt_addition").takeIf { it >= 0 }?.let { idx ->
            cursor.getInt(idx) == 1
        } ?: false
        val validReds = if (digit3Play != null && lotteryType.isDigit3Type) {
            digit3Play.matchesShape(redBalls)
        } else {
            redBalls.isNotEmpty() && (lotteryType.allowDuplicateRed || redBalls.distinct().size == redBalls.size) && redBalls.all { it in lotteryType.redRange }
        }
        require(validReds) { "损坏红球数据" }
        require(blueBalls.distinct().size == blueBalls.size && blueBalls.all { it in 1..lotteryType.maxBlueNumber }) { "损坏蓝球数据" }
        return PredictionRecord(
            id = id,
            lotteryType = lotteryType,
            targetIssue = targetIssue,
            redBalls = redBalls,
            blueBalls = blueBalls,
            strategy = strategy,
            createdAt = createdAt,
            note = note,
            kind = PredictionKind.valueOf(cursor.getString(cursor.getColumnIndexOrThrow("prediction_kind"))),
            kl8PlayType = cursor.getString(cursor.getColumnIndexOrThrow("kl8_play_type"))?.let(Kl8PlayType::valueOf),
            blueSource = BlueSource.valueOf(cursor.getString(cursor.getColumnIndexOrThrow("blue_source"))),
            createdAtEpoch = cursor.getLong(cursor.getColumnIndexOrThrow("created_at_epoch")),
            archiveEntryId = cursor.getString(cursor.getColumnIndexOrThrow("archive_entry_id")),
            digit3PlayType = digit3Play,
            redDanBalls = redDanBalls,
            blueDanBalls = blueDanBalls,
            isDltAddition = isDltAddition
        )
    }
}
