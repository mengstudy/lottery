import Foundation
import LotteryCore

/// 记忆归档存储契约（对应 Android `MemoryArchiveStore`）。
public protocol MemoryArchiveStore {
    func begin(_ start: ArchiveRunStart) throws
    func complete(_ id: String, _ result: AiRecommendationResult, at: Int64) throws -> [String]
    func finish(_ id: String, status: ArchiveRunStatus, at: Int64, category: String) throws
    func saveCollection(_ snapshot: CollectionSnapshot, at: Int64) throws -> String
    func recoverInterrupted(sessionId: String, at: Int64) throws
    func overview(_ type: LotteryType) throws -> MemoryArchiveOverview
    func detail(_ id: String) throws -> ArchiveRunDetail?
    func collection(_ id: String) throws -> ArchiveCollectionDetail?
    func settle(_ type: LotteryType, check: CancellationCheck) throws -> SettlementResult
    func performance(_ type: LotteryType, periods: Int, cutoffIssue: String?) throws -> PerformanceReport
    func learning(_ request: AiRecommendationRequest, _ options: AiMemoryOptions) throws -> LearningContext
    func reviewOptions(_ type: LotteryType, limit: Int) throws -> [IssueReviewOption]
    func issueReview(_ type: LotteryType, issue: String) throws -> IssueReviewDetail
    func exportBackupJson(nowEpoch: Int64) throws -> String
    func inspectBackup(_ jsonText: String) throws -> ArchiveBackupSummary
    func restoreBackupJson(_ jsonText: String) throws -> ArchiveBackupRestoreResult
}

/// 归档写入一律使用稳定 ID 的 INSERT，绝不使用 REPLACE（历史快照不可被覆盖）。
public final class SqlMemoryArchiveStore: MemoryArchiveStore {
    private let sql: ArchiveSql
    private let drawLookup: (LotteryType, [String]) -> [String: LotteryRecord]
    private let knownDraw: (LotteryType, String) -> Bool

    public init(
        _ sql: ArchiveSql,
        drawLookup: @escaping (LotteryType, [String]) -> [String: LotteryRecord] = { _, _ in [:] },
        knownDraw: @escaping (LotteryType, String) -> Bool = { _, _ in false }
    ) {
        self.sql = sql
        self.drawLookup = drawLookup
        self.knownDraw = knownDraw
    }

    private func insert(_ table: String, _ fields: [(String, SQLiteValue)]) throws {
        let columns = fields.map { $0.0 }.joined(separator: ",")
        let placeholders = Array(repeating: "?", count: fields.count).joined(separator: ",")
        try sql.execute("INSERT INTO \(table) (\(columns)) VALUES (\(placeholders))", fields.map { $0.1 })
    }

    private func timing(_ type: LotteryType, _ issue: String) -> ArchiveTiming {
        ArchiveTimingPolicy.classify(hasKnownDraw: !issue.isBlankText && knownDraw(type, issue))
    }

    private func evidence(_ value: ArchiveTiming) -> String {
        value == .POST_DRAW ? "LOCAL_DRAW_PRESENT" : "NO_TRUSTED_DRAW_TIME"
    }

    private func acceptedIds(_ id: String) throws -> [String] {
        try sql.query(
            "SELECT id FROM accepted_ai_entries WHERE run_id=? ORDER BY accepted_index",
            [.text(id)]
        ).compactMap { $0["id"] }
    }

    private func rejectionJson(_ reasons: OrderedMap<String, Int>) -> String {
        var object = JSONObject()
        for (key, value) in reasons { object[key] = .integer(Int64(value)) }
        return JSONWriter.string(from: .object(object))
    }

    // MARK: - 收集批次

