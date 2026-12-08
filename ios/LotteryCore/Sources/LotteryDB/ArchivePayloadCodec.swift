import Foundation
import LotteryCore

/// 归档 JSON 协议：只依赖显式字段名，不依赖业务类型的反射，
/// 因此与 Android 端一样不受模型字段改名影响。
public enum ArchivePayloadCodec {
    public static let VERSION = 2

    // MARK: - 基础构造

    private static func obj(_ pairs: [(String, JSONValue?)]) -> JSONObject {
        var object = JSONObject()
        for (name, value) in pairs {
            if let value { object[name] = value }
        }
        return object
    }

    private static func intArray(_ values: [Int]) -> JSONValue {
        .array(values.map { .integer(Int64($0)) })
    }

    private static func intObject(_ map: OrderedMap<Int, Int>) -> JSONValue {
        var object = JSONObject()
        for (key, value) in map { object[String(key)] = .integer(Int64(value)) }
        return .object(object)
    }

    private static func intListObject(_ map: OrderedMap<Int, [Int]>) -> JSONValue {
        var object = JSONObject()
        for (key, value) in map { object[String(key)] = intArray(value) }
        return .object(object)
    }

    private static func stringListObject(_ map: OrderedMap<String, [Int]>) -> JSONValue {
        var object = JSONObject()
        for (key, value) in map { object[key] = intArray(value) }
        return .object(object)
    }

    private static func doubleObject(_ map: OrderedMap<String, Double>) -> JSONValue {
        var object = JSONObject()
        for (key, value) in map { object[key] = .number(value) }
        return .object(object)
    }

    private static func groups(_ values: [Pair<[Int], [Int]>], legacy: Bool = false) -> JSONValue {
        .array(values.map { pair in
            .object(
                legacy
                    ? obj([("first", intArray(pair.first)), ("second", intArray(pair.second))])
                    : obj([("reds", intArray(pair.first)), ("blues", intArray(pair.second))])
            )
        })
    }

    // MARK: - 号码数组

    public static func encodeNumbers(_ values: [Int]) -> String {
        JSONWriter.string(from: intArray(values))
    }

    public static func encodeGroups(_ values: [Pair<[Int], [Int]>]) -> String {
        JSONWriter.string(
            from: .object(obj([("payload_schema_version", .integer(Int64(VERSION))), ("groups", groups(values))]))
        )
    }

    public static func decodeGroups(_ raw: String) throws -> [Pair<[Int], [Int]>] {
        let root = try JSONParser.parse(raw)
        let rows: [JSONValue]
        if case .array(let items) = root {
            rows = items
        } else if case .object(let envelope) = root {
            try requireRule(try version(envelope) == VERSION, "不支持的收集归档格式版本")
            guard let value = envelope["groups"], case .array(let items) = value else {
                throw RuleViolation("归档号码数组损坏")
            }
            rows = items
        } else {
            throw RuleViolation("归档号码数组损坏")
        }
        return try rows.map { element in
            guard let row = element.asObject else { throw RuleViolation("归档号码数组损坏") }
            return Pair(try numbers(row["reds"] ?? row["first"]), try numbers(row["blues"] ?? row["second"]))
        }
    }

    private static func numbers(_ value: JSONValue?) throws -> [Int] {
        guard let value, let items = value.asArray else { throw RuleViolation("归档号码数组损坏") }
        return try items.map { element in
            guard let number = element.asInt else { throw RuleViolation("归档号码不是整数") }
            return number
        }
    }

    private static func version(_ root: JSONObject) throws -> Int {
        guard let value = root["payload_schema_version"] else { return 1 }
        guard let number = value.asInt else { throw RuleViolation("归档格式版本号无效") }
        return number
    }

    // MARK: - 收集批次

