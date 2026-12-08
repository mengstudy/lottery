import Foundation

/// 纯收集解析器。含糊或非法的行只上报，绝不部分接受。
public enum CollectedNumbersParser {

    public static let VERSION = "collected-v2"

    private static let brackets = makeRegex("【[^】]*】|\\[[^\\]]*\\]|\\([^)]*\\)|（[^）]*）")
    private static let prefix = makeRegex("^(?:(?:他人)?第?\\s*\\d+\\s*注[:：\\s]*|注\\s*\\d+[:：\\s]*|\\d+[.、)]\\s+)")
    private static let redLabel = makeRegex("(?:红球|前区|红)[:：]?")
    private static let blueLabel = makeRegex("(?:蓝球|后区|蓝)[:：]?")
    private static let ambiguous = makeRegex("-\\s*\\d|\\d[.．]\\d")
    private static let nonDigits = makeRegex("[^0-9]+")

    private static func makeRegex(_ pattern: String) -> NSRegularExpression {
        // 模式均为常量，构造失败属于编程错误。
        try! NSRegularExpression(pattern: pattern)
    }

    public static func parse(
        text: String,
        type: LotteryType,
        check: CancellationCheck = noCancellationCheck
    ) throws -> FrequencyAnalysisResult {
        if let message = CollectionInputPolicy.error(text) {
            throw RuleViolation(message)
        }
        var groups: [Pair<[Int], [Int]>] = []
        var issues: [String] = []
        var invalid = 0
        for (index, line) in lines(of: text).enumerated() {
            try checkNotCancelled(check)
            if line.allSatisfy({ $0.isWhitespace }) { continue }
            do {
                var cleaned = replacingAll(line, brackets, with: " ")
                cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
                cleaned = replacingFirst(cleaned, prefix, with: "")
                cleaned = replacingAll(cleaned, redLabel, with: "")
                cleaned = replacingAll(cleaned, blueLabel, with: "+")
                cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
                try requireRule(
                    !containsMatch(cleaned, ambiguous),
                    "不支持负数、小数或范围，请用空格列出整数号码"
                )
                try requireRule(
                    type.maxBlueNumber > 0 || !cleaned.contains("+"),
                    "\(type.title)无蓝球，请使用空格分隔整行号码，不能使用加号"
                )
                let parts = cleaned.components(separatedBy: "+")
                try requireRule(parts.count <= 2, "一行只能有一个红蓝球分隔符")
                let reds = try segment(parts[0], range: type.redRange, isRed: true, type: type, check: check)
                var blues: [Int] = []
                if parts.count == 2 {
                    // 走到这里说明存在 '+'，即 maxBlueNumber > 0，区间必然非空。
                    blues = try segment(
                        parts[1],
                        range: 1...type.maxBlueNumber,
                        isRed: false,
                        type: type,
                        check: check
                    )
                }
                try requireRule(!reds.isEmpty || !blues.isEmpty, "未识别到号码")
                groups.append(Pair(reds, blues))
            } catch let error as RuleViolation {
                invalid += 1
                if issues.count < 10 {
                    issues.append("第\(index + 1)行：\(error.message)")
                }
            }
        }

        // groupingBy{}.eachCount() 的键顺序即首次出现顺序。
        var reds = OrderedMap<Int, Int>()
        for group in groups {
            for ball in group.first { reds[ball] = (reds[ball] ?? 0) + 1 }
        }
        var blues = OrderedMap<Int, Int>()
        for group in groups {
            for ball in group.second { blues[ball] = (blues[ball] ?? 0) + 1 }
        }

        return FrequencyAnalysisResult(
            validGroupsCount: groups.count,
            frequencyMap: reds,
            sortedByFreq: sortedByFrequency(reds),
            parsedBets: groups.map(\.first).filter { !$0.isEmpty },
            blueFrequencyMap: blues,
            sortedBluesByFreq: sortedByFrequency(blues),
            parsedCompleteBets: groups,
            validationIssues: issues,
            rejectedRows: invalid,
            parserVersion: VERSION
        )
    }

    private static func segment(
        _ value: String,
        range: ClosedRange<Int>,
        isRed: Bool,
        type: LotteryType,
        check: CancellationCheck
    ) throws -> [Int] {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = splitOnNonDigits(trimmed).filter { !$0.isEmpty }
        var all: [Int] = []
        for token in tokens {
            try checkNotCancelled(check)
            let parts: [String]
            if isRed && type.isDigitType && token.count == type.redCount {
                parts = token.map { String($0) }
            } else {
                try requireRule(
                    token.count <= 2 || token.count % 2 == 0,
                    "连写数字长度为奇数，不能确定号码边界"
                )
                parts = token.count <= 2 ? [token] : chunked(token, size: 2)
            }
            for part in parts {
                guard let number = Int(part) else { throw RuleViolation("号码不是整数") }
                try requireRule(
                    range.contains(number),
                    "号码超出范围\(range.lowerBound)~\(range.upperBound)"
                )
                if !isRed || !type.allowDuplicateRed {
                    try requireRule(!all.contains(number), "同一行号码重复，请核对或拆为多行")
                }
                all.append(number)
            }
        }
        return (isRed && type.keepRedOrder) ? all : all.sorted()
    }

    /// 频次降序、同频次按号码升序。
    private static func sortedByFrequency(_ counts: OrderedMap<Int, Int>) -> [Pair<Int, Int>] {
        counts.pairs
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .map { Pair($0.key, $0.value) }
    }

    /// 等价于 Kotlin 的 `text.lineSequence()`：以 \r\n、\n、\r 为分隔，保留空行。
    private static func lines(of text: String) -> [String] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        return normalized.components(separatedBy: CharacterSet(charactersIn: "\n\r"))
    }

    private static func splitOnNonDigits(_ text: String) -> [String] {
        let ns = text as NSString
        let matches = nonDigits.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        var result: [String] = []
        var lastStart = 0
        for match in matches {
            result.append(ns.substring(with: NSRange(location: lastStart, length: match.range.location - lastStart)))
            lastStart = match.range.location + match.range.length
        }
        result.append(ns.substring(from: lastStart))
        return result
    }

    /// 等价于 Kotlin 的 `chunked(2)`。
    private static func chunked(_ text: String, size: Int) -> [String] {
        var result: [String] = []
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: size, limitedBy: text.endIndex) ?? text.endIndex
            result.append(String(text[index..<next]))
            index = next
        }
        return result
    }

    private static func replacingAll(_ text: String, _ regex: NSRegularExpression, with template: String) -> String {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }

    /// 等价于 Kotlin 的 `replaceFirst(Regex, String)`：替换第一个匹配（`^` 锚定下即行首前缀）。
    private static func replacingFirst(_ text: String, _ regex: NSRegularExpression, with template: String) -> String {
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: text, options: [], range: range) else { return text }
        return ns.replacingCharacters(in: match.range, with: template)
    }

    private static func containsMatch(_ text: String, _ regex: NSRegularExpression) -> Bool {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }
}
