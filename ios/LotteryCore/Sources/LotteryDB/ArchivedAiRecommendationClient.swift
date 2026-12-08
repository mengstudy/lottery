import Foundation
import LotteryCore

/// AI 请求归档状态机：先落归档再发请求，任何失败都留下可归因的终态。
/// 归档内容只含安全事实与提示词，绝不含 AiConfig、请求头或异常正文。
public final class ArchivedAiRecommendationClient {
    private let delegate: AiRecommendationClient
    private let archive: MemoryArchiveStore
    private let sessionId: String
    private let now: () -> Int64

    public init(
        delegate: AiRecommendationClient,
        archive: MemoryArchiveStore,
        sessionId: String,
        now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
    ) {
        self.delegate = delegate
        self.archive = archive
        self.sessionId = sessionId
        self.now = now
    }

    public func generate(
        request: AiRecommendationRequest,
        collection: CollectionSnapshot?
    ) async throws -> AiRecommendationResult {
        try Task.checkCancellation()
        if let snapshot = collection, let message = CollectionInputPolicy.error(snapshot.rawText) {
            throw RuleViolation(message)
        }
        let endpointHost: String
        do {
            try CredentialScope.requireEndpoint(request.config.baseUrl)
            guard let host = CredentialScope.host(request.config.baseUrl) else {
                throw RuleViolation("AI接口地址无效")
            }
            endpointHost = host
        } catch {
            throw RuleViolation("AI接口地址无效，请填写合法的HTTP(S)地址，不包含账号、查询参数或片段")
        }

        let id = UUID().uuidString
        var dispatched = false
        var received = false
        // 远端失败已按归因落库后，必须原样上抛，不能再被归档兜底文案吞掉。
        var archivedDelegateFailure: Error? = nil
        do {
            try Task.checkCancellation()
            let prompt = AiPromptBuilder.build(request)
            // 归档提交失败时绝不发出 HTTP 请求。
            let start = ArchiveRunStart(
                id: id,
                sessionId: sessionId,
                lotteryType: request.lotteryType,
                targetIssue: request.targetNextIssue,
                createdAt: now(),
                provider: request.config.provider.title,
                endpointHost: endpointHost,
                model: request.config.modelName,
                temperature: request.config.temperature,
                facts: SafeAiArchiveFacts.from(request),
                prompt: prompt,
                collection: collection
            )
            try archive.begin(start)
            try Task.checkCancellation()
            dispatched = true
            let result: AiRecommendationResult
            do {
                result = try await delegate.generateRecommendation(request: request.withPreparedPrompt(prompt))
            } catch is CancellationError {
                received = true
                throw CancellationError()
            } catch {
                received = true
                try archive.finish(id, status: .FAILED, at: now(), category: Self.category(error))
                archivedDelegateFailure = error
                throw error
            }
            received = true
            let receivedAt = result.responseReceivedAtEpoch ?? now()
            let ids = try archive.complete(id, result, at: receivedAt)
            return result.withArchive(runId: id, entryIds: ids)
        } catch is CancellationError {
            try? archive.finish(
                id,
                status: .CANCELLED,
                at: now(),
                category: dispatched ? "LOCAL_CANCEL_REMOTE_UNKNOWN" : "CANCELLED_BEFORE_SEND"
            )
            throw CancellationError()
        } catch {
            if let archivedDelegateFailure { throw archivedDelegateFailure }
            try? archive.finish(
                id,
                status: .FAILED,
                at: now(),
                category: received ? "ARCHIVE_FINALIZE_FAILED_RESPONSE_RECEIVED" : "EXECUTION_OR_ARCHIVE_FAILED"
            )
            throw AiServiceFailure("推演或归档未完成，请检查存储和网络；不会自动重发", underlying: error)
        }
    }

    /// 失败归因：沿 underlying 链最多向下 8 层，与 Android 的 cause 链一致。
    private static func category(_ error: Error) -> String {
        var current: Error? = error
        for _ in 0..<8 {
            guard let value = current else { break }
            if let http = value as? AiHttpFailure { return "HTTP_\(http.statusCode)" }
            if let transport = value as? HttpTransportError {
                switch transport.kind {
                case .timeout: return "NETWORK_TIMEOUT"
                case .dns: return "NETWORK_DNS"
                default: break
                }
            }
            if let service = value as? AiServiceFailure {
                current = service.underlying
                continue
            }
            current = (value as NSError).userInfo[NSUnderlyingErrorKey] as? Error
        }
        return "REQUEST_FAILED"
    }
}
