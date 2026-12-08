import SwiftUI
import LotteryCore

/// 复盘对照中的号码球（对应 Android `ReviewBall`）。
struct ReviewBallView: View {
    let number: Int
    let isBlue: Bool
    let isHit: Bool
    var muted: Bool = false

    private var backgroundColor: Color {
        if muted { return Color(hex: 0xF1F5F9) }
        return isBlue ? AppColor.bluePrimary : AppColor.redPrimary
    }

    private var textColor: Color {
        muted ? Color(hex: 0x94A3B8) : Color.white
    }

    private var borderColor: Color {
        if !muted, isHit { return Color(hex: 0xF59E0B) }
        if muted { return Color(hex: 0xE2E8F0) }
        return backgroundColor
    }

    var body: some View {
        Text(NumberFormat.two(number))
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(textColor)
            .frame(width: 26, height: 26)
            .background(backgroundColor)
            .clipShape(Circle())
            .overlay(
                Circle().strokeBorder(borderColor, lineWidth: (!muted && isHit) ? 1.5 : 1)
            )
    }
}

/// 复盘对照中的单条号码方案卡片（对应 Android `ReviewItemCard`）。
struct ReviewItemCardView: View {
    let item: IssueReviewItem
    let hasDraw: Bool

    private var badge: (text: String, background: Color, foreground: Color) {
        if item.isRejected {
            return ("未采纳", Color(hex: 0xFEE2E2), Color(hex: 0xB91C1C))
        }
        switch item.kind {
        case .SINGLE:
            return ("单注", Color(hex: 0xEDE9FE), AppColor.purplePrimary)
        case .COMPOUND:
            return ("复式·仅统计", Color(hex: 0xE0F2FE), Color(hex: 0x0369A1))
        case .REFERENCE:
            return ("参考池·对照", Color(hex: 0xECFDF5), Color(hex: 0x047857))
        default:
            return ("旧记录·仅命中", Color(hex: 0xF1F5F9), AppColor.textSecondary)
        }
    }

