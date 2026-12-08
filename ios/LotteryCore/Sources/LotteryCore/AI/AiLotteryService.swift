import Foundation

/// AI 大模型服务层，支持所有兼容 OpenAI `/v1/chat/completions` 规范的平台
/// （DeepSeek、硅基流动、阿里通义千问、中国电信星辰、OpenAI 以及自定义中转）。
/// 传输实现通过 `HttpClient` 协议注入，核心库不直接依赖 URLSession。
public final class AiLotteryService: AiRecommendationClient {
    private static let tag = "AiLotteryService"

    private let http: HttpClient
    private let now: () -> Int64

    public init(
        http: HttpClient,
        now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
    ) {
        self.http = http
        self.now = now
    }

    /// 规范化 API 终端地址。
    public func normalizeEndpointUrl(_ baseUrl: String) -> String {
        var trimmed = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.hasSuffix("/chat/completions") { return trimmed }
        if trimmed.hasSuffix("/v1") { return trimmed + "/chat/completions" }
        return trimmed + "/v1/chat/completions"
    }

    /// 测试大模型 API 连通性，返回模型回复文本。
    public func testConnection(_ config: AiConfig) async throws -> String {
        let startTime = now()
        let endpoint = normalizeEndpointUrl(config.baseUrl)
        AppLogger.i(
            Self.tag,
            "开始测试连接: 平台=[\(config.provider.title)], 接口=[\(endpoint)], 模型=[\(config.modelName)]"
        )
        do {
            if config.baseUrl.isBlankText {
                AppLogger.w(Self.tag, "测试中断: API 接口地址为空")
                throw RuleViolation("API 接口地址不能为空")
            }
            if config.apiKey.isBlankText {
                AppLogger.w(Self.tag, "测试中断: API Key 为空")
                throw RuleViolation("API Key 不能为空，请先填写")
            }

            let body = JSONWriter.string(from: .object(JSONObject([
                ("model", .string(config.modelName.trimmingCharacters(in: .whitespacesAndNewlines))),
                ("messages", .array([
                    .object(JSONObject([
                        ("role", .string("system")),
                        ("content", .string("You are a helpful assistant."))
                    ])),
                    .object(JSONObject([
                        ("role", .string("user")),
                        ("content", .string("请直接回复：OK"))
                    ]))
                ])),
                ("temperature", .number(0.3)),
                ("max_tokens", .integer(30))
            ])))
            let request = HttpRequest.post(
                endpoint,
                headers: [
                    HttpHeader(name: "Authorization", value: "Bearer \(config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))"),
                    HttpHeader(name: "Content-Type", value: "application/json")
                ],
                body: body,
                timeout: 360
            )
            let response = try await http.send(request)
            let elapsed = now() - startTime
            AppLogger.i(Self.tag, "收到测试响应: HTTP \(response.statusCode), 耗时: \(elapsed)ms")

            if !(200...299).contains(response.statusCode) {
                let errMsg = errorMessage(response.body)
                AppLogger.e(Self.tag, "测试连接失败: HTTP \(response.statusCode), 错误: \(errMsg)")
                throw AiHttpFailure(statusCode: response.statusCode, "HTTP \(response.statusCode): \(errMsg)")
            }

            let reply: String
            do {
                let root = try JSONParser.parse(response.body)
                if let choices = root.asObject?["choices"]?.asArray,
                   let first = choices.first?.asObject,
                   let content = first["message"]?.asObject?["content"]?.asString {
                    reply = content
                } else {
                    reply = "响应成功但内容为空"
                }
            } catch {
                AppLogger.w(Self.tag, "解析测试响应JSON失败: \(error.localizedDescription)")
                reply = "连接成功，但解析响应失败: \(error.localizedDescription)"
            }
            let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
            AppLogger.i(Self.tag, "测试连接成功! 耗时: \(elapsed)ms, 模型回复: \(trimmed)")
            return trimmed
        } catch is CancellationError {
            AppLogger.i(Self.tag, "测试连接被取消")
            throw CancellationError()
        } catch let failure as AiHttpFailure {
            throw failure
        } catch let failure as RuleViolation {
            throw failure
        } catch {
            let elapsed = now() - startTime
            AppLogger.e(Self.tag, "测试连接异常 (耗时 \(elapsed)ms): \(error.localizedDescription)", error)
            throw AiServiceFailure(friendlyTestMessage(error), underlying: error)
        }
    }

