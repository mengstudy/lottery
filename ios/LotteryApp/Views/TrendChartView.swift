import SwiftUI
import LotteryCore
import LotteryState

private let trendIssueColWidth: CGFloat = 74
private let trendCellSize: CGFloat = 32
private let trendCellHeight: CGFloat = 30
private let trendHeaderHeight: CGFloat = 34
private let trendSummaryRowHeight: CGFloat = 24
private let trendRowsSpace = "trendRowsSpace"

// 红球各分位折线调色板 (红1..红6及备用)
private let trendRedLinePalette: [Color] = [
    Color(hex: 0xDC2626), // 红1：深红/龙头
    Color(hex: 0xEA580C), // 红2：鲜橙
    Color(hex: 0x16A34A), // 红3：翡翠绿
    Color(hex: 0x0D9488), // 红4：青绿
    Color(hex: 0x9333EA), // 红5：亮紫
    Color(hex: 0xE11D48), // 红6：洋红/凤尾
    Color(hex: 0xD97706), // 备用7
    Color(hex: 0x4F46E5), // 备用8
    Color(hex: 0x059669), // 备用9
    Color(hex: 0x0284C7)  // 备用10
]

// 蓝球各分位折线调色板 (蓝1..蓝2)
private let trendBlueLinePalette: [Color] = [
    Color(hex: 0x2563EB), // 蓝1：湛蓝
    Color(hex: 0x0284C7)  // 蓝2：蔚蓝
]

/// 交互式全景网格走势图界面（对应 Android `TrendChartScreen`）。
struct TrendChartView: View {
    @ObservedObject var adapter: LotteryViewModelAdapter

    @State private var showConnectLines = false // 连线走势开关

    private var state: LotteryUiState { adapter.state }

    private var minRed: Int { state.currentType.minRedNumber }
    private var maxRed: Int { state.currentType.maxRedNumber }
    private var redColCount: Int { maxRed - minRed + 1 }
    private var maxBlue: Int { state.currentType.maxBlueNumber }

    private var redNumbers: [Int] {
        minRed <= maxRed ? Array(minRed...maxRed) : []
    }

    private var blueNumbers: [Int] {
        maxBlue > 0 ? Array(1...maxBlue) : []
    }

    private var trendRedCount: Int {
        switch state.currentType {
        case .SSQ: return 6
        case .DLT: return 5
        case .KL8: return 10
        case .FC3D, .PL3: return 3
        case .PL5: return 5
        }
    }

    private var redLegendIndices: [Int] {
        Array(0..<min(trendRedCount, trendRedLinePalette.count))
    }

