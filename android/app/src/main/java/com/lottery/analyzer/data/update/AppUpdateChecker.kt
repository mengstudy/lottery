package com.lottery.analyzer.data.update

import com.google.gson.JsonObject
import com.google.gson.JsonParser
import com.lottery.analyzer.util.AppLogger
import com.lottery.analyzer.util.executeAndReadString
import java.util.concurrent.TimeUnit
import kotlin.coroutines.cancellation.CancellationException
import okhttp3.OkHttpClient
import okhttp3.Request

/**
 * GitHub Release 版本信息数据模型
 */
data class AppReleaseInfo(
    val tagName: String,
    val versionName: String,
    val title: String,
    val releaseNotes: String,
    val htmlUrl: String,
    val publishedAt: String,
    val apkDownloadUrl: String? = null,
    val apkFileName: String? = null,
    val apkSizeBytes: Long? = null
)

/**
 * 检查更新结果状态
 */
sealed interface AppUpdateCheckResult {
    data class UpToDate(
        val currentVersion: String,
        val latestRelease: AppReleaseInfo
    ) : AppUpdateCheckResult

    data class UpdateAvailable(
        val currentVersion: String,
        val latestRelease: AppReleaseInfo
    ) : AppUpdateCheckResult

    data class Error(
        val message: String
    ) : AppUpdateCheckResult
}

/**
 * 基于 GitHub Releases 的应用更新检查器
 */
