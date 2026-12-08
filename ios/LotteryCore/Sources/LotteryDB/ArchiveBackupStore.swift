import Foundation
import LotteryCore

/// 业务档案导出与迁移恢复。
///
/// 安全边界：
/// 1. 只导出/恢复预测记录与记忆归档业务表，绝不涉及 AI 密钥、凭证偏好与本地日志；
/// 2. 导入前强制校验格式、版本与结构；写入全程处于单一 SQLite 事务，异常自动回滚。
public final class ArchiveBackupStore {
    public static let FORMAT_ID = "lottery-archive-backup"
    public static let BACKUP_VERSION = 1

    /// 严格白名单：只允许业务表。
    static let tableColumns: [(table: String, columns: [String])] = [
        ("collected_batches", [
            "id", "lottery_type", "target_issue", "origin", "source_label", "created_at_epoch",
            "snapshot_hash", "parser_version", "raw_text", "groups_json", "declared_kind",
            "play_type", "timing_status", "timing_evidence", "baseline_seed", "evaluation_protocol"
        ]),
        ("ai_request_archive", [
            "id", "session_id", "lottery_type", "target_issue", "origin", "status",
            "timing_status", "timing_evidence", "created_at_epoch", "response_at_epoch", "updated_at_epoch",
            "provider_name", "endpoint_host", "model_name", "temperature", "requested_count",
            "parsed_count", "accepted_count", "collection_batch_id", "facts_json", "prompt_version",
            "rule_version", "rejection_json", "finish_reason", "failure_category", "baseline_seed", "evaluation_protocol"
        ]),
        ("ai_archive_payload", [
            "run_id", "raw_prompt", "raw_response", "prompt_truncated", "response_truncated"
        ]),
        ("recommendation_entries", [
            "id", "run_id", "parent_entry_id", "collection_batch_id", "lottery_type", "target_issue",
            "stage", "origin", "ordinal", "accepted_index", "red_json", "blue_json", "kind",
            "play_type", "blue_source", "rejection_reason", "raw_line", "timing_status", "timing_evidence",
            "created_at_epoch", "response_at_epoch", "edited_at_epoch", "confirmed_at_epoch",
            "prediction_id", "strategy_id", "candidate_id", "baseline_order", "baseline_seed",
            "evaluation_protocol", "policy_key"
        ]),
        ("user_predictions", [
            "id", "lottery_type", "target_issue", "red_balls", "blue_balls", "strategy", "created_at",
            "note", "prediction_kind", "kl8_play_type", "blue_source", "created_at_epoch",
            "quarantined", "archive_entry_id"
        ]),
        ("archive_draw_heads", [
            "lottery_type", "issue", "draw_revision", "rule_version", "source_digest", "updated_at_epoch"
        ]),
        ("archive_evaluations", [
            "subject_id", "lottery_type", "issue", "draw_revision", "rule_version", "track", "kind",
            "play_type", "red_count", "blue_count", "strategy_id", "policy_key", "run_id",
            "timing_status", "origin", "red_hits", "blue_hits", "expected_red", "expected_blue",
            "random_red", "random_blue", "constrained_red", "constrained_blue", "constrained_samples",
            "pool_red", "pool_blue", "prospective", "accepted", "numbers_hash", "evaluated_at_epoch"
        ]),
        ("archive_source_versions", [
            "lottery_type", "issue", "version"
        ]),
        ("archive_policy_state", [
            "lottery_type", "policy_key", "history_periods", "as_of_issue", "weights_json",
            "evidence_digest", "status", "policy_version"
        ])
    ]

    static let integerColumns: Set<String> = [
        "created_at_epoch", "response_at_epoch", "updated_at_epoch", "edited_at_epoch",
        "confirmed_at_epoch", "evaluated_at_epoch", "baseline_seed", "requested_count",
        "parsed_count", "accepted_count", "prompt_truncated", "response_truncated",
        "ordinal", "accepted_index", "prediction_id", "baseline_order", "quarantined",
        "red_count", "blue_count", "red_hits", "blue_hits", "constrained_samples",
        "prospective", "accepted", "version", "history_periods"
    ]

    static let realColumns: Set<String> = [
        "temperature", "expected_red", "expected_blue", "random_red", "random_blue",
        "constrained_red", "constrained_blue", "pool_red", "pool_blue"
    ]

    static func isIntegerColumn(_ tableName: String, _ column: String) -> Bool {
        integerColumns.contains(column) || (tableName == "user_predictions" && column == "id")
    }

    private let sql: ArchiveSql

    public init(_ sql: ArchiveSql) {
        self.sql = sql
    }