    private var footerText: String? {
        if item.isRejected {
            return "未采纳原因：\(item.rejectionReason ?? "规则校验未通过")"
        }
        if let prize = item.prizeSummary, !prize.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return prize
        }
        return nil
    }

    private var hitText: String? {
        guard hasDraw, !item.isRejected, let redHits = item.redHits else { return nil }
        let showBlue = !item.blues.isEmpty || ((item.blueHits ?? 0) > 0)
        return showBlue ? "中 \(redHits)红+\(item.blueHits ?? 0)蓝" : "中 \(redHits) 码"
    }

    var body: some View {
        AppCard(
            padding: 10,
            background: item.isWon ? Color(hex: 0xFFFBEB) : Color.white,
            cornerRadius: 10
        ) {
            VStack(alignment: .leading, spacing: 6) {
                headerRow

                if !item.reds.isEmpty || !item.blues.isEmpty {
                    FlowLayout(spacing: 5, lineSpacing: 5) {
                        ForEach(Array(item.reds.enumerated()), id: \.offset) { _, num in
                            ReviewBallView(
                                number: num,
                                isBlue: false,
                                isHit: !hasDraw || item.hitReds.contains(num),
                                muted: hasDraw && !item.hitReds.contains(num)
                            )
                        }
                        ForEach(Array(item.blues.enumerated()), id: \.offset) { _, num in
                            ReviewBallView(
                                number: num,
                                isBlue: true,
                                isHit: !hasDraw || item.hitBlues.contains(num),
                                muted: hasDraw && !item.hitBlues.contains(num)
                            )
                        }
                    }
                }

                if let footerText {
                    Text(footerText)
                        .font(.system(size: 11, weight: item.isWon ? .bold : .regular))
                        .foregroundColor(item.isWon ? Color(hex: 0xB45309) : AppColor.textSecondary)
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(item.isWon ? Color(hex: 0xFCD34D) : AppColor.border, lineWidth: 1)
        )
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(badge.text)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(badge.foreground)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(badge.background)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            Text(item.label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppColor.textPrimary)

            Spacer(minLength: 0)

            if let hitText {
                Text(hitText)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(item.isWon ? Color(hex: 0xB45309) : AppColor.textPrimary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(item.isWon ? Color(hex: 0xFEF3C7) : Color(hex: 0xF1F5F9))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
    }
}

/// 改号前后差异与命中影响卡片（对应 Android `EditComparisonCard`）。
struct EditComparisonCardView: View {
    let comparison: IssueEditComparison
    let hasDraw: Bool

    private var beforeText: String {
        var text = "改号前：" + comparison.originalItem.reds.map { NumberFormat.two($0) }.joined(separator: " ")
        if !comparison.originalItem.blues.isEmpty {
            text += " + " + comparison.originalItem.blues.map { NumberFormat.two($0) }.joined(separator: " ")
        }
        return text
    }

    private var afterText: String {
        var text = "改号后：" + comparison.finalItem.reds.map { NumberFormat.two($0) }.joined(separator: " ")
        if !comparison.finalItem.blues.isEmpty {
            text += " + " + comparison.finalItem.blues.map { NumberFormat.two($0) }.joined(separator: " ")
        }
        return text
    }

    private var diffText: String? {
        var parts: [String] = []
        if !comparison.addedReds.isEmpty {
            parts.append("新增红球[" + comparison.addedReds.map { NumberFormat.two($0) }.joined(separator: ",") + "]")
        }
        if !comparison.removedReds.isEmpty {
            parts.append("删去红球[" + comparison.removedReds.map { NumberFormat.two($0) }.joined(separator: ",") + "]")
        }
        if !comparison.addedBlues.isEmpty {
            parts.append("新增蓝球[" + comparison.addedBlues.map { NumberFormat.two($0) }.joined(separator: ",") + "]")
        }
        if !comparison.removedBlues.isEmpty {
            parts.append("删去蓝球[" + comparison.removedBlues.map { NumberFormat.two($0) }.joined(separator: ",") + "]")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var deltaSummary: String? {
        guard hasDraw, let redDelta = comparison.redHitDelta else { return nil }
        let blueDelta = comparison.blueHitDelta ?? 0
        let hasBlue = !comparison.finalItem.blues.isEmpty || !comparison.originalItem.blues.isEmpty
        var summary = "改号影响：红球"
        summary += redDelta > 0 ? "+\(redDelta)" : "\(redDelta)"
        if hasBlue {
            summary += " / 蓝球"
            summary += blueDelta > 0 ? "+\(blueDelta)" : "\(blueDelta)"
        }
        return summary
    }

    private var deltaColor: Color {
        let total = (comparison.redHitDelta ?? 0) + (comparison.blueHitDelta ?? 0)
        if total > 0 { return AppColor.greenPrimary }
        if total < 0 { return AppColor.redPrimary }
        return AppColor.textSecondary
    }

    var body: some View {
        AppCard(padding: 10, background: Color(hex: 0xFFF7ED), cornerRadius: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 6) {
                    Text(comparison.finalItem.label)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(AppColor.textPrimary)

                    Spacer(minLength: 0)

                    if let deltaSummary {
                        Text(deltaSummary)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(deltaColor)
                    }
                }

                Text(beforeText)
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
                Text(afterText)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AppColor.textPrimary)

                if let diffText {
                    Text(diffText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(AppColor.orangePrimary)
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(hex: 0xFED7AA), lineWidth: 1)
        )
    }
}

/// 分析看板内嵌的「当期逐期开奖复盘」卡片（对应 Android `DashboardIssueReviewCard`）。
struct DashboardIssueReviewCardView: View {
    let issue: String
    let reviewDetail: IssueReviewDetail?
    let onOpenFullReview: (String?) -> Void

    private var detail: IssueReviewDetail? {
        guard let reviewDetail, reviewDetail.issue == issue else { return nil }
        return reviewDetail
    }

    private var acceptedAi: [IssueReviewItem] {
        detail?.aiOriginalItems.filter { !$0.isRejected } ?? []
    }

    private var userFinals: [IssueReviewItem] {
        detail?.userFinalItems ?? []
    }

    private var collected: [IssueReviewItem] {
        detail?.collectedItems ?? []
    }

    private var localCandidates: [IssueReviewItem] {
        detail?.localCandidates ?? []
    }

    private var editComparisons: [IssueEditComparison] {
        detail?.editComparisons ?? []
    }

    private var hasAnyData: Bool {
        !userFinals.isEmpty || !acceptedAi.isEmpty || !collected.isEmpty || !localCandidates.isEmpty
    }

    var body: some View {
        AppCard(padding: 14, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 6) {
                    Text("🔍 第 \(issue) 期 · 开奖复盘对照")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(AppColor.textPrimary)

                    Spacer(minLength: 0)

                    Text(hasAnyData ? "查看完整复盘 >" : "复盘中心 >")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(AppColor.purplePrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AppColor.purpleLight)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .contentShape(Rectangle())
                        .onTapGesture { onOpenFullReview(hasAnyData ? issue : nil) }
                }

                if !hasAnyData {
                    Text("本期暂无收集号码、AI 推演或保存预测记录，点击右侧可进入复盘中心查看其它已归档期号。")
                        .font(.system(size: 12))
                        .foregroundColor(AppColor.textSecondary)
                } else {
                    Text("用户保存 \(userFinals.count) · AI精选 \(acceptedAi.count) · 收集参考 \(collected.count) · 本地候选 \(localCandidates.count)")
                        .font(.system(size: 12))
                        .foregroundColor(AppColor.textSecondary)

                    // 优先展示改号前后对比摘要（若有）
                    if let comparison = editComparisons.first {
                        EditComparisonCardView(
                            comparison: comparison,
                            hasDraw: detail?.drawRecord != nil
                        )
                    }

                    // 预览最多 2 条核心记录（优先用户最终保存，其次 AI 精选）
                    ForEach(Array((userFinals + acceptedAi).prefix(2)), id: \.id) { item in
                        ReviewItemCardView(item: item, hasDraw: detail?.drawRecord != nil)
                    }
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
    }
}

/// 复盘分区标题（对应 Android `ReviewSectionHeader`）。
struct ReviewSectionHeaderView: View {
    let title: String
    let subtitle: String
    let accentColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(accentColor)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 可折叠的复盘分区标题（对应 Android `CollapsibleSectionHeader`）。
struct CollapsibleSectionHeaderView: View {
    let title: String
    let expanded: Bool
    let onToggle: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppColor.textPrimary)
            Spacer(minLength: 0)
            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(AppColor.textSecondary)
                .frame(width: 18, height: 18)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(hex: 0xE2E8F0).opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { onToggle() }
    }
}

/// 空分区提示（对应 Android `EmptySectionHint`）。
struct EmptySectionHintView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundColor(AppColor.textSecondary)
            .padding(.vertical, 4)
    }
}
