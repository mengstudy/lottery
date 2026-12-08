import Foundation
import LotteryCore

/// 版本化结算与逐期统计。历史修订保持可审计，旧版本行不会被覆盖删除。
public final class ArchiveLearningStore {
    private let sql: ArchiveSql

    public init(_ sql: ArchiveSql) {
        self.sql = sql
    }

    private struct Subject {
        let id: String
        let row: SQLiteRow
        let reds: [Int]
        let blues: [Int]
        let facts: JSONObject?
        let seed: Int64
    }

    private struct EvaluationRow {
        let subjectId: String
        let fields: [(String, SQLiteValue)]
    }

    private func insert(_ table: String, _ fields: [(String, SQLiteValue)]) throws {
        let columns = fields.map { $0.0 }.joined(separator: ",")
        let placeholders = Array(repeating: "?", count: fields.count).joined(separator: ",")
        try sql.execute("INSERT INTO \(table) (\(columns)) VALUES (\(placeholders))", fields.map { $0.1 })
    }

    private func numbers(_ raw: String?) throws -> [Int] {
        guard let raw else { return [] }
        guard let value = try? JSONParser.parse(raw), let items = value.asArray else {
            throw RuleViolation("归档号码数组损坏")
        }
        return try items.map { element in
            guard let number = element.asInt else { throw RuleViolation("归档号码不是整数") }
            return number
        }
    }

    public func targets(_ type: LotteryType) throws -> [String] {
        try sql.query(
            """
            SELECT target_issue FROM recommendation_entries WHERE lottery_type=?
            UNION SELECT target_issue FROM collected_batches WHERE lottery_type=?
            """,
            [.text(type.rawValue), .text(type.rawValue)]
        )
        .compactMap { $0["target_issue"] }
        .filter { (5...12).contains($0.utf16.count) && NumberFormat.isDigits($0) }
    }

    private func subjects(_ type: LotteryType, _ issue: String) throws -> [Subject] {
        var facts: [String: JSONObject] = [:]
        let factRows = try sql.query(
            "SELECT id,facts_json FROM ai_request_archive WHERE lottery_type=? AND target_issue=?",
            [.text(type.rawValue), .text(issue)]
        )
        for row in factRows {
            guard let id = row["id"], let raw = row["facts_json"] else { continue }
            guard let decoded = try? ArchivePayloadCodec.decodeFacts(raw) else { continue }
            guard decoded["lotteryType"]?.asString == type.rawValue,
                  decoded["targetIssue"]?.asString == issue,
                  let analysisIssue = decoded["analysis"]?.asObject?["issue"]?.asString,
                  NumberFormat.compareNumeric(analysisIssue, issue) == .orderedAscending,
                  let mode = decoded["mode"]?.asString,
                  AiAnalysisMode.allCases.contains(where: { $0.rawValue == mode }) else { continue }
            facts[id] = decoded
        }

        var result: [Subject] = []
        let entryRows = try sql.query(
            "SELECT * FROM recommendation_entries WHERE lottery_type=? AND target_issue=?",
            [.text(type.rawValue), .text(issue)]
        )
        for row in entryRows {
            guard let id = row["id"],
                  let kindRaw = row["kind"],
                  let kind = PredictionKind(rawValue: kindRaw),
                  let reds = try? numbers(row["red_json"]),
                  let blues = try? numbers(row["blue_json"]) else { continue }
            let play = row["play_type"].flatMap { Kl8PlayType(rawValue: $0) }
            let draft = PredictionDraft(
                lotteryType: type,
                redBalls: reds,
                blueBalls: blues,
                strategy: "核验",
                kind: kind,
                kl8PlayType: play,
                blueSource: .PROVIDED
            )
            guard (try? PredictionRules.validate(draft)) != nil else { continue }
            let runId = row["run_id"]
            result.append(
                Subject(
                    id: id,
                    row: row,
                    reds: reds,
                    blues: blues,
                    facts: runId.flatMap { facts[$0] },
                    seed: row.int64("baseline_seed") ?? StableSeed.int64(id)
                )
            )
        }

        let batchRows = try sql.query(
            "SELECT * FROM collected_batches WHERE lottery_type=? AND target_issue=?",
            [.text(type.rawValue), .text(issue)]
        )
        for batch in batchRows {
            guard let batchId = batch["id"],
                  let groupsRaw = batch["groups_json"],
                  let groups = try? ArchivePayloadCodec.decodeGroups(groupsRaw),
                  let kindRaw = batch["declared_kind"],
                  let kind = PredictionKind(rawValue: kindRaw) else { continue }
            let play = batch["play_type"].flatMap { Kl8PlayType(rawValue: $0) }
            let seedSource = batch["baseline_seed"] ?? batchId
            for (index, group) in groups.enumerated() {
                let valid: Bool
                if kind == .REFERENCE && group.first.isEmpty {
                    valid = !group.second.isEmpty
                        && Set(group.second).count == group.second.count
                        && group.second.allSatisfy { type.maxBlueNumber >= 1 && (1...type.maxBlueNumber).contains($0) }
                } else {
                    let draft = PredictionDraft(
                        lotteryType: type,
                        redBalls: group.first,
                        blueBalls: group.second,
                        strategy: "收集核验",
                        kind: kind,
                        kl8PlayType: play,
                        blueSource: .PROVIDED
                    )
                    valid = (try? PredictionRules.validate(draft)) != nil
                }
                guard valid else { continue }
                let row = batch.merging([
                    ("stage", "COLLECTED"),
                    ("kind", kind.rawValue),
                    ("accepted_index", "0"),
                    ("run_id", nil),
                    ("strategy_id", nil)
                ])
                result.append(
                    Subject(
                        id: "B:\(batchId):\(index)",
                        row: row,
                        reds: group.first,
                        blues: group.second,
                        facts: nil,
                        seed: StableSeed.int64("\(seedSource):\(index)")
                    )
                )
            }
        }
        return result
    }

