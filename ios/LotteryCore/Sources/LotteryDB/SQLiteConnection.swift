import Foundation
import CSQLite
import LotteryCore

public enum LotteryDB {
    public static let schemaVersion = 6
    public static let archiveFileName = "user_predictions.db"
}

/// SQLITE_TRANSIENT 在 C 里是宏，Swift 无法直接导入。
private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// 绑定参数。整数与浮点分开绑定，避免依赖 SQLite 的类型亲和性推断。
public enum SQLiteValue {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)

    public static func of(_ value: Int?) -> SQLiteValue { value.map { .integer(Int64($0)) } ?? .null }
    public static func of(_ value: Int64?) -> SQLiteValue { value.map { .integer($0) } ?? .null }
    public static func of(_ value: Double?) -> SQLiteValue { value.map { .real($0) } ?? .null }
    public static func of(_ value: Float?) -> SQLiteValue { value.map { .real(Double($0)) } ?? .null }
    public static func of(_ value: String?) -> SQLiteValue { value.map { .text($0) } ?? .null }
    public static func of(_ value: Bool?) -> SQLiteValue { value.map { .integer($0 ? 1 : 0) } ?? .null }
}

public struct SQLiteError: Error, LocalizedError {
    public let code: Int32
    public let message: String
    public let sql: String

    public var errorDescription: String? { "数据库操作失败(\(code))：\(message)" }
}

/// 查询结果行。保留列顺序；SQL NULL 与列不存在都返回 nil（与 Android `Map<String, String?>` 的取值语义一致）。
public struct SQLiteRow: Equatable {
    public private(set) var keys: [String]
    private var storage: [String: String]

    init(keys: [String], storage: [String: String]) {
        self.keys = keys
        self.storage = storage
    }

    public subscript(key: String) -> String? { storage[key] }

    public func has(_ key: String) -> Bool { keys.contains(key) }

    public var values: [String?] { keys.map { storage[$0] } }

    public var pairs: [(key: String, value: String?)] { keys.map { ($0, storage[$0]) } }

    /// 非空字段取值；字段缺失或为 NULL 时抛业务错误，避免静默当成空串。
    public func required(_ key: String) throws -> String {
        guard let value = storage[key] else { throw RuleViolation("数据库记录缺少字段 \(key)") }
        return value
    }

    public func int(_ key: String) -> Int? { storage[key].flatMap { Int($0) } }
    public func int64(_ key: String) -> Int64? { storage[key].flatMap { Int64($0) } }
    public func double(_ key: String) -> Double? { storage[key].flatMap { Double($0) } }
    public func bool(_ key: String) -> Bool? { storage[key].map { $0 == "1" } }

    /// 追加或覆盖字段（归档核验时给收集批次补上 stage/kind 等派生列）。
    public func merging(_ extra: [(String, String?)]) -> SQLiteRow {
        var keys = self.keys
        var storage = self.storage
        for (key, value) in extra {
            if !keys.contains(key) { keys.append(key) }
            if let value { storage[key] = value } else { storage.removeValue(forKey: key) }
        }
        return SQLiteRow(keys: keys, storage: storage)
    }

    public func filterKeys(_ allowed: Set<String>) -> SQLiteRow {
        let keys = self.keys.filter { allowed.contains($0) }
        var storage: [String: String] = [:]
        for key in keys { storage[key] = self.storage[key] }
        return SQLiteRow(keys: keys, storage: storage)
    }

    public static func == (lhs: SQLiteRow, rhs: SQLiteRow) -> Bool {
        lhs.keys == rhs.keys && lhs.storage == rhs.storage
    }
}

/// 归档 Store 依赖的最小 SQL 抽象（对应 Android 的 `ArchiveSql`）。
public protocol ArchiveSql {
    func execute(_ sql: String, _ args: [SQLiteValue]) throws
    func query(_ sql: String, _ args: [SQLiteValue]) throws -> [SQLiteRow]
    func transaction<T>(_ block: () throws -> T) throws -> T
}

public extension ArchiveSql {
    /// 无参数语句的便捷重载（协议要求本身不能声明默认参数）。
    func execute(_ sql: String) throws { try execute(sql, []) }
    func query(_ sql: String) throws -> [SQLiteRow] { try query(sql, []) }
}

/// SQLite 薄封装：只提供业务需要的 prepare/step、事务与版本号读写。
public final class SQLiteConnection: ArchiveSql {
    private var handle: OpaquePointer?
    private var depth = 0
    public let path: String

