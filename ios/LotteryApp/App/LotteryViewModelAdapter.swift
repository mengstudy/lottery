import Foundation
import LotteryCore
import LotteryState

/// 状态层到 SwiftUI 的桥接：订阅 actor 状态快照并转发为 `@Published`。
/// 视图只读 `state`，业务动作通过 `send(_:)` 投递到 actor，界面层不含任何业务计算。
@MainActor
final class LotteryViewModelAdapter: ObservableObject {
    @Published private(set) var state = LotteryUiState()

    let vm: LotteryViewModel

    init(vm: LotteryViewModel) {
        self.vm = vm
        Task { [weak self] in
            guard let self else { return }
            await vm.observe { snapshot in
                Task { @MainActor [weak self] in
                    self?.state = snapshot
                }
            }
            // actor 初始化阶段不能调用隔离方法，因此启动必须显式调用一次。
            await vm.start()
        }
    }

    /// 投递一个业务动作到状态层（fire-and-forget）。
    func send(_ action: @escaping @Sendable (LotteryViewModel) async -> Void) {
        let vm = self.vm
        Task { await action(vm) }
    }

    /// 投递一个带返回值的业务动作，结果回到主线程。
    func run<T>(
        _ action: @escaping @Sendable (LotteryViewModel) async throws -> T,
        onResult: @escaping @MainActor (Result<T, Error>) -> Void
    ) {
        let vm = self.vm
        Task {
            let result: Result<T, Error>
            do {
                result = .success(try await action(vm))
            } catch {
                result = .failure(error)
            }
            onResult(result)
        }
    }
}