class AppUpdateChecker(
    private val client: OkHttpClient = defaultHttpClient()
) {
    /**
     * 请求 GitHub 最新 Release 并与当前应用版本比对
     */
    suspend fun checkForUpdate(currentVersion: String): AppUpdateCheckResult {
        val request = Request.Builder()
            .url(LATEST_RELEASE_API)
            .header("Accept", "application/vnd.github+json")
            .header("User-Agent", USER_AGENT)
            .get()
            .build()

        return try {
            val (code, body) = client.newCall(request).executeAndReadString(maxBodyBytes = 1024L * 1024L)
            when (code) {
                in 200..299 -> {
                    val release = parseLatestReleaseJson(body)
                    val compare = compareVersions(currentVersion, release.versionName)
                    if (compare < 0) {
                        AppLogger.i(TAG, "发现新版本: ${release.tagName} (当前: $currentVersion)")
                        AppUpdateCheckResult.UpdateAvailable(currentVersion, release)
                    } else {
                        AppLogger.i(TAG, "当前已是最新版本: $currentVersion (远端: ${release.tagName})")
                        AppUpdateCheckResult.UpToDate(currentVersion, release)
                    }
                }
                404 -> {
                    AppLogger.w(TAG, "仓库暂无已发布的 Release (HTTP 404)")
                    AppUpdateCheckResult.Error("仓库暂无已发布的 Release，请稍后再试或直接前往 Releases 页面查看")
                }
                403 -> {
                    AppLogger.w(TAG, "GitHub API 访问受限 (HTTP 403)")
                    AppUpdateCheckResult.Error("GitHub API 请求频率受限，请稍后再试或手动前往 Releases 页面查看")
                }
                else -> {
                    AppLogger.w(TAG, "检查更新失败，HTTP 状态码: $code")
                    AppUpdateCheckResult.Error("检查更新失败（HTTP $code），请检查网络后重试")
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            AppLogger.e(TAG, "检查更新异常: ${e.message}", e)
            AppUpdateCheckResult.Error("网络请求失败：${e.message ?: "请检查网络连接"}")
        }
    }

    companion object {
        private const val TAG = "AppUpdateChecker"
        private const val USER_AGENT = "LotteryAnalyzer-Android"

        const val REPO_URL = "https://github.com/mengstudy/lottery"
        const val RELEASES_URL = "https://github.com/mengstudy/lottery/releases"
        const val LATEST_RELEASE_API = "https://api.github.com/repos/mengstudy/lottery/releases/latest"

        private fun defaultHttpClient(): OkHttpClient {
            return OkHttpClient.Builder()
                .connectTimeout(15, TimeUnit.SECONDS)
                .readTimeout(15, TimeUnit.SECONDS)
                .build()
        }

        /**
         * 解析 GitHub `/releases/latest` 接口返回的 JSON 字符串
         */
        fun parseLatestReleaseJson(rawJson: String): AppReleaseInfo {
            val root: JsonObject = JsonParser.parseString(rawJson).asJsonObject
            val tagName = root.getStringOrEmpty("tag_name").ifBlank {
                throw IllegalArgumentException("Release 缺少 tag_name 字段")
            }
            val normalizedVersion = normalizeVersion(tagName)
            val title = root.getStringOrEmpty("name").ifBlank { tagName }
            val releaseNotes = root.getStringOrEmpty("body").ifBlank { "暂无更新说明" }
            val htmlUrl = root.getStringOrEmpty("html_url").ifBlank { RELEASES_URL }
            val publishedAt = root.getStringOrEmpty("published_at")

            var apkDownloadUrl: String? = null
            var apkFileName: String? = null
            var apkSizeBytes: Long? = null

            val assetsElement = root.get("assets")
            if (assetsElement != null && assetsElement.isJsonArray) {
                for (item in assetsElement.asJsonArray) {
                    if (!item.isJsonObject) continue
                    val asset = item.asJsonObject
                    val fileName = asset.getStringOrEmpty("name")
                    val downloadUrl = asset.getStringOrEmpty("browser_download_url")
                    if (fileName.endsWith(".apk", ignoreCase = true) && downloadUrl.isNotBlank()) {
                        apkFileName = fileName
                        apkDownloadUrl = downloadUrl
                        val sizeEl = asset.get("size")
                        if (sizeEl != null && !sizeEl.isJsonNull) {
                            apkSizeBytes = runCatching { sizeEl.asLong }.getOrNull()
                        }
                        break
                    }
                }
            }

            return AppReleaseInfo(
                tagName = tagName,
                versionName = normalizedVersion,
                title = title,
                releaseNotes = releaseNotes,
                htmlUrl = htmlUrl,
                publishedAt = publishedAt,
                apkDownloadUrl = apkDownloadUrl,
                apkFileName = apkFileName,
                apkSizeBytes = apkSizeBytes
            )
        }

        /**
         * 规范化版本号字符串，去除前导 v/V 与首尾空白
         */
        fun normalizeVersion(version: String): String {
            return version.trim().removePrefix("v").removePrefix("V")
        }

        /**
         * 比较两个语义化版本号：
         * 返回值 < 0 表示 current < remote（存在新版本）
         * 返回值 == 0 表示版本相同
         * 返回值 > 0 表示 current > remote
         */
        fun compareVersions(current: String, remote: String): Int {
            val left = parseVersionParts(current)
            val right = parseVersionParts(remote)
            val maxLen = maxOf(left.numbers.size, right.numbers.size)
            for (i in 0 until maxLen) {
                val l = left.numbers.getOrElse(i) { 0 }
                val r = right.numbers.getOrElse(i) { 0 }
                if (l != r) return l.compareTo(r)
            }
            // 主版本号完全相同时，正式版高于预发布版（如 1.0.9 > 1.0.9-rc1）
            return when {
                !left.isPreRelease && right.isPreRelease -> 1
                left.isPreRelease && !right.isPreRelease -> -1
                else -> 0
            }
        }

        private data class VersionParts(
            val numbers: List<Int>,
            val isPreRelease: Boolean
        )

        private fun parseVersionParts(raw: String): VersionParts {
            val clean = normalizeVersion(raw).substringBefore('+')
            val hasPreRelease = clean.contains('-')
            val core = clean.substringBefore('-')
            val numbers = core.split('.')
                .filter { it.isNotBlank() }
                .map { segment ->
                    val digits = segment.takeWhile { it.isDigit() }
                    digits.toIntOrNull() ?: 0
                }
            return VersionParts(
                numbers = if (numbers.isEmpty()) listOf(0) else numbers,
                isPreRelease = hasPreRelease
            )
        }

        private fun JsonObject.getStringOrEmpty(key: String): String {
            val element = get(key) ?: return ""
            if (element.isJsonNull) return ""
            return runCatching { element.asString }.getOrDefault("")
        }
    }
}
