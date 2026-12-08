import Foundation

/// `NSRegularExpression` 薄封装：补齐 Kotlin `Regex` 的 `matches` / `find` / `replaceFirst` 语义。
/// 编译结果带缓存，避免在逐行解析里重复编译同一模式。
public enum TextRegex {
    private static let lock = NSLock()
    private static var cache: [String: NSRegularExpression] = [:]

    public static func regex(_ pattern: String) -> NSRegularExpression? {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[pattern] { return cached }
        guard let compiled = try? NSRegularExpression(pattern: pattern) else { return nil }
        cache[pattern] = compiled
        return compiled
    }

    private static func fullRange(_ text: String) -> NSRange {
        NSRange(text.startIndex..<text.endIndex, in: text)
    }

    /// 整串匹配（等价于 Kotlin `Regex.matches`）。
    public static func matchesEntire(_ pattern: String, _ text: String) -> Bool {
        entireMatch(pattern, text) != nil
    }

    /// 整串匹配并返回匹配结果，便于取捕获组。
    public static func entireMatch(_ pattern: String, _ text: String) -> NSTextCheckingResult? {
        guard let regex = regex(pattern) else { return nil }
        let range = fullRange(text)
        guard let match = regex.firstMatch(in: text, options: [.anchored], range: range) else { return nil }
        guard match.range == range else { return nil }
        return match
    }

    /// 首个匹配（等价于 Kotlin `Regex.find`）。
    public static func firstMatch(_ pattern: String, _ text: String) -> NSTextCheckingResult? {
        guard let regex = regex(pattern) else { return nil }
        return regex.firstMatch(in: text, options: [], range: fullRange(text))
    }

    /// 取捕获组文本；组不存在或未参与匹配时返回 nil。
    public static func group(_ match: NSTextCheckingResult, _ index: Int, in text: String) -> String? {
        guard index < match.numberOfRanges else { return nil }
        let range = match.range(at: index)
        guard range.location != NSNotFound, let converted = Range(range, in: text) else { return nil }
        return String(text[converted])
    }

    /// 替换第一个匹配（等价于 Kotlin `replaceFirst(Regex, replacement)`）。
    public static func replacingFirst(_ text: String, pattern: String, with template: String) -> String {
        guard let regex = regex(pattern),
              let match = regex.firstMatch(in: text, options: [], range: fullRange(text)),
              let converted = Range(match.range, in: text) else { return text }
        return text.replacingCharacters(in: converted, with: template)
    }
}