    public func saveCollection(_ snapshot: CollectionSnapshot, at: Int64) throws -> String {
        try sql.transaction {
            if let message = CollectionInputPolicy.error(snapshot.rawText) { throw RuleViolation(message) }
            try requireRule(snapshot.sourceLabel.utf16.count <= 100, "收集来源标签不能超过100字符")
            if !snapshot.targetIssue.isBlankText { try PredictionRules.validateTarget(snapshot.targetIssue) }
            let json = ArchivePayloadCodec.encodeGroups(snapshot.groups)
            let hash = ArchivePayloadCodec.collectionHash(snapshot)
            let existing = try sql.query(
                "SELECT id FROM collected_batches WHERE lottery_type=? AND target_issue=? AND origin=? AND snapshot_hash=?",
                [
                    .text(snapshot.lotteryType.rawValue),
                    .text(snapshot.targetIssue),
                    .text(snapshot.origin.rawValue),
                    .text(hash)
                ]
            ).first
            if let existingId = existing?["id"] { return existingId }
            let id = UUID().uuidString
            let eligibility = timing(snapshot.lotteryType, snapshot.targetIssue)
            try insert("collected_batches", [
                ("id", .text(id)),
                ("lottery_type", .text(snapshot.lotteryType.rawValue)),
                ("target_issue", .text(snapshot.targetIssue)),
                ("origin", .text(snapshot.origin.rawValue)),
                ("source_label", .text(snapshot.sourceLabel)),
                ("created_at_epoch", .integer(at)),
                ("snapshot_hash", .text(hash)),
                ("parser_version", .text(snapshot.parserVersion)),
                ("raw_text", .text(snapshot.rawText)),
                ("groups_json", .text(json)),
                ("declared_kind", .text(snapshot.declaredKind.rawValue)),
                ("play_type", .of(snapshot.kl8PlayType?.rawValue)),
                ("timing_status", .text(eligibility.rawValue)),
                ("timing_evidence", .text(evidence(eligibility))),
                ("baseline_seed", .integer(StableSeed.int64(id))),
                ("evaluation_protocol", .text("eval-v1"))
            ])
            return id
        }
    }

    // MARK: - AI 请求归档