    private func rules(_ type: LotteryType, _ subject: Subject) throws -> CandidateRules {
        let facts = subject.facts
        var hard: String? = nil
        if let strategy = facts?["windowContext"]?.asObject?["strategy"]?.asString,
           strategy == "SEGMENT" || strategy == "CONSECUTIVE" {
            hard = strategy
        }
        var pools: [[Int]] = []
        if let rows = facts?["collectedGroups"]?.asArray {
            pools = try rows.compactMap { row in
                guard let object = row.asObject else { throw RuleViolation("归档收集号码损坏") }
                guard let redsValue = object["reds"] else { return nil }
                guard let reds = redsValue.asArray else { throw RuleViolation("归档收集号码损坏") }
                let values = try reds.map { element -> Int in
                    guard let number = element.asInt else { throw RuleViolation("归档收集号码损坏") }
                    return number
                }
                return values.isEmpty ? nil : values
            }
        }
        if pools.isEmpty, let rows = facts?["otherRedFrequency"]?.asArray {
            let values = try rows.map { row -> Int in
                guard let number = row.asObject?["number"]?.asInt else { throw RuleViolation("归档频次行损坏") }
                return number
            }
            if !values.isEmpty { pools = [values] }
        }
        return CandidateRules(
            type: type,
            redCount: subject.reds.count,
            blueCount: subject.blues.count,
            hardStrategy: hard,
            fusion: facts?["mode"]?.asString == AiAnalysisMode.HEART_FUSION.rawValue,
            otherPools: pools
        )
    }

    // MARK: - 结算