    public init(path: String) throws {
        var database: OpaquePointer?
        let status = sqlite3_open_v2(path, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard status == SQLITE_OK, let opened = database else {
            let message = database.map { String(cString: sqlite3_errmsg($0)) } ?? "无法打开数据库"
            if let database { sqlite3_close(database) }
            throw SQLiteError(code: status, message: message, sql: "open \(path)")
        }
        sqlite3_busy_timeout(opened, 5000)
        self.handle = opened
        self.path = path
    }

    deinit { close() }

    public var isOpen: Bool { handle != nil }

    public var inTransaction: Bool { depth > 0 }

    public var lastInsertRowId: Int64 {
        guard let handle else { return 0 }
        return sqlite3_last_insert_rowid(handle)
    }

    public var changes: Int32 {
        guard let handle else { return 0 }
        return sqlite3_changes(handle)
    }

    public func close() {
        if let handle { sqlite3_close(handle) }
        handle = nil
    }

    public func userVersion() throws -> Int32 {
        guard let row = try query("PRAGMA user_version").first else { return 0 }
        return Int32(row["user_version"] ?? "") ?? 0
    }

    public func setUserVersion(_ value: Int32) throws {
        try execute("PRAGMA user_version=\(value)")
    }

    public func tableColumns(_ table: String) throws -> Set<String> {
        Set(try query("PRAGMA table_info(\(table))").compactMap { $0["name"] })
    }

    public func execute(_ sql: String, _ args: [SQLiteValue]) throws {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        try bind(args, to: statement, sql: sql)
        var status = sqlite3_step(statement)
        while status == SQLITE_ROW { status = sqlite3_step(statement) }
        guard status == SQLITE_DONE else { throw failure(status, sql: sql) }
    }

    public func query(_ sql: String, _ args: [SQLiteValue]) throws -> [SQLiteRow] {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        try bind(args, to: statement, sql: sql)
        let columnCount = Int(sqlite3_column_count(statement))
        var names: [String] = []
        for index in 0..<columnCount {
            if let name = sqlite3_column_name(statement, Int32(index)) {
                names.append(String(cString: name))
            } else {
                names.append("column\(index)")
            }
        }
        var rows: [SQLiteRow] = []
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_ROW {
                var storage: [String: String] = [:]
                for index in 0..<columnCount {
                    let column = Int32(index)
                    guard sqlite3_column_type(statement, column) != SQLITE_NULL,
                          let text = sqlite3_column_text(statement, column) else { continue }
                    let length = Int(sqlite3_column_bytes(statement, column))
                    storage[names[index]] = String(
                        decoding: UnsafeBufferPointer(start: text, count: length),
                        as: UTF8.self
                    )
                }
                rows.append(SQLiteRow(keys: names, storage: storage))
            } else if status == SQLITE_DONE {
                break
            } else {
                throw failure(status, sql: sql)
            }
        }
        return rows
    }

    /// 事务可嵌套：内层直接执行，由最外层统一提交或回滚（与 Android `inTransaction()` 语义一致）。
    public func transaction<T>(_ block: () throws -> T) throws -> T {
        if depth > 0 { return try block() }
        try execute("BEGIN IMMEDIATE")
        depth += 1
        do {
            let result = try block()
            depth -= 1
            try execute("COMMIT")
            return result
        } catch {
            depth -= 1
            try? execute("ROLLBACK")
            throw error
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        guard let handle else {
            throw SQLiteError(code: SQLITE_MISUSE, message: "数据库连接已关闭", sql: sql)
        }
        var statement: OpaquePointer?
        let status = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard status == SQLITE_OK, let prepared = statement else {
            let message = String(cString: sqlite3_errmsg(handle))
            if let statement { sqlite3_finalize(statement) }
            throw SQLiteError(code: status, message: message, sql: sql)
        }
        return prepared
    }

    private func bind(_ args: [SQLiteValue], to statement: OpaquePointer, sql: String) throws {
        for (index, value) in args.enumerated() {
            let position = Int32(index + 1)
            let status: Int32
            switch value {
            case .null:
                status = sqlite3_bind_null(statement, position)
            case .integer(let number):
                status = sqlite3_bind_int64(statement, position, number)
            case .real(let number):
                status = sqlite3_bind_double(statement, position, number)
            case .text(let text):
                status = text.withCString { pointer in
                    sqlite3_bind_text(statement, position, pointer, -1, sqliteTransient)
                }
            }
            guard status == SQLITE_OK else { throw failure(status, sql: sql) }
        }
    }

    private func failure(_ status: Int32, sql: String) -> SQLiteError {
        let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "未知错误"
        return SQLiteError(code: status, message: message, sql: sql)
    }
}
