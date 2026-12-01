package com.lottery.analyzer.ui.components

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.ErrorOutline
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.NewReleases
import androidx.compose.material.icons.filled.SystemUpdate
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lottery.analyzer.data.update.AppReleaseInfo
import com.lottery.analyzer.data.update.AppUpdateCheckResult
import com.lottery.analyzer.data.update.AppUpdateChecker
import com.lottery.analyzer.ui.theme.BackgroundLight
import com.lottery.analyzer.ui.theme.BlueLight
import com.lottery.analyzer.ui.theme.BluePrimary
import com.lottery.analyzer.ui.theme.BorderLight
import com.lottery.analyzer.ui.theme.GreenLight
import com.lottery.analyzer.ui.theme.GreenPrimary
import com.lottery.analyzer.ui.theme.OrangeLight
import com.lottery.analyzer.ui.theme.OrangePrimary
import com.lottery.analyzer.ui.theme.RedLight
import com.lottery.analyzer.ui.theme.RedPrimary
import com.lottery.analyzer.ui.theme.TextPrimary
import com.lottery.analyzer.ui.theme.TextSecondary

/**
 * 关于应用与检查更新弹窗
 */
@Composable
fun AboutDialog(
    versionName: String,
    versionCode: Long,
    isCheckingUpdate: Boolean,
    updateCheckResult: AppUpdateCheckResult?,
    onCheckUpdate: () -> Unit,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current

    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth()
            ) {
                Icon(
                    imageVector = Icons.Default.Info,
                    contentDescription = null,
                    tint = BluePrimary,
                    modifier = Modifier.size(22.dp)
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = "关于「彩票大师」",
                    fontSize = 18.sp,
                    fontWeight = FontWeight.Bold,
                    color = TextPrimary
                )
            }
        },
        text = {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 460.dp)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                // 当前版本信息卡片
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(BackgroundLight)
                        .border(1.dp, BorderLight, RoundedCornerShape(10.dp))
                        .padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Text(
                        text = "当前版本",
                        fontSize = 12.sp,
                        color = TextSecondary
                    )
                    Text(
                        text = "v$versionName (Build $versionCode)",
                        fontSize = 15.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = TextPrimary
                    )
                    Text(
                        text = "支持双色球、大乐透、快乐8走势分析、缩水矩阵与 AI 辅助推演",
                        fontSize = 12.sp,
                        color = TextSecondary,
                        lineHeight = 17.sp
                    )
                }

                // 开源仓库卡片
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(BlueLight.copy(alpha = 0.45f))
                        .border(1.dp, BluePrimary.copy(alpha = 0.25f), RoundedCornerShape(10.dp))
                        .padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        text = "GitHub 开源仓库",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        color = BluePrimary
                    )
                    Text(
                        text = AppUpdateChecker.REPO_URL,
                        fontSize = 12.sp,
                        fontFamily = FontFamily.Monospace,
                        color = TextPrimary,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.clickable {
                            openBrowserUrl(context, AppUpdateChecker.REPO_URL)
                        }
                    )
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        OutlinedButton(
                            onClick = { openBrowserUrl(context, AppUpdateChecker.REPO_URL) },
                            modifier = Modifier.weight(1f),
                            shape = RoundedCornerShape(8.dp)
                        ) {
                            Icon(
                                imageVector = Icons.AutoMirrored.Filled.OpenInNew,
                                contentDescription = null,
                                modifier = Modifier.size(15.dp)
                            )
                            Spacer(modifier = Modifier.width(4.dp))
                            Text("打开仓库", fontSize = 12.sp)
                        }
                        OutlinedButton(
                            onClick = {
                                copyToClipboard(context, "仓库地址", AppUpdateChecker.REPO_URL)
                            },
                            modifier = Modifier.weight(1f),
                            shape = RoundedCornerShape(8.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Default.ContentCopy,
                                contentDescription = null,
                                modifier = Modifier.size(15.dp)
                            )
                            Spacer(modifier = Modifier.width(4.dp))
                            Text("复制链接", fontSize = 12.sp)
                        }
                    }
                }

                // 版本更新检测卡片
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(Color.White)
                        .border(1.dp, BorderLight, RoundedCornerShape(10.dp))
                        .padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = "应用更新",
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = TextPrimary
                            )
                            Text(
                                text = "通过 GitHub Releases 检测新版本",
                                fontSize = 11.sp,
                                color = TextSecondary
                            )
                        }
                        Button(
                            onClick = onCheckUpdate,
                            enabled = !isCheckingUpdate,
                            shape = RoundedCornerShape(8.dp),
                            colors = ButtonDefaults.buttonColors(containerColor = BluePrimary)
                        ) {
                            if (isCheckingUpdate) {
                                CircularProgressIndicator(
                                    modifier = Modifier.size(14.dp),
                                    strokeWidth = 2.dp,
                                    color = Color.White
                                )
                                Spacer(modifier = Modifier.width(6.dp))
                                Text("检查中", fontSize = 12.sp)
                            } else {
                                Icon(
                                    imageVector = Icons.Default.SystemUpdate,
                                    contentDescription = null,
                                    modifier = Modifier.size(15.dp)
                                )
                                Spacer(modifier = Modifier.width(4.dp))
                                Text("检查更新", fontSize = 12.sp)
                            }
                        }
                    }

                    when (updateCheckResult) {
                        is AppUpdateCheckResult.UpToDate -> {
                            UpToDateBanner(
                                release = updateCheckResult.latestRelease,
                                onOpenReleases = {
                                    openBrowserUrl(context, updateCheckResult.latestRelease.htmlUrl)
                                }
                            )
                        }
                        is AppUpdateCheckResult.UpdateAvailable -> {
                            UpdateAvailableBanner(
                                release = updateCheckResult.latestRelease,
                                onDownloadApk = { apkUrl ->
                                    openBrowserUrl(context, apkUrl)
                                },
                                onOpenReleasePage = {
                                    openBrowserUrl(context, updateCheckResult.latestRelease.htmlUrl)
                                }
                            )
                        }
                        is AppUpdateCheckResult.Error -> {
                            UpdateErrorBanner(
                                message = updateCheckResult.message,
                                onOpenReleases = {
                                    openBrowserUrl(context, AppUpdateChecker.RELEASES_URL)
                                }
                            )
                        }
                        null -> {
                            Text(
                                text = "点击右侧「检查更新」获取最新版本信息，也可前往 Releases 页面查看历史发布记录。",
                                fontSize = 11.sp,
                                color = TextSecondary,
                                lineHeight = 16.sp
                            )
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = { openBrowserUrl(context, AppUpdateChecker.RELEASES_URL) }) {
                Text("Releases 页面", color = BluePrimary)
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Icon(
                    imageVector = Icons.Default.Close,
                    contentDescription = null,
                    modifier = Modifier.size(16.dp),
                    tint = TextSecondary
                )
                Spacer(modifier = Modifier.width(4.dp))
                Text("关闭", color = TextSecondary)
            }
        },
        containerColor = Color.White,
        shape = RoundedCornerShape(16.dp)
    )
}

