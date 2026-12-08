import Foundation

/// A local suggestion is never an official issue number: saving always requires confirmation.
public enum NextIssuePolicy {

    /// 期号加一并保持原有位数（前导零不丢失）；非法期号返回空串。
    public static func increment(_ issue: String) -> String {
        if isBlank(issue) || issue.utf16.count > 12 || !NumberFormat.isDigits(issue) { return "" }
        return NumberFormat.nextIssue(issue)
    }

    /// 依据最近一期开奖给出"待人工确认"的下一期期号；跨年、数据过旧或年末边界一律不给建议。
    public static func suggest(_ record: LotteryRecord?, today: LocalDate = LocalDate.today()) -> String {
        guard let record else { return "" }
        guard let date = LocalDate.parse(String(record.drawDate.prefix(10))) else { return "" }
        // No invented annual draw counts or holiday calendar. Ask for the official issue at boundaries.
        if date.year != today.year
            || !(0...14).contains(date.days(to: today))
            || (date.month == 12 && date.day >= 25) {
            return ""
        }
        return increment(record.issue)
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
