import Foundation

/// 与 Android 端 `java.time.LocalDate` 对齐的最小日期值类型（只有年/月/日，无时区、无时间）。
/// 不使用 `Date` + `Calendar` 做天数差，避免时区偏移与平台差异。
public struct LocalDate: Equatable, Hashable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// 严格解析 ISO `yyyy-MM-dd`；格式或日期非法时返回 nil。
    /// 等价于 Kotlin `runCatching { LocalDate.parse(text) }.getOrNull()`。
    public static func parse(_ text: String) -> LocalDate? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        let yearText = String(parts[0])
        let monthText = String(parts[1])
        let dayText = String(parts[2])
        guard yearText.utf16.count == 4, monthText.utf16.count == 2, dayText.utf16.count == 2 else { return nil }
        guard NumberFormat.isDigits(yearText),
              NumberFormat.isDigits(monthText),
              NumberFormat.isDigits(dayText) else { return nil }
        guard let year = Int(yearText), let month = Int(monthText), let day = Int(dayText) else { return nil }
        guard (1...12).contains(month) else { return nil }
        guard (1...daysInMonth(year: year, month: month)).contains(day) else { return nil }
        return LocalDate(year: year, month: month, day: day)
    }

    /// 当前系统时区下的今天（等价于 `LocalDate.now()`）。
    public static func today() -> LocalDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let parts = calendar.dateComponents([.year, .month, .day], from: Date())
        return LocalDate(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// 等价于 `ChronoUnit.DAYS.between(self, other)`：other 晚于 self 时为正数。
    public func days(to other: LocalDate) -> Int {
        LocalDate.dayNumber(year: other.year, month: other.month, day: other.day)
            - LocalDate.dayNumber(year: year, month: month, day: day)
    }

    private static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        case 2: return isLeapYear(year) ? 29 : 28
        default: return 0
        }
    }

    private static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    /// 公历日期到天数的换算（Howard Hinnant 的 days_from_civil），与 `Calendar` 无关，跨平台确定。
    private static func dayNumber(year: Int, month: Int, day: Int) -> Int {
        var y = year
        if month <= 2 { y -= 1 }
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = month > 2 ? month - 3 : month + 9
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }
}