@Composable
private fun UpToDateBanner(
    release: AppReleaseInfo,
    onOpenReleases: () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .background(GreenLight)
            .padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(
                imageVector = Icons.Default.CheckCircle,
                contentDescription = null,
                tint = GreenPrimary,
                modifier = Modifier.size(16.dp)
            )
            Spacer(modifier = Modifier.width(6.dp))
            Text(
                text = "当前已是最新版本 (${release.tagName})",
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = GreenPrimary
            )
        }
        if (release.publishedAt.isNotBlank()) {
            Text(
                text = "发布时间：${release.publishedAt.take(10)}",
                fontSize = 11.sp,
                color = TextSecondary
            )
        }
        Text(
            text = "查看发布详情 →",
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium,
            color = BluePrimary,
            modifier = Modifier.clickable(onClick = onOpenReleases)
        )
    }
}

@Composable
private fun UpdateAvailableBanner(
    release: AppReleaseInfo,
    onDownloadApk: (String) -> Unit,
    onOpenReleasePage: () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .background(OrangeLight)
            .border(1.dp, OrangePrimary.copy(alpha = 0.35f), RoundedCornerShape(8.dp))
            .padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(
                imageVector = Icons.Default.NewReleases,
                contentDescription = null,
                tint = OrangePrimary,
                modifier = Modifier.size(17.dp)
            )
            Spacer(modifier = Modifier.width(6.dp))
            Text(
                text = "发现新版本：${release.tagName}",
                fontSize = 13.sp,
                fontWeight = FontWeight.Bold,
                color = OrangePrimary
            )
        }
        if (release.title.isNotBlank() && release.title != release.tagName) {
            Text(
                text = release.title,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                color = TextPrimary
            )
        }
        if (release.publishedAt.isNotBlank()) {
            Text(
                text = "发布日期：${release.publishedAt.take(10)}",
                fontSize = 11.sp,
                color = TextSecondary
            )
        }
        Text(
            text = release.releaseNotes,
            fontSize = 11.sp,
            color = TextPrimary,
            lineHeight = 16.sp,
            maxLines = 8,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(6.dp))
                .background(Color.White.copy(alpha = 0.7f))
                .padding(8.dp)
        )
        if (release.apkFileName != null) {
            val sizeText = release.apkSizeBytes?.let { " (${formatBytes(it)})" }.orEmpty()
            Text(
                text = "安装包：${release.apkFileName}$sizeText",
                fontSize = 11.sp,
                color = TextSecondary
            )
        }
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            val apkUrl = release.apkDownloadUrl
            if (apkUrl != null) {
                Button(
                    onClick = { onDownloadApk(apkUrl) },
                    modifier = Modifier.weight(1f),
                    shape = RoundedCornerShape(8.dp),
                    colors = ButtonDefaults.buttonColors(containerColor = OrangePrimary)
                ) {
                    Icon(
                        imageVector = Icons.Default.Download,
                        contentDescription = null,
                        modifier = Modifier.size(15.dp)
                    )
                    Spacer(modifier = Modifier.width(4.dp))
                    Text("下载 APK", fontSize = 12.sp)
                }
            }
            OutlinedButton(
                onClick = onOpenReleasePage,
                modifier = Modifier.weight(1f),
                shape = RoundedCornerShape(8.dp)
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.OpenInNew,
                    contentDescription = null,
                    modifier = Modifier.size(15.dp)
                )
                Spacer(modifier = Modifier.width(4.dp))
                Text("查看发布页", fontSize = 12.sp)
            }
        }
    }
}

