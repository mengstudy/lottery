import Foundation
import LotteryCore
import LotteryDB
import LotteryState

/// 依赖装配（对应 Android `LotteryViewModel` 构造 + `LotteryApp` 启动初始化）。
/// 平台实现（URLSession / UserDefaults / Keychain）只在这里注入，业务层只依赖协议。
struct AppEnvironment {
    let database: LotteryDatabase
    let archiveStore: SqlMemoryArchiveStore
    let viewModel: LotteryViewModel

    private struct UncheckedBox<T>: @unchecked Sendable {
        let value: T
    }

    static func make() throws -> AppEnvironment {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let database = LotteryDatabase(directory: support.appendingPathComponent("databases", isDirectory: true))
        let http = URLSessionHttpClient()

        // 归档库与开奖库联动（结算与时间证据判定需要开奖数据）
        let predictionDao = try PredictionDao(database: database)
        let repository = try SqlLotteryRepository(database: database, http: http)

        let vault = CredentialVault(
            storage: KeychainSecretStorage(service: "com.lottery.analyzer.secret"),
            cipher: AesGcmSecretCipher(key: { try KeychainMasterKey().loadOrCreate() })
        )
        let aiSettings = AiModelRegistryStore(
            prefs: UserDefaultsAiPrefStorage(),
            vault: vault,
            onWarn: { AppLogger.w("AiModelRegistryStore", $0) }
        )

        let viewModel = LotteryViewModel(
            repository: repository,
            aiSettings: aiSettings,
            archiveStore: predictionDao.archiveStore,
            aiService: AiLotteryService(http: http),
            updateChecker: AppUpdateChecker(http: http),
            viewState: UserDefaultsViewStateStore(),
            appVersion: { AppVersionInfo.current }
        )
        return AppEnvironment(
            database: database,
            archiveStore: predictionDao.archiveStore,
            viewModel: viewModel
        )
    }

    /// 启动维护（对应 Android `LotteryApp.onCreate`）：恢复中断归档、清理载荷、按当前开奖重结算。
    func runStartupMaintenance() {
        let box = UncheckedBox(value: archiveStore)
        Task.detached(priority: .utility) {
            let archive = box.value
            do {
                try archive.recoverInterrupted(
                    sessionId: ArchiveProcessSession.id,
                    at: Int64(Date().timeIntervalSince1970 * 1000)
                )
                try archive.prunePayloads()
                for type in LotteryType.allCases {
                    _ = try archive.settle(type)
                }
            } catch {
                AppLogger.w("MemoryArchive", "归档恢复未完成，后续请求会再次校验存储", error)
            }
            AppLogger.i("LotteryApp", "彩票数据分析助手启动，系统初始化就绪")
        }
    }
}
