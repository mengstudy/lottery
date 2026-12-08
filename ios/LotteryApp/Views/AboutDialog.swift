import SwiftUI
import UIKit
import LotteryCore
import LotteryState

/// 关于应用与检查更新弹窗（对应 Android `AboutDialog`）。
/// 由 `MainContainerView` 以 `.sheet` 呈现，关闭时把 `state.showAboutDialog` 置回 false。
struct AboutDialog: View {
    @ObservedObject var adapter: LotteryViewModelAdapter
    @Environment(\.openURL) private var openURL

    @State private var version = AppVersionInfo.current
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    private var state: LotteryUiState { adapter.state }

    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()
            dialogCard
                .padding(.horizontal, 20)
        }
        .overlay(alignment: .bottom) { toastView }
        .onAppear { refreshVersion() }
        .onDisappear { toastTask?.cancel() }
    }

    // MARK: - 弹窗骨架（对应 Material3 `AlertDialog`，containerColor = White, shape = 16.dp）

    private var dialogCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleRow
                .padding(.horizontal, 24)
                .padding(.top, 24)

            AboutDialogScrollArea(maxHeight: 460) {
                contentColumn
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)

            buttonRow
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 24)
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: Color.black.opacity(0.22), radius: 18, x: 0, y: 8)
    }

    private var titleRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 22))
                .foregroundColor(AppColor.bluePrimary)

            Text("关于「彩票大师」")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(AppColor.textPrimary)

            Spacer(minLength: 0)
        }
    }

    private var contentColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            versionCard
            repositoryCard
            updateCard
        }
    }

    // MARK: - 当前版本信息卡片

    private var versionCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("当前版本")
                .font(.system(size: 12))
                .foregroundColor(AppColor.textSecondary)

            Text("v\(version.first) (Build \(version.second))")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(AppColor.textPrimary)

            Text("支持双色球、大乐透、快乐8走势分析、缩水矩阵与 AI 辅助推演")
                .font(.system(size: 12))
                .foregroundColor(AppColor.textSecondary)
                .lineSpacing(5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppColor.background)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - 开源仓库卡片

    private var repositoryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("GitHub 开源仓库")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(AppColor.bluePrimary)

            Text(AppUpdateChecker.repoUrl)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(AppColor.textPrimary)
                .lineLimit(2)
                .truncationMode(.tail)
                .contentShape(Rectangle())
                .onTapGesture { openExternalUrl(AppUpdateChecker.repoUrl) }

            HStack(spacing: 8) {
                aboutOutlinedButton(title: "打开仓库", icon: "arrow.up.right.square", iconSize: 15) {
                    openExternalUrl(AppUpdateChecker.repoUrl)
                }
                aboutOutlinedButton(title: "复制链接", icon: "doc.on.doc", iconSize: 15) {
                    UIPasteboard.general.string = AppUpdateChecker.repoUrl
                    showToast("已复制仓库地址")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppColor.blueLight.opacity(0.45))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(AppColor.bluePrimary.opacity(0.25), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - 版本更新检测卡片

    private var updateCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("应用更新")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppColor.textPrimary)
                    Text("通过 GitHub Releases 检测新版本")
                        .font(.system(size: 11))
                        .foregroundColor(AppColor.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                checkUpdateButton
            }

            resultBanner(state.updateCheckResult)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var checkUpdateButton: some View {
        let isChecking = state.isCheckingUpdate
        return Button {
            adapter.send { await $0.checkForUpdates() }
        } label: {
            HStack(spacing: 0) {
                if isChecking {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                        .frame(width: 14, height: 14)
                    Spacer().frame(width: 6)
                    Text("检查中")
                        .font(.system(size: 12))
                } else {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 15))
                    Spacer().frame(width: 4)
                    Text("检查更新")
                        .font(.system(size: 12))
                }
            }
            .foregroundColor(isChecking ? Color.white.opacity(0.38) : Color.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(isChecking ? AppColor.bluePrimary.opacity(0.38) : AppColor.bluePrimary)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isChecking)
    }

    @ViewBuilder private func resultBanner(_ result: AppUpdateCheckResult?) -> some View {
        if let result {
            switch result {
            case .upToDate(_, let release):
                UpToDateBanner(release: release) {
                    openExternalUrl(release.htmlUrl)
                }
            case .updateAvailable(_, let release):
                UpdateAvailableBanner(
                    release: release,
                    onDownloadApk: { apkUrl in openExternalUrl(apkUrl) },
                    onOpenReleasePage: { openExternalUrl(release.htmlUrl) }
                )
            case .error(let message):
                UpdateErrorBanner(message: message) {
                    openExternalUrl(AppUpdateChecker.releasesUrl)
                }
            }
        } else {
            Text("点击右侧「检查更新」获取最新版本信息，也可前往 Releases 页面查看历史发布记录。")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)
                .lineSpacing(5)
        }
    }

    private var buttonRow: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)

            Button {
                adapter.send { await $0.setAboutDialogVisible(false) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16))
                    Text("关闭")
                        .font(.system(size: 14))
                }
                .foregroundColor(AppColor.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)

            Button {
                openExternalUrl(AppUpdateChecker.releasesUrl)
            } label: {
                Text("Releases 页面")
                    .font(.system(size: 14))
                    .foregroundColor(AppColor.bluePrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 交互

    private func refreshVersion() {
        adapter.run({ await $0.appVersionInfo() }) { result in
            if case .success(let pair) = result {
                version = pair
            }
        }
    }

    private func openExternalUrl(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        openURL(url) { accepted in
            if !accepted {
                Task { @MainActor in showToast("未找到可用的浏览器应用") }
            }
        }
    }

    @ViewBuilder private var toastView: some View {
        if let toastMessage {
            Text(toastMessage)
                .font(.system(size: 13))
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.black.opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .transition(.opacity)
        }
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                toastMessage = nil
            }
        }
    }
}