@Composable
private fun UpdateErrorBanner(
    message: String,
    onOpenReleases: () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .background(RedLight)
            .padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(
                imageVector = Icons.Default.ErrorOutline,
                contentDescription = null,
                tint = RedPrimary,
                modifier = Modifier.size(16.dp)
            )
            Spacer(modifier = Modifier.width(6.dp))
            Text(
                text = "检查更新未完成",
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                color = RedPrimary
            )
        }
        Text(
            text = message,
            fontSize = 11.sp,
            color = TextPrimary,
            lineHeight = 16.sp
        )
        Text(
            text = "前往 GitHub Releases 手动查看 →",
            fontSize = 11.sp,
            fontWeight = FontWeight.Medium,
            color = BluePrimary,
            modifier = Modifier.clickable(onClick = onOpenReleases)
        )
    }
}

private fun formatBytes(bytes: Long): String {
    if (bytes < 1024L) return "${bytes}B"
    val kb = bytes / 1024.0
    if (kb < 1024.0) return String.format("%.1f KB", kb)
    val mb = kb / 1024.0
    return String.format("%.2f MB", mb)
}

private fun openBrowserUrl(context: Context, url: String) {
    try {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
    } catch (_: Exception) {
        Toast.makeText(context, "未找到可用的浏览器应用", Toast.LENGTH_SHORT).show()
    }
}

private fun copyToClipboard(context: Context, label: String, text: String) {
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
    if (clipboard != null) {
        clipboard.setPrimaryClip(ClipData.newPlainText(label, text))
        Toast.makeText(context, "已复制$label", Toast.LENGTH_SHORT).show()
    }
}