    /// 生成 AI 模拟选号与分析。
    public func generateRecommendation(request: AiRecommendationRequest) async throws -> AiRecommendationResult {
        let config = request.config
        let lotteryType = request.lotteryType
        let analysis = request.analysis
        let targetNextIssue = request.targetNextIssue
        let mode = request.mode
        let betCount = request.betCount
        let kl8PlayType = request.kl8PlayType
        let startTime = now()
        let endpoint = normalizeEndpointUrl(config.baseUrl)
        AppLogger.i(
            Self.tag,
            "发起 AI 推演: 彩种=[\(lotteryType.title)], 目标期=[\(targetNextIssue)], 模式=[\(mode.title)], 注数=[\(betCount)], 平台=[\(config.provider.title)], 模型=[\(config.modelName)]"
        )
        do {
            try requireRule((1...20).contains(betCount), "推荐注数须为1~20")
            try requireRule(analysis.lotteryType == lotteryType, "分析彩种不匹配")
            if let window = request.windowContext {
                try requireRule(
                    window.stats.type == lotteryType && window.stats.lastIssue == analysis.issue,
                    "频次与遗漏分析截止期不一致"
                )
            }
            if config.apiKey.isBlankText {
                AppLogger.w(Self.tag, "AI推演终止: 未配置 API Key")
                throw RuleViolation("请先配置并保存 AI API Key")
            }

            let prompt = request.preparedPrompt ?? AiPromptBuilder.build(request)
            let body = JSONWriter.string(from: .object(JSONObject([
                ("model", .string(config.modelName.trimmingCharacters(in: .whitespacesAndNewlines))),
                ("messages", .array([
                    .object(JSONObject([
                        ("role", .string("system")),
                        ("content", .string(prompt.system))
                    ])),
                    .object(JSONObject([
                        ("role", .string("user")),
                        ("content", .string(prompt.user))
                    ]))
                ])),
                ("temperature", .number(Double(config.temperature))),
                // 为推理型模型预留充裕输出上限，避免思考过程耗尽 token 导致正文为空。
                ("max_tokens", .integer(8192))
            ])))
            let httpRequest = HttpRequest.post(
                endpoint,
                headers: [
                    HttpHeader(name: "Authorization", value: "Bearer \(config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))"),
                    HttpHeader(name: "Content-Type", value: "application/json")
                ],
                body: body,
                timeout: 360
            )

            AppLogger.i(Self.tag, "请求正在发送至云端，等待模型推理...")
            try Task.checkCancellation()
            let response = try await http.send(httpRequest)
            let responseReceivedAt = now()
            let elapsed = responseReceivedAt - startTime
            AppLogger.i(Self.tag, "收到云端推演响应: HTTP \(response.statusCode), 耗时: \(elapsed)ms")

            if !(200...299).contains(response.statusCode) {
                let errMsg = errorMessage(response.body)
                AppLogger.e(Self.tag, "推演请求返回错误: HTTP \(response.statusCode), 内容: \(errMsg)")
                throw AiHttpFailure(statusCode: response.statusCode, "HTTP \(response.statusCode): \(errMsg)")
            }

            let content: String
            let finishReason: String?
            do {
                let root = try JSONParser.parse(response.body)
                guard let choices = root.asObject?["choices"]?.asArray,
                      let choice0 = choices.first?.asObject,
                      let message = choice0["message"]?.asObject else {
                    throw RuleViolation("响应缺少 choices[0].message")
                }
                content = message["content"]?.asString ?? ""
                finishReason = choice0["finish_reason"]?.asString
            } catch {
                AppLogger.e(Self.tag, "解析大模型响应 JSON 失败", error)
                throw AiServiceFailure(
                    "解析大模型响应失败: \(error.localizedDescription)\n原始响应: \(response.body)",
                    underlying: error
                )
            }

            var selectionResult: AiCandidateSelectionResult? = nil
            if request.selectionContext != nil {
                selectionResult = try AiCandidateSelectionParser.parse(content, request) {
                    try Task.checkCancellation()
                }
            }
            let validation: AiBetValidation
            if let selectionResult {
                validation = selectionResult.validation
            } else {
                validation = try AiBetGuardrails.parse(content, request) { try Task.checkCancellation() }
            }
            let validBets = validation.bets
            let strategySummary = selectionResult?.summary ?? Self.parseStrategySummary(content)
            let reasonsText = validation.rejectionReasons.pairs
                .map { "\($0.key)=\($0.value)" }
                .joined(separator: ", ")
            AppLogger.i(
                Self.tag,
                "AI核验完成：请求\(betCount)注，识别\(validation.parsedCount)组，保留\(validBets.count)注，finish=\(finishReason ?? "null")，正文长度=\(content.utf16.count)，剔除原因={\(reasonsText)}"
            )
            if validBets.isEmpty {
                let preview = content.replacingOccurrences(of: "\n", with: " ").takeText(160)
                AppLogger.w(Self.tag, "AI响应未提取到有效方案，内容预览: \(preview.isBlankText ? "<空内容>" : preview)")
            }

            return AiRecommendationResult(
                mode: mode,
                targetIssue: targetNextIssue,
                rawResponse: content,
                analysisText: selectionResult?.explanation ?? content,
                recommendedBets: validBets,
                strategySummary: strategySummary,
                lotteryType: lotteryType,
                kl8PlayType: lotteryType == .KL8 ? kl8PlayType : nil,
                digit3PlayType: lotteryType.isDigit3Type ? request.digit3PlayType : nil,
                requestedCount: betCount,
                parsedCount: validation.parsedCount,
                rejectionReasons: validation.rejectionReasons,
                windowContext: request.windowContext,
                baseIssue: analysis.issue,
                providerName: config.provider.title,
                modelName: config.modelName.trimmingCharacters(in: .whitespacesAndNewlines),
                candidateAudit: validation.entries,
                finishReason: finishReason,
                responseReceivedAtEpoch: responseReceivedAt,
                memoryContext: request.memoryContext,
                selectionContext: request.selectionContext
            )
        } catch is CancellationError {
            AppLogger.i(Self.tag, "AI 推演任务被取消")
            throw CancellationError()
        } catch let failure as AiHttpFailure {
            throw failure
        } catch let failure as AiServiceFailure {
            throw failure
        } catch let failure as RuleViolation {
            throw failure
        } catch {
            let elapsed = now() - startTime
            AppLogger.e(Self.tag, "推演过程发生异常 (耗时 \(elapsed)ms): \(error.localizedDescription)", error)
            throw AiServiceFailure(friendlyGenerateMessage(error), underlying: error)
        }
    }

