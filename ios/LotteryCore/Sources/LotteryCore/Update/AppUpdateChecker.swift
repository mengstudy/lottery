import Foundation

/// GitHub Release 版本信息数据模型。
/// Android 端只识别 `.apk` 资产；iOS 端同时接受 `.ipa`，字段名保持与 Android 一致以便对拍。
public struct AppReleaseInfo: Equatable {
    public let tagName: String
    public let versionName: String
    public let title: String
    public let releaseNotes: String
    public let htmlUrl: String
    public let publishedAt: String
    public let apkDownloadUrl: String?
    public let apkFileName: String?
    public let apkSizeBytes: Int64?

    public init(
        tagName: String,
        versionName: String,
        title: String,
        releaseNotes: String,
        htmlUrl: String,
        publishedAt: String,
        apkDownloadUrl: String? = nil,
        apkFileName: String? = nil,
        apkSizeBytes: Int64? = nil
    ) {
        self.tagName = tagName
        self.versionName = versionName
        self.title = title
        self.releaseNotes = releaseNotes
        self.htmlUrl = htmlUrl
        self.publishedAt = publishedAt
        self.apkDownloadUrl = apkDownloadUrl
        self.apkFileName = apkFileName
        self.apkSizeBytes = apkSizeBytes
    }
}

/// 检查更新结果状态（对应 Android 的 sealed interface）。
public enum AppUpdateCheckResult: Equatable {
    case upToDate(currentVersion: String, latestRelease: AppReleaseInfo)
    case updateAvailable(currentVersion: String, latestRelease: AppReleaseInfo)
    case error(message: String)
}

/// 更新检查契约，便于状态层注入测试替身。
public protocol AppUpdateChecking {
    func checkForUpdate(currentVersion: String) async throws -> AppUpdateCheckResult
}

/// 基于 GitHub Releases 的应用更新检查器。传输实现通过 `HttpClient` 注入。
public struct AppUpdateChecker: AppUpdateChecking {
    private static let tag = "AppUpdateChecker"
    private static let userAgent = "LotteryAnalyzer-iOS"

    public static let repoUrl = "https://github.com/mengstudy/lottery"
    public static let releasesUrl = "https://github.com/mengstudy/lottery/releases"
    public static let latestReleaseApi = "https://api.github.com/repos/mengstudy/lottery/releases/latest"

    private let http: HttpClient

    public init(http: HttpClient) {
        self.http = http
    }

