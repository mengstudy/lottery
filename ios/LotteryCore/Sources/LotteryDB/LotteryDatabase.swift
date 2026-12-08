import Foundation
import LotteryCore

/// 数据库打开与迁移入口（对应 Android `DatabaseHelper`）。
/// 每个库文件一个连接，进程内缓存；打开时幂等补表、补列并写入版本号。
public final class LotteryDatabase {
    private let directory: URL
    private var cache: [String: SQLiteConnection] = [:]
    private let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
    }

    /// 开奖库（按彩种分库）。
    public func drawConnection(for type: LotteryType) throws -> SQLiteConnection {
        try connection(type.dbName)
    }

    /// 预测与记忆归档库。
    public func archiveConnection() throws -> SQLiteConnection {
        try connection(LotteryDB.archiveFileName)
    }

    public func connection(_ fileName: String) throws -> SQLiteConnection {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[fileName], cached.isOpen { return cached }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let connection = try SQLiteConnection(path: directory.appendingPathComponent(fileName).path)
        do {
            try migrate(connection, fileName: fileName)
        } catch {
            connection.close()
            throw error
        }
        cache[fileName] = connection
        return connection
    }

    public func closeAll() {
        lock.lock()
        defer { lock.unlock() }
        for connection in cache.values { connection.close() }
        cache.removeAll()
    }

    private func migrate(_ db: SQLiteConnection, fileName: String) throws {
        let isArchive = fileName == LotteryDB.archiveFileName
        if isArchive { try db.execute("PRAGMA foreign_keys=ON") }
        let supported = Int32(isArchive ? PredictionSchema.VERSION : 1)
        let current = try db.userVersion()
        try requireRule(current <= supported, "数据库版本高于当前程序，拒绝降级打开")
        try db.transaction {
            try ensureTablesExist(db, fileName: fileName)
            if isArchive {
                for statement in PredictionSchema.upgrades(existingColumns: try db.tableColumns("user_predictions")) {
                    try db.execute(statement)
                }
                for statement in MemoryArchiveSchema.statements { try db.execute(statement) }
                for table in MemoryArchiveSchema.tables {
                    for statement in MemoryArchiveSchema.upgrades(table: table, columns: try db.tableColumns(table)) {
                        try db.execute(statement)
                    }
                }
                try db.execute(PredictionSchema.QUARANTINE_INVALID_TYPES)
            }
            try db.setUserVersion(supported)
        }
    }

    private func ensureTablesExist(_ db: SQLiteConnection, fileName: String) throws {
        switch fileName {
        case "lottery.db":
            // 双色球 SSQ
            try db.execute("""
            CREATE TABLE IF NOT EXISTS lottery_results (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                issue TEXT UNIQUE NOT NULL,
                red_1 INTEGER NOT NULL,
                red_2 INTEGER NOT NULL,
                red_3 INTEGER NOT NULL,
                red_4 INTEGER NOT NULL,
                red_5 INTEGER NOT NULL,
                red_6 INTEGER NOT NULL,
                blue INTEGER NOT NULL,
                draw_date DATE NOT NULL,
                region TEXT,
                has_fuyun_prize INTEGER DEFAULT 0
            );
            """)
            if !try db.tableColumns("lottery_results").contains("has_fuyun_prize") {
                try db.execute("ALTER TABLE lottery_results ADD COLUMN has_fuyun_prize INTEGER DEFAULT 0")
            }
            try db.execute("CREATE INDEX IF NOT EXISTS idx_ssq_issue ON lottery_results(issue);")
            try db.execute("CREATE INDEX IF NOT EXISTS idx_ssq_draw_date ON lottery_results(draw_date);")
        case "dlt_lottery.db":
            // 大乐透 DLT
            try db.execute("""
            CREATE TABLE IF NOT EXISTS lottery_results (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                issue TEXT UNIQUE NOT NULL,
                red_1 INTEGER NOT NULL,
                red_2 INTEGER NOT NULL,
                red_3 INTEGER NOT NULL,
                red_4 INTEGER NOT NULL,
                red_5 INTEGER NOT NULL,
                blue_1 INTEGER NOT NULL,
                blue_2 INTEGER NOT NULL,
                draw_date DATE NOT NULL,
                region TEXT
            );
            """)
            try db.execute("CREATE INDEX IF NOT EXISTS idx_dlt_issue ON lottery_results(issue);")
            try db.execute("CREATE INDEX IF NOT EXISTS idx_dlt_draw_date ON lottery_results(draw_date);")
        case "kl8_lottery.db":
            // 快乐8 KL8
            let redColumns = (1...20).map { "red_\($0) INTEGER NOT NULL" }.joined(separator: ", ")
            try db.execute("""
            CREATE TABLE IF NOT EXISTS lottery_results (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                issue TEXT UNIQUE NOT NULL,
                \(redColumns),
                draw_date DATE NOT NULL,
                region TEXT
            );
            """)
            try db.execute("CREATE INDEX IF NOT EXISTS idx_kl8_issue ON lottery_results(issue);")
            try db.execute("CREATE INDEX IF NOT EXISTS idx_kl8_draw_date ON lottery_results(draw_date);")
        case "fc3d_lottery.db":
            // 福彩3D FC3D
            try db.execute("""
            CREATE TABLE IF NOT EXISTS lottery_results (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                issue TEXT UNIQUE NOT NULL,
                red_1 INTEGER NOT NULL,
                red_2 INTEGER NOT NULL,
                red_3 INTEGER NOT NULL,
                draw_date DATE NOT NULL,
                region TEXT
            );
            """)
            try db.execute("CREATE INDEX IF NOT EXISTS idx_fc3d_issue ON lottery_results(issue);")
            try db.execute("CREATE INDEX IF NOT EXISTS idx_fc3d_draw_date ON lottery_results(draw_date);")
        case "pl3_lottery.db":
            // 排列3 PL3
            try db.execute("""
            CREATE TABLE IF NOT EXISTS lottery_results (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                issue TEXT UNIQUE NOT NULL,
                red_1 INTEGER NOT NULL,
                red_2 INTEGER NOT NULL,
                red_3 INTEGER NOT NULL,
                draw_date DATE NOT NULL,
                region TEXT
            );
            """)
            try db.execute("CREATE INDEX IF NOT EXISTS idx_pl3_issue ON lottery_results(issue);")
            try db.execute("CREATE INDEX IF NOT EXISTS idx_pl3_draw_date ON lottery_results(draw_date);")
        case "pl5_lottery.db":
            // 排列5 PL5
            try db.execute("""
            CREATE TABLE IF NOT EXISTS lottery_results (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                issue TEXT UNIQUE NOT NULL,
                red_1 INTEGER NOT NULL,
                red_2 INTEGER NOT NULL,
                red_3 INTEGER NOT NULL,
                red_4 INTEGER NOT NULL,
                red_5 INTEGER NOT NULL,
                draw_date DATE NOT NULL,
                region TEXT
            );
            """)
            try db.execute("CREATE INDEX IF NOT EXISTS idx_pl5_issue ON lottery_results(issue);")
            try db.execute("CREATE INDEX IF NOT EXISTS idx_pl5_draw_date ON lottery_results(draw_date);")
        case LotteryDB.archiveFileName:
            // 用户预测与选号策略记录库
            try db.execute("""
            CREATE TABLE IF NOT EXISTS user_predictions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                lottery_type TEXT NOT NULL,
                target_issue TEXT NOT NULL,
                red_balls TEXT NOT NULL,
                blue_balls TEXT NOT NULL,
                strategy TEXT NOT NULL,
                created_at TEXT NOT NULL,
                note TEXT
            );
            """)
            try db.execute("CREATE INDEX IF NOT EXISTS idx_pred_type_issue ON user_predictions(lottery_type, target_issue);")
            try db.execute("CREATE INDEX IF NOT EXISTS idx_pred_id ON user_predictions(id);")
        default:
            break
        }
    }
}
