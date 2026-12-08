import Foundation
import LotteryCore

/// 用户预测与实战选号数据访问对象。
public final class PredictionDao {
    private let connection: SQLiteConnection
    private let sql: ArchiveSql
    private let archive: SqlMemoryArchiveStore

    public init(connection: SQLiteConnection, archive: SqlMemoryArchiveStore) {
        self.connection = connection
        self.sql = connection
        self.archive = archive
    }

    /// 便捷构造：归档库 + 开奖库联动（结算与时间证据判定需要开奖数据）。
    public convenience init(database: LotteryDatabase) throws {
        let connection = try database.archiveConnection()
        let draws = LotteryDao(database)
        self.init(
            connection: connection,
            archive: SqlMemoryArchiveStore(
                connection,
                drawLookup: { type, issues in (try? draws.getRecordsByIssues(type, issues)) ?? [:] },
                knownDraw: { type, issue in (try? draws.getRecordByIssue(type, issue)) != nil }
            )
        )
    }

    public var archiveStore: SqlMemoryArchiveStore { archive }

    /// 插入一条预测选号记录，返回自增主键。
    public func insert(_ record: PredictionRecord) throws -> Int64 {
        try PredictionRules.validate(record)
        let normalized = record.normalizedForStorage()
        return try sql.transaction {
            try PredictionArchiveOps.assertNoDuplicate(sql, normalized)
            let entryId = try archive.confirm(normalized)
            let fields: [(String, SQLiteValue)] = [
                ("lottery_type", .text(normalized.lotteryType.rawValue)),
                ("target_issue", .text(normalized.targetIssue)),
                ("red_balls", .text(normalized.redBalls.map(String.init).joined(separator: ","))),
                ("blue_balls", .text(normalized.blueBalls.map(String.init).joined(separator: ","))),
                ("strategy", .text(normalized.strategy)),
                ("created_at", .text(normalized.createdAt)),
                ("note", .text(normalized.note)),
                ("prediction_kind", .text(normalized.kind.rawValue)),
                ("kl8_play_type", .of(normalized.kl8PlayType?.rawValue)),
                ("blue_source", .text(normalized.blueSource.rawValue)),
                ("created_at_epoch", .integer(normalized.createdAtEpoch)),
                ("archive_entry_id", .text(entryId)),
                ("digit3_play_type", .of(normalized.digit3PlayType?.rawValue)),
                ("red_dan_balls", .text(normalized.redDanBalls.map(String.init).joined(separator: ","))),
                ("blue_dan_balls", .text(normalized.blueDanBalls.map(String.init).joined(separator: ","))),
                ("is_dlt_addition", .integer(normalized.isDltAddition ? 1 : 0))
            ]
            let columns = fields.map { $0.0 }.joined(separator: ",")
            let placeholders = Array(repeating: "?", count: fields.count).joined(separator: ",")
            try sql.execute("INSERT INTO user_predictions (\(columns)) VALUES (\(placeholders))", fields.map { $0.1 })
            let id = connection.lastInsertRowId
            try sql.execute("UPDATE recommendation_entries SET prediction_id=? WHERE id=?", [.integer(id), .text(entryId)])
            return id
        }
    }

    /// 批量插入（全量事务）。
    public func insertAll(_ records: [PredictionRecord]) throws -> Int {
        try requireRule(!records.isEmpty, "没有待保存方案")
        return try sql.transaction {
            for record in records { _ = try insert(record) }
            return records.count
        }
    }

    public func delete(_ id: Int64) throws -> Bool {
        try sql.transaction { try PredictionArchiveOps.deletePrediction(sql, id) }
    }

    /// 清空指定彩种的所有记录；`type` 为 nil 时清空全部。
    public func clear(_ type: LotteryType? = nil) throws -> Bool {
        try sql.transaction { try PredictionArchiveOps.clearPredictions(sql, type) }
    }

    public func getCount(_ type: LotteryType? = nil) throws -> Int {
        let selection = "quarantined = 0" + (type == nil ? "" : " AND lottery_type = ?")
        let args: [SQLiteValue] = type.map { [.text($0.rawValue)] } ?? []
        let row = try sql.query("SELECT COUNT(*) AS n FROM user_predictions WHERE \(selection)", args).first
        return Int(row?["n"] ?? "") ?? 0
    }

    /// 分页查询（按 id 倒序），用于有限预览与懒加载。
    public func getPaged(_ type: LotteryType? = nil, limit: Int = 20, offset: Int = 0) throws -> [PredictionRecord] {
        try load(type, suffix: "LIMIT \(offset), \(limit)")
    }

    /// 查询全部记录（按 id 倒序）。
    public func getAll(_ type: LotteryType? = nil) throws -> [PredictionRecord] {
        try load(type, suffix: "")
    }

