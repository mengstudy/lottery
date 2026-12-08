import Foundation
import SwiftUI
import LotteryCore

/// 确认弹窗类型（对应 Android 中 `recordToDelete` 与 `showClearConfirm` 两个状态）。
private enum PredictionConfirmDialog {
    case deleteRecord(Int64)
    case clearAll
}

/// 预测选号记录与开奖比对卡片（对应 Android `PredictionRecordsCard`）。
struct PredictionRecordsCardView: View {
    let lotteryType: LotteryType
    let records: [PredictionVerificationResult]
    let totalCount: Int
    let currentPage: Int
    let pageSize: Int
    let onPageChange: (Int) -> Void
    let onDelete: (Int64) -> Void
    let onClearAll: () -> Void
    var onOpenReview: (() -> Void)? = nil
    var initialExpanded: Bool = true

    @State private var isExpanded: Bool
    @State private var activeDialog: PredictionConfirmDialog? = nil

    init(
        lotteryType: LotteryType,
        records: [PredictionVerificationResult],
        totalCount: Int,
        currentPage: Int,
        pageSize: Int,
        onPageChange: @escaping (Int) -> Void,
        onDelete: @escaping (Int64) -> Void,
        onClearAll: @escaping () -> Void,
        onOpenReview: (() -> Void)? = nil,
        initialExpanded: Bool = true
    ) {
        self.lotteryType = lotteryType
        self.records = records
        self.totalCount = totalCount
        self.currentPage = currentPage
        self.pageSize = pageSize
        self.onPageChange = onPageChange
        self.onDelete = onDelete
        self.onClearAll = onClearAll
        self.onOpenReview = onOpenReview
        self.initialExpanded = initialExpanded
        _isExpanded = State(initialValue: initialExpanded)
    }

    private var totalPages: Int {
        max(1, (totalCount + pageSize - 1) / pageSize)
    }

    private var safePage: Int {
        min(max(currentPage, 0), totalPages - 1)
    }