    private static func collection(_ snapshot: CollectionSnapshot, legacy: Bool) -> JSONObject {
        obj([
            ("lotteryType", .string(snapshot.lotteryType.rawValue)),
            ("targetIssue", .string(snapshot.targetIssue)),
            ("rawText", .string(snapshot.rawText)),
            ("groups", groups(snapshot.groups, legacy: legacy)),
            ("sourceLabel", .string(snapshot.sourceLabel)),
            ("origin", .string(snapshot.origin.rawValue)),
            ("parserVersion", .string(snapshot.parserVersion)),
            ("declaredKind", .string(snapshot.declaredKind.rawValue)),
            ("kl8PlayType", snapshot.kl8PlayType.map { JSONValue.string($0.rawValue) })
        ])
    }

    public static func collectionHash(_ snapshot: CollectionSnapshot) -> String {
        StableSeed.hex(
            JSONWriter.string(
                from: .object(obj([
                    ("payload_schema_version", .integer(Int64(VERSION))),
                    ("snapshot", .object(collection(snapshot, legacy: false)))
                ]))
            )
        )
    }

    // MARK: - 事实快照

    private static func levels(_ values: [MissingGroupLevel]) -> JSONValue {
        .array(values.map { level in
            .object(obj([
                ("level", .string(level.level)),
                ("allNumbers", intArray(level.allNumbers)),
                ("hitNumbers", intArray(level.hitNumbers))
            ]))
        })
    }

    private static func analysis(_ value: IssueAnalysis) -> JSONObject {
        obj([
            ("lotteryType", .string(value.lotteryType.rawValue)),
            ("issue", .string(value.issue)),
            ("drawDate", .string(value.drawDate)),
            ("redBalls", intArray(value.redBalls)),
            ("blueBalls", intArray(value.blueBalls)),
            ("oddEvenRatio", .string(value.oddEvenRatio)),
            ("zoneRatio", .string(value.zoneRatio)),
            ("sumValue", .integer(Int64(value.sumValue))),
            ("spanValue", .integer(Int64(value.spanValue))),
            ("consecutivePairs", .array(value.consecutivePairs.map { .string($0) })),
            ("sameTailPairs", intListObject(value.sameTailPairs)),
            ("redMissingValues", intArray(value.redMissingValues)),
            ("blueMissingValues", intArray(value.blueMissingValues)),
            ("maxRedMissing", .integer(Int64(value.maxRedMissing))),
            ("missingSum", .integer(Int64(value.missingSum))),
            ("currentDrawnGroups", stringListObject(value.currentDrawnGroups)),
            ("allMissingGroups", levels(value.allMissingGroups)),
            ("nextSimulatedGroups", levels(value.nextSimulatedGroups)),
            ("hotNumbers", intArray(value.hotNumbers)),
            ("warmNumbers", intArray(value.warmNumbers)),
            ("coldNumbers", intArray(value.coldNumbers))
        ])
    }

    private static func stats(_ value: WindowFrequencyStats) -> JSONObject {
        obj([
            ("type", .string(value.type.rawValue)),
            ("requestedPeriods", .integer(Int64(value.requestedPeriods))),
            ("sampleCount", .integer(Int64(value.sampleCount))),
            ("firstIssue", .string(value.firstIssue)),
            ("lastIssue", .string(value.lastIssue)),
            ("excludedCount", .integer(Int64(value.excludedCount))),
            ("redFrequency", intObject(value.redFrequency)),
            ("blueFrequency", intObject(value.blueFrequency)),
            ("sumMean", .number(value.sumMean)),
            ("sumMedian", .number(value.sumMedian)),
            ("sumStdDev", .number(value.sumStdDev)),
            ("sumHistogram", intObject(value.sumHistogram)),
            ("oddHistogram", intObject(value.oddHistogram)),
            ("consecutiveHistogram", intObject(value.consecutiveHistogram))
        ])
    }

