import Foundation

public struct AiCandidateSelectionResult: Equatable {
    public let validation: AiBetValidation
    public let explanation: String
    public let summary: String

    public init(validation: AiBetValidation, explanation: String, summary: String) {
        self.validation = validation
        self.explanation = explanation
        self.summary = summary
    }
}

/// 候选编号选择模式：模型只能返回编号，号码永远来自本地候选池。
public enum AiCandidateSelectionParser {

    public static func parse(
        _ content: String,
        _ request: AiRecommendationRequest,
        checkCancelled: CancellationCheck = noCancellationCheck
    ) throws -> AiCandidateSelectionResult {
        guard let selection = request.selectionContext else {
            throw RuleViolation("缺少本地候选上下文")
        }
        var candidates: [String: LocalCandidate] = [:]
        for candidate in selection.candidates { candidates[candidate.id] = candidate }
        let rules = CandidateRules.from(r: request)
        var accepted: [Pair<[Int], [Int]>] = []
        var audit: [ArchivedCandidate] = []
        var rejected = OrderedMap<String, Int>()
        var used = Set<String>()

        func reject(_ ordinal: Int, _ id: String, _ reason: String, _ candidate: LocalCandidate? = nil) {
            rejected[reason] = (rejected[reason] ?? 0) + 1
            audit.append(
                ArchivedCandidate(
                    ordinal: ordinal,
                    rawLine: id.takeText(2048),
                    reds: candidate?.reds,
                    blues: candidate?.blues,
                    rejection: reason,
                    candidateId: id.takeText(100)
                )
            )
        }

        let body = stripFence(content.trimmingCharacters(in: .whitespacesAndNewlines), prefix: "```json")
        var root: JSONObject? = nil
        if let value = try? JSONParser.parse(body), let object = value.asObject {
            root = object
        }
        if root == nil, let start = body.firstIndex(of: "{"), let end = body.lastIndex(of: "}"), start < end {
            let slice = String(body[start...end])
            if let value = try? JSONParser.parse(slice), let object = value.asObject {
                root = object
            }
        }
        let ids = root?["candidate_ids"]?.asArray
        guard let root, let ids, ids.count <= 200 else {
            reject(1, "", "未返回有效的候选编号JSON")
            return AiCandidateSelectionResult(
                validation: AiBetValidation(bets: [], parsedCount: 0, rejectionReasons: rejected, entries: audit),
                explanation: "响应格式不符合候选选择要求",
                summary: "候选选择未通过"
            )
        }

        for (index, value) in ids.enumerated() {
            try checkNotCancelled(checkCancelled)
            guard let id = value.asString else {
                reject(index + 1, JSONWriter.string(from: value), "候选编号必须为字符串")
                continue
            }
            guard let candidate = candidates[id] else {
                reject(index + 1, id, "候选编号不存在")
                continue
            }
            if !used.insert(id).inserted {
                reject(index + 1, id, "候选编号重复", candidate)
                continue
            }
            if let invalid = rules.rejection(reds: candidate.reds, blues: candidate.blues) {
                reject(index + 1, id, invalid, candidate)
                continue
            }
            if accepted.count >= request.betCount {
                reject(index + 1, id, "超过请求注数", candidate)
                continue
            }
            audit.append(
                ArchivedCandidate(
                    ordinal: index + 1,
                    rawLine: id,
                    reds: candidate.reds,
                    blues: candidate.blues,
                    acceptedIndex: accepted.count,
                    candidateId: id
                )
            )
            accepted.append(Pair(candidate.reds, candidate.blues))
        }

        func text(_ name: String, _ fallback: String) -> String {
            guard let value = root[name]?.asString else { return fallback }
            return value.takeText(2000)
        }

        return AiCandidateSelectionResult(
            validation: AiBetValidation(
                bets: accepted,
                parsedCount: ids.count,
                rejectionReasons: rejected,
                entries: audit
            ),
            explanation: text("explanation", "模型未提供说明"),
            summary: text("strategy_summary", "从本地合法候选中选择")
        )
    }

    /// 等价于 Kotlin `removePrefix(...).removeSuffix("```").trim()`：前后缀不存在时原样返回。
    private static func stripFence(_ text: String, prefix: String) -> String {
        var value = text
        if value.hasPrefix("```json") {
            value.removeFirst(prefix.count)
        } else if value.hasPrefix("```") {
            value.removeFirst(3)
        }
        if value.hasSuffix("```") {
            value.removeLast(3)
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