    /// 提取策略总结。
    private static func parseStrategySummary(_ text: String) -> String {
        let pattern = #"【策略总结】[:：]?\s*(.*)"#
        for rawLine in text.textLines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let match = TextRegex.firstMatch(pattern, line),
                  let summary = TextRegex.group(match, 1, in: line)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                  !summary.isBlankText else { continue }
            return summary
        }
        return "AI 大模型多维统计综合推演"
    }

    /// 非 2xx 响应里的错误文案：优先取 `error.message`，解析失败时回退到原文。
    private func errorMessage(_ body: String) -> String {
        guard let root = try? JSONParser.parse(body),
              let message = root.asObject?["error"]?.asObject?["message"]?.asString else {
            return body
        }
        return message
    }

    private func friendlyTestMessage(_ error: Error) -> String {
        if let transport = error as? HttpTransportError {
            switch transport.kind {
            case .timeout:
                return "测试超时：无法在规定时间内连通接口，请检查网络或更换 Base URL"
            case .dns:
                return "网络解析失败：无法找到域名主机，请检查接口地址"
            default:
                break
            }
        }
        return error.localizedDescription.isEmpty ? "连接异常" : error.localizedDescription
    }

    private func friendlyGenerateMessage(_ error: Error) -> String {
        if let transport = error as? HttpTransportError {
            switch transport.kind {
            case .timeout:
                return "推演超时：云端大模型响应耗时较长（超过等待上限），可能该平台节点繁忙，建议稍后重试或切换轻量模型"
            case .dns:
                return "网络连接异常：无法访问 API 域名，请检查手机网络设置"
            default:
                break
            }
        }
        return error.localizedDescription.isEmpty ? "AI 生成异常" : error.localizedDescription
    }
}