    private static func memory(_ value: LearningContext) -> JSONObject {
        obj([
            ("asOfIssue", .string(value.asOfIssue)),
            ("historyPeriods", .integer(Int64(value.historyPeriods))),
            ("formalIssues", .integer(Int64(value.formalIssues))),
            ("observationIssues", .integer(Int64(value.observationIssues))),
            ("evaluatedPlans", .integer(Int64(value.evaluatedPlans))),
            ("requestedGroups", .integer(Int64(value.requestedGroups))),
            ("retainedGroups", .integer(Int64(value.retainedGroups))),
            ("formalSummary", .string(value.formalSummary)),
            ("weights", doubleObject(value.weights)),
            ("policyKey", .string(value.policyKey)),
            ("policyStatus", .string(value.policyStatus)),
            ("policyVersion", .string(value.policyVersion)),
            ("evidenceDigest", .string(value.evidenceDigest))
        ])
    }

    private static func selection(_ value: CandidateSelectionContext) -> JSONObject {
        obj([
            ("seed", .integer(value.seed)),
            ("baselineOrder", .array(value.baselineOrder.map { .string($0) })),
            ("generatorVersion", .string(value.generatorVersion)),
            ("evaluationProtocol", .string(value.evaluationProtocol)),
            ("basis", .string(value.basis)),
            ("candidates", .array(value.candidates.map { candidate in
                .object(obj([
                    ("id", .string(candidate.id)),
                    ("strategy", .string(candidate.strategy)),
                    ("reds", intArray(candidate.reds)),
                    ("blues", intArray(candidate.blues)),
                    ("sum", .integer(Int64(candidate.sum))),
                    ("odd", .integer(Int64(candidate.odd))),
                    ("zones", intArray(candidate.zones)),
                    ("consecutive", .integer(Int64(candidate.consecutive))),
                    ("heartOverlap", .integer(Int64(candidate.heartOverlap))),
                    ("minOtherOverlap", .integer(Int64(candidate.minOtherOverlap))),
                    ("maxOtherOverlap", .integer(Int64(candidate.maxOtherOverlap)))
                ]))
            }))
        ])
    }

    public static func encodeFacts(_ value: SafeAiArchiveFacts) -> String {
        JSONWriter.string(
            from: .object(obj([
                ("payload_schema_version", .integer(Int64(VERSION))),
                ("lotteryType", .string(value.lotteryType.rawValue)),
                ("targetIssue", .string(value.targetIssue)),
                ("mode", .string(value.mode.rawValue)),
                ("analysis", .object(analysis(value.analysis))),
                ("windowContext", value.windowContext.map { context in
                    JSONValue.object(obj([
                        ("stats", .object(stats(context.stats))),
                        ("strategy", .string(context.strategy.rawValue))
                    ]))
                }),
                ("hearts", intArray(value.hearts)),
                ("otherRedFrequency", .array(value.otherRedFrequency.map { pair in
                    .object(obj([("number", .integer(Int64(pair.first))), ("count", .integer(Int64(pair.second)))]))
                })),
                ("otherBlueFrequency", .array(value.otherBlueFrequency.map { pair in
                    .object(obj([("number", .integer(Int64(pair.first))), ("count", .integer(Int64(pair.second)))]))
                })),
                ("collectedGroups", groups(value.collectedGroups)),
                ("kl8PlayType", value.kl8PlayType.map { JSONValue.string($0.rawValue) }),
                ("requestedCount", .integer(Int64(value.requestedCount))),
                ("memoryContext", value.memoryContext.map { JSONValue.object(memory($0)) }),
                ("selectionContext", value.selectionContext.map { JSONValue.object(selection($0)) })
            ]))
        )
    }

    /// 返回归一化到协议 v2 的事实对象；绝不反射当前业务模型。
    public static func decodeFacts(_ raw: String) throws -> JSONObject {
        let root = try JSONParser.parse(raw)
        guard case .object(var object) = root else { throw RuleViolation("不支持的事实归档格式版本") }
        let current = try version(object)
        try requireRule((1...VERSION).contains(current), "不支持的事实归档格式版本")
        if current == 1 {
            for name in ["otherRedFrequency", "otherBlueFrequency"] {
                guard let rows = object[name]?.asArray else { continue }
                object[name] = .array(try rows.map { row in
                    guard let rowObject = row.asObject else { throw RuleViolation("归档频次行损坏") }
                    return .object(obj([("number", rowObject["first"]), ("count", rowObject["second"])]))
                })
            }
            if let collected = object["collectedGroups"] {
                object["collectedGroups"] = groups(try decodeGroups(JSONWriter.string(from: collected)))
            }
        }
        object["payload_schema_version"] = .integer(Int64(VERSION))
        return object
    }