    var body: some View {
        AppCard(padding: 14, background: AppColor.surface, cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 0) {
                headerRow

                Text("记录推荐选号及策略，下一期开奖数据更新时将自动比对命中情况与中奖等级")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
                    .padding(.leading, 14)
                    .padding(.top, 2)
                    .padding(.bottom, 8)

                if isExpanded {
                    expandedContent
                }
            }
        }
        .alert(Text(dialogTitle), isPresented: dialogPresented) {
            dialogActions
        } message: {
            Text(dialogMessage)
        }
    }

    // MARK: - 顶栏标题

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(hex: 0x059669))
                    .frame(width: 8, height: 16)

                Text("📋 预测选号记录与开奖比对 (\(records.count)条)")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)
            }

            Spacer(minLength: 0)

            HStack(alignment: .center, spacing: 0) {
                if let onOpenReview {
                    Text("逐期复盘")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(Color(hex: 0x059669))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(hex: 0xECFDF5))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { onOpenReview() }

                    Spacer().frame(width: 6)
                }

                if !records.isEmpty && isExpanded {
                    Text("清空")
                        .font(.system(size: 11))
                        .foregroundColor(Color(hex: 0xEF4444))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                        .onTapGesture { activeDialog = .clearAll }
                }

                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 24))
                    .foregroundColor(AppColor.textSecondary)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) {
                isExpanded.toggle()
            }
        }
    }

    // MARK: - 展开内容

    @ViewBuilder
    private var expandedContent: some View {
        if records.isEmpty {
            Text("暂无预测记录。在上方自选心水或智能选号后，点击「记录为下期预测」即可在此比对！")
                .font(.system(size: 12))
                .foregroundColor(Color(hex: 0x94A3B8))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(records.enumerated()), id: \.offset) { _, result in
                    SinglePredictionItemView(result: result) {
                        activeDialog = .deleteRecord(result.record.id)
                    }
                }

                // 分页控制器：全链路惰性分页，无 20 条上限截断，任意深度的历史预测均可翻页
                if totalPages > 1 {
                    paginationRow
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var paginationRow: some View {
        HStack(alignment: .center, spacing: 0) {
            Button {
                if safePage > 0 {
                    onPageChange(safePage - 1)
                }
            } label: {
                Text("上一页")
                    .font(.system(size: 12))
            }
            .disabled(safePage <= 0)

            Spacer(minLength: 0)

            Text("第 \(safePage + 1) / \(totalPages) 页 (共 \(totalCount) 条)")
                .font(.system(size: 12))
                .foregroundColor(AppColor.textSecondary)

            Spacer(minLength: 0)

            Button {
                if safePage < totalPages - 1 {
                    onPageChange(safePage + 1)
                }
            } label: {
                Text("下一页")
                    .font(.system(size: 12))
            }
            .disabled(safePage >= totalPages - 1)
        }
        .tint(AppColor.redPrimary)
        .padding(.vertical, 4)
    }

    // MARK: - 确认弹窗

    private var dialogPresented: Binding<Bool> {
        Binding(
            get: { activeDialog != nil },
            set: { presented in
                if !presented {
                    activeDialog = nil
                }
            }
        )
    }

    private var dialogTitle: String {
        switch activeDialog {
        case .some(.deleteRecord): return "确认删除记录？"
        case .some(.clearAll): return "清空全部记录？"
        case .none: return ""
        }
    }

    private var dialogMessage: String {
        switch activeDialog {
        case .some(.deleteRecord): return "删除后不可恢复。"
        case .some(.clearAll): return "将清空当前彩种所有的预测与比对记录。"
        case .none: return ""
        }
    }

    @ViewBuilder
    private var dialogActions: some View {
        switch activeDialog {
        case .some(.deleteRecord(let recordId)):
            Button("删除", role: .destructive) {
                onDelete(recordId)
                activeDialog = nil
            }
            Button("取消", role: .cancel) {
                activeDialog = nil
            }
        case .some(.clearAll):
            Button("清空", role: .destructive) {
                onClearAll()
                activeDialog = nil
            }
            Button("取消", role: .cancel) {
                activeDialog = nil
            }
        case .none:
            EmptyView()
        }
    }
}

/// 单条预测记录（对应 Android `SinglePredictionItem`）。
private struct SinglePredictionItemView: View {
    let result: PredictionVerificationResult
    let onDeleteClick: () -> Void

    private static let createdAtFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    private var record: PredictionRecord { result.record }
    private var isDrawn: Bool { result.isDrawn }
    private var hitRedSet: Set<Int> { Set(result.hitRedBalls) }
    private var hitBlueSet: Set<Int> { Set(result.hitBlueBalls) }

    private var playBadge: String? {
        record.kl8PlayType?.title ?? record.digit3PlayType?.title
    }

    private var strategyText: String {
        let addBadge = record.isDltAddition ? "[追加] " : ""
        let playPrefix = playBadge.map { "[\($0)] " } ?? ""
        return "\(record.kind.title) · \(addBadge)\(playPrefix)\(record.strategy)"
    }

    private var createdAtText: String {
        guard record.createdAtEpoch > 0 else { return record.createdAt }
        let date = Date(timeIntervalSince1970: Double(record.createdAtEpoch) / 1000)
        return Self.createdAtFormatter.string(from: date)
    }

    /// 非 3 球常规形态、且非 1D/2D/猜1D/猜2D 的玩法用文本标签展示。
    private var tagStylePlay: Digit3PlayType? {
        guard let play = record.digit3PlayType, !play.usesThreeDigitPool else { return nil }
        switch play {
        case .ONE_D, .TWO_D, .GUESS_1D, .GUESS_2D:
            return nil
        default:
            return play
        }
    }

    private var summaryColor: Color {
        if result.isWon { return AppColor.redPrimary }
        if !isDrawn { return Color(hex: 0xD97706) }
        return AppColor.textSecondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleRow

            Spacer().frame(height: 4)

            ballsSection

            Spacer().frame(height: 4)

            summaryRow
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(result.isWon ? Color(hex: 0xFEF2F2) : Color(hex: 0xF8FAFC))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 第一行：目标期号、策略标签（单行截断）、时间与删除按钮

    private var titleRow: some View {
        HStack(alignment: .center, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                Text("目标第 \(record.targetIssue) 期")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AppColor.redDark)

                Text(strategyText)
                    .font(.system(size: 10))
                    .foregroundColor(AppColor.bluePrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color(hex: 0xEFF6FF))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }

            Spacer(minLength: 6)

            HStack(alignment: .center, spacing: 0) {
                Text(createdAtText)
                    .font(.system(size: 10))
                    .foregroundColor(AppColor.textSecondary)

                Button(action: onDeleteClick) {
                    Image(systemName: "trash")
                        .font(.system(size: 15))
                        .foregroundColor(Color(hex: 0x94A3B8))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
            }
            .layoutPriority(1)
        }
    }

    // MARK: - 第二行：预测号码展示（命中的球带金色高亮边框和对勾标识，紧凑 24pt）

    @ViewBuilder
    private var ballsSection: some View {
        if let play = tagStylePlay {
            Text(play.formatBalls(reds: record.redBalls))
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(result.isWon ? Color(hex: 0x166534) : AppColor.textPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(result.isWon ? Color(hex: 0xDCFCE7) : Color(hex: 0xF1F5F9))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            FlowLayout(spacing: 4, lineSpacing: 2) {
                ForEach(Array(record.redDanBalls.enumerated()), id: \.offset) { _, ball in
                    redDanBall(ball)
                }
                if !record.redDanBalls.isEmpty && !record.redBalls.isEmpty {
                    dragLabel
                }
                ForEach(Array(record.redBalls.enumerated()), id: \.offset) { _, ball in
                    redBall(ball)
                }

                if !record.blueDanBalls.isEmpty || !record.blueBalls.isEmpty {
                    plusLabel
                    ForEach(Array(record.blueDanBalls.enumerated()), id: \.offset) { _, blue in
                        blueDanBall(blue)
                    }
                    if !record.blueDanBalls.isEmpty && !record.blueBalls.isEmpty {
                        dragLabel
                    }
                    ForEach(Array(record.blueBalls.enumerated()), id: \.offset) { _, blue in
                        blueBall(blue)
                    }
                }
            }
        }
    }

    private func redDanBall(_ ball: Int) -> some View {
        let isHit = isDrawn && ball >= 0 && hitRedSet.contains(ball)
        return LotteryBallView(
            number: ball,
            style: .red,
            size: 24,
            badgeText: isHit ? "✓" : "胆",
            badgeBackgroundColor: isHit ? Color(hex: 0x16A34A) : Color(hex: 0xD97706),
            isHeartSelected: isHit,
            fontSize: 11
        )
    }

    private func redBall(_ ball: Int) -> some View {
        let isHit = isDrawn && ball >= 0 && hitRedSet.contains(ball)
        return LotteryBallView(
            number: ball,
            style: .red,
            size: 24,
            badgeText: isHit ? "✓" : nil,
            badgeBackgroundColor: Color(hex: 0x16A34A),
            isHeartSelected: isHit,
            fontSize: 11
        )
    }

    private func blueDanBall(_ blue: Int) -> some View {
        let isHit = isDrawn && hitBlueSet.contains(blue)
        return LotteryBallView(
            number: blue,
            style: .blue,
            size: 24,
            badgeText: isHit ? "✓" : "胆",
            badgeBackgroundColor: isHit ? Color(hex: 0x16A34A) : Color(hex: 0xD97706),
            isHeartSelected: isHit,
            fontSize: 11
        )
    }

    private func blueBall(_ blue: Int) -> some View {
        let isHit = isDrawn && hitBlueSet.contains(blue)
        return LotteryBallView(
            number: blue,
            style: .blue,
            size: 24,
            badgeText: isHit ? "✓" : nil,
            badgeBackgroundColor: Color(hex: 0x16A34A),
            isHeartSelected: isHit,
            fontSize: 11
        )
    }

    private var dragLabel: some View {
        Text("拖")
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(Color(hex: 0x64748B))
            .padding(.horizontal, 2)
            .padding(.vertical, 4)
    }

    private var plusLabel: some View {
        Text("+")
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(Color(hex: 0x94A3B8))
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
    }

    // MARK: - 第三行：核验比对结果状态与开奖号码

    private var summaryRow: some View {
        HStack(alignment: .center, spacing: 0) {
            Text(result.resultSummary)
                .font(.system(size: 11, weight: result.isWon ? .bold : .medium))
                .foregroundColor(summaryColor)

            Spacer(minLength: 0)

            if isDrawn, let actual = result.actualRecord {
                Text(actualText(actual))
                    .font(.system(size: 10))
                    .foregroundColor(AppColor.textSecondary)
            }
        }
    }

    private func actualText(_ actual: LotteryRecord) -> String {
        var text = "开奖: " + actual.redBalls.map { String($0) }.joined(separator: " ")
        if !actual.blueBalls.isEmpty {
            text += " + " + actual.blueBalls.map { String($0) }.joined(separator: " ")
        }
        return text
    }
}