    public func begin(_ start: ArchiveRunStart) throws {
        try sql.transaction {
            try requireRule(
                !start.id.isBlankText && !start.sessionId.isBlankText && (1...20).contains(start.facts.requestedCount),
                "归档请求参数无效"
            )
            try requireRule(
                start.facts.lotteryType == start.lotteryType && start.facts.targetIssue == start.targetIssue,
                "归档事实与请求不一致"
            )
            if let collection = start.collection {
                try requireRule(
                    collection.lotteryType == start.lotteryType && collection.targetIssue == start.targetIssue,
                    "收集批次与请求不一致"
                )
            }
            let factsJson = ArchivePayloadCodec.encodeFacts(start.facts)
            try requireRule(factsJson.utf16.count <= 512000, "归档事实快照过大")
            var batch: String? = nil
            if let collection = start.collection {
                batch = try saveCollection(collection, at: start.createdAt)
            }
            let eligibility = timing(start.lotteryType, start.targetIssue)
            let hasSelection = start.facts.selectionContext != nil
            try insert("ai_request_archive", [
                ("id", .text(start.id)),
                ("session_id", .text(start.sessionId)),
                ("lottery_type", .text(start.lotteryType.rawValue)),
                ("target_issue", .text(start.targetIssue)),
                ("origin", .text(start.origin.rawValue)),
                ("status", .text(ArchiveRunStatus.PENDING.rawValue)),
                ("timing_status", .text(eligibility.rawValue)),
                ("timing_evidence", .text(evidence(eligibility))),
                ("created_at_epoch", .integer(start.createdAt)),
                ("updated_at_epoch", .integer(start.createdAt)),
                ("provider_name", .text(start.provider)),
                ("endpoint_host", .text(start.endpointHost)),
                ("model_name", .text(start.model)),
                ("temperature", .real(Double(start.temperature))),
                ("requested_count", .integer(Int64(start.facts.requestedCount))),
                ("collection_batch_id", .of(batch)),
                ("facts_json", .text(factsJson)),
                ("prompt_version", .text(hasSelection ? "AIv3-selection" : "AIv2")),
                ("rule_version", .text(hasSelection ? "selection-v1" : "guardrails-v2")),
                ("baseline_seed", .integer(StableSeed.int64(start.id))),
                ("evaluation_protocol", .text("eval-v1"))
            ])
            if let selection = start.facts.selectionContext {
                let policyKey = ArchiveLearningStore.policyKey(start.facts)
                for (index, candidate) in selection.candidates.enumerated() {
                    try insert("recommendation_entries", [
                        ("id", .text(UUID().uuidString)),
                        ("run_id", .text(start.id)),
                        ("collection_batch_id", .of(batch)),
                        ("lottery_type", .text(start.lotteryType.rawValue)),
                        ("target_issue", .text(start.targetIssue)),
                        ("stage", .text("LOCAL_CANDIDATE")),
                        ("origin", .text(start.origin.rawValue)),
                        ("ordinal", .integer(Int64(index + 1))),
                        ("red_json", .text(ArchivePayloadCodec.encodeNumbers(candidate.reds))),
                        ("blue_json", .text(ArchivePayloadCodec.encodeNumbers(candidate.blues))),
                        ("kind", .text(PredictionKind.SINGLE.rawValue)),
                        ("play_type", .of(start.facts.kl8PlayType?.rawValue)),
                        ("blue_source", .text(BlueSource.GENERATED_CONFIRMED.rawValue)),
                        ("timing_status", .text(eligibility.rawValue)),
                        ("timing_evidence", .text(evidence(eligibility))),
                        ("created_at_epoch", .integer(start.createdAt)),
                        ("strategy_id", .text(candidate.strategy)),
                        ("candidate_id", .text(candidate.id)),
                        ("baseline_order", .integer(Int64(selection.baselineOrder.firstIndex(of: candidate.id) ?? -1))),
                        ("baseline_seed", .integer(StableSeed.int64("\(start.id):\(candidate.id)"))),
                        ("evaluation_protocol", .text("eval-v1")),
                        ("policy_key", .text(policyKey))
                    ])
                }
            }
            let prompt = ArchivePayloadCodec.encodePrompt(start.prompt)
            try insert("ai_archive_payload", [
                ("run_id", .text(start.id)),
                ("raw_prompt", .text(prompt.takeText(65536))),
                ("prompt_truncated", .integer(prompt.utf16.count > 65536 ? 1 : 0))
            ])
        }
    }

