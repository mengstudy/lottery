import Foundation
import LotteryCore

/// 界面输入态持久化（对应 Android `SavedStateHandle`）。
/// 只保存业务输入，绝不保存 API Key 等凭据；键统一加命名空间前缀。
final class UserDefaultsViewStateStore: ViewStateStore {
    private let defaults: UserDefaults
    private let namespace: String

    init(defaults: UserDefaults = .standard, namespace: String = "viewstate.") {
        self.defaults = defaults
        self.namespace = namespace
    }

    private func storageKey(_ key: String) -> String { namespace + key }

    func bool(_ key: String) -> Bool? {
        defaults.object(forKey: storageKey(key)) as? Bool
    }

    func int(_ key: String) -> Int? {
        defaults.object(forKey: storageKey(key)) as? Int
    }

    func string(_ key: String) -> String? {
        defaults.object(forKey: storageKey(key)) as? String
    }

    func intArray(_ key: String) -> [Int]? {
        defaults.object(forKey: storageKey(key)) as? [Int]
    }

    func set(_ value: Bool?, for key: String) {
        if let value {
            defaults.set(value, forKey: storageKey(key))
        } else {
            defaults.removeObject(forKey: storageKey(key))
        }
    }

    func set(_ value: Int?, for key: String) {
        if let value {
            defaults.set(value, forKey: storageKey(key))
        } else {
            defaults.removeObject(forKey: storageKey(key))
        }
    }

    func set(_ value: String?, for key: String) {
        if let value {
            defaults.set(value, forKey: storageKey(key))
        } else {
            defaults.removeObject(forKey: storageKey(key))
        }
    }

    func set(_ value: [Int]?, for key: String) {
        if let value {
            defaults.set(value, forKey: storageKey(key))
        } else {
            defaults.removeObject(forKey: storageKey(key))
        }
    }

    var keys: [String] {
        defaults.dictionaryRepresentation().keys
            .filter { $0.hasPrefix(namespace) }
            .map { String($0.dropFirst(namespace.count)) }
            .sorted()
    }
}

/// AI 配置键值存储（对应 Android `SharedPreferences`）。
/// `update` 内先收集修改再一次性提交，与 `prefs.update { ... }` 的原子语义一致。
final class UserDefaultsAiPrefStorage: AiPrefStorage {
    private let defaults: UserDefaults
    private let namespace: String

    init(defaults: UserDefaults = .standard, namespace: String = "ai.") {
        self.defaults = defaults
        self.namespace = namespace
    }

    private func storageKey(_ key: String) -> String { namespace + key }

    func contains(_ key: String) -> Bool {
        defaults.object(forKey: storageKey(key)) != nil
    }

    func getString(_ key: String, _ defaultValue: String?) -> String? {
        defaults.string(forKey: storageKey(key)) ?? defaultValue
    }

    func getFloat(_ key: String, _ defaultValue: Float) -> Float {
        defaults.object(forKey: storageKey(key)) as? Float ?? defaultValue
    }

    func getBool(_ key: String, _ defaultValue: Bool) -> Bool {
        defaults.object(forKey: storageKey(key)) as? Bool ?? defaultValue
    }

    func update(_ block: (AiPrefEditor) -> Void) throws {
        let editor = Editor(defaults: defaults, namespace: namespace)
        block(editor)
        editor.commit()
    }

    private final class Editor: AiPrefEditor {
        private enum Value {
            case string(String)
            case float(Float)
            case bool(Bool)
            case removed
        }

        private let defaults: UserDefaults
        private let namespace: String
        private var pending: [String: Value] = [:]

        init(defaults: UserDefaults, namespace: String) {
            self.defaults = defaults
            self.namespace = namespace
        }

        @discardableResult func putString(_ key: String, _ value: String?) -> AiPrefEditor {
            pending[key] = value.map(Value.string) ?? .removed
            return self
        }

        @discardableResult func putFloat(_ key: String, _ value: Float) -> AiPrefEditor {
            pending[key] = .float(value)
            return self
        }

        @discardableResult func putBool(_ key: String, _ value: Bool) -> AiPrefEditor {
            pending[key] = .bool(value)
            return self
        }

        @discardableResult func remove(_ key: String) -> AiPrefEditor {
            pending[key] = .removed
            return self
        }

        func commit() {
            for (key, value) in pending {
                let storageKey = namespace + key
                switch value {
                case .string(let text): defaults.set(text, forKey: storageKey)
                case .float(let number): defaults.set(number, forKey: storageKey)
                case .bool(let flag): defaults.set(flag, forKey: storageKey)
                case .removed: defaults.removeObject(forKey: storageKey)
                }
            }
            pending.removeAll()
        }
    }
}
