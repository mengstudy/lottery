import Foundation

/// 保序 JSON 对象：键顺序即插入顺序，用于确定性序列化与哈希。
/// Android 端依赖 `linkedMapOf` 与 Gson 的字段声明顺序，iOS 侧不能用无序 Dictionary 承载业务顺序。
public struct JSONObject: Equatable {
    public private(set) var keys: [String] = []
    private var storage: [String: JSONValue] = [:]

    public init() {}

    public init(_ pairs: [(String, JSONValue)]) {
        for (key, value) in pairs {
            self[key] = value
        }
    }

    public subscript(key: String) -> JSONValue? {
        get { storage[key] }
        set {
            if let newValue {
                if storage[key] == nil { keys.append(key) }
                storage[key] = newValue
            } else if storage[key] != nil {
                storage[key] = nil
                keys.removeAll { $0 == key }
            }
        }
    }

    public var pairs: [(key: String, value: JSONValue)] {
        keys.compactMap { key in
            guard let value = storage[key] else { return nil }
            return (key, value)
        }
    }

    public var count: Int { keys.count }
    public var isEmpty: Bool { keys.isEmpty }
    public func has(_ key: String) -> Bool { storage[key] != nil }

    public static func == (lhs: JSONObject, rhs: JSONObject) -> Bool {
        lhs.keys == rhs.keys && lhs.storage == rhs.storage
    }
}

/// JSON 值。整数与浮点分开表达，避免序列化时出现平台相关的数字格式。
public enum JSONValue: Equatable {
    case null
    case bool(Bool)
    case integer(Int64)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object(JSONObject)

    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    public var asString: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var asBool: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    public var asInt64: Int64? {
        switch self {
        case .integer(let value): return value
        case .number(let value) where value == value.rounded(): return Int64(value)
        default: return nil
        }
    }

    public var asInt: Int? {
        guard let value = asInt64, let converted = Int(exactly: value) else { return nil }
        return converted
    }

    public var asDouble: Double? {
        switch self {
        case .integer(let value): return Double(value)
        case .number(let value): return value
        default: return nil
        }
    }

    public var asArray: [JSONValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    public var asObject: JSONObject? {
        if case .object(let value) = self { return value }
        return nil
    }

    /// 便捷构造：nil 表示 JSON null。
    public static func of(_ value: String?) -> JSONValue {
        value.map(JSONValue.string) ?? .null
    }

    public static func of(_ value: Int?) -> JSONValue {
        value.map { .integer(Int64($0)) } ?? .null
    }

    public static func of(_ value: Int64?) -> JSONValue {
        value.map(JSONValue.integer) ?? .null
    }

    public static func of(_ value: Double?) -> JSONValue {
        value.map(JSONValue.number) ?? .null
    }

    public static func of(_ value: Bool?) -> JSONValue {
        value.map(JSONValue.bool) ?? .null
    }
}

/// 确定性 JSON 写出器：键序固定、不转义 HTML 字符、整数与浮点格式固定。
/// 归档哈希与摘要只要求 iOS 内部自洽且可复现，因此不使用 JSONEncoder。
public enum JSONWriter {
    public static func string(from value: JSONValue) -> String {
        var output = ""
        write(value, into: &output)
        return output
    }

    private static func write(_ value: JSONValue, into output: inout String) {
        switch value {
        case .null:
            output += "null"
        case .bool(let flag):
            output += flag ? "true" : "false"
        case .integer(let number):
            output += String(number)
        case .number(let number):
            output += format(number)
        case .string(let text):
            write(text, into: &output)
        case .array(let items):
            output += "["
            for (index, item) in items.enumerated() {
                if index > 0 { output += "," }
                write(item, into: &output)
            }
            output += "]"
        case .object(let object):
            output += "{"
            for (index, pair) in object.pairs.enumerated() {
                if index > 0 { output += "," }
                write(pair.key, into: &output)
                output += ":"
                write(pair.value, into: &output)
            }
            output += "}"
        }
    }

    private static func write(_ text: String, into output: inout String) {
        output += "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": output += "\\\""
            case "\\": output += "\\\\"
            case "\n": output += "\\n"
            case "\r": output += "\\r"
            case "\t": output += "\\t"
            default:
                if scalar.value < 0x20 {
                    output += String(format: "\\u%04x", scalar.value)
                } else {
                    output.unicodeScalars.append(scalar)
                }
            }
        }
        output += "\""
    }

    private static func format(_ number: Double) -> String {
        if number.isNaN || number.isInfinite { return "null" }
        if number == number.rounded(), abs(number) < 1e15 {
            return String(format: "%.1f", number)
        }
        return "\(number)"
    }
}

/// JSON 解析：读取侧不关心键序，统一转成 `JSONValue`。
public enum JSONParser {
    public enum ParseError: Error, LocalizedError {
        case invalidUTF8
        case invalidJSON(String)

        public var errorDescription: String? {
            switch self {
            case .invalidUTF8: return "响应不是合法的 UTF-8 文本"
            case .invalidJSON(let detail): return "响应不是合法的 JSON：\(detail)"
            }
        }
    }

    public static func parse(_ text: String) throws -> JSONValue {
        guard let data = text.data(using: .utf8) else { throw ParseError.invalidUTF8 }
        return try parse(data: data)
    }

    public static func parse(data: Data) throws -> JSONValue {
        let raw: Any
        do {
            raw = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw ParseError.invalidJSON(error.localizedDescription)
        }
        return convert(raw)
    }

    private static func convert(_ raw: Any) -> JSONValue {
        switch raw {
        case is NSNull:
            return .null
        case let number as NSNumber:
            let type = String(cString: number.objCType)
            if type == "d" || type == "f" {
                return .number(number.doubleValue)
            }
            if type == "c" || type == "C" || type == "B" {
                return .bool(number.boolValue)
            }
            return .integer(number.int64Value)
        case let flag as Bool:
            return .bool(flag)
        case let text as String:
            return .string(text)
        case let items as [Any]:
            return .array(items.map(convert))
        case let pairs as [String: Any]:
            // 读取侧只需要稳定顺序用于遍历，按键名字典序排列即可。
            let object = JSONObject(pairs.keys.sorted().map { ($0, convert(pairs[$0]!)) })
            return .object(object)
        default:
            return .null
        }
    }
}