    public func complete(_ id: String, _ result: AiRecommendationResult, at: Int64) throws -> [String] {
        try sql.transaction {
            guard let run = try sql.query("SELECT * FROM ai_request_archive WHERE id=?", [.text(id)]).first else {
                throw RuleViolation("请求档案不存在")
            }
            if run["status"] != ArchiveRunStatus.PENDING.rawValue { return try acceptedIds(id) }
            guard let typeRaw = run["lottery_type"], let type = LotteryType(rawValue: typeRaw) else {
                throw RuleViolation("请求档案彩种损坏")
            }
            try requireRule(
                type == result.lotteryType && run["target_issue"] == result.targetIssue,
                "返回结果与归档请求不一致"
            )
            let eligibility = timing(type, result.targetIssue)
            let audits: [ArchivedCandidate] = result.candidateAudit.isEmpty
                ? result.recommendedBets.enumerated().map { index, bet in
                    ArchivedCandidate(
                        ordinal: index + 1,
                        rawLine: "",
                        reds: bet.first,
                        blues: bet.second,
                        acceptedIndex: index
                    )
                }
                : result.candidateAudit
            let validated = audits
                .filter { $0.acceptedIndex != nil && $0.rejection == nil }
                .sorted { ($0.acceptedIndex ?? 0) < ($1.acceptedIndex ?? 0) }
            try requireRule(
                validated.compactMap { $0.acceptedIndex } == Array(0..<validated.count),
                "保留方案编号不连续"
            )
            try requireRule(
                validated.map { Pair($0.reds ?? [], $0.blues ?? []) } == result.recommendedBets,
                "原始方案与保留方案关联不完整"
            )
            for candidate in validated {
                try PredictionRules.validate(
                    PredictionDraft(
                        lotteryType: type,
                        redBalls: candidate.reds ?? [],
                        blueBalls: candidate.blues ?? [],
                        strategy: "AI归档",
                        kind: .SINGLE,
                        kl8PlayType: result.kl8PlayType,
                        blueSource: .PROVIDED
                    )
                )
            }
            for candidate in audits {
                var local: SQLiteRow? = nil
                if let candidateId = candidate.candidateId {
                    local = try sql.query(
                        "SELECT * FROM recommendation_entries WHERE run_id=? AND stage='LOCAL_CANDIDATE' AND candidate_id=?",
                        [.text(id), .text(candidateId)]
                    ).first
                }
                if candidate.acceptedIndex != nil && run["prompt_version"] == "AIv3-selection" {
                    try requireRule(
                        local != nil
                            && local?["red_json"] == ArchivePayloadCodec.encodeNumbers(candidate.reds ?? [])
                            && local?["blue_json"] == ArchivePayloadCodec.encodeNumbers(candidate.blues ?? []),
                        "AI返回了候选池之外的号码"
                    )
                }
                try insert("recommendation_entries", [
                    ("id", .text(UUID().uuidString)),
                    ("run_id", .text(id)),
                    ("collection_batch_id", .of(run["collection_batch_id"])),
                    ("parent_entry_id", .of(local?["id"])),
                    ("lottery_type", .text(type.rawValue)),
                    ("target_issue", .text(result.targetIssue)),
                    ("stage", .text("AI_ORIGINAL")),
                    ("origin", .of(run["origin"])),
                    ("ordinal", .integer(Int64(candidate.ordinal))),
                    ("accepted_index", .of(candidate.acceptedIndex)),
                    ("red_json", candidate.reds.map { SQLiteValue.text(ArchivePayloadCodec.encodeNumbers($0)) } ?? .null),
                    ("blue_json", candidate.blues.map { SQLiteValue.text(ArchivePayloadCodec.encodeNumbers($0)) } ?? .null),
                    ("kind", .text(PredictionKind.SINGLE.rawValue)),
                    ("play_type", .of(result.kl8PlayType?.rawValue)),
                    ("blue_source", .text(BlueSource.PROVIDED.rawValue)),
                    ("rejection_reason", .of(candidate.rejection)),
                    ("raw_line", .text(candidate.rawLine.takeText(2048))),
                    ("timing_status", .text(eligibility.rawValue)),
                    ("timing_evidence", .text(evidence(eligibility))),
                    ("created_at_epoch", .integer(run.int64("created_at_epoch") ?? 0)),
                    ("response_at_epoch", .integer(at)),
                    ("candidate_id", .of(candidate.candidateId)),
                    ("strategy_id", .of(local?["strategy_id"])),
                    ("baseline_seed", .integer(StableSeed.int64("\(id):original:\(candidate.ordinal)"))),
                    ("evaluation_protocol", .text("eval-v1")),
                    ("policy_key", .of(local?["policy_key"]))
                ])
            }
            let requested = run.int("requested_count") ?? 0
            let status: ArchiveRunStatus = (result.recommendedBets.count < requested || result.finishReason == "length")
                ? .PARTIAL
                : .COMPLETED
            try sql.execute(
                """
                UPDATE ai_request_archive SET status=?,response_at_epoch=?,updated_at_epoch=?,parsed_count=?,accepted_count=?,
                rejection_json=?,finish_reason=?,timing_status=?,timing_evidence=? WHERE id=? AND status='PENDING'
                """,
                [
                    .text(status.rawValue),
                    .integer(at),
                    .integer(at),
                    .integer(Int64(result.parsedCount)),
                    .integer(Int64(result.recommendedBets.count)),
                    .text(rejectionJson(result.rejectionReasons)),
                    .of(result.finishReason),
                    .text(eligibility.rawValue),
                    .text(evidence(eligibility)),
                    .text(id)
                ]
            )
            try sql.execute(
                "UPDATE ai_archive_payload SET raw_response=?,response_truncated=? WHERE run_id=?",
                [
                    .text(result.rawResponse.takeText(65536)),
                    .integer(result.rawResponse.utf16.count > 65536 ? 1 : 0),
                    .text(id)
                ]
            )
            return try acceptedIds(id)
        }
    }

