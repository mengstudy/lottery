import Foundation

/// 可复现的伪随机数发生器（SplitMix64）。
/// 归档里保存了候选池与基线的种子，引擎必须能在同一平台内用同一种子复现同一序列。
/// 不追求与 Android `java.util.Random` 逐位一致（两端数据各自独立）。
public struct SeededRandomNumberGenerator: RandomNumberGenerator {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed
    }

    public init(seed: Int64) {
        self.state = UInt64(bitPattern: seed)
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// `[0, upperBound)` 上的无偏整数（拒绝采样，避免取模偏差）。
    public mutating func nextInt(upperBound: Int) -> Int {
        precondition(upperBound > 0, "上界必须为正数")
        let bound = UInt64(upperBound)
        let limit = UInt64.max - (UInt64.max % bound) - 1
        var value = next()
        while value > limit {
            value = next()
        }
        return Int(value % bound)
    }

    /// `[lowerBound, upperBound)` 上的无偏整数。
    public mutating func nextInt(lowerBound: Int, upperBound: Int) -> Int {
        precondition(upperBound > lowerBound, "区间必须非空")
        return lowerBound + nextInt(upperBound: upperBound - lowerBound)
    }

    /// `[0, 1)` 上的浮点数。
    public mutating func nextDouble() -> Double {
        Double(next() >> 11) * (1.0 / 9007199254740992.0)
    }
}

public extension Array where Element == Int {
    /// 按给定发生器做 Fisher–Yates 洗牌，返回新数组（不修改原数组）。
    func shuffled(using generator: inout SeededRandomNumberGenerator) -> [Int] {
        var result = self
        guard result.count > 1 else { return result }
        for index in stride(from: result.count - 1, to: 0, by: -1) {
            let target = generator.nextInt(upperBound: index + 1)
            result.swapAt(index, target)
        }
        return result
    }
}

public extension Array {
    /// 按给定发生器做 Fisher–Yates 洗牌，返回新数组（不修改原数组）。
    func shuffledElements(using generator: inout SeededRandomNumberGenerator) -> [Element] {
        var result = self
        guard result.count > 1 else { return result }
        for index in stride(from: result.count - 1, to: 0, by: -1) {
            let target = generator.nextInt(upperBound: index + 1)
            result.swapAt(index, target)
        }
        return result
    }
}
