import Foundation
import LotteryCore

/// 开奖历史数据访问对象（每个彩种一个独立库文件）。
public final class LotteryDao {
    private let database: LotteryDatabase

    public init(_ database: LotteryDatabase) {
        self.database = database
    }

    /// 获取指定彩种的全部开奖记录；`asc` 为 true 时按开奖日期/期号升序（计算遗漏需要升序）。
    public func getAllRecords(_ type: LotteryType, asc: Bool = false) throws -> [LotteryRecord] {
        let db = try database.drawConnection(for: type)
        let order = asc ? "draw_date ASC, issue ASC" : "draw_date DESC, issue DESC"
        return try db.query("SELECT * FROM lottery_results ORDER BY \(order)").map { parseRecord(type, $0) }
    }

    /// 按期号集合批量查询（分批 IN 查询，避免 N+1）。
    public func getRecordsByIssues(_ type: LotteryType, _ issues: [String]) throws -> [String: LotteryRecord] {
        var seen = Set<String>()
        var distinctIssues: [String] = []
        for issue in issues where !issue.isBlankText && seen.insert(issue).inserted {
            distinctIssues.append(issue)
        }
        if distinctIssues.isEmpty { return [:] }
        let db = try database.drawConnection(for: type)
        var result: [String: LotteryRecord] = [:]
        let batchSize = 100
        var index = 0
        while index < distinctIssues.count {
            let batch = Array(distinctIssues[index..<min(index + batchSize, distinctIssues.count)])
            let placeholders = Array(repeating: "?", count: batch.count).joined(separator: ",")
            let rows = try db.query(
                "SELECT * FROM lottery_results WHERE issue IN (\(placeholders))",
                batch.map { .text($0) }
            )
            for row in rows {
                let record = parseRecord(type, row)
                result[record.issue] = record
            }
            index += batchSize
        }
        return result
    }

    public func getRecordByIssue(_ type: LotteryType, _ issue: String) throws -> LotteryRecord? {
        let db = try database.drawConnection(for: type)
        guard let row = try db.query("SELECT * FROM lottery_results WHERE issue = ?", [.text(issue)]).first else {
            return nil
        }
        return parseRecord(type, row)
    }

    /// 插入或更新单条开奖记录（用于网络同步）。
    public func insertOrUpdateRecord(_ type: LotteryType, _ record: LotteryRecord) throws -> Bool {
        let db = try database.drawConnection(for: type)
        let fields = contentValues(type, record)
        let assignments = fields.map { "\($0.0)=?" }.joined(separator: ",")
        try db.execute(
            "UPDATE lottery_results SET \(assignments) WHERE issue = ?",
            fields.map { $0.1 } + [.text(record.issue)]
        )
        if db.changes > 0 { return true }
        return try insert(db, fields)
    }

    /// 批量事务写入（用于全量历史同步）。
    public func batchInsertOrUpdateRecords(_ type: LotteryType, _ records: [LotteryRecord]) throws -> Int {
        if records.isEmpty { return 0 }
        let db = try database.drawConnection(for: type)
        var count = 0
        try db.transaction {
            for record in records {
                let fields = contentValues(type, record)
                let assignments = fields.map { "\($0.0)=?" }.joined(separator: ",")
                try db.execute(
                    "UPDATE lottery_results SET \(assignments) WHERE issue = ?",
                    fields.map { $0.1 } + [.text(record.issue)]
                )
                if db.changes > 0 {
                    count += 1
                } else if try insert(db, fields) {
                    count += 1
                }
            }
        }
        return count
    }

    private func insert(_ db: SQLiteConnection, _ fields: [(String, SQLiteValue)]) throws -> Bool {
        let columns = fields.map { $0.0 }.joined(separator: ",")
        let placeholders = Array(repeating: "?", count: fields.count).joined(separator: ",")
        try db.execute("INSERT INTO lottery_results (\(columns)) VALUES (\(placeholders))", fields.map { $0.1 })
        return db.lastInsertRowId > 0
    }

    private func contentValues(_ type: LotteryType, _ record: LotteryRecord) -> [(String, SQLiteValue)] {
        var fields: [(String, SQLiteValue)] = [
            ("issue", .text(record.issue)),
            ("draw_date", .text(record.drawDate)),
            ("region", .text(record.region))
        ]
        func red(_ index: Int) -> SQLiteValue {
            .integer(Int64(index < record.redBalls.count ? record.redBalls[index] : 0))
        }
        switch type {
        case .SSQ:
            for index in 0..<6 { fields.append(("red_\(index + 1)", red(index))) }
            fields.append(("blue", .integer(Int64(record.blueBalls.first ?? 0))))
            fields.append(("has_fuyun_prize", .integer(record.hasFuyunPrize ? 1 : 0)))
        case .DLT:
            for index in 0..<5 { fields.append(("red_\(index + 1)", red(index))) }
            fields.append(("blue_1", .integer(Int64(record.blueBalls.count > 0 ? record.blueBalls[0] : 0))))
            fields.append(("blue_2", .integer(Int64(record.blueBalls.count > 1 ? record.blueBalls[1] : 0))))
        case .KL8:
            for index in 0..<20 { fields.append(("red_\(index + 1)", red(index))) }
        case .FC3D, .PL3:
            for index in 0..<3 { fields.append(("red_\(index + 1)", red(index))) }
        case .PL5:
            for index in 0..<5 { fields.append(("red_\(index + 1)", red(index))) }
        }
        return fields
    }

    private func parseRecord(_ type: LotteryType, _ row: SQLiteRow) -> LotteryRecord {
        var redBalls: [Int] = []
        var blueBalls: [Int] = []
        switch type {
        case .SSQ:
            for index in 1...6 { redBalls.append(row.int("red_\(index)") ?? 0) }
            blueBalls.append(row.int("blue") ?? 0)
        case .DLT:
            for index in 1...5 { redBalls.append(row.int("red_\(index)") ?? 0) }
            blueBalls.append(row.int("blue_1") ?? 0)
            blueBalls.append(row.int("blue_2") ?? 0)
        case .KL8:
            for index in 1...20 { redBalls.append(row.int("red_\(index)") ?? 0) }
        case .FC3D, .PL3:
            for index in 1...3 { redBalls.append(row.int("red_\(index)") ?? 0) }
        case .PL5:
            for index in 1...5 { redBalls.append(row.int("red_\(index)") ?? 0) }
        }
        return LotteryRecord(
            issue: row["issue"] ?? "",
            drawDate: row["draw_date"] ?? "",
            redBalls: type.keepRedOrder ? redBalls : redBalls.sorted(),
            blueBalls: blueBalls.sorted(),
            region: row["region"] ?? "",
            hasFuyunPrize: row.bool("has_fuyun_prize") ?? false
        )
    }
}
