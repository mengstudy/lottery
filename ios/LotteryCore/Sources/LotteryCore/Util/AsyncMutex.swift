import Foundation

/// 协程互斥锁：等价于 Kotlin 的 `Mutex` + `withLock`。
///
/// 用普通类 + NSLock + 续延实现（不使用 actor / Sendable 约束）：
/// 这样闭包可以在调用方上下文里直接执行，跨隔离域传递时也不会引入并发检查错误。
/// 等待者按到达顺序排队；释放时把所有权直接移交给队首等待者，避免出现无人持锁的空窗。
public final class AsyncMutex {
    private let lock = NSLock()
    private var isLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init() {}

    private func acquire() async {
        lock.lock()
        if !isLocked {
            isLocked = true
            lock.unlock()
            return
        }
        lock.unlock()

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if !isLocked {
                // 排队期间锁已被释放：直接取得所有权。
                isLocked = true
                lock.unlock()
                continuation.resume()
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }

    private func release() {
        lock.lock()
        if waiters.isEmpty {
            isLocked = false
            lock.unlock()
            return
        }
        // 所有权移交给队首等待者：isLocked 保持 true。
        let next = waiters.removeFirst()
        lock.unlock()
        next.resume()
    }

    /// 在持锁期间执行 `body`。等待期间不可取消；拿到锁后若任务已取消则立即释放并抛出 `CancellationError`。
    public func withLock<T>(_ body: () async throws -> T) async throws -> T {
        await acquire()
        do {
            try Task.checkCancellation()
            let value = try await body()
            release()
            return value
        } catch {
            release()
            throw error
        }
    }
}
