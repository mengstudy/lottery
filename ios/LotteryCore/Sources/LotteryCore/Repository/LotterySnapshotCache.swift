import Foundation

/// 单个彩种的完整内存快照：升序开奖记录 + 每期开奖前的遗漏快照。
public struct LotterySnapshot: Equatable {
    public let records: [LotteryRecord]
    public let missingStats: [String: MissingStat]

    public init(records: [LotteryRecord], missingStats: [String: MissingStat]) {
        self.records = records
        self.missingStats = missingStats
    }
}

/// 读者始终拿到一份完整快照；同一彩种的刷新串行执行。
///
/// 与 Android `LotterySnapshotCache` 的语义一一对应：
/// - 未强制刷新且已有快照时立即返回旧快照（即使正在刷新）；
/// - 同一彩种的加载在互斥锁内串行，首次并发读者共享同一次加载；
/// - 加载失败或被取消时绝不替换已有快照。
public final class LotterySnapshotCache {
    public typealias Loader = (LotteryType) async throws -> LotterySnapshot

    private let loader: Loader
    private let stateLock = NSLock()
    private var snapshots: [LotteryType: LotterySnapshot] = [:]
    private var locks: [LotteryType: AsyncMutex] = [:]

    public init(_ loader: @escaping Loader) {
        self.loader = loader
    }

    public func load(_ type: LotteryType, force: Bool = false) async throws -> LotterySnapshot {
        if !force, let cached = snapshot(for: type) { return cached }
        let mutex = mutex(for: type)
        return try await mutex.withLock {
            if !force, let cached = self.snapshot(for: type) { return cached }
            let loaded = try await self.loader(type)
            self.store(loaded, for: type)
            return loaded
        }
    }

    private func snapshot(for type: LotteryType) -> LotterySnapshot? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return snapshots[type]
    }

    private func store(_ snapshot: LotterySnapshot, for type: LotteryType) {
        stateLock.lock()
        snapshots[type] = snapshot
        stateLock.unlock()
    }

    private func mutex(for type: LotteryType) -> AsyncMutex {
        stateLock.lock()
        defer { stateLock.unlock() }
        if let existing = locks[type] { return existing }
        let created = AsyncMutex()
        locks[type] = created
        return created
    }
}
