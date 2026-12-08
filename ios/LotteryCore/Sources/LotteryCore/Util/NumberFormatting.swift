import Foundation

/// 号码与期号的格式化工具。统一使用 POSIX locale，避免不同地区设置影响补零与小数格式。
public enum NumberFormat {
    /// 左侧补零到指定宽度（期号、号码展示）。
    public static func pad(_ value: Int, width: Int) -> String {
        let digits = String(abs(value))
        let sign = value < 0 ? "-" : ""
        if digits.count >= width { return sign + digits }
        return sign + String(repeating: "0", count: width - digits.count) + digits
    }

    /// 两位补零（号码球展示）。
    public static func two(_ value: Int) -> String {
        pad(value, width: 2)
    }

    /// 固定小数位，使用 POSIX locale。
    public static func fixed(_ value: Double, fractionDigits: Int) -> String {
        String(format: "%.\(fractionDigits)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    /// 百分比展示（value 为 0...1）。
    public static func percent(_ value: Double, fractionDigits: Int = 1) -> String {
        fixed(value * 100, fractionDigits: fractionDigits) + "%"
    }

    /// 期号加一：按十进制字符串进位，并保持原有位数（前导零不丢失）。
    /// 与 Android `NextIssuePolicy` 的 BigInteger + padStart 语义一致，但不需要大整数。
    public static func nextIssue(_ issue: String) -> String {
        var digits = Array(issue)
        var carry = true
        var index = digits.count - 1
        while carry, index >= 0 {
            if let value = digits[index].wholeNumberValue, value < 9 {
                digits[index] = Character(String(value + 1))
                carry = false
            } else {
                digits[index] = "0"
                index -= 1
            }
        }
        if carry {
            return "1" + String(digits)
        }
        return String(digits)
    }

    /// 判断字符串是否为纯数字。
    public static func isDigits(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// 数字字符串的数值比较（期号比较用，避免溢出与字典序误判）。
    public static func compareNumeric(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = lhs.trimmingCharacters(in: .whitespaces)
        let right = rhs.trimmingCharacters(in: .whitespaces)
        let leftDigits = left.drop { $0 == "0" }
        let rightDigits = right.drop { $0 == "0" }
        if leftDigits.count != rightDigits.count {
            return leftDigits.count < rightDigits.count ? .orderedAscending : .orderedDescending
        }
        for (a, b) in zip(leftDigits, rightDigits) where a != b {
            return a < b ? .orderedAscending : .orderedDescending
        }
        return .orderedSame
    }
}
