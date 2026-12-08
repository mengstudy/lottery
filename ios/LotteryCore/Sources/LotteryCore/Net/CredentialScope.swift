import Foundation

/// AI 接口地址与凭据作用域校验（对应 Android `CredentialScope`）。
public enum CredentialScope {
    /// 只接受不含账号、查询参数与片段的 HTTP(S) 地址。
    public static func requireEndpoint(_ baseUrl: String) throws {
        let trimmed = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = components.host,
              !host.isBlankText,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil else {
            throw RuleViolation("请输入合法的 HTTP(S) 接口地址，不包含账号、查询参数或片段")
        }
    }

    /// 归档只记录主机名，绝不记录完整地址（可能带路径中的私有信息）。
    public static func host(_ baseUrl: String) -> String? {
        URLComponents(string: baseUrl.trimmingCharacters(in: .whitespacesAndNewlines))?.host
    }

    /// 凭据作用域 ID：同一平台 + 同一主机端口路径共用一份 API Key。
    public static func id(provider: String, baseUrl: String) -> String {
        let trimmed = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        var normalized = trimmed
        if let components = URLComponents(string: trimmed),
           let scheme = components.scheme?.lowercased(),
           let host = components.host,
           !host.isBlankText,
           components.user == nil,
           components.password == nil,
           components.query == nil,
           components.fragment == nil {
            let path = components.path
            var trimmedPath = path
            while trimmedPath.hasSuffix("/") { trimmedPath.removeLast() }
            normalized = "\(scheme)://\(host.lowercased()):\(components.port ?? -1)\(trimmedPath)"
        } else {
            while normalized.hasSuffix("/") { normalized.removeLast() }
        }
        return StableSeed.hex("\(provider)|\(normalized)")
    }
}
