import SwiftUI
import UIKit
import LotteryCore
import LotteryState

/// 手机端运行与调试日志查看器弹窗（对应 Android `LogViewerDialog`）。
/// 由 `MainContainerView` 以 `.sheet` 呈现，关闭时把 `state.showLogDialog` 置回 false。
struct LogViewerDialog: View {
    @ObservedObject var adapter: LotteryViewModelAdapter
    @ObservedObject private var logStore = AppLogStore.shared

    @State private var selectedFilter = "全部" // 全部, 仅错误, AI相关, 数据同步
    @State private var consoleHeight: CGFloat = 440
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    private static let filterNames = ["全部", "仅错误", "AI相关", "数据同步"]

    private var allLogs: [AppLogStore.Entry] { logStore.entries }

    /// 最新的日志显示在最顶部（对应 Android 的 `filter { }.reversed()`）。
    private var filteredLogs: [AppLogStore.Entry] {
        let newestFirst = allLogs.reversed()
        switch selectedFilter {
        case "仅错误":
            return newestFirst.filter { $0.level == "ERROR" }
        case "AI相关":
            return newestFirst.filter { $0.tag.range(of: "Ai", options: .caseInsensitive) != nil }
        case "数据同步":
            return newestFirst.filter { $0.tag.range(of: "Sync", options: .caseInsensitive) != nil }
        default:
            return Array(newestFirst)
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()
            dialogCard
                .padding(.horizontal, 20)
        }
        .overlay(alignment: .bottom) { toastView }
        .onDisappear { toastTask?.cancel() }
    }

    // MARK: - 弹窗骨架（对应 Material3 `AlertDialog`）

    private var dialogCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleRow
                .padding(.horizontal, 24)
                .padding(.top, 24)

            contentArea
                .padding(.horizontal, 24)
                .padding(.top, 16)

            buttonRow
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 24)
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: Color.black.opacity(0.22), radius: 18, x: 0, y: 8)
    }

    private var titleRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "terminal")
                    .font(.system(size: 24))
                    .foregroundColor(AppColor.redPrimary)
                Text("程序运行日志")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)
            }

            Spacer(minLength: 0)

            Text("\(allLogs.count)条")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(AppColor.textSecondary)
        }
    }

    private var contentArea: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 1. 过滤标签栏
            filterRow

            // 2. 日志列表滚动区
            if filteredLogs.isEmpty {
                emptyState
            } else {
                consoleArea
            }
        }
    }

    private var filterRow: some View {
        HStack(spacing: 6) {
            ForEach(Self.filterNames, id: \.self) { filterName in
                filterChip(filterName)
            }
            Spacer(minLength: 0)
        }
    }

    private func filterChip(_ filterName: String) -> some View {
        let isSelected = filterName == selectedFilter
        return Text(filterName)
            .font(.system(size: 11, weight: isSelected ? .bold : .regular))
            .foregroundColor(isSelected ? Color.white : AppColor.textPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isSelected ? AppColor.redPrimary : Color(hex: 0xF1F5F9))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { selectedFilter = filterName }
    }

    private var emptyState: some View {
        Text(allLogs.isEmpty ? "暂无运行日志" : "没有符合当前筛选条件的日志")
            .font(.system(size: 13))
            .foregroundColor(AppColor.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 180)
    }

    /// 深色控制台背景 + 列表滚动区（高度按内容自适应，上限约等于 Android 的 480dp 区域）。
    private var consoleArea: some View {
        ScrollView(showsIndicators: true) {
            LazyVStack(spacing: 8) {
                ForEach(filteredLogs, id: \.id) { logEntry in
                    LogItemView(entry: logEntry)
                }
            }
            .padding(8)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: LogConsoleHeightKey.self, value: proxy.size.height)
                }
            )
        }
        .frame(height: consoleHeight)
        .background(Color(hex: 0x0F172A))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onPreferenceChange(LogConsoleHeightKey.self) { height in
            consoleHeight = min(max(height, 40), 440)
        }
    }

    private var buttonRow: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)

            logTextButton(title: "关闭", icon: "xmark", iconSize: 16) {
                adapter.send { await $0.setLogDialogVisible(false) }
            }

            // 复制日志到剪贴板
            logOutlinedButton(title: "复制日志", icon: "doc.on.doc", iconSize: 14) {
                UIPasteboard.general.string = logStore.exportText()
                showToast("已复制全部日志到剪贴板")
            }

            // 清空日志
            logOutlinedButton(title: "清空", icon: "trash", iconSize: 14) {
                logStore.clear()
            }
        }
    }

    // MARK: - 提示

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

/// 单条日志展示项（对应 Android `LogItemView`）。
private struct LogItemView: View {
    let entry: AppLogStore.Entry

    private var levelColor: Color {
        switch entry.level {
        case "ERROR": return Color(hex: 0xEF4444)
        case "WARN": return Color(hex: 0xF59E0B)
        case "INFO": return Color(hex: 0x38BDF8)
        default: return Color(hex: 0x94A3B8)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                Text(entry.timeFormatted)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(Color(hex: 0x94A3B8))

                Spacer().frame(width: 6)

                Text("[\(entry.level)]")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(levelColor)

                Spacer().frame(width: 4)

                Text(entry.tag)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(Color(hex: 0xA5B4FC))

                Spacer(minLength: 0)
            }

            Text(entry.message)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(Color(hex: 0xE2E8F0))
                .lineSpacing(4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .background(Color(hex: 0x1E293B).opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

/// 控制台内容高度测量（用于 `heightIn(max = 480.dp)` 的自适应等价实现）。
private struct LogConsoleHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Material3 `TextButton` 等价按钮。
private func logTextButton(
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
                .font(.system(size: 14))
        }
        .foregroundColor(AppColor.redPrimary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
    .buttonStyle(.plain)
}

/// Material3 `OutlinedButton` 等价按钮。
private func logOutlinedButton(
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
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
    }
    .buttonStyle(.plain)
}
