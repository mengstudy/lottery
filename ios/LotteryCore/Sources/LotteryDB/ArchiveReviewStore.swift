import Foundation
import LotteryCore

/// 逐期开奖复盘聚合查询：复用归档与结算底座，不重复建设表结构。
public final class ArchiveReviewStore {
    private let sql: ArchiveSql
    private let drawLookup: (LotteryType, [String]) -> [String: LotteryRecord]

    public init(_ sql: ArchiveSql, drawLookup: @escaping (LotteryType, [String]) -> [String: LotteryRecord]) {
        self.sql = sql
        self.drawLookup = drawLookup
    }

    private func parseNumbers(_ raw: String?) -> [Int] {
        guard let raw, let value = try? JSONParser.parse(raw), let items = value.asArray else { return [] }
        return items.compactMap { $0.asInt }
    }

    /// 可供复盘的期号列表（收集批次、AI 推演、用户保存与本地预测记录）。
    public func reviewOptions(_ type: LotteryType, limit: Int = 50) throws -> [IssueReviewOption] {
        let collectionIssues = Set(
            try sql.query("SELECT DISTINCT target_issue FROM collected_batches WHERE lottery_type=?", [.text(type.rawValue)])
                .compactMap { $0["target_issue"] }
        )
        let aiRunIssues = Set(
            try sql.query("SELECT DISTINCT target_issue FROM ai_request_archive WHERE lottery_type=?", [.text(type.rawValue)])
                .compactMap { $0["target_issue"] }
        )
        let entryRows = try sql.query(
            "SELECT DISTINCT target_issue, stage FROM recommendation_entries WHERE lottery_type=?",
            [.text(type.rawValue)]
        )
        var userFinalIssues = Set(entryRows.filter { $0["stage"] == "USER_FINAL" }.compactMap { $0["target_issue"] })
        var allRawIssues = collectionIssues
        allRawIssues.formUnion(aiRunIssues)
        allRawIssues.formUnion(entryRows.compactMap { $0["target_issue"] })

        // 兼容未写入 recommendation_entries 或独立存在的 user_predictions 记录
        if let rows = try? sql.query(
            "SELECT DISTINCT target_issue FROM user_predictions WHERE quarantined=0 AND lottery_type=?",
            [.text(type.rawValue)]
        ) {
            let predictionIssues = rows.compactMap { $0["target_issue"] }
            allRawIssues.formUnion(predictionIssues)
            userFinalIssues.formUnion(predictionIssues)
        }

        let sortedIssues = allRawIssues
            .filter { !$0.isBlankText && NumberFormat.isDigits($0) }
            .sorted { lhs, rhs in
                let numeric = NumberFormat.compareNumeric(lhs, rhs)
                if numeric != .orderedSame { return numeric == .orderedDescending }
                return lhs > rhs
            }
            .prefix(limit)

        if sortedIssues.isEmpty { return [] }
        let draws = drawLookup(type, Array(sortedIssues))
        return sortedIssues.map { issue in
            let draw = draws[issue]
            return IssueReviewOption(
                issue: issue,
                hasDraw: draw != nil,
                drawDate: draw?.drawDate,
                hasCollection: collectionIssues.contains(issue),
                hasAiRun: aiRunIssues.contains(issue),
                hasUserFinal: userFinalIssues.contains(issue)
            )
        }
    }

