import Foundation

/// AI 配置与多模型列表的存储契约（对应 Android `AiSettingsStore`）。
/// 多模型相关方法在协议扩展里给出默认实现，单测替身只需实现前三项。
public protocol AiSettingsStore {
    func getAiConfig() throws -> AiConfig
    func saveAiConfig(_ config: AiConfig) throws
    func selectProviderPreset(_ provider: AiProvider) throws -> AiConfig

    func getModelRegistry() throws -> AiModelRegistryState
    func getConfigForProfile(_ profileId: String) throws -> AiConfig?
    func upsertModelProfile(
        _ profile: AiModelProfile,
        apiKey: String?,
        setAsDefault: Bool,
        setAsBackup: Bool
    ) throws -> AiModelRegistryState
    func deleteModelProfile(_ profileId: String) throws -> AiModelRegistryState
    func setDefaultModelProfile(_ profileId: String) throws -> AiModelRegistryState
    func setBackupModelProfile(_ profileId: String?) throws -> AiModelRegistryState
    func getBackupAiConfig() throws -> AiConfig?
}

public extension AiSettingsStore {
    func getModelRegistry() throws -> AiModelRegistryState { AiModelRegistryState() }

    func getConfigForProfile(_ profileId: String) throws -> AiConfig? { nil }

    func upsertModelProfile(
        _ profile: AiModelProfile,
        apiKey: String?,
        setAsDefault: Bool,
        setAsBackup: Bool
    ) throws -> AiModelRegistryState { try getModelRegistry() }

    func deleteModelProfile(_ profileId: String) throws -> AiModelRegistryState { try getModelRegistry() }

    func setDefaultModelProfile(_ profileId: String) throws -> AiModelRegistryState { try getModelRegistry() }

    func setBackupModelProfile(_ profileId: String?) throws -> AiModelRegistryState { try getModelRegistry() }

    func getBackupAiConfig() throws -> AiConfig? { nil }
}

/// 轻量键值对存储抽象，便于多模型列表逻辑在单测中独立验证。
public protocol AiPrefEditor: AnyObject {
    @discardableResult func putString(_ key: String, _ value: String?) -> AiPrefEditor
    @discardableResult func putFloat(_ key: String, _ value: Float) -> AiPrefEditor
    @discardableResult func putBool(_ key: String, _ value: Bool) -> AiPrefEditor
    @discardableResult func remove(_ key: String) -> AiPrefEditor
}

public protocol AiPrefStorage: AnyObject {
    func contains(_ key: String) -> Bool
    func getString(_ key: String, _ defaultValue: String?) -> String?
    func getFloat(_ key: String, _ defaultValue: Float) -> Float
    func getBool(_ key: String, _ defaultValue: Bool) -> Bool
    /// 原子提交一组修改；写入失败时抛出错误（对应 Android 的 `check(prefs.update { ... })`）。
    func update(_ block: (AiPrefEditor) -> Void) throws
}

/// 内存键值实现：单测与预览使用。
public final class InMemoryAiPrefStorage: AiPrefStorage {
    private enum Value {
        case string(String)
        case float(Float)
        case bool(Bool)
    }

    private final class Editor: AiPrefEditor {
        private var pending: [String: Value?]
        private let storage: InMemoryAiPrefStorage

        init(storage: InMemoryAiPrefStorage) {
            self.storage = storage
            self.pending = [:]
        }

        @discardableResult func putString(_ key: String, _ value: String?) -> AiPrefEditor {
            pending[key] = .some(value.map(Value.string))
            return self
        }

        @discardableResult func putFloat(_ key: String, _ value: Float) -> AiPrefEditor {
            pending[key] = .some(.float(value))
            return self
        }

        @discardableResult func putBool(_ key: String, _ value: Bool) -> AiPrefEditor {
            pending[key] = .some(.bool(value))
            return self
        }

        @discardableResult func remove(_ key: String) -> AiPrefEditor {
            pending[key] = .some(nil)
            return self
        }

        func commit() {
            for (key, value) in pending {
                if let value {
                    storage.values[key] = value
                } else {
                    storage.values[key] = nil
                }
            }
        }
    }

    fileprivate var values: [String: Value] = [:]

    public init() {}

    public func contains(_ key: String) -> Bool { values[key] != nil }

    public func getString(_ key: String, _ defaultValue: String?) -> String? {
        if case .string(let value)? = values[key] { return value }
        return defaultValue
    }

    public func getFloat(_ key: String, _ defaultValue: Float) -> Float {
        if case .float(let value)? = values[key] { return value }
        return defaultValue
    }

    public func getBool(_ key: String, _ defaultValue: Bool) -> Bool {
        if case .bool(let value)? = values[key] { return value }
        return defaultValue
    }

    public func update(_ block: (AiPrefEditor) -> Void) throws {
        let editor = Editor(storage: self)
        block(editor)
        editor.commit()
    }
}
