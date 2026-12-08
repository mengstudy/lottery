import Foundation

/// 预测记录分页核验结果（总数、有效页码、当前页记录）。
public struct PagedPredictionsResult: Equatable {
    public let totalCount: Int
    public let validPage: Int
    public let records: [PredictionVerificationResult]

    public init(totalCount: Int, validPage: Int, records: [PredictionVerificationResult]) {
        self.totalCount = totalCount
        self.validPage = validPage
        self.records = records
    }
}

/// 数据层契约。Kotlin 的 `suspend fun ...: Result<T>` 在 iOS 侧统一映射为 `async throws`。
/// 所有参数都显式给出，不依赖默认实参，避免协议扩展与实现之间的重载歧义。
public protocol LotteryRepositoryContract {
    /// 获取降序排序的开奖记录列表（适合手机端列表自顶向下显示最新期数）。
    func getRecordsDesc(_ type: LotteryType) async throws -> [LotteryRecord]
    /// 获取指定期号的深度分析数据。
    func getAnalysisForIssue(_ type: LotteryType, _ issue: String) async throws -> IssueAnalysis?
    /// 获取某个球号的最近历史遗漏走势。
    func getNumberTrend(_ type: LotteryType, _ number: Int, isBlue: Bool, limit: Int) async throws -> [Pair<String, Int>]
    /// 联网同步最新开奖数据并刷新内存缓存。
    func syncLatestData(_ type: LotteryType) async throws -> SyncReport
    /// 联网全量同步所有历史数据并刷新内存缓存。
    func syncAllHistoryData(
        _ type: LotteryType,
        onProgress: (@Sendable (Int, Int) async -> Void)?
    ) async throws -> SyncReport
    /// 批量保存预测记录，返回实际保存条数。
    func savePredictions(_ records: [PredictionRecord]) async throws -> Int
    /// 删除单条预测记录。
    func deletePrediction(_ id: Int64) async throws -> Bool
    /// 清空指定彩种的预测记录；`nil` 表示清空全部。
    func clearPredictions(_ type: LotteryType?) async throws -> Bool
    /// 数据层惰性分页查询预测记录并批量核验（彻底解决 N+1 与全量查询内存开销）。
    func getVerifiedPredictionsPaged(
        _ type: LotteryType?,
        page: Int,
        pageSize: Int
    ) async throws -> PagedPredictionsResult
    /// 复式缩水与旋转矩阵计算。
    func executeShrink(
        _ type: LotteryType,
        _ selectedBalls: [Int],
        _ config: ShrinkFilterConfig
    ) async throws -> ShrinkResult
    /// 全景网格走势图矩阵数据。
    func getTrendMatrixData(_ type: LotteryType, limit: Int, descOrder: Bool) async throws -> TrendMatrixData
}