    /// 指定期号的逐期复盘完整对照数据。
    public func issueReview(_ type: LotteryType, issue: String) throws -> IssueReviewDetail {
        let drawRecord = drawLookup(type, [issue])[issue]
        let activeHead = try sql.query(
            "SELECT draw_revision, rule_version FROM archive_draw_heads WHERE lottery_type=? AND issue=?",
            [.text(type.rawValue), .text(issue)]
        ).first
        let drawRevision = activeHead?["draw_revision"]
        let ruleVersion = activeHead?["rule_version"]

        var evalMap: [String: (red: Int, blue: Int)] = [:]
        if let drawRevision, let ruleVersion {
            let rows = try sql.query(
                """
                SELECT subject_id, red_hits, blue_hits FROM archive_evaluations
                WHERE lottery_type=? AND issue=? AND draw_revision=? AND rule_version=?
                """,
                [.text(type.rawValue), .text(issue), .text(drawRevision), .text(ruleVersion)]
            )
            for row in rows {
                guard let subjectId = row["subject_id"] else { continue }
                evalMap[subjectId] = (row.int("red_hits") ?? 0, row.int("blue_hits") ?? 0)
            }
        }

        // 1. 收集号码批次
        var collectedItems: [IssueReviewItem] = []
        let batches = try sql.query(
            "SELECT * FROM collected_batches WHERE lottery_type=? AND target_issue=? ORDER BY created_at_epoch DESC",
            [.text(type.rawValue), .text(issue)]
        )
        for batch in batches {
            guard let batchId = batch["id"] else { continue }
            let sourceLabel = batch["source_label"].flatMap { $0.isBlankText ? nil : $0 } ?? "手工收集"
            let kind = batch["declared_kind"].flatMap { PredictionKind(rawValue: $0) } ?? .REFERENCE
            let playType = batch["play_type"].flatMap { Kl8PlayType(rawValue: $0) }
            let timingStatus = batch["timing_status"] ?? ArchiveTiming.INSUFFICIENT_TIMING_EVIDENCE.rawValue
            let createdAt = batch.int64("created_at_epoch") ?? 0
            let groups = (try? ArchivePayloadCodec.decodeGroups(batch["groups_json"] ?? "[]")) ?? []
            for (index, group) in groups.enumerated() {
                let subjectId = "B:\(batchId):\(index)"
                collectedItems.append(
                    buildItem(
                        id: subjectId,
                        stage: "COLLECTED",
                        label: "\(sourceLabel) (#\(index + 1))",
                        type: type,
                        issue: issue,
                        reds: group.first.sorted(),
                        blues: group.second.sorted(),
                        kind: kind,
                        playType: playType,
                        timingStatus: timingStatus,
                        drawRecord: drawRecord,
                        settledHits: evalMap[subjectId],
                        createdAtEpoch: createdAt
                    )
                )
            }
        }

        // AI 请求元信息，用于丰富展示标签
        var runMeta: [String: String] = [:]
        for row in try sql.query(
            "SELECT id, provider_name, model_name FROM ai_request_archive WHERE lottery_type=? AND target_issue=?",
            [.text(type.rawValue), .text(issue)]
        ) {
            guard let id = row["id"] else { continue }
            runMeta[id] = "\(row["provider_name"] ?? "")/\(row["model_name"] ?? "")"
        }

        // 2. 推荐条目（本地候选、AI 精选/原始、用户确认）
        let entries = try sql.query(
            """
            SELECT * FROM recommendation_entries WHERE lottery_type=? AND target_issue=?
            ORDER BY created_at_epoch ASC, ordinal ASC
            """,
            [.text(type.rawValue), .text(issue)]
        )

        var localCandidates: [IssueReviewItem] = []
        var aiOriginalItems: [IssueReviewItem] = []
        var userFinalItems: [IssueReviewItem] = []
        var entryById: [String: IssueReviewItem] = [:]

        for row in entries {
            guard let id = row["id"], let stage = row["stage"] else { continue }
            let reds = parseNumbers(row["red_json"]).sorted()
            let blues = parseNumbers(row["blue_json"]).sorted()
            let kind = row["kind"].flatMap { PredictionKind(rawValue: $0) } ?? .SINGLE
            let playType = row["play_type"].flatMap { Kl8PlayType(rawValue: $0) }
            let timingStatus = row["timing_status"] ?? ArchiveTiming.INSUFFICIENT_TIMING_EVIDENCE.rawValue
            let rejection = row["rejection_reason"]
            let acceptedIndex = row.int("accepted_index")
            let isRejected = stage == "AI_ORIGINAL" && (acceptedIndex == nil || rejection != nil)
            let modelInfo = row["run_id"].flatMap { runMeta[$0] }
            let strategyId = row["strategy_id"]
            let edited = row["edited_at_epoch"] != nil
            let createdAt = row.int64("created_at_epoch") ?? 0
            let ordinal = row.int("ordinal") ?? 0

            var label = stage
            switch stage {
            case "LOCAL_CANDIDATE":
                var text = "本地候选 "
                text += row["candidate_id"] ?? "#\(ordinal)"
                if let strategyId, !strategyId.isBlankText { text += " · \(strategyId)" }
                label = text
            case "AI_ORIGINAL":
                var text = isRejected ? "AI 原始(未采纳)" : "AI 精选 #\((acceptedIndex ?? ordinal) + 1)"
                if let modelInfo, !modelInfo.isBlankText { text += " · \(modelInfo)" }
                label = text
            case "USER_FINAL":
                var text = edited ? "用户改号确认" : "用户确认保存"
                if let modelInfo, !modelInfo.isBlankText { text += " · 来源:\(modelInfo)" }
                label = text
            default:
                break
            }

            let item = buildItem(
                id: id,
                stage: stage,
                label: label,
                type: type,
                issue: issue,
                reds: reds,
                blues: blues,
                kind: kind,
                playType: playType,
                timingStatus: timingStatus,
                drawRecord: drawRecord,
                settledHits: evalMap[id],
                isRejected: isRejected,
                rejectionReason: rejection,
                parentEntryId: row["parent_entry_id"],
                edited: edited,
                strategyId: strategyId,
                createdAtEpoch: createdAt
            )
            entryById[id] = item
            switch stage {
            case "LOCAL_CANDIDATE": localCandidates.append(item)
            case "AI_ORIGINAL": aiOriginalItems.append(item)
            case "USER_FINAL": userFinalItems.append(item)
            default: break
            }
        }

        // 补充 user_predictions 中未关联 archive_entry_id 的独立/旧预测记录
        if let predictionRows = try? sql.query(
            "SELECT * FROM user_predictions WHERE quarantined=0 AND lottery_type=? AND target_issue=? ORDER BY id DESC",
            [.text(type.rawValue), .text(issue)]
        ) {
            let linkedArchiveIds = Set(entries.compactMap { $0.int64("prediction_id") })
            for prediction in predictionRows {
                guard let predictionId = prediction.int64("id") else { continue }
                let archiveEntryId = prediction["archive_entry_id"]
                if linkedArchiveIds.contains(predictionId) || (archiveEntryId != nil && entryById[archiveEntryId!] != nil) {
                    continue
                }
                let reds = (prediction["red_balls"] ?? "").split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.sorted()
                let blues = (prediction["blue_balls"] ?? "").split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.sorted()
                let kind = prediction["prediction_kind"].flatMap { PredictionKind(rawValue: $0) } ?? .LEGACY_UNCONFIRMED
                let playType = prediction["kl8_play_type"].flatMap { Kl8PlayType(rawValue: $0) }
                let strategy = prediction["strategy"].flatMap { $0.isBlankText ? nil : $0 } ?? "预测保存"
                let createdAt = prediction.int64("created_at_epoch") ?? 0
                userFinalItems.append(
                    buildItem(
                        id: "P:\(predictionId)",
                        stage: "USER_PREDICTION",
                        label: strategy,
                        type: type,
                        issue: issue,
                        reds: reds,
                        blues: blues,
                        kind: kind,
                        playType: playType,
                        timingStatus: ArchiveTiming.INSUFFICIENT_TIMING_EVIDENCE.rawValue,
                        drawRecord: drawRecord,
                        settledHits: nil,
                        createdAtEpoch: createdAt
                    )
                )
            }
        }

        // 3. 改号前后差异与命中变化对照
        var editComparisons: [IssueEditComparison] = []
        for finalItem in userFinalItems {
            guard let parentId = finalItem.parentEntryId, let originalItem = entryById[parentId] else { continue }
            let redChanged = finalItem.reds != originalItem.reds
            let blueChanged = finalItem.blues != originalItem.blues
            if !redChanged && !blueChanged && !finalItem.edited { continue }
            let originalReds = Set(originalItem.reds)
            let finalReds = Set(finalItem.reds)
            let originalBlues = Set(originalItem.blues)
            let finalBlues = Set(finalItem.blues)
            editComparisons.append(
                IssueEditComparison(
                    finalItem: finalItem,
                    originalItem: originalItem,
                    addedReds: finalItem.reds.filter { !originalReds.contains($0) },
                    removedReds: originalItem.reds.filter { !finalReds.contains($0) },
                    addedBlues: finalItem.blues.filter { !originalBlues.contains($0) },
                    removedBlues: originalItem.blues.filter { !finalBlues.contains($0) },
                    redHitDelta: hitDelta(finalItem.redHits, originalItem.redHits),
                    blueHitDelta: hitDelta(finalItem.blueHits, originalItem.blueHits)
                )
            )
        }

        return IssueReviewDetail(
            lotteryType: type,
            issue: issue,
            drawRecord: drawRecord,
            drawRevision: drawRevision,
            collectedItems: collectedItems,
            localCandidates: localCandidates,
            aiOriginalItems: aiOriginalItems,
            userFinalItems: userFinalItems.sorted { $0.createdAtEpoch > $1.createdAtEpoch },
            editComparisons: editComparisons
        )
    }

