import Foundation
import LotteryCore

/// 预测记录与记忆归档库的联动操作（删除联动清理、同期号码判重）。
public enum PredictionArchiveOps {

    /// 同一彩种与目标期号下已存在相同号码组合时阻止写入（忽略已隔离记录）。
    public static func assertNoDuplicate(_ sql: ArchiveSql, _ record: PredictionRecord) throws {
        let keepOrder = record.lotteryType.keepRedOrder && record.digit3PlayType?.isOrderInsensitive != true
        let targetReds = keepOrder ? record.redBalls : record.redBalls.sorted()
        let targetBlues = record.blueBalls.sorted()
        let targetRedDans = record.redDanBalls.sorted()
        let targetBlueDans = record.blueDanBalls.sorted()
        let targetPlay = record.kl8PlayType?.rawValue
        let targetDigit3Play = record.digit3PlayType?.rawValue

        let existing = try sql.query(
            """
            SELECT red_balls, blue_balls, kl8_play_type, digit3_play_type, red_dan_balls, blue_dan_balls, is_dlt_addition
            FROM user_predictions WHERE quarantined = 0 AND lottery_type = ? AND target_issue = ?
            """,
            [.text(record.lotteryType.rawValue), .text(record.targetIssue)]
        )
        let duplicated = existing.contains { row in
            let rawReds = parseBalls(row["red_balls"])
            let reds = keepOrder ? rawReds : rawReds.sorted()
            let blues = parseBalls(row["blue_balls"]).sorted()
            let redDans = parseBalls(row["red_dan_balls"]).sorted()
            let blueDans = parseBalls(row["blue_dan_balls"]).sorted()
            let addFlag = (row["is_dlt_addition"].flatMap { Int($0) } ?? 0) == 1
            return reds == targetReds
                && blues == targetBlues
                && redDans == targetRedDans
                && blueDans == targetBlueDans
                && row["kl8_play_type"] == targetPlay
                && row["digit3_play_type"] == targetDigit3Play
                && addFlag == record.isDltAddition
        }
        if duplicated {
            throw RuleViolation("第 \(record.targetIssue) 期已存在相同号码方案，请勿重复保存")
        }
    }

    /// 删除单条预测记录，并联动清理其 USER_FINAL 归档条目与结算记录（AI_ORIGINAL 与 LOCAL_CANDIDATE 不受影响）。
    public static func deletePrediction(_ sql: ArchiveSql, _ id: Int64) throws -> Bool {
        guard let row = try sql.query(
            "SELECT id, archive_entry_id FROM user_predictions WHERE id = ?",
            [.integer(id)]
        ).first else { return false }

        var entryIds: [String] = []
        if let archiveEntryId = row["archive_entry_id"], !archiveEntryId.isBlankText {
            entryIds.append(archiveEntryId)
        }
        if let linked = try? sql.query(
            "SELECT id FROM recommendation_entries WHERE stage = 'USER_FINAL' AND prediction_id = ?",
            [.integer(id)]
        ) {
            for entry in linked {
                if let entryId = entry["id"], !entryIds.contains(entryId) { entryIds.append(entryId) }
            }
        }

        try cleanupUserFinalEntries(sql, entryIds)
        try sql.execute("DELETE FROM user_predictions WHERE id = ?", [.integer(id)])
        return true
    }

    /// 清空指定彩种（或全部）预测记录，并联动清理其 USER_FINAL 归档条目与结算记录。
    public static func clearPredictions(_ sql: ArchiveSql, _ type: LotteryType?) throws -> Bool {
        let rows: [SQLiteRow]
        if let type {
            rows = try sql.query(
                "SELECT id, archive_entry_id FROM user_predictions WHERE lottery_type = ?",
                [.text(type.rawValue)]
            )
        } else {
            rows = try sql.query("SELECT id, archive_entry_id FROM user_predictions")
        }

        var entryIds: [String] = []
        var predictionIds: [Int64] = []
        for row in rows {
            if let id = row.int64("id") { predictionIds.append(id) }
            if let archiveEntryId = row["archive_entry_id"],
               !archiveEntryId.isBlankText,
               !entryIds.contains(archiveEntryId) {
                entryIds.append(archiveEntryId)
            }
        }

        if !predictionIds.isEmpty {
            let placeholders = Array(repeating: "?", count: predictionIds.count).joined(separator: ",")
            if let linked = try? sql.query(
                "SELECT id FROM recommendation_entries WHERE stage = 'USER_FINAL' AND prediction_id IN (\(placeholders))",
                predictionIds.map { .integer($0) }
            ) {
                for entry in linked {
                    if let entryId = entry["id"], !entryIds.contains(entryId) { entryIds.append(entryId) }
                }
            }
        }

        try cleanupUserFinalEntries(sql, entryIds)
        if let type {
            try sql.execute("DELETE FROM user_predictions WHERE lottery_type = ?", [.text(type.rawValue)])
        } else {
            try sql.execute("DELETE FROM user_predictions")
        }
        return true
    }

    private static func cleanupUserFinalEntries(_ sql: ArchiveSql, _ entryIds: [String]) throws {
        if entryIds.isEmpty { return }
        for entryId in entryIds {
            try sql.execute("DELETE FROM archive_evaluations WHERE subject_id = ?", [.text(entryId)])
            try sql.execute(
                "DELETE FROM recommendation_entries WHERE id = ? AND stage = 'USER_FINAL'",
                [.text(entryId)]
            )
        }
    }

    private static func parseBalls(_ raw: String?) -> [Int] {
        guard let raw, !raw.isBlankText else { return [] }
        return raw.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }
}