    public func settle(
        _ type: LotteryType,
        draws: [String: LotteryRecord],
        check: CancellationCheck = noCancellationCheck
    ) throws -> SettlementResult {
        var revised = 0
        var evaluated = 0
        var skipped = 0
        let now = Int64(Date().timeIntervalSince1970 * 1000)

        var heads: [String: SQLiteRow] = [:]
        for row in try sql.query("SELECT * FROM archive_draw_heads WHERE lottery_type=?", [.text(type.rawValue)]) {
            if let issue = row["issue"] { heads[issue] = row }
        }
        var versions: [String: String] = [:]
        for row in try sql.query("SELECT issue,version FROM archive_source_versions WHERE lottery_type=?", [.text(type.rawValue)]) {
            if let issue = row["issue"], let version = row["version"] { versions[issue] = version }
        }

        let orderedIssues = draws.keys.sorted { NumberFormat.compareNumeric($0, $1) == .orderedAscending }
        for issue in orderedIssues {
            guard let draw = draws[issue] else { continue }
            try checkNotCancelled(check)
            let drawValid = draw.redBalls.count == type.redCount
                && (type.allowDuplicateRed || Set(draw.redBalls).count == type.redCount)
                && draw.redBalls.allSatisfy { type.redRange.contains($0) }
                && draw.blueBalls.count == type.blueCount
                && Set(draw.blueBalls).count == type.blueCount
                && draw.blueBalls.allSatisfy { type.maxBlueNumber >= 1 && (1...type.maxBlueNumber).contains($0) }
            if !drawValid {
                skipped += 1
                continue
            }
            let fingerprint = versions[issue] ?? "0"
            let revision = ArchiveEvaluationEngine.revision(type: type, draw: draw)
            let head = heads[issue]
            if head?["draw_revision"] == revision,
               head?["rule_version"] == ArchiveEvaluationEngine.VERSION,
               head?["source_digest"] == fingerprint {
                continue
            }

            let source = try subjects(type, issue)
            let localCandidates = source.filter { $0.row["stage"] == "LOCAL_CANDIDATE" }
            var poolMeans: [String: (red: Double, blue: Double)] = [:]
            for run in Set(localCandidates.compactMap { $0.row["run_id"] }) {
                let acceptedSize = source.count {
                    $0.row["run_id"] == run
                        && $0.row["stage"] == "AI_ORIGINAL"
                        && $0.row["accepted_index"] != nil
                        && $0.row["rejection_reason"] == nil
                }
                let chosen = localCandidates
                    .filter { $0.row["run_id"] == run }
                    .sorted {
                        ($0.row["baseline_order"].flatMap { Int($0) } ?? Int.max)
                            < ($1.row["baseline_order"].flatMap { Int($0) } ?? Int.max)
                    }
                    .prefix(acceptedSize)
                guard !chosen.isEmpty else { continue }
                let redHits = chosen.map { ArchiveEvaluationEngine.hits(numbers: $0.reds, actual: draw.redBalls) }
                let blueHits = chosen.map { ArchiveEvaluationEngine.hits(numbers: $0.blues, actual: draw.blueBalls) }
                poolMeans[run] = (
                    Double(redHits.reduce(0, +)) / Double(chosen.count),
                    Double(blueHits.reduce(0, +)) / Double(chosen.count)
                )
            }

            var rows: [EvaluationRow] = []
            for subject in source {
                try checkNotCancelled(check)
                var matching: CandidateRules? = nil
                if !(subject.row["run_id"] != nil && subject.facts == nil) {
                    matching = try? rules(type, subject)
                }
                let safeRules = matching
                    ?? CandidateRules(type: type, redCount: subject.reds.count, blueCount: subject.blues.count)
                let random = try ArchiveEvaluationEngine.baseline(
                    rules: safeRules,
                    seed: subject.seed,
                    draw: draw,
                    constrained: false,
                    check: check
                )
                let constrained: BaselineResult
                if let matching {
                    if matching.hardStrategy == nil && !matching.fusion {
                        constrained = random
                    } else {
                        constrained = try ArchiveEvaluationEngine.baseline(
                            rules: matching,
                            seed: StableSeed.int64("\(subject.seed):constraints"),
                            draw: draw,
                            constrained: true,
                            check: check
                        )
                    }
                } else {
                    constrained = BaselineResult(red: nil, blue: nil, samples: 0)
                }
                var pool: (red: Double, blue: Double)? = nil
                if subject.row["stage"] == "AI_ORIGINAL",
                   subject.row["accepted_index"] != nil,
                   let run = subject.row["run_id"] {
                    pool = poolMeans[run]
                }
                let prospective = (subject.row["evaluation_protocol"] == ArchiveEvaluationEngine.VERSION
                    && (subject.row["run_id"] == nil || subject.facts != nil)
                    && matching != nil) ? 1 : 0
                let accepted = (subject.row["accepted_index"] != nil && subject.row["rejection_reason"] == nil) ? 1 : 0
                rows.append(
                    EvaluationRow(
                        subjectId: subject.id,
                        fields: [
                            ("subject_id", .text(subject.id)),
                            ("lottery_type", .text(type.rawValue)),
                            ("issue", .text(issue)),
                            ("draw_revision", .text(revision)),
                            ("rule_version", .text(ArchiveEvaluationEngine.VERSION)),
                            ("track", .of(subject.row["stage"])),
                            ("kind", .of(subject.row["kind"])),
                            ("play_type", .of(subject.row["play_type"])),
                            ("red_count", .integer(Int64(subject.reds.count))),
                            ("blue_count", .integer(Int64(subject.blues.count))),
                            ("strategy_id", .of(subject.row["strategy_id"])),
                            ("policy_key", .of(subject.row["policy_key"])),
                            ("run_id", .of(subject.row["run_id"])),
                            ("timing_status", .of(subject.row["timing_status"])),
                            ("origin", .of(subject.row["origin"])),
                            ("red_hits", .integer(Int64(ArchiveEvaluationEngine.hits(numbers: subject.reds, actual: draw.redBalls)))),
                            ("blue_hits", .integer(Int64(ArchiveEvaluationEngine.hits(numbers: subject.blues, actual: draw.blueBalls)))),
                            ("expected_red", .real(Double(subject.reds.count) * Double(type.redCount) / Double(type.maxRedNumber))),
                            ("expected_blue", .real(type.maxBlueNumber == 0 ? 0 : Double(subject.blues.count) * Double(type.blueCount) / Double(type.maxBlueNumber))),
                            ("random_red", .of(random.red)),
                            ("random_blue", .of(random.blue)),
                            ("constrained_red", .of(constrained.red)),
                            ("constrained_blue", .of(constrained.blue)),
                            ("constrained_samples", .integer(Int64(constrained.samples))),
                            ("pool_red", .of(pool?.red)),
                            ("pool_blue", .of(pool?.blue)),
                            ("prospective", .integer(Int64(prospective))),
                            ("accepted", .integer(Int64(accepted))),
                            ("numbers_hash", .text(StableSeed.hex("\(subject.reds.sorted())|\(subject.blues.sorted())"))),
                            ("evaluated_at_epoch", .integer(now))
                        ]
                    )
                )
            }

            try sql.transaction {
                try checkNotCancelled(check)
                let current = try sql.query(
                    "SELECT version FROM archive_source_versions WHERE lottery_type=? AND issue=?",
                    [.text(type.rawValue), .text(issue)]
                ).first?["version"] ?? "0"
                if current != fingerprint {
                    skipped += 1
                    return
                }
                for row in rows {
                    let exists = try !sql.query(
                        "SELECT subject_id FROM archive_evaluations WHERE subject_id=? AND draw_revision=? AND rule_version=?",
                        [.text(row.subjectId), .text(revision), .text(ArchiveEvaluationEngine.VERSION)]
                    ).isEmpty
                    if exists {
                        let updates = row.fields.filter {
                            $0.0 != "subject_id" && $0.0 != "draw_revision" && $0.0 != "rule_version"
                        }
                        let assignments = updates.map { "\($0.0)=?" }.joined(separator: ",")
                        try sql.execute(
                            "UPDATE archive_evaluations SET \(assignments) WHERE subject_id=? AND draw_revision=? AND rule_version=?",
                            updates.map { $0.1 } + [
                                .text(row.subjectId),
                                .text(revision),
                                .text(ArchiveEvaluationEngine.VERSION)
                            ]
                        )
                    } else {
                        try insert("archive_evaluations", row.fields)
                    }
                }
                if head == nil {
                    try insert("archive_draw_heads", [
                        ("lottery_type", .text(type.rawValue)),
                        ("issue", .text(issue)),
                        ("draw_revision", .text(revision)),
                        ("rule_version", .text(ArchiveEvaluationEngine.VERSION)),
                        ("source_digest", .text(fingerprint)),
                        ("updated_at_epoch", .integer(now))
                    ])
                } else {
                    try sql.execute(
                        "UPDATE archive_draw_heads SET draw_revision=?,rule_version=?,source_digest=?,updated_at_epoch=? WHERE lottery_type=? AND issue=?",
                        [
                            .text(revision),
                            .text(ArchiveEvaluationEngine.VERSION),
                            .text(fingerprint),
                            .integer(now),
                            .text(type.rawValue),
                            .text(issue)
                        ]
                    )
                }
                revised += 1
                evaluated += rows.count
            }
        }
        return SettlementResult(revisedIssues: revised, evaluated: evaluated, skipped: skipped)
    }

