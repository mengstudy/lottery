import Foundation

public extension String {
    /// 等价于 Kotlin 的 `isBlank()`。
    var isBlankText: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// 等价于 Kotlin 的 `take(n)`（按 UTF-16 码元截断）。
    func takeText(_ count: Int) -> String {
        guard utf16.count > count else { return self }
        return String(decoding: Array(utf16.prefix(count)), as: UTF16.self)
    }

    /// 等价于 Kotlin 的 `String.substringBefore(delimiter)`：找不到分隔符时返回整串。
    func substringBeforeText(_ delimiter: String) -> String {
        guard let range = range(of: delimiter) else { return self }
        return String(self[startIndex..<range.lowerBound])
    }

    /// 等价于 Kotlin 的 `String.lines()`：按 \r\n / \n / \r 切分并保留空行。
    var textLines: [String] {
        replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
    }
}