    public func finish(_ id: String, status: ArchiveRunStatus, at: Int64, category: String) throws {
        try requireRule(
            status == .FAILED || status == .CANCELLED || status == .INTERRUPTED,
            "结束状态无效"
        )
        try sql.execute(
            "UPDATE ai_request_archive SET status=?,updated_at_epoch=?,failure_category=? WHERE id=? AND status='PENDING'",
            [.text(status.rawValue), .integer(at), .text(category), .text(id)]
        )
    }

    public func recoverInterrupted(sessionId: String, at: Int64) throws {
        try sql.execute(
            """
            UPDATE ai_request_archive SET status='INTERRUPTED',updated_at_epoch=?,failure_category='PROCESS_INTERRUPTED_REMOTE_UNKNOWN'
            WHERE status='PENDING' AND session_id<>?
            """,
            [.integer(at), .text(sessionId)]
        )
    }

    /// 与预测记录写入处于同一事务：AI 原始条目永不被改写，用户改号只会新增 USER_FINAL 行。
    public func confirm(_ record: PredictionRecord) throws -> String {
        if let snapshot = record.collectionSnapshot {
            try requireRule(
                snapshot.lotteryType == record.lotteryType && snapshot.targetIssue == record.targetIssue,
                "收集批次与预测记录不一致"
            )
        }
        var parent: SQLiteRow? = nil
        if let parentId = record.archiveParentEntryId {
            guard let found = try sql.query("SELECT * FROM accepted_ai_entries WHERE id=?", [.text(parentId)]).first else {
                throw RuleViolation("找不到AI原始方案档案")
            }
            try requireRule(found["lottery_type"] == record.lotteryType.rawValue, "归档来源彩种不一致")
            parent = found
        }
        let eligibility = timing(record.lotteryType, record.targetIssue)
        var collection = parent?["collection_batch_id"]
        if collection == nil, let snapshot = record.collectionSnapshot {
            collection = try saveCollection(snapshot, at: record.createdAtEpoch)
        }
        let id = UUID().uuidString
        let changed = parent != nil && (
            parent?["red_json"] != ArchivePayloadCodec.encodeNumbers(record.redBalls)
                || parent?["blue_json"] != ArchivePayloadCodec.encodeNumbers(record.blueBalls)
                || parent?["target_issue"] != record.targetIssue
        )
        let editedAt = record.archiveEditedAtEpoch ?? (changed ? record.createdAtEpoch : nil)
        try insert("recommendation_entries", [
            ("id", .text(id)),
            ("run_id", .of(parent?["run_id"])),
            ("parent_entry_id", .of(record.archiveParentEntryId)),
            ("collection_batch_id", .of(collection)),
            ("lottery_type", .text(record.lotteryType.rawValue)),
            ("target_issue", .text(record.targetIssue)),
            ("stage", .text("USER_FINAL")),
            ("origin", parent?["origin"].map { SQLiteValue.text($0) } ?? .text(ArchiveOrigin.REALTIME_RECOMMEND.rawValue)),
            ("ordinal", .integer(0)),
            ("red_json", .text(ArchivePayloadCodec.encodeNumbers(record.redBalls))),
            ("blue_json", .text(ArchivePayloadCodec.encodeNumbers(record.blueBalls))),
            ("kind", .text(record.kind.rawValue)),
            ("play_type", .of(record.kl8PlayType?.rawValue)),
            ("blue_source", .text(record.blueSource.rawValue)),
            ("timing_status", .text(eligibility.rawValue)),
            ("timing_evidence", .text(evidence(eligibility))),
            ("created_at_epoch", .integer(record.createdAtEpoch)),
            ("edited_at_epoch", .of(editedAt)),
            ("confirmed_at_epoch", .integer(record.createdAtEpoch)),
            ("strategy_id", .of(parent?["strategy_id"])),
            ("baseline_seed", .integer(StableSeed.int64(id))),
            ("evaluation_protocol", .text("eval-v1")),
            ("policy_key", .of(parent?["policy_key"]))
        ])
        return id
    }