    /// 导出全部预测与记忆归档为 JSON（不含任何 API Key 或凭证）。
    public func exportJson(nowEpoch: Int64) throws -> String {
        var root = JSONObject()
        root["format"] = .string(ArchiveBackupStore.FORMAT_ID)
        root["backup_version"] = .integer(Int64(ArchiveBackupStore.BACKUP_VERSION))
        root["db_schema_version"] = .integer(Int64(PredictionSchema.VERSION))
        root["exported_at_epoch"] = .integer(nowEpoch)
        root["excludes_credentials"] = .bool(true)
        var tables = JSONObject()
        for (table, columns) in ArchiveBackupStore.tableColumns {
            let rows = try sql.query("SELECT \(columns.joined(separator: ",")) FROM \(table)")
            var items: [JSONValue] = []
            for row in rows {
                var object = JSONObject()
                for column in columns {
                    guard let raw = row[column] else {
                        object[column] = .null
                        continue
                    }
                    if ArchiveBackupStore.isIntegerColumn(table, column) {
                        object[column] = .integer(Int64(raw) ?? 0)
                    } else if ArchiveBackupStore.realColumns.contains(column) {
                        object[column] = .number(Double(raw) ?? 0)
                    } else {
                        object[column] = .string(raw)
                    }
                }
                items.append(.object(object))
            }
            tables[table] = .array(items)
        }
        root["tables"] = .object(tables)
        return JSONWriter.string(from: .object(root))
    }

    /// 解析并校验备份摘要，供 UI 在覆盖恢复前展示确认信息。
    public func inspectBackup(_ jsonText: String) throws -> ArchiveBackupSummary {
        let root = try parseAndValidateRoot(jsonText)
        guard let tables = root["tables"]?.asObject else { throw RuleViolation("备份缺少数据表内容") }
        return ArchiveBackupSummary(
            format: root["format"]?.asString ?? "",
            backupVersion: root["backup_version"]?.asInt ?? 0,
            dbSchemaVersion: root["db_schema_version"]?.asInt ?? 0,
            exportedAtEpoch: root["exported_at_epoch"]?.asInt64 ?? 0,
            predictionCount: tables["user_predictions"]?.asArray?.count ?? 0,
            collectionBatchCount: tables["collected_batches"]?.asArray?.count ?? 0,
            aiRunCount: tables["ai_request_archive"]?.asArray?.count ?? 0,
            entryCount: tables["recommendation_entries"]?.asArray?.count ?? 0,
            excludesCredentials: true
        )
    }

    /// 事务原子恢复：按外键依赖顺序清理并重建，任何错误自动回滚。
    public func restoreFromJson(_ jsonText: String) throws -> ArchiveBackupRestoreResult {
        let root = try parseAndValidateRoot(jsonText)
        guard let tables = root["tables"]?.asObject else { throw RuleViolation("备份缺少数据表内容") }
        return try sql.transaction {
            // 1. 子表 -> 父表顺序清空
            try sql.execute("DELETE FROM user_predictions")
            try sql.execute("DELETE FROM archive_evaluations")
            try sql.execute("DELETE FROM archive_draw_heads")
            try sql.execute("DELETE FROM archive_policy_state")
            try sql.execute("DELETE FROM ai_archive_payload")
            try sql.execute("UPDATE recommendation_entries SET parent_entry_id = NULL")
            try sql.execute("DELETE FROM recommendation_entries")
            try sql.execute("DELETE FROM ai_request_archive")
            try sql.execute("DELETE FROM collected_batches")
            try sql.execute("DELETE FROM archive_source_versions")

            // 2. 无自引用/外键上游的父表
            let batchCount = try insertTableRows(tables, "collected_batches")
            let runCount = try insertTableRows(tables, "ai_request_archive")
            try insertTableRows(tables, "ai_archive_payload")

            // 3. 父级优先插入 recommendation_entries（满足 parent_entry_id 自引用外键）
            let entryCount = try insertRecommendationEntriesTopologically(tables["recommendation_entries"]?.asArray)

            // 4. 预测记录及关联结算表
            let predictionCount = try insertTableRows(tables, "user_predictions")
            try insertTableRows(tables, "archive_draw_heads")
            try insertTableRows(tables, "archive_evaluations")
            try insertTableRows(tables, "archive_policy_state")

            // 5. 最后覆盖恢复 archive_source_versions，避免触发器改变原始版本号
            try sql.execute("DELETE FROM archive_source_versions")
            try insertTableRows(tables, "archive_source_versions")

            return ArchiveBackupRestoreResult(
                predictionCount: predictionCount,
                collectionBatchCount: batchCount,
                aiRunCount: runCount,
                entryCount: entryCount
            )
        }
    }

