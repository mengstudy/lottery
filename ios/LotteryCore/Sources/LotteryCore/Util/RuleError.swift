import Foundation

/// 业务规则错误：文案与 Android 端 `require(cond) { "..." }` 保持一致，便于两端提示对齐。
public struct RuleViolation: Error, LocalizedError, Equatable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

/// 协作式取消：对应 Android 引擎里的 `check()`（协程 ensureActive）。
public struct OperationCancelled: Error, Equatable {
    public init() {}
}

public typealias CancellationCheck = () throws -> Void

/// 等价于 Kotlin 的 `require(condition) { message }`。
@inline(__always)
public func requireRule(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition { throw RuleViolation(message()) }
}

/// 等价于 Kotlin 的 `check()`：未取消时继续，已取消时抛出 `OperationCancelled`。
@inline(__always)
public func checkNotCancelled(_ check: CancellationCheck) throws {
    try check()
}

/// 默认的取消检查（永不取消），用于不需要取消的调用点。
public let noCancellationCheck: CancellationCheck = {}
