import XCTest
@testable import LotteryCore

/// 测试用的一次性闸门：先 `wait()` 的任务会被挂起，直到 `open()`。
final class AsyncGate {
    private let lock = NSLock()
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func open() {
        lock.lock()
        isOpen = true
        let pending = waiters
        waiters = []
        lock.unlock()
        for continuation in pending { continuation.resume() }
    }

    func wait() async {
        lock.lock()
        if isOpen {
            lock.unlock()
            return
        }
        lock.unlock()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if isOpen {
                lock.unlock()
                continuation.resume()
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }
}

/// 调用计数（跨任务安全）。
actor CallCounter {
    private var value = 0

    func next() -> Int {
        value += 1
        return value
    }

    func current() -> Int { value }
}

final class LotterySnapshotCacheTests: XCTestCase {
    private func snapshot(_ issue: String) -> LotterySnapshot {
        LotterySnapshot(
            records: [LotteryRecord(issue: issue, drawDate: "2026-11-01", redBalls: [1])],
            missingStats: [
                issue: MissingStat(
                    issue: issue,
                    redMissing: OrderedMap([(1, Int(issue) ?? 0)])
                )
            ]
        )
    }

    func testRefreshPublishesOnlyCompletedSnapshot() async throws {
        let counter = CallCounter()
        let entered = AsyncGate()
        let release = AsyncGate()
        let cache = LotterySnapshotCache { _ in
            let call = await counter.next()
            if call == 2 {
                entered.open()
                await release.wait()
            }
            return self.snapshot(String(call))
        }

        _ = try await cache.load(.SSQ)
        let refresh = Task { try await cache.load(.SSQ, force: true) }
        await entered.wait()
        let during = try await cache.load(.SSQ)
        XCTAssertEqual("1", during.records.first?.issue)
        XCTAssertEqual(["1"], Array(during.missingStats.keys))

        release.open()
        let after = try await refresh.value
        XCTAssertEqual("2", after.records.first?.issue)
        XCTAssertEqual(["2"], Array(after.missingStats.keys))
    }

    func testFailedOrCancelledLoadNeverReplacesValidSnapshot() async throws {
        let shouldFail = FailFlag()
        let cache = LotterySnapshotCache { _ in
            if await shouldFail.value { throw CancellationError() }
            return self.snapshot("1")
        }
        _ = try await cache.load(.SSQ)
        await shouldFail.set(true)
        do {
            _ = try await cache.load(.SSQ, force: true)
            XCTFail("must cancel")
        } catch is CancellationError {
            // 预期
        }
        let snapshot = try await cache.load(.SSQ)
        XCTAssertEqual("1", snapshot.records.first?.issue)
    }

    func testConcurrentInitialReadersShareOneLoad() async throws {
        let counter = CallCounter()
        let cache = LotterySnapshotCache { _ in
            _ = await counter.next()
            try await Task.sleep(nanoseconds: 10_000_000)
            return self.snapshot("1")
        }
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<20 {
                group.addTask { _ = try? await cache.load(.KL8) }
            }
        }
        let calls = await counter.current()
        XCTAssertEqual(1, calls)
    }
}

/// 跨任务可写的布尔开关。
actor FailFlag {
    private(set) var value = false

    func set(_ newValue: Bool) {
        value = newValue
    }
}
