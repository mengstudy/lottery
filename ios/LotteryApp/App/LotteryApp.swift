import SwiftUI
import LotteryCore

/// 应用入口：初始化日志与依赖，失败时展示启动错误页。
@main
struct LotteryApp: App {
    @StateObject private var startup = AppStartup()

    var body: some Scene {
        WindowGroup {
            Group {
                if let adapter = startup.adapter {
                    MainContainerView(adapter: adapter)
                } else {
                    StartupFailureView(message: startup.errorMessage ?? "初始化失败")
                }
            }
            .lotteryMasterTheme()
        }
    }
}

@MainActor
final class AppStartup: ObservableObject {
    @Published private(set) var adapter: LotteryViewModelAdapter?
    @Published private(set) var errorMessage: String?

    init() {
        AppLogStore.shared.bootstrap()
        do {
            let environment = try AppEnvironment.make()
            environment.runStartupMaintenance()
            adapter = LotteryViewModelAdapter(vm: environment.viewModel)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            errorMessage = "初始化失败：\(message)"
            AppLogger.e("LotteryApp", "初始化失败", error)
        }
    }
}

struct StartupFailureView: View {
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundColor(AppColor.redPrimary)
            Text("应用启动失败")
                .font(AppFont.titleMedium)
                .foregroundColor(AppColor.textPrimary)
            Text(message)
                .font(AppFont.bodyMedium)
                .foregroundColor(AppColor.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppColor.background.ignoresSafeArea())
    }
}
