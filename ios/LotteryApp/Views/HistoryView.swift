import SwiftUI
import LotteryCore
import LotteryState

/// 历史开奖列表（对应 Android `HistoryScreen`）。
struct HistoryView: View {
    @ObservedObject var adapter: LotteryViewModelAdapter
    let onNavigateToDetail: (String) -> Void

    @State private var searchKeyword = ""

    private var state: LotteryUiState { adapter.state }

    private var filteredRecords: [LotteryRecord] {
        let keyword = searchKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if keyword.isEmpty { return state.recordsDesc }
        return state.recordsDesc.filter {
            $0.issue.contains(keyword) || $0.drawDate.contains(keyword)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 1. 彩种选择栏
            LotteryTypeSelectorBar(currentType: state.currentType) { type in
                adapter.send { await $0.switchLotteryType(type) }
            }

            Spacer().frame(height: 10)

            // 2. 搜索框与统计数量
            HStack(alignment: .center, spacing: 10) {
                searchField

                Text("共 \(filteredRecords.count) 期")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(AppColor.textSecondary)
            }

            Spacer().frame(height: 10)

            // 3. 历史记录卡片流
            content
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(AppColor.background)
    }

    private var searchField: some View {
        HStack(alignment: .center, spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(AppColor.textSecondary)
                .frame(width: 18, height: 18)
            TextField("搜索期号或日期 (如 2024...)", text: $searchKeyword)
                .font(.system(size: 13))
                .foregroundColor(AppColor.textPrimary)
                .autocorrectionDisabled()
                .submitLabel(.search)
        }
        .padding(.horizontal, 10)
        .frame(height: 46)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
    }

    @ViewBuilder private var content: some View {
        if state.isLoading {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(AppColor.redPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if filteredRecords.isEmpty {
            VStack(alignment: .center, spacing: 12) {
                Text(state.recordsDesc.isEmpty
                     ? "本地暂无 \(state.currentType.title) 开奖数据"
                     : "未找到匹配的历史记录")
                    .font(.system(size: 14))
                    .foregroundColor(AppColor.textSecondary)
                    .multilineTextAlignment(.center)

                if state.recordsDesc.isEmpty {
                    HStack(alignment: .center, spacing: 10) {
                        Button {
                            adapter.send { await $0.syncLatestData() }
                        } label: {
                            Text("⚡ 快速同步最新")
                                .font(.system(size: 12))
                                .foregroundColor(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(AppColor.redPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }

                        Button {
                            adapter.send { await $0.syncAllHistoryData() }
                        } label: {
                            Text("🌐 全量拉取历史大底")
                                .font(.system(size: 12))
                                .foregroundColor(AppColor.redPrimary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .strokeBorder(AppColor.redPrimary, lineWidth: 1)
                                )
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(filteredRecords, id: \.issue) { record in
                        HistoryItemCardView(type: state.currentType, record: record) {
                            adapter.send { await $0.selectIssue(record.issue) }
                            onNavigateToDetail(record.issue)
                        }
                    }
                }
            }
        }
    }
}

/// 单期历史记录卡片（对应 Android `HistoryItemCard`）。
private struct HistoryItemCardView: View {
    let type: LotteryType
    let record: LotteryRecord
    let onClick: () -> Void

    private var sumValue: Int {
        record.redBalls.reduce(0, +)
    }

    private var oddCount: Int {
        record.redBalls.filter { $0 % 2 != 0 }.count
    }

    var body: some View {
        AppCard(padding: 12, cornerRadius: 14) {
            VStack(alignment: .leading, spacing: 0) {
                // 顶栏：期号、日期、查看分析指示
                HStack(alignment: .center, spacing: 0) {
                    HStack(alignment: .center, spacing: 8) {
                        Text("第 \(record.issue) 期")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(AppColor.redDark)
                        Text(record.drawDate)
                            .font(.system(size: 11))
                            .foregroundColor(AppColor.textSecondary)
                    }

                    Spacer(minLength: 0)

                    HStack(alignment: .center, spacing: 2) {
                        Text("深度分析")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(AppColor.bluePrimary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(AppColor.bluePrimary)
                            .frame(width: 16, height: 16)
                    }
                }

                Spacer().frame(height: 10)

                // 号码球展示
                ballsContent

                Spacer().frame(height: 8)

                // 底部轻量指标
                HStack(alignment: .center, spacing: 8) {
                    metricChip("和值: \(sumValue)")
                    metricChip("奇偶: \(oddCount):\(record.redBalls.count - oddCount)")
                    if !record.region.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        metricChip("出奖: \(record.region)")
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onClick() }
    }

    @ViewBuilder private var ballsContent: some View {
        switch type {
        case .SSQ:
            HStack(alignment: .center, spacing: 8) {
                ForEach(Array(record.redBalls.enumerated()), id: \.offset) { _, ball in
                    LotteryBallView(number: ball, style: .red, size: 32, fontSize: 13)
                }
                if let blue = record.blueBalls.first {
                    LotteryBallView(number: blue, style: .blue, size: 32, fontSize: 13)
                }
            }
        case .DLT:
            HStack(alignment: .center, spacing: 8) {
                ForEach(Array(record.redBalls.enumerated()), id: \.offset) { _, ball in
                    LotteryBallView(number: ball, style: .red, size: 32, fontSize: 13)
                }
                ForEach(Array(record.blueBalls.enumerated()), id: \.offset) { _, blue in
                    LotteryBallView(number: blue, style: .blue, size: 32, fontSize: 13)
                }
            }
        case .KL8:
            FlowLayout(spacing: 5, lineSpacing: 5) {
                ForEach(Array(record.redBalls.enumerated()), id: \.offset) { _, ball in
                    LotteryBallView(number: ball, style: .orange, size: 26, fontSize: 11)
                }
            }
        case .FC3D, .PL3, .PL5:
            HStack(alignment: .center, spacing: 10) {
                ForEach(Array(record.redBalls.enumerated()), id: \.offset) { _, ball in
                    LotteryBallView(number: ball, style: .red, size: 34, fontSize: 14)
                }
            }
        }
    }

    private func metricChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(AppColor.textSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color(hex: 0xF1F5F9))
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}