    private func load(_ type: LotteryType?, suffix: String) throws -> [PredictionRecord] {
        let selection = "quarantined = 0" + (type == nil ? "" : " AND lottery_type = ?")
        let args: [SQLiteValue] = type.map { [.text($0.rawValue)] } ?? []
        let rows = try sql.query(
            "SELECT * FROM user_predictions WHERE \(selection) ORDER BY id DESC \(suffix)",
            args
        )
        var list: [PredictionRecord] = []
        for row in rows {
            do {
                list.append(try parseRecord(row))
            } catch {
                // 损坏记录直接隔离，避免反复抛错影响列表可用性。
                if let id = row.int64("id") {
                    try? sql.execute("UPDATE user_predictions SET quarantined = 1 WHERE id = ?", [.integer(id)])
                }
            }
        }
        return list
    }

    private func parseRecord(_ row: SQLiteRow) throws -> PredictionRecord {
        let id = row.int64("id") ?? 0
        let typeRaw = try row.required("lottery_type")
        guard let lotteryType = LotteryType(rawValue: typeRaw) else { throw RuleViolation("未知彩种：\(typeRaw)") }
        let targetIssue = try row.required("target_issue")
        let redBalls = try parseBallList(try row.required("red_balls"))
        let blueRaw = try row.required("blue_balls")
        let blueBalls = blueRaw.isBlankText ? [] : try parseBallList(blueRaw)
        let strategy = try row.required("strategy")
        let createdAt = try row.required("created_at")
        let note = row["note"] ?? ""

        var digit3Play: Digit3PlayType? = nil
        if let raw = row["digit3_play_type"] {
            guard let play = Digit3PlayType(rawValue: raw) else { throw RuleViolation("损坏玩法数据") }
            digit3Play = play
        }
        let redDanBalls = try parseOptionalBallList(row["red_dan_balls"])
        let blueDanBalls = try parseOptionalBallList(row["blue_dan_balls"])
        let isDltAddition = row.bool("is_dlt_addition") ?? false

        let validReds: Bool
        if let digit3Play, lotteryType.isDigit3Type {
            validReds = digit3Play.matchesShape(reds: redBalls)
        } else {
            validReds = !redBalls.isEmpty
                && (lotteryType.allowDuplicateRed || Set(redBalls).count == redBalls.count)
                && redBalls.allSatisfy { lotteryType.redRange.contains($0) }
        }
        try requireRule(validReds, "损坏红球数据")
        try requireRule(
            Set(blueBalls).count == blueBalls.count
                && blueBalls.allSatisfy { lotteryType.maxBlueNumber >= 1 && (1...lotteryType.maxBlueNumber).contains($0) },
            "损坏蓝球数据"
        )

        guard let kind = PredictionKind(rawValue: try row.required("prediction_kind")) else {
            throw RuleViolation("损坏注型数据")
        }
        var kl8PlayType: Kl8PlayType? = nil
        if let raw = row["kl8_play_type"] {
            guard let play = Kl8PlayType(rawValue: raw) else { throw RuleViolation("损坏玩法数据") }
            kl8PlayType = play
        }
        guard let blueSource = BlueSource(rawValue: try row.required("blue_source")) else {
            throw RuleViolation("损坏蓝球来源数据")
        }

        return PredictionRecord(
            id: id,
            lotteryType: lotteryType,
            targetIssue: targetIssue,
            redBalls: redBalls,
            blueBalls: blueBalls,
            strategy: strategy,
            createdAt: createdAt,
            note: note,
            kind: kind,
            kl8PlayType: kl8PlayType,
            blueSource: blueSource,
            createdAtEpoch: row.int64("created_at_epoch") ?? 0,
            archiveEntryId: row["archive_entry_id"],
            digit3PlayType: digit3Play,
            redDanBalls: redDanBalls,
            blueDanBalls: blueDanBalls,
            isDltAddition: isDltAddition
        )
    }

    private func parseBallList(_ raw: String) throws -> [Int] {
        try raw.split(separator: ",").map { part in
            guard let value = Int(part.trimmingCharacters(in: .whitespaces)) else {
                throw RuleViolation("损坏号码数据")
            }
            return value
        }
    }

    private func parseOptionalBallList(_ raw: String?) throws -> [Int] {
        guard let raw, !raw.isBlankText else { return [] }
        return try parseBallList(raw)
    }
}

private extension PredictionRecord {
    /// 落库前归一化：非保序彩种红球排序、蓝球与胆码排序。
    func normalizedForStorage() -> PredictionRecord {
        let keepOrder = lotteryType.keepRedOrder && digit3PlayType?.isOrderInsensitive != true
        return PredictionRecord(
            id: id,
            lotteryType: lotteryType,
            targetIssue: targetIssue,
            redBalls: keepOrder ? redBalls : redBalls.sorted(),
            blueBalls: blueBalls.sorted(),
            strategy: strategy,
            createdAt: createdAt,
            note: note,
            kind: kind,
            kl8PlayType: kl8PlayType,
            blueSource: blueSource,
            createdAtEpoch: createdAtEpoch,
            archiveEntryId: archiveEntryId,
            archiveParentEntryId: archiveParentEntryId,
            collectionSnapshot: collectionSnapshot,
            archiveEditedAtEpoch: archiveEditedAtEpoch,
            digit3PlayType: digit3PlayType,
            redDanBalls: redDanBalls.sorted(),
            blueDanBalls: blueDanBalls.sorted(),
            isDltAddition: isDltAddition
        )
    }
}