    private var blueLegendIndices: [Int] {
        Array(0..<min(state.currentType.blueCount, trendBlueLinePalette.count))
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            // 1. 顶栏彩种选择
            LotteryTypeSelectorBar(currentType: state.currentType) { type in
                adapter.send { await $0.switchLotteryType(type) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            // 2. 控制条 (期数选择 + 排序切换 + 走势连线)
            controlBar

            // 分位折线图例指示条 (折线开启时呈现)
            if showConnectLines {
                legendBar
            }

            Spacer().frame(height: 4)

            // 3. 核心走势图网格主体 (左侧固定期号 + 右侧横向滚动号码)
            if state.isTrendLoading || state.trendMatrixData == nil {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(AppColor.redPrimary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let trendData = state.trendMatrixData {
                TrendGridView(
                    data: trendData,
                    minRed: minRed,
                    redColCount: redColCount,
                    redNumbers: redNumbers,
                    blueNumbers: blueNumbers,
                    showConnectLines: showConnectLines
                )
                .background(Color.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0xF8FAFC))
        .onAppear { adapter.send { await $0.loadTrendMatrixData() } }
        .onChange(of: state.currentType) { _ in
            adapter.send { await $0.loadTrendMatrixData() }
        }
    }

    // MARK: - 控制条

    private var controlBar: some View {
        HStack(alignment: .center) {
            // 期数切换胶囊
            HStack(spacing: 4) {
                ForEach(Array([30, 50, 100].enumerated()), id: \.offset) { item in
                    limitChip(item.element)
                }
            }

            Spacer(minLength: 0)

            // 功能开关区
            HStack(alignment: .center, spacing: 8) {
                connectLinesToggle
                orderToggle
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }

    private func limitChip(_ limit: Int) -> some View {
        let isSelected = limit == state.trendMatrixLimit
        return Text("\(limit)期")
            .font(.system(size: 11, weight: isSelected ? .bold : .regular))
            .foregroundColor(isSelected ? Color.white : AppColor.textPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isSelected ? AppColor.redPrimary : Color(hex: 0xE2E8F0))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { adapter.send { await $0.setTrendLimit(limit) } }
    }

    private var connectLinesToggle: some View {
        HStack(alignment: .center, spacing: 3) {
            Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 14))
                .foregroundColor(showConnectLines ? Color(hex: 0x4F46E5) : AppColor.textSecondary)
            Text("折线")
                .font(.system(size: 11, weight: showConnectLines ? .bold : .regular))
                .foregroundColor(showConnectLines ? Color(hex: 0x4F46E5) : AppColor.textSecondary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(showConnectLines ? Color(hex: 0xE0E7FF) : Color(hex: 0xF1F5F9))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(showConnectLines ? Color(hex: 0x6366F1) : AppColor.border, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { showConnectLines.toggle() }
    }

    private var orderToggle: some View {
        HStack(alignment: .center, spacing: 2) {
            Image(systemName: state.trendDescOrder ? "arrow.down" : "arrow.up")
                .font(.system(size: 14))
                .foregroundColor(AppColor.textPrimary)
            Text(state.trendDescOrder ? "最新在上" : "最新在下")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textPrimary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Color(hex: 0xF1F5F9))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { adapter.send { await $0.toggleTrendOrder() } }
    }

    // MARK: - 分位折线图例

    private var legendBar: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("分位折线:")
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(Color(hex: 0x4F46E5))
            ForEach(Array(redLegendIndices.enumerated()), id: \.offset) { item in
                legendDot(color: trendRedLinePalette[item.element], label: "红\(item.element + 1)")
            }
            if maxBlue > 0 {
                ForEach(Array(blueLegendIndices.enumerated()), id: \.offset) { item in
                    legendDot(color: trendBlueLinePalette[item.element], label: "蓝\(item.element + 1)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(Color(hex: 0xEEF2FF))
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(alignment: .center, spacing: 2) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(color)
        }
    }
}

/// 底部统计指标（对应 Android `NumberTrendSummary` 的四项）。
private enum TrendSummaryMetric: Int, CaseIterable {
    case hitCount
    case avgMissing
    case maxMissing
    case currentMissing

    var label: String {
        switch self {
        case .hitCount: return "出现次数"
        case .avgMissing: return "平均遗漏"
        case .maxMissing: return "最大遗漏"
        case .currentMissing: return "当前遗漏"
        }
    }

    func value(_ summary: NumberTrendSummary) -> String {
        switch self {
        case .hitCount: return "\(summary.hitCount)"
        case .avgMissing: return String(summary.avgMissing)
        case .maxMissing: return "\(summary.maxMissing)"
        case .currentMissing: return "\(summary.currentMissing)"
        }
    }
}

/// 走势图网格主体：表头与底部统计栏固定，左侧期号列固定，中间号码区横向滚动。
private struct TrendGridView: View {
    let data: TrendMatrixData
    let minRed: Int
    let redColCount: Int
    let redNumbers: [Int]
    let blueNumbers: [Int]
    let showConnectLines: Bool

    @State private var verticalOffset: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            gridBody(width: geo.size.width, height: geo.size.height)
        }
    }

    private func gridBody(width: CGFloat, height: CGFloat) -> some View {
        let rowsHeight = max(
            height - trendHeaderHeight - 1 - trendSummaryRowHeight * CGFloat(TrendSummaryMetric.allCases.count),
            0
        )
        return ZStack(alignment: .topLeading) {
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(spacing: 0) {
                    headerRow

                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(data.rows.enumerated()), id: \.offset) { item in
                                gridRow(index: item.offset, row: item.element)
                            }
                        }
                        .background(
                            GeometryReader { proxy in
                                Color.clear
                                    .onChange(of: proxy.frame(in: .named(trendRowsSpace)).minY) { newValue in
                                        verticalOffset = max(-newValue, 0)
                                    }
                            }
                        )
                    }
                    .frame(height: rowsHeight)
                    .coordinateSpace(name: trendRowsSpace)

                    Rectangle()
                        .fill(AppColor.border)
                        .frame(height: 1)

                    summarySection
                }
                .padding(.leading, trendIssueColWidth)
            }

            fixedIssueColumn(rowsHeight: rowsHeight)
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }

    // MARK: - 表头

    private var headerRow: some View {
        HStack(spacing: 0) {
            ForEach(Array(redNumbers.enumerated()), id: \.offset) { item in
                headerCell(
                    text: NumberFormat.two(item.element),
                    textColor: AppColor.redPrimary,
                    background: Color(hex: 0xFEF2F2)
                )
            }
            ForEach(Array(blueNumbers.enumerated()), id: \.offset) { item in
                headerCell(
                    text: NumberFormat.two(item.element),
                    textColor: AppColor.bluePrimary,
                    background: Color(hex: 0xF0F9FF)
                )
            }
        }
        .frame(height: trendHeaderHeight)
        .background(Color(hex: 0xF1F5F9))
    }

    private func headerCell(text: String, textColor: Color, background: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(textColor)
            .frame(width: trendCellSize, height: trendHeaderHeight)
            .background(background)
            .overlay(Rectangle().stroke(AppColor.border, lineWidth: 0.5))
    }

    // MARK: - 表体行

    private func gridRow(index: Int, row: TrendRow) -> some View {
        let rowBg = index % 2 == 0 ? Color.white : Color(hex: 0xFAFAFA)
        let totalWidth = trendCellSize * CGFloat(row.redCells.count + row.blueCells.count)
        let previousRow = index > 0 ? data.rows[index - 1] : nil
        return ZStack(alignment: .leading) {
            if showConnectLines, let prev = previousRow {
                connectLinesCanvas(row: row, prev: prev)
                    .frame(width: totalWidth, height: trendCellHeight)
            }
            HStack(spacing: 0) {
                ForEach(Array(row.redCells.enumerated()), id: \.offset) { item in
                    TrendCellItemView(cell: item.element, isBlue: false)
                }
                ForEach(Array(row.blueCells.enumerated()), id: \.offset) { item in
                    TrendCellItemView(cell: item.element, isBlue: true)
                }
            }
            .frame(height: trendCellHeight)
        }
        .frame(width: totalWidth, height: trendCellHeight, alignment: .leading)
        .background(rowBg)
    }

    private func connectLinesCanvas(row: TrendRow, prev: TrendRow) -> some View {
        Canvas { context, _ in
            let startY = trendCellHeight / 2
            let endY = -trendCellHeight / 2

            // 绘制红球分位折线 (第 1 位..第 K 位)
            let minRedCount = min(row.hitRedNumbers.count, prev.hitRedNumbers.count)
            for k in 0..<minRedCount {
                let currBall = row.hitRedNumbers[k]
                let prevBall = prev.hitRedNumbers[k]
                let startX = CGFloat(currBall - minRed) * trendCellSize + trendCellSize / 2
                let endX = CGFloat(prevBall - minRed) * trendCellSize + trendCellSize / 2
                var path = Path()
                path.move(to: CGPoint(x: startX, y: startY))
                path.addLine(to: CGPoint(x: endX, y: endY))
                context.stroke(
                    path,
                    with: .color(trendRedLinePalette[k % trendRedLinePalette.count]),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round)
                )
            }

            // 绘制蓝球分位折线 (第 1 位..第 B 位)
            let minBlueCount = min(row.hitBlueNumbers.count, prev.hitBlueNumbers.count)
            let redOffset = CGFloat(redColCount) * trendCellSize
            for b in 0..<minBlueCount {
                let currBall = row.hitBlueNumbers[b]
                let prevBall = prev.hitBlueNumbers[b]
                let startX = redOffset + CGFloat(currBall - 1) * trendCellSize + trendCellSize / 2
                let endX = redOffset + CGFloat(prevBall - 1) * trendCellSize + trendCellSize / 2
                var path = Path()
                path.move(to: CGPoint(x: startX, y: startY))
                path.addLine(to: CGPoint(x: endX, y: endY))
                context.stroke(
                    path,
                    with: .color(trendBlueLinePalette[b % trendBlueLinePalette.count]),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round)
                )
            }
        }
    }

    // MARK: - 底部固定指标统计栏

    private var summarySection: some View {
        VStack(spacing: 0) {
            ForEach(Array(TrendSummaryMetric.allCases.enumerated()), id: \.offset) { item in
                summaryRow(index: item.offset, metric: item.element)
            }
        }
    }

    private func summaryRow(index: Int, metric: TrendSummaryMetric) -> some View {
        let sBg = index % 2 == 0 ? Color(hex: 0xF1F5F9) : Color(hex: 0xF8FAFC)
        return HStack(spacing: 0) {
            ForEach(Array(data.redSummaries.enumerated()), id: \.offset) { item in
                summaryCell(item.element, metric: metric, isBlue: false)
            }
            if !blueNumbers.isEmpty {
                ForEach(Array(data.blueSummaries.enumerated()), id: \.offset) { item in
                    summaryCell(item.element, metric: metric, isBlue: true)
                }
            }
        }
        .frame(height: trendSummaryRowHeight)
        .background(sBg)
    }

    private func summaryCell(_ summary: NumberTrendSummary, metric: TrendSummaryMetric, isBlue: Bool) -> some View {
        let highlighted = metric == .hitCount && summary.hitCount > (isBlue ? 3 : 5)
        return Text(metric.value(summary))
            .font(.system(size: 9, weight: highlighted ? .bold : .regular))
            .foregroundColor(
                highlighted
                    ? (isBlue ? AppColor.bluePrimary : AppColor.redPrimary)
                    : AppColor.textSecondary
            )
            .frame(width: trendCellSize, height: trendSummaryRowHeight)
            .overlay(Rectangle().stroke(AppColor.border, lineWidth: 0.5))
    }

    // MARK: - 左侧固定期号列

    private func fixedIssueColumn(rowsHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text("期号")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(AppColor.textPrimary)
                .frame(width: trendIssueColWidth, height: trendHeaderHeight)
                .background(Color(hex: 0xF1F5F9))
                .overlay(Rectangle().stroke(AppColor.border, lineWidth: 0.5))

            VStack(spacing: 0) {
                ForEach(Array(data.rows.enumerated()), id: \.offset) { item in
                    issueCell(item.element, index: item.offset)
                }
            }
            .offset(y: -verticalOffset)
            .frame(width: trendIssueColWidth, height: rowsHeight, alignment: .top)
            .clipped()

            Rectangle()
                .fill(AppColor.border)
                .frame(width: trendIssueColWidth, height: 1)

            ForEach(Array(TrendSummaryMetric.allCases.enumerated()), id: \.offset) { item in
                summaryLabelCell(item.element, index: item.offset)
            }
        }
        .frame(width: trendIssueColWidth, alignment: .topLeading)
    }