/// 已是最新版本横幅（对应 Android `UpToDateBanner`）。
private struct UpToDateBanner: View {
    let release: AppReleaseInfo
    let onOpenReleases: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16))
                    .foregroundColor(AppColor.greenPrimary)

                Text("当前已是最新版本 (\(release.tagName))")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppColor.greenPrimary)
            }

            if !release.publishedAt.isBlankText {
                Text("发布时间：\(release.publishedAt.takeText(10))")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
            }

            Text("查看发布详情 →")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(AppColor.bluePrimary)
                .contentShape(Rectangle())
                .onTapGesture { onOpenReleases() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(AppColor.greenLight)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// 发现新版本横幅（对应 Android `UpdateAvailableBanner`）。
private struct UpdateAvailableBanner: View {
    let release: AppReleaseInfo
    let onDownloadApk: (String) -> Void
    let onOpenReleasePage: () -> Void

    private var sizeText: String {
        release.apkSizeBytes.map { " (\(formatBytes($0)))" } ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 17))
                    .foregroundColor(AppColor.orangePrimary)

                Text("发现新版本：\(release.tagName)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(AppColor.orangePrimary)
            }

            if !release.title.isBlankText && release.title != release.tagName {
                Text(release.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AppColor.textPrimary)
            }

            if !release.publishedAt.isBlankText {
                Text("发布日期：\(release.publishedAt.takeText(10))")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
            }

            Text(release.releaseNotes)
                .font(.system(size: 11))
                .foregroundColor(AppColor.textPrimary)
                .lineSpacing(5)
                .lineLimit(8)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(Color.white.opacity(0.7))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            if let apkFileName = release.apkFileName {
                Text("安装包：\(apkFileName)\(sizeText)")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
            }

            HStack(spacing: 8) {
                if let apkUrl = release.apkDownloadUrl {
                    aboutFilledButton(
                        title: "下载 APK",
                        icon: "arrow.down.circle",
                        iconSize: 15,
                        containerColor: AppColor.orangePrimary
                    ) {
                        onDownloadApk(apkUrl)
                    }
                }

                aboutOutlinedButton(title: "查看发布页", icon: "arrow.up.right.square", iconSize: 15) {
                    onOpenReleasePage()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(AppColor.orangeLight)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(AppColor.orangePrimary.opacity(0.35), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// 检查更新失败横幅（对应 Android `UpdateErrorBanner`）。
private struct UpdateErrorBanner: View {
    let message: String
    let onOpenReleases: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle")
                    .font(.system(size: 16))
                    .foregroundColor(AppColor.redPrimary)

                Text("检查更新未完成")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppColor.redPrimary)
            }

            Text(message)
                .font(.system(size: 11))
                .foregroundColor(AppColor.textPrimary)
                .lineSpacing(5)

            Text("前往 GitHub Releases 手动查看 →")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(AppColor.bluePrimary)
                .contentShape(Rectangle())
                .onTapGesture { onOpenReleases() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(AppColor.redLight)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// 内容滚动区：按内容高度自适应，超过 `maxHeight` 时内部滚动（等价于 `heightIn(max = 460.dp)`）。
private struct AboutDialogScrollArea<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder var content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView(showsIndicators: true) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: AboutDialogContentHeightKey.self, value: proxy.size.height)
                    }
                )
        }
        .frame(height: contentHeight <= 0 ? maxHeight : min(contentHeight, maxHeight))
        .onPreferenceChange(AboutDialogContentHeightKey.self) { height in
            contentHeight = height
        }
    }
}

private struct AboutDialogContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 安装包体积文案（对应 Android `formatBytes`）。
private func formatBytes(_ bytes: Int64) -> String {
    if bytes < 1024 { return "\(bytes)B" }
    let kb = Double(bytes) / 1024.0
    if kb < 1024.0 { return NumberFormat.fixed(kb, fractionDigits: 1) + " KB" }
    let mb = kb / 1024.0
    return NumberFormat.fixed(mb, fractionDigits: 2) + " MB"
}

/// Material3 `OutlinedButton` 等价按钮（shape = 8.dp，权重均分）。
private func aboutOutlinedButton(
    title: String,
    icon: String,
    iconSize: CGFloat,
    action: @escaping () -> Void
) -> some View {
    Button(action: action) {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: iconSize))
            Text(title)
                .font(.system(size: 12))
        }
        .foregroundColor(AppColor.redPrimary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
    }
    .buttonStyle(.plain)
}

/// Material3 `Button` 等价按钮（shape = 8.dp，权重均分）。
private func aboutFilledButton(
    title: String,
    icon: String,
    iconSize: CGFloat,
    containerColor: Color,
    action: @escaping () -> Void
) -> some View {
    Button(action: action) {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: iconSize))
            Text(title)
                .font(.system(size: 12))
        }
        .foregroundColor(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(containerColor)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
    .buttonStyle(.plain)
}