    private func parseAndValidateRoot(_ jsonText: String) throws -> JSONObject {
        try requireRule(!jsonText.isBlankText, "备份文件内容为空")
        guard let value = try? JSONParser.parse(jsonText) else {
            throw RuleViolation("备份文件不是有效的 JSON 格式")
        }
        guard let root = value.asObject else { throw RuleViolation("备份文件格式无效") }
        guard let format = root["format"]?.asString else {
            throw RuleViolation("不支持的备份文件类型，请选择本应用导出的 JSON 备份")
        }
        try requireRule(format == ArchiveBackupStore.FORMAT_ID, "不支持的备份文件类型，请选择本应用导出的 JSON 备份")
        guard let backupVersion = root["backup_version"]?.asInt else { throw RuleViolation("备份版本号缺失") }
        try requireRule(
            (1...ArchiveBackupStore.BACKUP_VERSION).contains(backupVersion),
            "备份版本(\(backupVersion))高于当前应用支持范围，请先升级应用"
        )
        guard let schemaVersion = root["db_schema_version"]?.asInt else { throw RuleViolation("数据库版本信息缺失") }
        try requireRule(
            schemaVersion <= PredictionSchema.VERSION,
            "备份数据库版本(\(schemaVersion))高于当前应用，无法降级恢复"
        )
        guard let tables = root["tables"]?.asObject else { throw RuleViolation("备份缺少数据表内容") }
        try requireRule(
            tables.has("user_predictions") && tables.has("collected_batches") && tables.has("ai_request_archive"),
            "备份关键业务表不完整，已中止恢复"
        )
        return root
    }

    private func insertTableRows(_ tables: JSONObject, _ tableName: String) throws -> Int {
        guard let rows = tables[tableName]?.asArray else { return 0 }
        guard let entry = ArchiveBackupStore.tableColumns.first(where: { $0.table == tableName }) else { return 0 }
        var count = 0
        for element in rows {
            guard let object = element.asObject else { throw RuleViolation("表 \(tableName) 包含无效记录行") }
            try insertSingleRow(tableName, entry.columns, object)
            count += 1
        }
        return count
    }

    private func insertRecommendationEntriesTopologically(_ rows: [JSONValue]?) throws -> Int {
        guard let rows, !rows.isEmpty else { return 0 }
        guard let entry = ArchiveBackupStore.tableColumns.first(where: { $0.table == "recommendation_entries" }) else {
            return 0
        }
        var remaining: [JSONObject] = []
        for element in rows {
            guard let object = element.asObject else { throw RuleViolation("recommendation_entries 包含无效记录行") }
            remaining.append(object)
        }
        var insertedIds = Set<String>()
        var count = 0
        while !remaining.isEmpty {
            var ready: [JSONObject] = []
            var rest: [JSONObject] = []
            for object in remaining {
                let parentValue = object["parent_entry_id"]
                if let parentValue, !parentValue.isNull {
                    if let parentId = parentValue.asString, insertedIds.contains(parentId) {
                        ready.append(object)
                    } else {
                        rest.append(object)
                    }
                } else {
                    ready.append(object)
                }
            }
            try requireRule(!ready.isEmpty, "推荐条目存在断链或循环父级引用，已回滚恢复")
            for object in ready {
                try insertSingleRow("recommendation_entries", entry.columns, object)
                if let id = object["id"]?.asString { insertedIds.insert(id) }
                count += 1
            }
            remaining = rest
        }
        return count
    }

    private func insertSingleRow(_ tableName: String, _ allowedColumns: [String], _ object: JSONObject) throws {
        let columns = allowedColumns.filter { object.has($0) }
        if columns.isEmpty { return }
        let values = columns.map { jsonValueToSqlArg(tableName, $0, object[$0]) }
        let placeholders = Array(repeating: "?", count: columns.count).joined(separator: ",")
        try sql.execute(
            "INSERT INTO \(tableName) (\(columns.joined(separator: ","))) VALUES (\(placeholders))",
            values
        )
    }

    private func jsonValueToSqlArg(_ tableName: String, _ column: String, _ value: JSONValue?) -> SQLiteValue {
        guard let value, !value.isNull else { return .null }
        if ArchiveBackupStore.isIntegerColumn(tableName, column) { return .integer(value.asInt64 ?? 0) }
        if ArchiveBackupStore.realColumns.contains(column) { return .real(value.asDouble ?? 0) }
        if case .bool(let flag) = value { return .integer(flag ? 1 : 0) }
        return .text(value.asString ?? "")
    }
}
