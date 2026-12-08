import SwiftUI
import LotteryCore
import LotteryState

/// 开奖结算与历史对照（对应 Android `MemoryPerformanceCard`）。
struct MemoryPerformanceCard: View {
    @ObservedObject var adapter: LotteryViewModelAdapter
    @State private var track = "AI_ACCEPTED"

    private static let tracks: [(id: String, title: String)] = [
        ("COLLECTED", "收集"),
        ("AI_ORIGINAL", "原始合法"),
        ("AI_ACCEPTED", "AI保留"),
        ("USER_FINAL", "用户确认"),
        ("LOCAL_CANDIDATE", "本地候选")
    ]

    private var state: LotteryUiState { adapter.state }
    private var report: PerformanceReport { state.performanceReport }

    private var visibleRows: [PerformanceRow] {
        report.rows.filter { $0.track == track }
    }

    private var settlementLine: String {
        if state.isSettlingArchive { return "正在核验档案…" }
        return "已核验\(report.issues)期 · 正式\(report.formalIssues)期 · 观察\(report.observationIssues)期 · 待开奖/未匹配\(report.pendingIssues)期"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("开奖结算与历史对照")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(AppColor.textPrimary)

            Text(settlementLine)
                .font(.system(size: 12))
                .foregroundColor(AppColor.textPrimary)

            Text("按同彩种、注型、号码规模和时间资格分开统计；先取每期组均值，再跨期平均。不同轨道不合并为独立样本。")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)

            FlowLayout(spacing: 4, lineSpacing: 4) {
                ForEach([30, 60, 100], id: \.self) { count in
                    chip(title: "\(count)期", selected: state.aiMemoryOptions.historyPeriods == count) {
                        let updated = state.aiMemoryOptions.setting(historyPeriods: count)
                        adapter.send { await $0.updateAiMemoryOptions(updated) }
                    }
                }
            }

            FlowLayout(spacing: 4, lineSpacing: 4) {
                ForEach(Array(Self.tracks.enumerated()), id: \.offset) { _, item in
                    chip(title: item.title, selected: track == item.id) {
                        track = item.id
                    }
                }
            }

            if visibleRows.isEmpty {
                Text("该轨道暂无已匹配开奖的合法方案。")
                    .font(.system(size: 12))
                    .foregroundColor(AppColor.textPrimary)
            }

            ForEach(Array(visibleRows.prefix(24).enumerated()), id: \.offset) { _, row in
                rowView(row)
            }

            if visibleRows.count > 24 {
                Text("仅预览前24个分组。")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
            }

            Text("随机对照使用固定种子和有限采样；采样不足不强行给出比较结果。复式/参考池只比命中，不计算单注奖级或收益。")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)

            if report.requestedGroups > 0 {
                Text("该窗口请求\(report.requestedGroups)组，保留\(report.retainedGroups)组（合规统计，非中奖率）")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
            }

            if state.settlementResult.skipped > 0 {
                Text("\(state.settlementResult.skipped)项因异常开奖或数据变化未结算，请刷新重试。")
                    .font(.system(size: 11))
                    .foregroundColor(Color(hex: 0xB3261E))
            }
        }
        .onChange(of: state.currentType) { _ in
            track = "AI_ACCEPTED"
        }
    }

    @ViewBuilder private func rowView(_ row: PerformanceRow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(kindTitle(row.kind)) \(row.redCount)+\(row.blueCount) \(row.play ?? "") · \(qualificationTitle(row.eligibility)) · \(row.issues)期/\(row.plans)组")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(AppColor.textPrimary)

            Text("实际平均命中：\(format(row.redMean, row.blueMean))\n同规模随机：\(format(row.randomRed, row.randomBlue))\n同约束随机：\(format(row.constrainedRed, row.constrainedBlue))")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)

            if row.track == "AI_ACCEPTED" {
                Text("同池同组数随机：\(format(row.poolRed, row.poolBlue))")
                    .font(.system(size: 11))
                    .foregroundColor(AppColor.textSecondary)
            }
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

    private func qualificationTitle(_ eligibility: String) -> String {
        switch eligibility {
        case "FORMAL": return "正式"
        case "POST_DRAW": return "开奖后观察"
        case "REVIEW": return "复盘/补录"
        default: return "时间证据不足"
        }
    }

    private func kindTitle(_ kind: String) -> String {
        switch kind {
        case "SINGLE": return "单注"
        case "COMPOUND": return "复式池"
        default: return "参考池"
        }
    }

    private func format(_ red: Double?, _ blue: Double?) -> String {
        guard let red, let blue else { return "采样不足/不适用" }
        return "红 \(NumberFormat.fixed(red, fractionDigits: 2)) / 蓝 \(NumberFormat.fixed(blue, fractionDigits: 2))"
    }
}
