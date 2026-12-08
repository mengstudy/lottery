import Foundation

public struct HttpHeader: Equatable {
    public let name: String
    public let value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

/// 与传输实现解耦的请求描述。头部保持声明顺序，便于对拍与排错。
public struct HttpRequest: Equatable {
    public let url: String
    public let method: String
    public let headers: [HttpHeader]
    /// UTF-8 文本正文（JSON）。
    public let body: String?
    /// 单次调用总上限（秒），对应 Android 的 `callTimeout`。
    public let timeout: TimeInterval

    public init(
        url: String,
        method: String = "GET",
        headers: [HttpHeader] = [],
        body: String? = nil,
        timeout: TimeInterval = 30
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
        self.timeout = timeout
    }

    public static func get(_ url: String, headers: [HttpHeader] = [], timeout: TimeInterval = 30) -> HttpRequest {
        HttpRequest(url: url, method: "GET", headers: headers, body: nil, timeout: timeout)
    }

    public static func post(
        _ url: String,
        headers: [HttpHeader] = [],
        body: String,
        timeout: TimeInterval = 360
    ) -> HttpRequest {
        HttpRequest(url: url, method: "POST", headers: headers, body: body, timeout: timeout)
    }

    public func header(_ name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

public struct HttpResponse: Equatable {
    public let statusCode: Int
    public let body: String

    public init(statusCode: Int, body: String) {
        self.statusCode = statusCode
        self.body = body
    }
}

/// 传输层失败。App 层的 URLSession 实现需要把 URLError 归一化成这四类，
/// 归档状态机依赖 `timeout` / `dns` 归因。
public struct HttpTransportError: Error, LocalizedError, Equatable {
    public enum Kind: Equatable {
        case timeout
        case dns
        case cancelled
        case other
    }

    public let kind: Kind
    public let detail: String

    public init(kind: Kind, detail: String = "") {
        self.kind = kind
        self.detail = detail
    }

    public var errorDescription: String? { detail.isEmpty ? "网络请求失败" : detail }
}

/// HTTP 传输契约：Core 只保留协议，URLSession 实现放在 App 层，便于单测注入。
public protocol HttpClient {
    func send(_ request: HttpRequest) async throws -> HttpResponse
}
