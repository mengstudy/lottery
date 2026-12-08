import SwiftUI
import LotteryCore
import LotteryState

/// 主容器（对应 Android `MainContainerScreen`）：顶栏彩种菜单 + 同步菜单 + 四 Tab + 全局弹窗。
struct MainContainerView: View {
    @ObservedObject var adapter: LotteryViewModelAdapter
    @State private var selectedTab = 0

    private struct TabItem {
        let title: String
        let icon: String
        let color: Color
    }

    private let tabs = [
        TabItem(title: "分析看板", icon: "square.grid.2x2", color: AppColor.redPrimary),
        TabItem(title: "历史列表", icon: "clock.arrow.circlepath", color: Color(hex: 0x1E88E5)),
        TabItem(title: "心水比对", icon: "sparkles", color: Color(hex: 0x7C3AED)),
        TabItem(title: "工具箱", icon: "chart.xyaxis.line", color: AppColor.orangePrimary)
    ]

    private var state: LotteryUiState { adapter.state }

    private var titleSuffix: String {
        switch selectedTab {
        case 0: return "深度走势"
        case 1: return "历史开奖"
        case 2: return "预测比对"
        default: return "走势工具"
        }
    }

    private var themeColors: [Color] {
        switch state.currentType {
        case .SSQ: return [AppColor.redDark, AppColor.redPrimary]
        case .DLT: return [Color(hex: 0x1565C0), AppColor.bluePrimary]
        case .KL8: return [Color(hex: 0xD84315), AppColor.orangePrimary]
        case .FC3D: return [Color(hex: 0x2E7D32), Color(hex: 0x43A047)]
        case .PL3: return [Color(hex: 0x00695C), Color(hex: 0x00897B)]
        case .PL5: return [Color(hex: 0x6A1B9A), Color(hex: 0x8E24AA)]
        }
    }

    private var menuDotColor: (LotteryType) -> Color {
        { type in
            switch type {
            case .SSQ: return AppColor.redPrimary
            case .DLT: return AppColor.bluePrimary
            case .KL8: return AppColor.orangePrimary
            case .FC3D: return Color(hex: 0x43A047)
            case .PL3: return Color(hex: 0x00897B)
            case .PL5: return Color(hex: 0x8E24AA)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            TabView(selection: $selectedTab) {
                DashboardView(adapter: adapter)
                    .tabItem { Label(tabs[0].title, systemImage: tabs[0].icon) }
                    .tag(0)
                HistoryView(adapter: adapter, onNavigateToDetail: { selectedTab = 0 })
                    .tabItem { Label(tabs[1].title, systemImage: tabs[1].icon) }
                    .tag(1)
                PredictCompareView(adapter: adapter)
                    .tabItem { Label(tabs[2].title, systemImage: tabs[2].icon) }
                    .tag(2)
                ToolsView(adapter: adapter)
                    .tabItem { Label(tabs[3].title, systemImage: tabs[3].icon) }
                    .tag(3)
            }
            .tint(tabs[selectedTab].color)
            .toolbarBackground(.visible, for: .tabBar)
            .toolbarBackground(Color.white, for: .tabBar)
        }
        .background(AppColor.background.ignoresSafeArea())
        .sheet(isPresented: pendingPresented) {
            PendingPredictionDialog(adapter: adapter)
        }
        .sheet(isPresented: aiSettingsPresented) {
            AiSettingsDialog(adapter: adapter)
        }
        .sheet(isPresented: logPresented) {
            LogViewerDialog(adapter: adapter)
        }
        .sheet(isPresented: aboutPresented) {
            AboutDialog(adapter: adapter)
        }
        .fullScreenCover(isPresented: reviewPresented) {
            IssueReviewDialog(adapter: adapter)
        }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack(spacing: 4) {
            Menu {
                ForEach(LotteryType.allCases, id: \.rawValue) { type in
                    Button {
                        adapter.send { await $0.switchLotteryType(type) }
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(menuDotColor(type))
                                .frame(width: 8, height: 8)
                            Text("\(type.title) (\(type.subtitle))")
                                .fontWeight(type == state.currentType ? .bold : .regular)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text("\(state.currentType.title) · \(titleSuffix)")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 20, height: 20)
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
            }
            .accessibilityLabel("切换彩种")

            Spacer(minLength: 0)

            Button {
                adapter.send { await $0.setAboutDialogVisible(true) }
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 18))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("关于与更新")

            Button {
                adapter.send { await $0.setLogDialogVisible(true) }
            } label: {
                Image(systemName: "terminal")
                    .font(.system(size: 18))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("运行日志")

            Button {
                adapter.send { await $0.setAiSettingsDialogVisible(true) }
            } label: {
                Image(systemName: "cpu")
                    .font(.system(size: 18))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("AI平台配置")

            Menu {
                Button {
                    adapter.send { await $0.syncLatestData() }
                } label: {
                    Label("⚡ 同步最新开奖 (最近 30 期)", systemImage: "cloud")
                }
                Button {
                    adapter.send { await $0.syncAllTypesLatestData() }
                } label: {
                    Label("🔄 一键更新所有彩种最新数据", systemImage: "checkmark.circle")
                }
                Button {
                    adapter.send { await $0.syncAllHistoryData() }
                } label: {
                    Label("🌐 更新全部历史数据 (全量大底)", systemImage: "cloud.arrow.down")
                }
            } label: {
                if state.isSyncing || state.isSyncingAll {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                        .frame(width: 18, height: 18)
                        .frame(width: 36, height: 36)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 18))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                }
            }
            .disabled(state.isSyncing || state.isSyncingAll)
            .accessibilityLabel("同步数据")
        }
        .padding(.horizontal, 8)
        .frame(height: 52)
        .background(
            LinearGradient(colors: themeColors, startPoint: .leading, endPoint: .trailing)
                .ignoresSafeArea(edges: .top)
        )
    }

    // MARK: - 弹窗绑定

    private var pendingPresented: Binding<Bool> {
        Binding(
            get: { !state.pendingPredictions.isEmpty },
            set: { presented in
                if !presented { adapter.send { await $0.dismissPendingPredictions() } }
            }
        )
    }

    private var aiSettingsPresented: Binding<Bool> {
        Binding(
            get: { state.showAiSettingsDialog },
            set: { presented in
                if !presented { adapter.send { await $0.setAiSettingsDialogVisible(false) } }
            }
        )
    }

    private var logPresented: Binding<Bool> {
        Binding(
            get: { state.showLogDialog },
            set: { presented in
                if !presented { adapter.send { await $0.setLogDialogVisible(false) } }
            }
        )
    }

    private var aboutPresented: Binding<Bool> {
        Binding(
            get: { state.showAboutDialog },
            set: { presented in
                if !presented { adapter.send { await $0.setAboutDialogVisible(false) } }
            }
        )
    }

    private var reviewPresented: Binding<Bool> {
        Binding(
            get: { state.showIssueReviewDialog },
            set: { presented in
                if !presented { adapter.send { await $0.closeIssueReview() } }
            }
        )
    }
}