    public static func selectionFromFacts(_ raw: String) throws -> CandidateSelectionContext? {
        guard let value = try decodeFacts(raw)["selectionContext"]?.asObject else { return nil }
        let candidateRows = try requireArray(value["candidates"], "候选池归档损坏")
        let candidates: [LocalCandidate] = try candidateRows.map { element in
            guard let candidate = element.asObject else { throw RuleViolation("候选池归档损坏") }
            return LocalCandidate(
                id: try requireString(candidate["id"], "候选池归档损坏"),
                strategy: try requireString(candidate["strategy"], "候选池归档损坏"),
                reds: try numbers(candidate["reds"]),
                blues: try numbers(candidate["blues"]),
                sum: try requireInt(candidate["sum"], "候选池归档损坏"),
                odd: try requireInt(candidate["odd"], "候选池归档损坏"),
                zones: try numbers(candidate["zones"]),
                consecutive: try requireInt(candidate["consecutive"], "候选池归档损坏"),
                heartOverlap: try requireInt(candidate["heartOverlap"], "候选池归档损坏"),
                minOtherOverlap: try requireInt(candidate["minOtherOverlap"], "候选池归档损坏"),
                maxOtherOverlap: try requireInt(candidate["maxOtherOverlap"], "候选池归档损坏")
            )
        }
        try requireRule((1...20).contains(candidates.count), "候选池归档损坏")
        let ids = candidates.map { $0.id }
        try requireRule(Set(ids).count == ids.count, "候选池归档损坏")
        let order = try requireArray(value["baselineOrder"], "候选池归档损坏").map { element in
            try requireString(element, "候选池归档损坏")
        }
        try requireRule(order.count == candidates.count && Set(order) == Set(ids), "候选池归档损坏")
        return CandidateSelectionContext(
            seed: try requireInt64(value["seed"], "候选池归档损坏"),
            candidates: candidates,
            baselineOrder: order,
            generatorVersion: try requireString(value["generatorVersion"], "候选池归档损坏"),
            evaluationProtocol: try requireString(value["evaluationProtocol"], "候选池归档损坏"),
            basis: try requireString(value["basis"], "候选池归档损坏")
        )
    }

    private static func requireArray(_ value: JSONValue?, _ message: String) throws -> [JSONValue] {
        guard let items = value?.asArray else { throw RuleViolation(message) }
        return items
    }

    private static func requireString(_ value: JSONValue?, _ message: String) throws -> String {
        guard let text = value?.asString else { throw RuleViolation(message) }
        return text
    }

    private static func requireInt(_ value: JSONValue?, _ message: String) throws -> Int {
        guard let number = value?.asInt else { throw RuleViolation(message) }
        return number
    }

    private static func requireInt64(_ value: JSONValue?, _ message: String) throws -> Int64 {
        guard let number = value?.asInt64 else { throw RuleViolation(message) }
        return number
    }

    // MARK: - 提示词

    public static func encodePrompt(_ value: AiPromptContent) -> String {
        JSONWriter.string(
            from: .object(obj([
                ("payload_schema_version", .integer(Int64(VERSION))),
                ("system", .string(value.system)),
                ("user", .string(value.user))
            ]))
        )
    }

    public static func decodePrompt(_ raw: String) throws -> AiPromptContent {
        let root = try JSONParser.parse(raw)
        guard let object = root.asObject else { throw RuleViolation("不支持的提示词归档格式版本") }
        let current = try version(object)
        try requireRule((1...VERSION).contains(current), "不支持的提示词归档格式版本")
        return AiPromptContent(
            system: try requireString(object["system"], "提示词归档内容缺失"),
            user: try requireString(object["user"], "提示词归档内容缺失")
        )
    }
}