    // MARK: - 查询

    public func overview(_ type: LotteryType) throws -> MemoryArchiveOverview {
        func count(_ table: String, _ extra: String = "") throws -> Int {
            let row = try sql.query(
                "SELECT COUNT(*) AS n FROM \(table) WHERE lottery_type=? \(extra)",
                [.text(type.rawValue)]
            ).first
            return Int(row?["n"] ?? "") ?? 0
        }
        let batchCount = try count("collected_batches")
        let runCount = try count("ai_request_archive")
        let originalCount = try count("recommendation_entries", "AND stage='AI_ORIGINAL'")
        let finalCount = try count("recommendation_entries", "AND stage='USER_FINAL'")
        let runs = try sql.query(
            """
            SELECT id,target_issue,status,created_at_epoch,requested_count,accepted_count,timing_status
            FROM ai_request_archive WHERE lottery_type=? ORDER BY created_at_epoch DESC,id DESC LIMIT 10
            """,
            [.text(type.rawValue)]
        )
        let batches = try sql.query(
            "SELECT id,target_issue,source_label,groups_json FROM collected_batches WHERE lottery_type=? ORDER BY created_at_epoch DESC,id DESC LIMIT 5",
            [.text(type.rawValue)]
        )
        let recentRuns = try runs.map { row in
            ArchiveRunSummary(
                id: try row.required("id"),
                targetIssue: try row.required("target_issue"),
                status: try row.required("status"),
                createdAt: row.int64("created_at_epoch") ?? 0,
                requested: row.int("requested_count") ?? 0,
                accepted: row.int("accepted_count") ?? 0,
                timing: try row.required("timing_status")
            )
        }
        let recentBatches = try batches.map { row in
            ArchiveCollectionSummary(
                id: try row.required("id"),
                targetIssue: try row.required("target_issue"),
                source: try row.required("source_label"),
                count: try ArchivePayloadCodec.decodeGroups(row.required("groups_json")).count
            )
        }
        return MemoryArchiveOverview(
            batchCount: batchCount,
            runCount: runCount,
            originalCount: originalCount,
            finalCount: finalCount,
            recentRuns: recentRuns,
            recentBatches: recentBatches
        )
    }

    public func collection(_ id: String) throws -> ArchiveCollectionDetail? {
        guard let batch = try sql.query("SELECT * FROM collected_batches WHERE id=?", [.text(id)]).first else {
            return nil
        }
        let groups = try ArchivePayloadCodec.decodeGroups(batch.required("groups_json"))
        let targetIssue = try batch.required("target_issue")
        let source = try batch.required("source_label")
        return ArchiveCollectionDetail(
            summary: ArchiveCollectionSummary(id: id, targetIssue: targetIssue, source: source, count: groups.count),
            rawText: batch["raw_text"],
            groups: groups
        )
    }

