import Foundation

/// 远端返回了非 2xx。归档失败归因需要状态码，因此单独建模。
public struct AiHttpFailure: Error, LocalizedError, Equatable {
    public let statusCode: Int
    public let message: String

    public init(statusCode: Int, _ message: String) {
        self.statusCode = statusCode
        self.message = message
    }

    public var errorDescription: String? { message }
}

/// AI 服务层失败。`underlying` 保留原始错误，供归档状态机逐层归因。
public struct AiServiceFailure: Error, LocalizedError {
    public let message: String
    public let underlying: Error?

    public init(_ message: String, underlying: Error? = nil) {
        self.message = message
        self.underlying = underlying
    }

    public var errorDescription: String? { message }
}