    // MARK: - 统计

    private func scope(_ type: LotteryType, _ periods: Int, _ cutoff: String?) throws -> (String, [SQLiteValue]) {
        try requireRule((1...200).contains(periods), "统计期数须为 1~200")
        if let cutoff { try PredictionRules.validateTarget(cutoff) }
        let end = cutoff == nil ? "" : " AND CAST(issue AS INTEGER)<=?"
        let filter = """
        e.lottery_type=? AND e.issue IN (SELECT issue FROM archive_draw_heads WHERE lottery_type=?\(end) \
        ORDER BY CAST(issue AS INTEGER) DESC LIMIT ?)
        """
        var args: [SQLiteValue] = [.text(type.rawValue), .text(type.rawValue)]
        if let cutoff { args.append(.text(cutoff)) }
        args.append(.integer(Int64(periods)))
        return (filter, args)
    }

    private let active = """
    FROM archive_evaluations e JOIN archive_draw_heads h ON e.lottery_type=h.lottery_type AND e.issue=h.issue \
    AND e.draw_revision=h.draw_revision AND e.rule_version=h.rule_version
    """

    private let eligibility = """
    CASE WHEN origin<>'REALTIME_RECOMMEND' THEN 'REVIEW' WHEN timing_status='POST_DRAW' THEN 'POST_DRAW' \
    WHEN timing_status='CONFIRMED_PRE_DRAW' AND prospective=1 THEN 'FORMAL' ELSE 'UNKNOWN' END
    """

