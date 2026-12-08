import Foundation

/// 保序映射：业务里有多处依赖插入顺序（候选池 baseline_order、归档行顺序、频次展示）。
/// Swift 的 Dictionary 不保证顺序，因此统一使用本类型承载"顺序敏感"的键值集合。
public struct OrderedMap<Key: Hashable, Value> {
    public private(set) var keys: [Key] = []
    private var storage: [Key: Value] = [:]

    public init() {}

    public init(_ pairs: [(Key, Value)]) {
        for (key, value) in pairs {
            self[key] = value
        }
    }

    public subscript(key: Key) -> Value? {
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

    public var count: Int { keys.count }
    public var isEmpty: Bool { keys.isEmpty }
    public var values: [Value] { keys.compactMap { storage[$0] } }
    public var pairs: [(key: Key, value: Value)] { keys.compactMap { key in storage[key].map { (key, $0) } } }

    public func has(_ key: Key) -> Bool { storage[key] != nil }

    public mutating func removeValue(forKey key: Key) -> Value? {
        guard let value = storage[key] else { return nil }
        storage[key] = nil
        keys.removeAll { $0 == key }
        return value
    }

    public func mapValues<T>(_ transform: (Value) throws -> T) rethrows -> OrderedMap<Key, T> {
        var result = OrderedMap<Key, T>()
        for key in keys {
            guard let value = storage[key] else { continue }
            result[key] = try transform(value)
        }
        return result
    }

    public func filter(_ isIncluded: (Key, Value) throws -> Bool) rethrows -> OrderedMap<Key, Value> {
        var result = OrderedMap<Key, Value>()
        for key in keys {
            guard let value = storage[key] else { continue }
            if try isIncluded(key, value) { result[key] = value }
        }
        return result
    }

    public func first(where predicate: (Key, Value) throws -> Bool) -> (key: Key, value: Value)? {
        for key in keys {
            guard let value = storage[key] else { continue }
            if (try? predicate(key, value)) == true { return (key, value) }
        }
        return nil
    }
}

extension OrderedMap: Sequence {
    public func makeIterator() -> AnyIterator<(key: Key, value: Value)> {
        var index = 0
        let snapshot = pairs
        return AnyIterator {
            guard index < snapshot.count else { return nil }
            defer { index += 1 }
            return snapshot[index]
        }
    }
}

extension OrderedMap: Equatable where Key: Equatable, Value: Equatable {
    public static func == (lhs: OrderedMap, rhs: OrderedMap) -> Bool {
        lhs.keys == rhs.keys && lhs.pairs.map(\.value) == rhs.pairs.map(\.value)
    }
}