    private func issueCell(_ row: TrendRow, index: Int) -> some View {
        let rowBg = index % 2 == 0 ? Color.white : Color(hex: 0xFAFAFA)
        return Text(String(row.issue.suffix(4)) + "期")
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundColor(AppColor.textSecondary)
            .frame(width: trendIssueColWidth, height: trendCellHeight)
            .background(rowBg)
            .overlay(Rectangle().stroke(AppColor.border, lineWidth: 0.5))
    }

    private func summaryLabelCell(_ metric: TrendSummaryMetric, index: Int) -> some View {
        let sBg = index % 2 == 0 ? Color(hex: 0xF1F5F9) : Color(hex: 0xF8FAFC)
        return Text(metric.label)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(AppColor.textPrimary)
            .frame(width: trendIssueColWidth, height: trendSummaryRowHeight)
            .background(sBg)
            .overlay(Rectangle().stroke(AppColor.border, lineWidth: 0.5))
    }
}

/// 走势图单网格单元（对应 Android `TrendCellItem`）。
private struct TrendCellItemView: View {
    let cell: TrendCell
    let isBlue: Bool

    var body: some View {
        ZStack {
            if cell.isHit {
                // 开出号码：实心拟物圆球
                Text(NumberFormat.two(cell.number))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 24, height: 24)
                    .background(isBlue ? AppColor.bluePrimary : AppColor.redPrimary)
                    .clipShape(Circle())
            } else {
                // 未开出：显示遗漏数
                Text("\(cell.missing)")
                    .font(.system(size: 10, weight: cell.missing >= 10 ? .bold : .regular))
                    .foregroundColor(cell.missing >= 10 ? Color(hex: 0x64748B) : Color(hex: 0xCBD5E1))
            }
        }
        .frame(width: trendCellSize, height: trendCellHeight)
        .overlay(Rectangle().stroke(AppColor.border, lineWidth: 0.5))
    }
}