    public func performance(
        _ type: LotteryType,
        periods: Int,
        cutoff: String?,
        policyKey: String? = nil
    ) throws -> PerformanceReport {
        let (scopeFilter, scopeArgs) = try scope(type, periods, cutoff)
        let filter = scopeFilter + (policyKey == nil ? "" : " AND e.policy_key=?")
        let args = scopeArgs + (policyKey.map { [SQLiteValue.text($0)] } ?? [])
        let base = "SELECT e.* \(active) WHERE \(filter)"
        let tracks = """
        SELECT * FROM (\(base)) UNION ALL SELECT subject_id,lottery_type,issue,draw_revision,rule_version,\
        'AI_ACCEPTED' AS track,kind,play_type,red_count,blue_count,strategy_id,policy_key,run_id,timing_status,origin,\
        red_hits,blue_hits,expected_red,expected_blue,random_red,random_blue,constrained_red,constrained_blue,\
        constrained_samples,pool_red,pool_blue,prospective,accepted,numbers_hash,evaluated_at_epoch \
        FROM (\(base)) WHERE track='AI_ORIGINAL' AND accepted=1
        """
        let grouped = try sql.query(
            """
            SELECT issue,track,kind,play_type,red_count,blue_count,\(eligibility) AS eligibility,COUNT(*) AS plans,
            AVG(red_hits) AS r,AVG(blue_hits) AS b,AVG(random_red) AS rr,AVG(random_blue) AS rb,
            CASE WHEN MIN(constrained_samples)>=32 THEN AVG(constrained_red) END AS cr,
            CASE WHEN MIN(constrained_samples)>=32 THEN AVG(constrained_blue) END AS cb,
            AVG(pool_red) AS pr,AVG(pool_blue) AS pb
            FROM (\(tracks)) GROUP BY issue,track,kind,play_type,red_count,blue_count,eligibility
            """,
            args + args
        )

        var order: [String] = []
        var buckets: [String: [SQLiteRow]] = [:]
        for row in grouped {
            let key = [
                row["track"], row["kind"], row["play_type"], row["red_count"], row["blue_count"], row["eligibility"]
            ].map { $0 ?? "" }.joined(separator: "\u{1}")
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(row)
        }

        var rows: [PerformanceRow] = []
        for key in order {
            guard let values = buckets[key], let first = values.first else { continue }
            func avg(_ name: String) -> Double? {
                let parsed = values.compactMap { $0.double(name) }
                guard parsed.count == values.count else { return nil }
                return parsed.reduce(0, +) / Double(parsed.count)
            }
            guard let redMean = avg("r"),
                  let blueMean = avg("b"),
                  let randomRed = avg("rr"),
                  let randomBlue = avg("rb") else { continue }
            let track = first["track"] ?? ""
            rows.append(
                PerformanceRow(
                    track: track,
                    kind: first["kind"] ?? "",
                    play: first["play_type"],
                    redCount: first.int("red_count") ?? 0,
                    blueCount: first.int("blue_count") ?? 0,
                    eligibility: first["eligibility"] ?? "",
                    issues: values.count,
                    plans: values.reduce(0) { $0 + (Int($1["plans"] ?? "") ?? 0) },
                    redMean: redMean,
                    blueMean: blueMean,
                    randomRed: randomRed,
                    randomBlue: randomBlue,
                    constrainedRed: avg("cr"),
                    constrainedBlue: avg("cb"),
                    poolRed: track == "AI_ACCEPTED" ? avg("pr") : nil,
                    poolBlue: track == "AI_ACCEPTED" ? avg("pb") : nil
                )
            )
        }
        rows.sort { lhs, rhs in
            if lhs.eligibility != rhs.eligibility { return lhs.eligibility < rhs.eligibility }
            if lhs.track != rhs.track { return lhs.track < rhs.track }
            if lhs.kind != rhs.kind { return lhs.kind < rhs.kind }
            if lhs.redCount != rhs.redCount { return lhs.redCount < rhs.redCount }
            return lhs.blueCount < rhs.blueCount
        }

        let cutoffEnd = cutoff == nil ? "" : " AND CAST(issue AS INTEGER)<=?"
        let requests = try sql.query(
            """
            SELECT COALESCE(SUM(requested_count),0) AS requested,COALESCE(SUM(accepted_count),0) AS retained
            FROM ai_request_archive WHERE lottery_type=? AND target_issue IN (
                SELECT issue FROM archive_draw_heads WHERE lottery_type=?\(cutoffEnd) \
                ORDER BY CAST(issue AS INTEGER) DESC LIMIT ?)
            """,
            scopeArgs
        ).first
        let settled = Set(
            try sql.query("SELECT issue FROM archive_draw_heads WHERE lottery_type=?", [.text(type.rawValue)])
                .compactMap { $0["issue"] }
        )
        let formalIssues = Set(grouped.filter { $0["eligibility"] == "FORMAL" }.compactMap { $0["issue"] }).count
        let observationIssues = Set(grouped.filter { $0["eligibility"] != "FORMAL" }.compactMap { $0["issue"] }).count
        let pending = try targets(type).filter { !settled.contains($0) }.count
        return PerformanceReport(
            rows: rows,
            issues: Set(grouped.compactMap { $0["issue"] }).count,
            formalIssues: formalIssues,
            observationIssues: observationIssues,
            pendingIssues: pending,
            requestedGroups: Int(requests?["requested"] ?? "") ?? 0,
            retainedGroups: Int(requests?["retained"] ?? "") ?? 0
        )
    }

