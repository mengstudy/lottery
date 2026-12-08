import Foundation

/// 原始分页与校验后的记录绝不能混为一谈：rawCount/invalidCount 用于判断分页是否可信。
public struct LotteryPage: Equatable {
    public let records: [LotteryRecord]
    public let rawCount: Int
    public let invalidCount: Int
    public let totalPages: Int?
    public let signature: String

    public init(
        records: [LotteryRecord],
        rawCount: Int,
        invalidCount: Int,
        totalPages: Int?,
        signature: String
    ) {
        self.records = records
        self.rawCount = rawCount
        self.invalidCount = invalidCount
        self.totalPages = totalPages
        self.signature = signature
    }

    public func hasMore(page: Int, pageSize: Int) -> Bool {
        if let totalPages { return page < totalPages }
        return rawCount >= pageSize
    }
}

public struct SyncReport: Equatable {
    public let updatedCount: Int
    public let invalidCount: Int

    public init(updatedCount: Int, invalidCount: Int = 0) {
        self.updatedCount = updatedCount
        self.invalidCount = invalidCount
    }
}

/// 官方接口响应解析：体彩中心（Sporttery）与福彩中心（CWL）两种结构。
public enum LotteryPageParser {

    public static func parse(type: LotteryType, text: String) throws -> LotteryPage {
        let root = try JSONParser.parse(text)
        guard let rootObject = root.asObject else { throw RuleViolation("Missing lottery response object") }
        let container: JSONObject
        if type.isSportteryApi {
            guard let value = rootObject["value"]?.asObject else { throw RuleViolation("Missing lottery response value") }
            container = value
        } else {
            container = rootObject
        }
        let name = type.isSportteryApi ? "list" : "result"
        guard let array = container[name]?.asArray else { throw RuleViolation("Missing lottery record array") }

        var records: [LotteryRecord] = []
        for item in array {
            // 单条异常只跳过该条，绝不让整页失败（否则无法确认历史完整性）。
            guard let object = item.asObject, let record = try? parseRecord(type: type, item: object) else { continue }
            records.append(record)
        }

        var pages: Int? = nil
        for object in [container, rootObject] {
            for key in ["pageCount", "totalPages", "pages"] {
                guard let value = object[key], let number = intValue(value), number >= 0 else { continue }
                pages = number
                break
            }
            if pages != nil { break }
        }
        try requireRule(pages != 0 || array.isEmpty, "Non-empty response with zero page count")

        return LotteryPage(
            records: records,
            rawCount: array.count,
            invalidCount: array.count - records.count,
            totalPages: pages,
            signature: StableSeed.hex(JSONWriter.string(from: .array(array)))
        )
    }

    private static func parseRecord(type: LotteryType, item: JSONObject) throws -> LotteryRecord {
        guard let issueRaw = stringValue(item[type.isSportteryApi ? "lotteryDrawNum" : "code"]) else {
            throw RuleViolation("Missing lottery issue")
        }
        let issue = issueRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        try requireRule(
            !issue.isBlankText && issue.utf16.count <= 12 && NumberFormat.isDigits(issue),
            "Invalid lottery issue"
        )
        guard let dateRaw = stringValue(item[type.isSportteryApi ? "lotteryDrawTime" : "date"]) else {
            throw RuleViolation("Missing lottery draw date")
        }
        let date = dateRaw.takeText(10)
        guard LocalDate.parse(date) != nil else { throw RuleViolation("Invalid lottery draw date") }

        let reds: [Int]
        let blues: [Int]
        if type.isSportteryApi {
            guard let result = stringValue(item["lotteryDrawResult"]) else { throw RuleViolation("Missing draw result") }
            let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
            var numbers: [Int] = []
            for token in trimmed.split(whereSeparator: { $0.isWhitespace }) {
                guard let number = Int(token) else { throw RuleViolation("Invalid draw result number") }
                numbers.append(number)
            }
            try requireRule(numbers.count == type.redCount + type.blueCount, "Draw result count mismatch")
            reds = Array(numbers.prefix(type.redCount))
            blues = Array(numbers.dropFirst(type.redCount))
        } else {
            guard let redRaw = stringValue(item["red"]) else { throw RuleViolation("Missing red balls") }
            reds = try splitNumbers(redRaw)
            if type.blueCount > 0 {
                guard let blueRaw = stringValue(item["blue"]) else { throw RuleViolation("Missing blue balls") }
                blues = try splitNumbers(blueRaw)
            } else {
                blues = []
            }
        }

        try requireRule(
            reds.count == type.redCount
                && (type.allowDuplicateRed || Set(reds).count == reds.count)
                && reds.allSatisfy { type.redRange.contains($0) },
            "Invalid red balls"
        )
        try requireRule(
            blues.count == type.blueCount
                && Set(blues).count == blues.count
                && blues.allSatisfy { type.maxBlueNumber >= 1 && (1...type.maxBlueNumber).contains($0) },
            "Invalid blue balls"
        )

        var hasFuyunPrize = false
        if type == .SSQ {
            let count = stringValue(item["fyjCount"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let money = stringValue(item["fyjMoney"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            hasFuyunPrize = (Double(count) ?? 0) > 0 || (Double(money) ?? 0) > 0
        }

        return LotteryRecord(
            issue: issue,
            drawDate: date,
            redBalls: type.keepRedOrder ? reds : reds.sorted(),
            blueBalls: blues.sorted(),
            hasFuyunPrize: hasFuyunPrize
        )
    }

    private static func splitNumbers(_ raw: String) throws -> [Int] {
        var numbers: [Int] = []
        for token in raw.split(separator: ",", omittingEmptySubsequences: false) {
            guard let number = Int(token.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                throw RuleViolation("Invalid ball number")
            }
            numbers.append(number)
        }
        return numbers
    }

    /// 宽松取串：接口有时把数字写成 JSON 数字而不是字符串。
    private static func stringValue(_ value: JSONValue?) -> String? {
        guard let value else { return nil }
        switch value {
        case .string(let text): return text
        case .integer(let number): return String(number)
        case .number(let number):
            if number == number.rounded(), abs(number) < 1e15 { return String(Int64(number)) }
            return String(number)
        case .bool(let flag): return flag ? "true" : "false"
        default: return nil
        }
    }

    private static func intValue(_ value: JSONValue) -> Int? {
        if let number = value.asInt { return number }
        if let text = value.asString { return Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }
}
