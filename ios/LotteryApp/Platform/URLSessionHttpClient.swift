import Foundation
import LotteryCore

/// URLSession 版传输实现（对应 Android 的 OkHttp）。
/// 核心库只认 `HttpClient` 协议与四类归一化错误，归因规则见 `HttpTransportError`。
struct URLSessionHttpClient: HttpClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func send(_ request: HttpRequest) async throws -> HttpResponse {
        try Task.checkCancellation()
        guard let url = URL(string: request.url) else {
            throw HttpTransportError(kind: .other, detail: "接口地址无效：\(request.url)")
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method
        for header in request.headers {
            urlRequest.setValue(header.value, forHTTPHeaderField: header.name)
        }
        if let body = request.body {
            urlRequest.httpBody = Data(body.utf8)
        }
        urlRequest.timeoutInterval = request.timeout

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch let error as URLError {
            if Task.isCancelled { throw CancellationError() }
            switch error.code {
            case .timedOut:
                throw HttpTransportError(kind: .timeout, detail: "请求超时")
            case .cancelled:
                throw HttpTransportError(kind: .cancelled, detail: "请求已取消")
            case .cannotFindHost, .dnsLookupFailed, .notConnectedToInternet, .networkConnectionLost:
                throw HttpTransportError(kind: .dns, detail: "域名解析或网络连接失败")
            default:
                throw HttpTransportError(kind: .other, detail: "网络请求失败：\(error.localizedDescription)")
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw HttpTransportError(kind: .other, detail: "网络请求失败：\(error.localizedDescription)")
        }

        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        // 与 OkHttp `body.string()` 一致按 UTF-8 解码；非法字节用替换字符兜底，绝不丢响应体。
        let body = String(decoding: data, as: UTF8.self)
        return HttpResponse(statusCode: statusCode, body: body)
    }
}
