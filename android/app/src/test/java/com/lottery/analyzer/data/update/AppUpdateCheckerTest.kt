package com.lottery.analyzer.data.update

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AppUpdateCheckerTest {

    @Test
    fun compareVersions_handlesSemanticAndMultiDigitSegments() {
        assertTrue(AppUpdateChecker.compareVersions("1.0.9", "1.0.10") < 0)
        assertTrue(AppUpdateChecker.compareVersions("v1.0.9", "1.1.0") < 0)
        assertTrue(AppUpdateChecker.compareVersions("1.0.9", "v1.0.9") == 0)
        assertTrue(AppUpdateChecker.compareVersions("1.1", "1.0.9") > 0)
        assertTrue(AppUpdateChecker.compareVersions("1.0.9-rc1", "1.0.9") < 0)
        assertTrue(AppUpdateChecker.compareVersions("1.0.9", "1.0.9-rc1") > 0)
    }

    @Test
    fun parseLatestReleaseJson_extractsReleaseAndApkAsset() {
        val json = """
            {
              "tag_name": "v1.0.10",
              "name": "v1.0.10 稳定版",
              "body": "1. 新增关于页面\n2. 新增检查更新功能",
              "html_url": "https://github.com/mengstudy/lottery/releases/tag/v1.0.10",
              "published_at": "2026-12-01T12:00:00Z",
              "assets": [
                {
                  "name": "checksums.txt",
                  "browser_download_url": "https://example.com/checksums.txt",
                  "size": 128
                },
                {
                  "name": "lottery-v1.0.10-release.apk",
                  "browser_download_url": "https://github.com/mengstudy/lottery/releases/download/v1.0.10/lottery-v1.0.10-release.apk",
                  "size": 15728640
                }
              ]
            }
        """.trimIndent()

        val info = AppUpdateChecker.parseLatestReleaseJson(json)
        assertEquals("v1.0.10", info.tagName)
        assertEquals("1.0.10", info.versionName)
        assertEquals("v1.0.10 稳定版", info.title)
        assertTrue(info.releaseNotes.contains("新增检查更新功能"))
        assertEquals("https://github.com/mengstudy/lottery/releases/tag/v1.0.10", info.htmlUrl)
        assertEquals("2026-12-01T12:00:00Z", info.publishedAt)
        assertEquals("lottery-v1.0.10-release.apk", info.apkFileName)
        assertEquals(
            "https://github.com/mengstudy/lottery/releases/download/v1.0.10/lottery-v1.0.10-release.apk",
            info.apkDownloadUrl
        )
        assertEquals(15728640L, info.apkSizeBytes)
    }

    @Test
    fun parseLatestReleaseJson_handlesMissingApkAsset() {
        val json = """
            {
              "tag_name": "v1.0.9",
              "name": "",
              "body": "",
              "html_url": "https://github.com/mengstudy/lottery/releases/tag/v1.0.9",
              "published_at": "2026-11-20T08:00:00Z",
              "assets": []
            }
        """.trimIndent()

        val info = AppUpdateChecker.parseLatestReleaseJson(json)
        assertEquals("v1.0.9", info.tagName)
        assertEquals("1.0.9", info.versionName)
        assertEquals("v1.0.9", info.title)
        assertEquals("暂无更新说明", info.releaseNotes)
        assertNull(info.apkDownloadUrl)
        assertNull(info.apkFileName)
        assertNull(info.apkSizeBytes)
    }

    @Test(expected = IllegalArgumentException::class)
    fun parseLatestReleaseJson_throwsWhenTagMissing() {
        AppUpdateChecker.parseLatestReleaseJson("""{"name": "no-tag"}""")
    }
}
