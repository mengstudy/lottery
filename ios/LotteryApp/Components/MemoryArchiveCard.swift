import SwiftUI
import LotteryCore
import LotteryState
import UniformTypeIdentifiers

/// 逐期记忆档案卡片（对应 Android `MemoryArchiveCard`）：概览、收集批次固化、归档详情、备份导出/导入。
struct MemoryArchiveCard: View {
    @ObservedObject var adapter: LotteryViewModelAdapter

    @State private var collecting = false
    @State private var target = ""
    @State private var source = ""
    @State private var originName = ArchiveOrigin.REALTIME_RECOMMEND.rawValue
    @State private var exportedJson = ""
    @State private var isExporting = false
    @State private var isImporting = false

    private enum Sheet: Int, Identifiable {
        case collect
        case runDetail
        case collectionDetail
        case backupConfirm

        var id: Int { rawValue }
    }

    private var state: LotteryUiState { adapter.state }

    private var selectedOrigin: ArchiveOrigin {
        ArchiveOrigin(rawValue: originName) ?? .REALTIME_RECOMMEND
    }

    private var canCollectBatch: Bool {
        CollectionInputPolicy.error(state.collectedBallsText, state.frequencyResult) == nil
            && !state.isParsingCollectedText
            && !state.frequencyResult.parsedCompleteBets.isEmpty
    }

    private var canConfirmCollect: Bool {
        (5...12).contains(target.count) && target.allSatisfy { $0.isASCII && $0.isNumber }
    }

    var body: some View {
        AppCard(padding: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("逐期记忆档案")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)

                Text("收集批次 \(state.memoryArchive.batchCount) · AI请求 \(state.memoryArchive.runCount) · 原始方案 \(state.memoryArchive.originalCount) · 确认版本 \(state.memoryArchive.finalCount)")
                    .font(.system(size: 12))
                    .foregroundColor(AppColor.textPrimary)

                Text("同步开奖或刷新后自动结算。缺少可信时间依据的记录仅作观察，不进入正式成绩与自动调权。")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)

                HStack(alignment: .center, spacing: 8) {
                    Button {
                        collecting = true
                    } label: {
                        Text("记录收集批次")
                            .font(.system(size: 13))
                            .foregroundColor(AppColor.redPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(AppColor.redPrimary, lineWidth: 1)
                            )
                    }
                    .disabled(!canCollectBatch)

                    Button {
                        adapter.send { await $0.openIssueReview() }
                    } label: {
                        Text("逐期复盘")
                            .font(.system(size: 13))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(AppColor.redPrimary)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }

                    Button {
                        adapter.send { await $0.refreshMemoryArchive() }
                    } label: {
                        Text("刷新")
                            .font(.system(size: 13))
                            .foregroundColor(AppColor.redPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 7)
                    }

                    Spacer(minLength: 0)
                }