    public func detail(_ id: String) throws -> ArchiveRunDetail? {
        guard let run = try sql.query(
            "SELECT id,target_issue,provider_name,model_name,status,finish_reason,rejection_json FROM ai_request_archive WHERE id=?",
            [.text(id)]
        ).first else { return nil }
        let rows = try sql.query(
            """
            SELECT stage,red_json,blue_json,rejection_reason,timing_status,edited_at_epoch
            FROM recommendation_entries WHERE run_id=? ORDER BY created_at_epoch,ordinal LIMIT 200
            """,
            [.text(id)]
        )
        func numbers(_ raw: String?) -> [Int]? {
            guard let raw, let value = try? JSONParser.parse(raw), let items = value.asArray else { return nil }
            return items.compactMap { $0.asInt }
        }
        let entries = try rows.map { row in
            ArchiveEntrySummary(
                stage: try row.required("stage"),
                reds: numbers(row["red_json"]),
                blues: numbers(row["blue_json"]),
                rejection: row["rejection_reason"],
                timing: try row.required("timing_status"),
                edited: row["edited_at_epoch"] != nil
            )
        }
        return ArchiveRunDetail(
            id: id,
            targetIssue: try run.required("target_issue"),
            provider: try run.required("provider_name"),
            model: try run.required("model_name"),
            status: try run.required("status"),
            finishReason: run["finish_reason"],
            rejectionJson: try run.required("rejection_json"),
            entries: entries
        )
    }

    /// 只回收已终结旧请求的可选原文载荷；结构化事实与条目永久保留。
    public func prunePayloads(keep: Int = 100) throws {
        try requireRule(keep >= 0, "保留数量不能为负")
        try sql.execute(
            """
            DELETE FROM ai_archive_payload WHERE run_id IN (
                SELECT r.id FROM ai_request_archive r WHERE status IN ('COMPLETED','PARTIAL','FAILED','CANCELLED','INTERRUPTED')
                AND (NOT EXISTS(SELECT 1 FROM recommendation_entries e WHERE e.run_id=r.id)
                    OR EXISTS(SELECT 1 FROM archive_draw_heads h JOIN archive_source_versions v
                        ON h.lottery_type=v.lottery_type AND h.issue=v.issue
                        WHERE h.lottery_type=r.lottery_type AND h.issue=r.target_issue
                        AND h.source_digest=CAST(v.version AS TEXT)))
                ORDER BY created_at_epoch DESC LIMIT -1 OFFSET ?)
            """,
            [.integer(Int64(keep))]
        )
    }

    // MARK: - 结算与统计

    public func settle(_ type: LotteryType, check: CancellationCheck = noCancellationCheck) throws -> SettlementResult {
        let lock = ArchiveLearningStore.lock(for: type)
        lock.lock()
        defer { lock.unlock() }
        let learning = ArchiveLearningStore(sql)
        let issues = try learning.targets(type)
        if issues.isEmpty { return SettlementResult() }
        return try learning.settle(type, draws: drawLookup(type, issues), check: check)
    }

    public func performance(_ type: LotteryType, periods: Int = 30, cutoffIssue: String? = nil) throws -> PerformanceReport {
        try ArchiveLearningStore(sql).performance(type, periods: periods, cutoff: cutoffIssue)
    }

    public func learning(_ request: AiRecommendationRequest, _ options: AiMemoryOptions) throws -> LearningContext {
        try ArchiveLearningStore(sql).learning(request, options)
    }

    public func reviewOptions(_ type: LotteryType, limit: Int = 50) throws -> [IssueReviewOption] {
        try ArchiveReviewStore(sql, drawLookup: drawLookup).reviewOptions(type, limit: limit)
    }

    public func issueReview(_ type: LotteryType, issue: String) throws -> IssueReviewDetail {
        try ArchiveReviewStore(sql, drawLookup: drawLookup).issueReview(type, issue: issue)
    }

    // MARK: - 备份

    public func exportBackupJson(nowEpoch: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) throws -> String {
        try ArchiveBackupStore(sql).exportJson(nowEpoch: nowEpoch)
    }

    public func inspectBackup(_ jsonText: String) throws -> ArchiveBackupSummary {
        try ArchiveBackupStore(sql).inspectBackup(jsonText)
    }

    public func restoreBackupJson(_ jsonText: String) throws -> ArchiveBackupRestoreResult {
        try ArchiveBackupStore(sql).restoreFromJson(jsonText)
    }
}