    private func hitDelta(_ final: Int?, _ original: Int?) -> Int? {
        guard let final, let original else { return nil }
        return final - original
    }

    private func buildItem(
        id: String,
        stage: String,
        label: String,
        type: LotteryType,
        issue: String,
        reds: [Int],
        blues: [Int],
        kind: PredictionKind,
        playType: Kl8PlayType?,
        timingStatus: String,
        drawRecord: LotteryRecord?,
        settledHits: (red: Int, blue: Int)?,
        isRejected: Bool = false,
        rejectionReason: String? = nil,
        parentEntryId: String? = nil,
        edited: Bool = false,
        strategyId: String? = nil,
        createdAtEpoch: Int64 = 0
    ) -> IssueReviewItem {
        let hitReds = drawRecord.map { record in Set(reds.filter { record.redBalls.contains($0) }) } ?? []
        let hitBlues = drawRecord.map { record in Set(blues.filter { record.blueBalls.contains($0) }) } ?? []

        let redHits: Int? = drawRecord == nil ? nil : (settledHits?.red ?? hitReds.count)
        let blueHits: Int? = drawRecord == nil ? nil : (settledHits?.blue ?? hitBlues.count)

        var prizeSummary: String? = nil
        var isWon = false
        if let drawRecord, !isRejected {
            let verifyRecord = PredictionRecord(
                lotteryType: type,
                targetIssue: issue,
                redBalls: reds,
                blueBalls: blues,
                strategy: label,
                createdAt: "",
                kind: kind,
                kl8PlayType: playType
            )
            let verification = LotteryAnalysisEngine.verifyPrediction(prediction: verifyRecord, actualDraw: drawRecord)
            prizeSummary = verification.resultSummary
            isWon = verification.isWon
        }

        return IssueReviewItem(
            id: id,
            stage: stage,
            label: label,
            reds: reds,
            blues: blues,
            kind: kind,
            playType: playType,
            redHits: redHits,
            blueHits: blueHits,
            hitReds: hitReds,
            hitBlues: hitBlues,
            isRejected: isRejected,
            rejectionReason: rejectionReason,
            timingStatus: timingStatus,
            parentEntryId: parentEntryId,
            edited: edited,
            prizeSummary: prizeSummary,
            isWon: isWon,
            strategyId: strategyId,
            createdAtEpoch: createdAtEpoch
        )
    }
}