    /// 请求 GitHub 最新 Release 并与当前应用版本比对。
    public func checkForUpdate(currentVersion: String) async throws -> AppUpdateCheckResult {
        let request = HttpRequest.get(
            Self.latestReleaseApi,
            headers: [
                HttpHeader(name: "Accept", value: "application/vnd.github+json"),
                HttpHeader(name: "User-Agent", value: Self.userAgent)
            ],
            timeout: 15
        )
        do {
            try Task.checkCancellation()
            let response = try await http.send(request)
            switch response.statusCode {
            case 200...299:
                let release = try Self.parseLatestReleaseJson(response.body)
                let compare = Self.compareVersions(currentVersion, release.versionName)
                if compare < 0 {
                    AppLogger.i(Self.tag, "发现新版本: \(release.tagName) (当前: \(currentVersion))")
                    return .updateAvailable(currentVersion: currentVersion, latestRelease: release)
                }
                AppLogger.i(Self.tag, "当前已是最新版本: \(currentVersion) (远端: \(release.tagName))")
                return .upToDate(currentVersion: currentVersion, latestRelease: release)
            case 404:
                AppLogger.w(Self.tag, "仓库暂无已发布的 Release (HTTP 404)")
                return .error(message: "仓库暂无已发布的 Release，请稍后再试或直接前往 Releases 页面查看")
            case 403:
                AppLogger.w(Self.tag, "GitHub API 访问受限 (HTTP 403)")
                return .error(message: "GitHub API 请求频率受限，请稍后再试或手动前往 Releases 页面查看")
            default:
                AppLogger.w(Self.tag, "检查更新失败，HTTP 状态码: \(response.statusCode)")
                return .error(message: "检查更新失败（HTTP \(response.statusCode)），请检查网络后重试")
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            AppLogger.e(Self.tag, "检查更新异常", error)
            let detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return .error(message: "网络请求失败：\(detail.isEmpty ? "请检查网络连接" : detail)")
        }
    }

    /// 解析 GitHub `/releases/latest` 接口返回的 JSON 字符串。
    public static func parseLatestReleaseJson(_ rawJson: String) throws -> AppReleaseInfo {
        let root = try JSONParser.parse(rawJson)
        guard let object = root.asObject else { throw RuleViolation("Release 响应不是 JSON 对象") }
        func string(_ key: String) -> String {
            guard let value = object[key], !value.isNull else { return "" }
            return value.asString ?? ""
        }
        let tagName = string("tag_name")
        if tagName.isBlankText { throw RuleViolation("Release 缺少 tag_name 字段") }
        let normalizedVersion = normalizeVersion(tagName)
        let title = string("name").isBlankText ? tagName : string("name")
        let releaseNotes = string("body").isBlankText ? "暂无更新说明" : string("body")
        let htmlUrl = string("html_url").isBlankText ? releasesUrl : string("html_url")
        let publishedAt = string("published_at")

        var apkDownloadUrl: String? = nil
        var apkFileName: String? = nil
        var apkSizeBytes: Int64? = nil
        if let assets = object["assets"]?.asArray {
            for item in assets {
                guard let asset = item.asObject else { continue }
                let fileName = (asset["name"]?.asString) ?? ""
                let downloadUrl = (asset["browser_download_url"]?.asString) ?? ""
                let lowered = fileName.lowercased()
                if (lowered.hasSuffix(".apk") || lowered.hasSuffix(".ipa")) && !downloadUrl.isBlankText {
                    apkFileName = fileName
                    apkDownloadUrl = downloadUrl
                    if let size = asset["size"], !size.isNull { apkSizeBytes = size.asInt64 }
                    break
                }
            }
        }

        return AppReleaseInfo(
            tagName: tagName,
            versionName: normalizedVersion,
            title: title,
            releaseNotes: releaseNotes,
            htmlUrl: htmlUrl,
            publishedAt: publishedAt,
            apkDownloadUrl: apkDownloadUrl,
            apkFileName: apkFileName,
            apkSizeBytes: apkSizeBytes
        )
    }

    /// 规范化版本号字符串，去除前导 v/V 与首尾空白。
    public static func normalizeVersion(_ version: String) -> String {
        var trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") { trimmed.removeFirst() }
        return trimmed
    }

    /// 比较两个语义化版本号：
    /// 返回值 < 0 表示 current < remote（存在新版本）；== 0 表示版本相同；> 0 表示 current > remote。
    public static func compareVersions(_ current: String, _ remote: String) -> Int {
        let left = parseVersionParts(current)
        let right = parseVersionParts(remote)
        let maxLen = max(left.numbers.count, right.numbers.count)
        for index in 0..<maxLen {
            let l = index < left.numbers.count ? left.numbers[index] : 0
            let r = index < right.numbers.count ? right.numbers[index] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        // 主版本号完全相同时，正式版高于预发布版（如 1.0.9 > 1.0.9-rc1）
        switch (left.isPreRelease, right.isPreRelease) {
        case (false, true): return 1
        case (true, false): return -1
        default: return 0
        }
    }

    private struct VersionParts {
        let numbers: [Int]
        let isPreRelease: Bool
    }

    private static func parseVersionParts(_ raw: String) -> VersionParts {
        let clean = normalizeVersion(raw).substringBeforeText("+")
        let hasPreRelease = clean.contains("-")
        let core = clean.substringBeforeText("-")
        let numbers = core
            .split(separator: ".", omittingEmptySubsequences: true)
            .map { segment -> Int in
                let digits = segment.prefix { $0.isNumber }
                return Int(digits) ?? 0
            }
        return VersionParts(numbers: numbers.isEmpty ? [0] : numbers, isPreRelease: hasPreRelease)
    }
}