                if let error = state.memoryArchiveError {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: 0xB3261E))
                }

                ForEach(Array(state.memoryArchive.recentBatches.enumerated()), id: \.offset) { _, batch in
                    Button {
                        adapter.send { await $0.showMemoryCollection(batch.id) }
                    } label: {
                        Text("收集 \(issueOrPending(batch.targetIssue)) · \(batch.source) · \(batch.count)组")
                            .font(.system(size: 12))
                            .foregroundColor(AppColor.redPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                ForEach(Array(state.memoryArchive.recentRuns.enumerated()), id: \.offset) { _, run in
                    Button {
                        adapter.send { await $0.showMemoryArchiveRun(run.id) }
                    } label: {
                        Text("\(issueOrPending(run.targetIssue)) · \(statusTitle(run.status)) · 保留\(run.accepted)/\(run.requested)注")
                            .font(.system(size: 12))
                            .foregroundColor(AppColor.redPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                MemoryPerformanceCard(adapter: adapter)

                Divider()
                    .padding(.vertical, 4)

                Text("档案备份与迁移（自动排除 API Key 与日志）")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppColor.textPrimary)

                FlowLayout(spacing: 8, lineSpacing: 6) {
                    Button {
                        startExport()
                    } label: {
                        Text("导出档案备份")
                            .font(.system(size: 12))
                            .foregroundColor(AppColor.redPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(AppColor.redPrimary, lineWidth: 1)
                            )
                    }
                    .disabled(state.isBackupBusy)

                    Button {
                        isImporting = true
                    } label: {
                        Text("导入并恢复")
                            .font(.system(size: 12))
                            .foregroundColor(AppColor.redPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(AppColor.redPrimary, lineWidth: 1)
                            )
                    }
                    .disabled(state.isBackupBusy)
                }

                if state.isBackupBusy {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(AppColor.redPrimary)
                        .frame(maxWidth: .infinity)
                }

                if let message = state.backupMessage {
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundColor(AppColor.greenPrimary)
                }

                if let error = state.backupError {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: 0xB3261E))
                }
            }
        }
        .sheet(item: sheetBinding) { item in
            sheetContent(item)
        }
        .fileExporter(
            isPresented: $isExporting,
            document: BackupDocument(text: exportedJson),
            contentType: .json,
            defaultFilename: BackupFileStore.suggestedFileName()
        ) { _ in }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.json, .plainText, .data]
        ) { result in
            if case .success(let url) = result {
                adapter.send { vm in
                    await vm.prepareBackupRestore(reader: { try BackupFileStore.read(url) })
                }
            }
        }
        .onAppear {
            target = state.nextIssueTarget
            adapter.send { await $0.refreshMemoryArchive() }
        }
        .onChange(of: state.currentType) { _ in
            collecting = false
            target = state.nextIssueTarget
            source = ""
            originName = ArchiveOrigin.REALTIME_RECOMMEND.rawValue
            adapter.send { await $0.refreshMemoryArchive() }
        }
        .onChange(of: state.nextIssueTarget) { _ in
            target = state.nextIssueTarget
        }
    }

    // MARK: - 弹窗绑定

    private var sheetBinding: Binding<Sheet?> {
        Binding(
            get: {
                if collecting { return .collect }
                if state.memoryArchiveDetail != nil { return .runDetail }
                if state.memoryCollectionDetail != nil { return .collectionDetail }
                if state.pendingBackupSummary != nil { return .backupConfirm }
                return nil
            },
            set: { newValue in
                guard newValue == nil else { return }
                if collecting { collecting = false }
                if state.memoryArchiveDetail != nil || state.memoryCollectionDetail != nil {
                    adapter.send { await $0.showMemoryArchiveRun(nil) }
                }
                if state.pendingBackupSummary != nil {
                    adapter.send { await $0.dismissBackupRestore() }
                }
            }
        )
    }

    @ViewBuilder private func sheetContent(_ item: Sheet) -> some View {
        switch item {
        case .collect:
            collectPanel
        case .runDetail:
            runDetailPanel
        case .collectionDetail:
            collectionDetailPanel
        case .backupConfirm:
            backupConfirmPanel
        }
    }

    // MARK: - 固化收集批次

    private var collectPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("固化收集批次")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(AppColor.textPrimary)

            VStack(alignment: .leading, spacing: 8) {
                labeledField(label: "已核对的目标期号", text: targetBinding)
                labeledField(label: "来源备注（可选）", text: sourceBinding)

                FlowLayout(spacing: 5, lineSpacing: 5) {
                    ForEach(ArchiveOrigin.allCases, id: \.rawValue) { origin in
                        chip(title: originTitle(origin), selected: selectedOrigin == origin) {
                            originName = origin.rawValue
                        }
                    }
                }

                Text("保存当前原文与解析快照，不随后续编辑改变。实时收集标签不等于已证明开奖前。")
                    .font(.system(size: 12))
                    .foregroundColor(AppColor.textSecondary)
            }

            HStack(alignment: .center, spacing: 12) {
                Spacer(minLength: 0)
                Button {
                    collecting = false
                } label: {
                    Text("取消")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(AppColor.redPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
                Button {
                    confirmCollect()
                } label: {
                    Text("确认归档")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(canConfirmCollect ? AppColor.redPrimary : AppColor.textSecondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
                .disabled(!canConfirmCollect)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AppColor.background.ignoresSafeArea())
    }

    private var targetBinding: Binding<String> {
        Binding(
            get: { target },
            set: { newValue in
                if newValue.count <= 12 { target = newValue }
            }
        )
    }

    private var sourceBinding: Binding<String> {
        Binding(
            get: { source },
            set: { newValue in source = String(newValue.prefix(100)) }
        )
    }

    private func confirmCollect() {
        let issue = target
        let origin = selectedOrigin
        let note = source
        adapter.send { await $0.saveCollectedBatch(issue, origin: origin, source: note) }
        collecting = false
    }

    // MARK: - 归档详情

    @ViewBuilder private var runDetailPanel: some View {
        if let detail = state.memoryArchiveDetail {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(issueOrPending(detail.targetIssue)) · \(statusTitle(detail.status))")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)

                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(detail.provider) / \(detail.model)")
                            .font(.system(size: 12))
                            .foregroundColor(AppColor.textPrimary)

                        if detail.finishReason == "length" {
                            Text("响应达到长度上限，保留了通过核验的完整方案。")
                                .font(.system(size: 12))
                                .foregroundColor(AppColor.textPrimary)
                        }

                        Text("原始方案与确认版本分别留档；最多展示200条。")
                            .font(.system(size: 11))
                            .foregroundColor(AppColor.textSecondary)

                        ForEach(Array(detail.entries.enumerated()), id: \.offset) { index, entry in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(index + 1). \(stageTitle(entry)) · \(entry.rejection ?? "已通过校验")")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(AppColor.textPrimary)
                                Text(entryNumbersText(entry))
                                    .font(.system(size: 12))
                                    .foregroundColor(AppColor.textPrimary)
                                Text(timingTitle(entry.timing))
                                    .font(.system(size: 11))
                                    .foregroundColor(AppColor.textSecondary)
                            }
                        }
                    }
                }
                .frame(maxHeight: 460)

                closeButton
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(AppColor.background.ignoresSafeArea())
        } else {
            EmptyView()
        }
    }

    @ViewBuilder private var collectionDetailPanel: some View {
        if let detail = state.memoryCollectionDetail {
            VStack(alignment: .leading, spacing: 12) {
                Text("收集 \(issueOrPending(detail.summary.targetIssue))")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)

                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(detail.summary.source) · \(detail.summary.count)组 · 未声明玩法时按参考池留档")
                            .font(.system(size: 12))
                            .foregroundColor(AppColor.textPrimary)

                        ForEach(Array(detail.groups.prefix(100).enumerated()), id: \.offset) { index, group in
                            Text("\(index + 1). \(groupText(group))")
                                .font(.system(size: 12))
                                .foregroundColor(AppColor.textPrimary)
                        }

                        if detail.groups.count > 100 {
                            Text("仅预览前100组，完整结构化数据已保留。")
                                .font(.system(size: 11))
                                .foregroundColor(AppColor.textSecondary)
                        }

                        Text("原文预览（最多3000字符）")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(AppColor.textPrimary)

                        Text(String((detail.rawText ?? "").prefix(3000)))
                            .font(.system(size: 11))
                            .foregroundColor(AppColor.textSecondary)
                    }
                }
                .frame(maxHeight: 460)

                closeButton
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(AppColor.background.ignoresSafeArea())
        } else {
            EmptyView()
        }
    }

    private var closeButton: some View {
        HStack(alignment: .center, spacing: 12) {
            Spacer(minLength: 0)
            Button {
                adapter.send { await $0.showMemoryArchiveRun(nil) }
            } label: {
                Text("关闭")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(AppColor.redPrimary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
        }
    }

    // MARK: - 导入恢复确认

    @ViewBuilder private var backupConfirmPanel: some View {
        if let summary = state.pendingBackupSummary {
            VStack(alignment: .leading, spacing: 12) {
                Text("确认导入并恢复档案")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)

                VStack(alignment: .leading, spacing: 6) {
                    Text("导出时间：\(exportedTimeText(summary.exportedAtEpoch))")
                        .font(.system(size: 12))
                        .foregroundColor(AppColor.textPrimary)
                    Text("包含数据：预测记录 \(summary.predictionCount) 条 · 收集批次 \(summary.collectionBatchCount) 批 · AI推演 \(summary.aiRunCount) 次 · 方案条目 \(summary.entryCount) 条")
                        .font(.system(size: 12))
                        .foregroundColor(AppColor.textPrimary)
                    Text("数据库版本：v\(summary.dbSchemaVersion)（备份协议 v\(summary.backupVersion)）")
                        .font(.system(size: 11))
                        .foregroundColor(AppColor.textSecondary)
                    Text("注意：本备份不包含 API Key 与诊断日志。确认恢复将用备份内容完整替换当前本地预测与归档记录，换机后请在 AI 设置中重新填写密钥。")
                        .font(.system(size: 12))
                        .foregroundColor(Color(hex: 0xB3261E))
                }

                HStack(alignment: .center, spacing: 12) {
                    Spacer(minLength: 0)
                    Button {
                        adapter.send { await $0.dismissBackupRestore() }
                    } label: {
                        Text("取消")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(AppColor.redPrimary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                    }
                    .disabled(state.isBackupBusy)

                    Button {
                        adapter.send { await $0.confirmBackupRestore() }
                    } label: {
                        Text("确认覆盖恢复")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(state.isBackupBusy ? AppColor.textSecondary : AppColor.redPrimary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                    }
                    .disabled(state.isBackupBusy)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(AppColor.background.ignoresSafeArea())
            .interactiveDismissDisabled(state.isBackupBusy)
        } else {
            EmptyView()
        }
    }

    // MARK: - 备份导出 / 导入

    private func startExport() {
        adapter.send { vm in
            await vm.exportArchiveBackup(writer: { json in
                Task { @MainActor in
                    self.exportedJson = json
                    self.isExporting = true
                }
            })
        }
    }

    // MARK: - 文案与格式化

    private func labeledField(label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)
            TextField("", text: text)
                .font(.system(size: 14))
                .foregroundColor(AppColor.textPrimary)
                .autocorrectionDisabled()
                .padding(.horizontal, 10)
                .frame(height: 44)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(AppColor.border, lineWidth: 1)
                )
        }
    }

    private func chip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(.system(size: 12, weight: selected ? .semibold : .regular))
            .foregroundColor(selected ? AppColor.redPrimary : AppColor.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(selected ? Color(hex: 0xFEF2F2) : Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? AppColor.redPrimary : AppColor.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }

    private func issueOrPending(_ issue: String) -> String {
        issue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "目标待确认" : issue
    }

    private func statusTitle(_ status: String) -> String {
        switch status {
        case "PENDING": return "进行中"
        case "COMPLETED": return "完成"
        case "PARTIAL": return "部分保留"
        case "FAILED": return "失败"
        case "CANCELLED": return "已取消"
        case "INTERRUPTED": return "进程中断"
        default: return "未知状态"
        }
    }

    private func originTitle(_ origin: ArchiveOrigin) -> String {
        switch origin {
        case .REALTIME_RECOMMEND: return "实时收集"
        case .HISTORY_REVIEW: return "历史复盘"
        case .MANUAL_BACKFILL: return "人工补录"
        }
    }

    private func stageTitle(_ entry: ArchiveEntrySummary) -> String {
        switch entry.stage {
        case "LOCAL_CANDIDATE": return "本地候选"
        case "AI_ORIGINAL": return "AI原始"
        default: return entry.edited ? "用户修改确认" : "用户确认"
        }
    }

    private func timingTitle(_ timing: String) -> String {
        switch timing {
        case ArchiveTiming.CONFIRMED_PRE_DRAW.rawValue: return "时间资格：已确认开奖前"
        case ArchiveTiming.POST_DRAW.rawValue: return "时间资格：开奖后记录"
        default: return "时间资格：证据不足，不计正式成绩"
        }
    }

    private func joined(_ balls: [Int]) -> String {
        balls.map { "\($0)" }.joined(separator: " ")
    }

    private func entryNumbersText(_ entry: ArchiveEntrySummary) -> String {
        var text = entry.reds.map { joined($0) } ?? "无法解析"
        if let blues = entry.blues, !blues.isEmpty {
            text += " + " + joined(blues)
        }
        return text
    }

    private func groupText(_ group: Pair<[Int], [Int]>) -> String {
        var text = joined(group.first)
        if !group.second.isEmpty {
            text += " + " + joined(group.second)
        }
        return text
    }

    private func exportedTimeText(_ epochMillis: Int64) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date(timeIntervalSince1970: Double(epochMillis) / 1000))
    }
}