    // MARK: - 学习上下文

    public func learning(_ request: AiRecommendationRequest, _ options: AiMemoryOptions) throws -> LearningContext {
        try sql.transaction {
            let type = request.lotteryType
            let cutoff = request.analysis.issue
            let key = ArchiveLearningStore.policyKey(SafeAiArchiveFacts.from(request))
            let report = try performance(type, periods: options.historyPeriods, cutoff: cutoff, policyKey: key)
            let (filter, args) = try scope(type, options.historyPeriods, cutoff)
            let evidence = try sql.query(
                """
                SELECT e.issue,e.strategy_id,
                AVG((red_hits-constrained_red)*1.0/MAX(red_count,1)+(blue_hits-constrained_blue)*1.0/MAX(blue_count,1)) AS score
                \(active) WHERE \(filter) AND track='LOCAL_CANDIDATE' AND e.policy_key=? AND timing_status='CONFIRMED_PRE_DRAW'
                AND origin='REALTIME_RECOMMEND' AND prospective=1 AND constrained_samples>=32
                GROUP BY e.issue,e.strategy_id ORDER BY CAST(e.issue AS INTEGER)
                """,
                args + [.text(key)]
            )
            let shape = CandidateRules.from(r: request)
            let families = WindowStrategy.allCases
                .filter { $0 != .CONSECUTIVE || shape.redCount >= 2 }
                .map { $0.rawValue }

            var scores: [String: [Double]] = [:]
            for row in evidence {
                guard let strategy = row["strategy_id"], let score = row.double("score") else { continue }
                scores[strategy, default: []].append(score)
            }
            var distinctIssues: [String] = []
            for issue in evidence.compactMap({ $0["issue"] }) where !distinctIssues.contains(issue) {
                distinctIssues.append(issue)
            }
            let asOf = distinctIssues.max { NumberFormat.compareNumeric($0, $1) == .orderedAscending } ?? ""
            let digest = StableSeed.hex(
                evidence.map { "\($0["issue"] ?? ""):\($0["strategy_id"] ?? ""):\($0["score"] ?? "")" }.joined()
            )
            let saved = try sql.query(
                "SELECT * FROM archive_policy_state WHERE lottery_type=? AND policy_key=? AND history_periods=?",
                [.text(type.rawValue), .text(key), .integer(Int64(options.historyPeriods))]
            ).first
            let historical: Bool = {
                guard let savedAsOf = saved?["as_of_issue"], NumberFormat.isDigits(savedAsOf) else { return false }
                return NumberFormat.compareNumeric(savedAsOf, cutoff) == .orderedDescending
            }()
            let old = historical ? nil : saved

            var weights = AdaptivePolicyEngine.uniform(families: families)
            if let raw = old?["weights_json"],
               let value = try? JSONParser.parse(raw),
               let object = value.asObject {
                var parsed = OrderedMap<String, Double>()
                var valid = true
                for (name, item) in object.pairs {
                    guard let number = item.asDouble else {
                        valid = false
                        break
                    }
                    parsed[name] = number
                }
                if valid {
                    let sameKeys = parsed.count == families.count && Set(parsed.keys) == Set(families)
                    let bounded = parsed.values.allSatisfy { $0.isFinite && $0 >= 0.1 }
                    let normalized = abs(parsed.values.reduce(0, +) - 1.0) < 1e-8
                    if sameKeys && bounded && normalized { weights = parsed }
                }
            }

            var status = "INSUFFICIENT_DATA"
            if distinctIssues.count < 30 { weights = AdaptivePolicyEngine.uniform(families) }
            if options.adaptive && distinctIssues.count >= 30 {
                let oldAsOf = old?["as_of_issue"] ?? ""
                let newer = old == nil
                    || oldAsOf.isEmpty
                    || NumberFormat.compareNumeric(asOf, oldAsOf) == .orderedDescending
                let proposed = AdaptivePolicyEngine.proposed(scores: scores, families: families)
                if newer { weights = AdaptivePolicyEngine.bounded(previous: weights, target: proposed) }
                let uniform = AdaptivePolicyEngine.uniform(families)
                if old != nil && !newer && (old?["evidence_digest"] != digest || old?["status"] == "CORRECTION_FROZEN") {
                    status = "CORRECTION_FROZEN"
                } else if proposed.pairs.allSatisfy({ abs($0.value - (uniform[$0.key] ?? 0)) < 1e-10 }) {
                    status = "NO_ADVANTAGE_EVIDENCE"
                } else {
                    status = "CONTROLLED"
                }
            }
            if !options.adaptive {
                weights = AdaptivePolicyEngine.uniform(families)
                status = "DISABLED"
            }

            let weightsText = weights.pairs.map { "\($0.key)=\($0.value)" }.joined(separator: ",")
            let version = String(StableSeed.hex("policy-v1:\(key):\(asOf):\(weightsText):\(digest)").prefix(16))
            var highWater = ""
            for candidate in [old?["as_of_issue"], asOf].compactMap({ $0 }) where !candidate.isBlankText {
                if highWater.isEmpty || NumberFormat.compareNumeric(candidate, highWater) == .orderedDescending {
                    highWater = candidate
                }
            }
            if options.adaptive && !historical {
                var weightsObject = JSONObject()
                for (name, value) in weights { weightsObject[name] = .number(value) }
                let weightsJson = JSONWriter.string(from: .object(weightsObject))
                if old == nil {
                    try insert("archive_policy_state", [
                        ("lottery_type", .text(type.rawValue)),
                        ("policy_key", .text(key)),
                        ("history_periods", .integer(Int64(options.historyPeriods))),
                        ("as_of_issue", .text(asOf)),
                        ("weights_json", .text(weightsJson)),
                        ("evidence_digest", .text(digest)),
                        ("status", .text(status)),
                        ("policy_version", .text(version))
                    ])
                } else {
                    try sql.execute(
                        """
                        UPDATE archive_policy_state SET as_of_issue=?,weights_json=?,evidence_digest=?,status=?,policy_version=?
                        WHERE lottery_type=? AND policy_key=? AND history_periods=?
                        """,
                        [
                            .text(highWater),
                            .text(weightsJson),
                            .text(digest),
                            .text(status),
                            .text(version),
                            .text(type.rawValue),
                            .text(key),
                            .integer(Int64(options.historyPeriods))
                        ]
                    )
                }
            }

            let formal = report.rows.filter { row in
                row.eligibility == "FORMAL"
                    && row.kind == PredictionKind.SINGLE.rawValue
                    && row.redCount == shape.redCount
                    && row.blueCount == shape.blueCount
                    && (type != .KL8 || row.play == request.kl8PlayType.rawValue)
            }
            let summary: String
            if formal.isEmpty {
                summary = "没有具备开奖前时间证据的历史成绩；不根据观察成绩调整策略。"
            } else {
                summary = formal.prefix(12).map { row in
                    """
                    \(row.track)/\(row.kind)/\(row.redCount)+\(row.blueCount)：\(row.issues)期\(row.plans)组，\
                    红均\(NumberFormat.fixed(row.redMean, fractionDigits: 2))，\
                    蓝均\(NumberFormat.fixed(row.blueMean, fractionDigits: 2))
                    """
                }.joined(separator: "；")
            }
            let uniquePlans = Int(
                try sql.query("SELECT COUNT(*) AS n \(active) WHERE \(filter)", args).first?["n"] ?? ""
            ) ?? 0
            return LearningContext(
                asOfIssue: cutoff,
                historyPeriods: options.historyPeriods,
                formalIssues: distinctIssues.count,
                observationIssues: report.observationIssues,
                evaluatedPlans: uniquePlans,
                requestedGroups: report.requestedGroups,
                retainedGroups: report.retainedGroups,
                formalSummary: summary,
                weights: weights,
                policyKey: key,
                policyStatus: historical ? "HISTORICAL_SCOPED" : status,
                policyVersion: version,
                evidenceDigest: digest
            )
        }
    }

    // MARK: - 静态工具

    private static var locks: [LotteryType: NSLock] = [:]
    private static let locksGuard = NSLock()

    public static func lock(for type: LotteryType) -> NSLock {
        locksGuard.lock()
        defer { locksGuard.unlock() }
        if let existing = locks[type] { return existing }
        let created = NSLock()
        locks[type] = created
        return created
    }

    public static func policyKey(_ f: SafeAiArchiveFacts) -> String {
        let play: String
        if f.lotteryType == .KL8 {
            play = f.kl8PlayType?.rawValue ?? "UNKNOWN"
        } else {
            play = "\(f.lotteryType.redCount)+\(f.lotteryType.blueCount)"
        }
        let hard: String
        if let name = f.windowContext?.strategy.rawValue, name == "SEGMENT" || name == "CONSECUTIVE" {
            hard = name
        } else {
            hard = "NONE"
        }
        let basis: String
        if let window = f.windowContext {
            basis = "frequency-v1:\(window.stats.requestedPeriods)"
        } else {
            basis = "omission-v1"
        }
        return "candidate-v1:\(basis):\(play):\(hard):\(f.mode == .HEART_FUSION)"
    }
}
