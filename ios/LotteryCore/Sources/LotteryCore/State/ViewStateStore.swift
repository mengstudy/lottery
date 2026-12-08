import Foundation

/// 界面输入态的持久化契约（对应 Android 的 `SavedStateHandle`）。
/// App 层用 UserDefaults 实现，测试用内存实现。
/// 约定：只保存业务输入，绝不保存 API Key 等凭据。
public protocol ViewStateStore: AnyObject {
    func bool(_ key: String) -> Bool?
    func int(_ key: String) -> Int?
    func string(_ key: String) -> String?
    func intArray(_ key: String) -> [Int]?
    func set(_ value: Bool?, for key: String)
    func set(_ value: Int?, for key: String)
    func set(_ value: String?, for key: String)
    func set(_ value: [Int]?, for key: String)
    /// 当前已保存的全部键（用于核对"未持久化凭据"这类约束）。
    var keys: [String] { get }
}

/// 内存实现：单测与预览使用，进程内保存。
public final class InMemoryViewStateStore: ViewStateStore {
    private enum Value {
        case bool(Bool)
        case int(Int)
        case string(String)
        case intArray([Int])
    }

    private var storage: [String: Value] = [:]

    public init() {}

    public func bool(_ key: String) -> Bool? {
        if case .bool(let value)? = storage[key] { return value }
        return nil
    }

    public func int(_ key: String) -> Int? {
        if case .int(let value)? = storage[key] { return value }
        return nil
    }

    public func string(_ key: String) -> String? {
        if case .string(let value)? = storage[key] { return value }
        return nil
    }

    public func intArray(_ key: String) -> [Int]? {
        if case .intArray(let value)? = storage[key] { return value }
        return nil
    }

    public func set(_ value: Bool?, for key: String) {
        storage[key] = value.map(Value.bool)
    }

    public func set(_ value: Int?, for key: String) {
        storage[key] = value.map(Value.int)
    }

    public func set(_ value: String?, for key: String) {
        storage[key] = value.map(Value.string)
    }

    public func set(_ value: [Int]?, for key: String) {
        storage[key] = value.map(Value.intArray)
    }

    public var keys: [String] { Array(storage.keys) }
}
