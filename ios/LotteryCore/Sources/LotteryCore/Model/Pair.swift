import Foundation

/// Kotlin `Pair<A, B>` 的等价物。
/// 用具名结构体而不是 Swift 元组：元组无法参与 Equatable / Hashable 合成，会让外层模型无法自动实现值相等。
public struct Pair<First, Second> {
    public let first: First
    public let second: Second

    public init(_ first: First, _ second: Second) {
        self.first = first
        self.second = second
    }
}

extension Pair: Equatable where First: Equatable, Second: Equatable {}

extension Pair: Hashable where First: Hashable, Second: Hashable {}
