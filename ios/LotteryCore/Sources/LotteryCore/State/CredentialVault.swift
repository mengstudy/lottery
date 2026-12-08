import Foundation
import Crypto

/// 凭据加解密契约。App 层可换成 Keychain 专用实现。
public protocol SecretCipher {
    func encrypt(_ value: String) throws -> String
    func decrypt(_ value: String) throws -> String
}

/// 凭据密文存储契约（App 层用 Keychain 实现）。
public protocol SecretStorage: AnyObject {
    func get(_ key: String) -> String?
    func put(_ key: String, _ value: String) throws
    func remove(_ key: String) throws
}

/// 凭据保险箱：密文读写失败时清理损坏数据并置位 `recoveryRequired`，由上层提示用户重新配置。
public final class CredentialVault {
    private let storage: SecretStorage
    private let cipher: SecretCipher
    private let lock = NSRecursiveLock()
    private var recovery = false

    public init(storage: SecretStorage, cipher: SecretCipher) {
        self.storage = storage
        self.cipher = cipher
    }

    /// 是否出现过无法解密的密文（读取后由调用方决定是否提示）。
    public var recoveryRequired: Bool {
        lock.lock()
        defer { lock.unlock() }
        return recovery
    }

    public func read(_ scope: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        guard let value = storage.get(scope) else { return "" }
        do {
            return try cipher.decrypt(value)
        } catch {
            try? storage.remove(scope)
            recovery = true
            return ""
        }
    }

    public func write(_ scope: String, _ secret: String) throws {
        lock.lock()
        defer { lock.unlock() }
        if secret.isBlankText {
            try storage.remove(scope)
        } else {
            try storage.put(scope, cipher.encrypt(secret))
        }
    }
}

/// AES-GCM 实现。密文格式为 `v1:<base64(nonce+ciphertext+tag)>`，
/// 与 Android 的 `v1:<iv>:<ct>` 布局不同，但两端数据独立，只需各自可解密。
public struct AesGcmSecretCipher: SecretCipher {
    private let key: () throws -> SymmetricKey

    public init(key: @escaping () throws -> SymmetricKey) {
        self.key = key
    }

    public func encrypt(_ value: String) throws -> String {
        let sealed = try AES.GCM.seal(Data(value.utf8), using: try key())
        guard let combined = sealed.combined else { throw RuleViolation("密钥加密失败") }
        return "v1:" + combined.base64EncodedString()
    }

    public func decrypt(_ value: String) throws -> String {
        guard value.hasPrefix("v1:"),
              let data = Data(base64Encoded: String(value.dropFirst(3))) else {
            throw RuleViolation("Unsupported credential format")
        }
        let box = try AES.GCM.SealedBox(combined: data)
        let opened = try AES.GCM.open(box, using: try key())
        guard let text = String(data: opened, encoding: .utf8) else {
            throw RuleViolation("Unsupported credential format")
        }
        return text
    }
}
