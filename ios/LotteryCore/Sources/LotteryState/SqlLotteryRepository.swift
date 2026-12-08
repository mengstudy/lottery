import Foundation
import LotteryCore
import LotteryDB

/// 进程级归档会话标识（对应 Android `ArchiveProcessSession.id`）。
/// 用于识别"上次进程中断遗留的未完成请求"。
public enum ArchiveProcessSession {
    public static let id: String = UUID().uuidString
}

/// 基于 SQLite 的数据层实现（对应 Android `LotteryRepository`）。
/// 用 actor 承载：数据库读写与遗漏计算都在 actor 线程执行，不占用主线程。
public actor SqlLotteryRepository: LotteryRepositoryContract {
    private struct IssueKey: Hashable {
        let type: LotteryType
        let issue: String
    }

    private let dao: LotteryDao
    private let predictionDao: PredictionDao
    private let syncService: LotterySyncService
    private let snapshots: LotterySnapshotCache

    public init(database: LotteryDatabase, http: HttpClient) throws {
        let dao = LotteryDao(database)
        let predictionDao = try PredictionDao(database: database)
        self.dao = dao
        self.predictionDao = predictionDao
        self.syncService = LotterySyncService(
            writeRecords: { type, records in try dao.batchInsertOrUpdateRecords(type, records) },
            http: http
        )
        self.snapshots = LotterySnapshotCache { type in
            let records = try dao.getAllRecords(type, asc: true)
            let missing = LotteryAnalysisEngine.calculateAllMissingStats(ascRecords: records, type: type)
            return LotterySnapshot(records: records, missingStats: missing)
        }
    }

    /// 读取（必要时重建）内存快照中的升序开奖记录。
    public func loadLotteryData(_ type: LotteryType, forceReload: Bool = false) async throws -> [LotteryRecord] {
        try await snapshots.load(type, force: forceReload).records
    }

    /// 获取降序排序的开奖记录列表（适合手机端列表自顶向下显示最新期数）。
    public func getRecordsDesc(_ type: LotteryType) async throws -> [LotteryRecord] {
        Array(try await loadLotteryData(type).reversed())
    }

    /// 获取指定期号的深度分析数据。
    public func getAnalysisForIssue(_ type: LotteryType, _ issue: String) async throws -> IssueAnalysis? {
        let snapshot = try await snapshots.load(type)
        guard let record = snapshot.records.first(where: { $0.issue == issue }) else { return nil }
        return LotteryAnalysisEngine.analyze(
            record: record,
            missingStat: snapshot.missingStats[issue],
            type: type
        )
    }

    /// 获取某个球号的最近历史遗漏走势。
    public func getNumberTrend(
        _ type: LotteryType,
        _ number: Int,
        isBlue: Bool,
        limit: Int
    ) async throws -> [Pair<String, Int>] {
        let snapshot = try await snapshots.load(type)
        let recent = Array(snapshot.records.suffix(limit))
        return recent.map { record in
            let stat = snapshot.missingStats[record.issue]
            let value = isBlue ? (stat?.blueMissing[number] ?? 0) : (stat?.redMissing[number] ?? 0)
            return Pair(record.issue, value)
        }
    }

    /// 1. 联网同步最新开奖数据并刷新内存缓存。
    public func syncLatestData(_ type: LotteryType) async throws -> SyncReport {
        do {
            let report = try await syncService.syncLatest(type: type)
            await refreshSnapshot(type)
            return report
        } catch {
            // 无论正常返回、网络异常还是任务被取消（如切彩种），都强制刷新内存缓存，让已入库数据立即可见。
            await refreshSnapshot(type)
            throw error
        }
    }

    /// 2. 联网全量同步所有历史数据并刷新内存缓存。
    public func syncAllHistoryData(
        _ type: LotteryType,
        onProgress: (@Sendable (Int, Int) async -> Void)?
    ) async throws -> SyncReport {
        do {
            let report = try await syncService.syncAllHistory(type: type) { page, count in
                if let onProgress { await onProgress(page, count) }
            }
            await refreshSnapshot(type)
            return report
        } catch {
            // 核心修复：无论正常完成、异常中断还是被主动取消，均强制刷新内存缓存。
            await refreshSnapshot(type)
            throw error
        }
    }

    /// 刷新快照：使用独立任务，等价于 Kotlin 的 `withContext(NonCancellable)`，
    /// 父任务被取消时刷新仍然完成。
    private func refreshSnapshot(_ type: LotteryType) async {
        let task = Task { try await snapshots.load(type, force: true) }
        _ = try? await task.value
    }

    /// 保存单条预测记录。
    public func savePrediction(_ record: PredictionRecord) async throws -> Int64 {
        let id = try predictionDao.insert(record)
        try requireRule(id > 0, "预测记录保存失败")
        return id
    }

    /// 批量保存预测记录。
    public func savePredictions(_ records: [PredictionRecord]) async throws -> Int {
        try predictionDao.insertAll(records)
    }

    /// 删除单条预测记录。
    public func deletePrediction(_ id: Int64) async throws -> Bool {
        try predictionDao.delete(id)
    }

    /// 清空指定彩种的预测记录。
    public func clearPredictions(_ type: LotteryType?) async throws -> Bool {
        try predictionDao.clear(type)
    }

    /// 数据层惰性分页查询预测记录并批量核验（批量去重分批核验，彻底解决 N+1 数据库查询）。
    public func getVerifiedPredictionsPaged(
        _ type: LotteryType?,
        page: Int,
        pageSize: Int
    ) async throws -> PagedPredictionsResult {
        let totalCount = try predictionDao.getCount(type)
        if totalCount <= 0 {
            return PagedPredictionsResult(totalCount: 0, validPage: 0, records: [])
        }
        try requireRule((1...100).contains(pageSize), "分页大小应为1~100")
        let maxPage = (totalCount - 1) / pageSize
        let validPage = min(max(page, 0), maxPage)
        let rawList = try predictionDao.getPaged(type, limit: pageSize, offset: validPage * pageSize)
        if rawList.isEmpty {
            return PagedPredictionsResult(totalCount: totalCount, validPage: validPage, records: [])
        }

        var grouped = OrderedMap<LotteryType, [PredictionRecord]>()
        for record in rawList {
            grouped[record.lotteryType] = (grouped[record.lotteryType] ?? []) + [record]
        }
        var actualRecords: [IssueKey: LotteryRecord] = [:]
        for (lotteryType, records) in grouped {
            var seen = Set<String>()
            var issues: [String] = []
            for record in records where !record.targetIssue.isBlankText && seen.insert(record.targetIssue).inserted {
                issues.append(record.targetIssue)
            }
            let batch = try dao.getRecordsByIssues(lotteryType, issues)
            for (issue, record) in batch {
                actualRecords[IssueKey(type: lotteryType, issue: issue)] = record
            }
        }

        let verified = rawList.map { prediction in
            LotteryAnalysisEngine.verifyPrediction(
                prediction: prediction,
                actualDraw: actualRecords[IssueKey(type: prediction.lotteryType, issue: prediction.targetIssue)]
            )
        }
        return PagedPredictionsResult(totalCount: totalCount, validPage: validPage, records: verified)
    }

    /// 查询预测记录（支持指定页码与大小）。
    public func getVerifiedPredictions(
        _ type: LotteryType?,
        page: Int = 0,
        pageSize: Int = 10
    ) async throws -> [PredictionVerificationResult] {
        try await getVerifiedPredictionsPaged(type, page: page, pageSize: pageSize).records
    }

    /// 复式缩水与旋转矩阵计算。
    public func executeShrink(
        _ type: LotteryType,
        _ selectedBalls: [Int],
        _ config: ShrinkFilterConfig
    ) async throws -> ShrinkResult {
        let ascList = try await loadLotteryData(type)
        let lastReds = Set(ascList.last?.redBalls ?? [])
        let historyRedSets = Set(ascList.map { Set($0.redBalls) })
        try Task.checkCancellation()
        return try LotteryShrinkEngine.executeShrink(
            selectedBalls: selectedBalls,
            type: type,
            config: config,
            lastDrawReds: lastReds,
            historyRedSets: historyRedSets,
            checkCancellation: { try Task.checkCancellation() }
        )
    }

    /// 获取全景网格走势图矩阵数据。
    public func getTrendMatrixData(
        _ type: LotteryType,
        limit: Int,
        descOrder: Bool
    ) async throws -> TrendMatrixData {
        let snapshot = try await snapshots.load(type)
        return TrendMatrixEngine.buildTrendMatrix(
            ascRecords: snapshot.records,
            missingMap: snapshot.missingStats,
            type: type,
            limit: limit,
            descOrder: descOrder
        )
    }
}
