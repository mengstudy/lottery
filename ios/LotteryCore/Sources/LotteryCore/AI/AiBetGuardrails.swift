import Foundation

public struct AiBetValidation: Equatable {
    /// (红球, 蓝球)
    public let bets: [Pair<[Int], [Int]>]
    public let parsedCount: Int
    public let rejectionReasons: OrderedMap<String, Int>
    public let entries: [ArchivedCandidate]

    public init(
        bets: [Pair<[Int], [Int]>] = [],
        parsedCount: Int = 0,
        rejectionReasons: OrderedMap<String, Int> = OrderedMap(),
        entries: [ArchivedCandidate] = []
    ) {
        self.bets = bets
        self.parsedCount = parsedCount
        self.rejectionReasons = rejectionReasons
        self.entries = entries
    }
}

/// 只解析【推荐第N注】行，绝不修复非法注，也绝不到正文里挖号码。
public enum AiBetGuardrails {
    private static let tagged = #"^【推荐第\s*\d+\s*注】\s*红球\s*[:：]\s*(.*)$"#
    private static let numberList = #"[0-9]+(?:[\s,，]+[0-9]+)*"#
    private static let wildcardNumberList = #"(?:-1|[0-9]+)(?:[\s,，]+(?:-1|[0-9]+))*"#

    public static func parse(
        _ text: String,
        _ request: AiRecommendationRequest,
        checkCancelled: CancellationCheck = noCancellationCheck
    ) throws -> AiBetValidation {
        if request.selectionContext != nil {
            return try AiCandidateSelectionParser.parse(text, request, checkCancelled: checkCancelled).validation
        }
        try requireRule((1...20).contains(request.betCount), "推荐注数须为1~20")
        if let window = request.windowContext {
            try requireRule(
                request.lotteryType.supportsWindowStrategy && window.stats.type == request.lotteryType,
                "频次策略与彩种不匹配"
            )
        }
        let type = request.lotteryType
        let rules = CandidateRules.from(r: request)
        var accepted: [Pair<[Int], [Int]>] = []
        var rejected = OrderedMap<String, Int>()
        var parsed = 0
        var entries: [ArchivedCandidate] = []
        var auditLine = ""
        var auditReds: [Int]? = nil
        var auditBlues: [Int]? = nil

        func reject(_ reason: String) {
            rejected[reason] = (rejected[reason] ?? 0) + 1
            entries.append(
                ArchivedCandidate(
                    ordinal: parsed,
                    rawLine: auditLine,
                    reds: auditReds,
                    blues: auditBlues,
                    rejection: reason
                )
            )
        }

        let allowWildcard = type.isDigit3Type
            && (request.digit3PlayType == .ONE_D || request.digit3PlayType == .TWO_D)

        func parseNumbers(_ part: String, isRed: Bool) -> [Int]? {
            let value = part.trimmingCharacters(in: .whitespacesAndNewlines)
            let pattern = (isRed && allowWildcard) ? wildcardNumberList : numberList
            guard TextRegex.matchesEntire(pattern, value) else { return nil }
            var numbers: [Int] = []
            for token in value.split(whereSeparator: { $0 == "," || $0 == "，" || $0.isWhitespace }) {
                guard let number = Int(token) else { return nil }
                numbers.append(number)
            }
            return numbers
        }

        for rawLine in text.textLines {
            try checkNotCancelled(checkCancelled)
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            auditLine = line.takeText(2048)
            auditReds = nil
            auditBlues = nil
            let body: String
            if let match = TextRegex.entireMatch(tagged, line) {
                body = TextRegex.group(match, 1, in: line) ?? ""
            } else if line.hasPrefix("【推荐") {
                parsed += 1
                reject("推荐格式错误")
                continue
            } else {
                continue
            }
            parsed += 1
            let parts = body.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
            if parts.count != (type.blueCount == 0 ? 1 : 2) {
                reject("红蓝球分隔格式错误")
                continue
            }
            let reds = parseNumbers(parts[0], isRed: true)
            let blues: [Int]?
            if type.blueCount == 0 {
                blues = []
            } else {
                let bluePart = TextRegex.replacingFirst(
                    parts[1].trimmingCharacters(in: .whitespacesAndNewlines),
                    pattern: #"^蓝球\s*[:：]\s*"#,
                    with: ""
                )
                blues = parseNumbers(bluePart, isRed: false)
            }
            auditReds = reds
            auditBlues = blues
            guard let reds, let blues else {
                reject("包含非整数或多余文本")
                continue
            }
            if let problem = rules.rejection(reds: reds, blues: blues) {
                reject(problem)
                continue
            }
            let keepOrder = type.keepRedOrder && !request.digit3PlayType.isOrderInsensitive
            let normalized = Pair(keepOrder ? reds : reds.sorted(), blues.sorted())
            if accepted.contains(normalized) {
                reject("推荐组重复")
                continue
            }
            if accepted.count >= request.betCount {
                reject("超过请求注数")
                continue
            }
            entries.append(
                ArchivedCandidate(
                    ordinal: parsed,
                    rawLine: auditLine,
                    reds: normalized.first,
                    blues: normalized.second,
                    acceptedIndex: accepted.count
                )
            )
            accepted.append(normalized)
        }
        return AiBetValidation(
            bets: accepted,
            parsedCount: parsed,
            rejectionReasons: rejected,
            entries: entries
        )
    }
}
