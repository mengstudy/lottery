import Foundation

/// 最小可用的任意精度无符号整数。
/// 只覆盖引擎实际需要的运算：乘以小整数、除以小整数、位长、与 Int64 的互转。
/// 用途：组合数 C(n,k)（如快乐8 的 C(80,20)）与期号等可能超出 Int64 的整数运算。
/// 不追求性能，基数取 1e9，便于用 UInt64 做单步乘除。
public struct BigUInt: Equatable, Comparable {
    private static let base: UInt64 = 1_000_000_000
    /// 小端序，无前导零；0 用空数组表示。
    private var limbs: [UInt32] = []

    public init(_ value: Int) {
        precondition(value >= 0, "BigUInt 不支持负数")
        var remaining = UInt64(value)
        while remaining > 0 {
            limbs.append(UInt32(remaining % BigUInt.base))
            remaining /= BigUInt.base
        }
    }

    public static let zero = BigUInt(0)
    public static let one = BigUInt(1)

    public var isZero: Bool { limbs.isEmpty }

    /// 乘以小整数（0...1e9 之外也安全，使用 UInt64 逐步进位）。
    public func multiplied(by factor: Int) -> BigUInt {
        precondition(factor >= 0, "乘数不能为负")
        if factor == 0 || isZero { return .zero }
        var result = BigUInt.zero
        result.limbs.reserveCapacity(limbs.count + 2)
        var carry: UInt64 = 0
        let multiplier = UInt64(factor)
        for limb in limbs {
            let product = UInt64(limb) * multiplier + carry
            result.limbs.append(UInt32(product % BigUInt.base))
            carry = product / BigUInt.base
        }
        while carry > 0 {
            result.limbs.append(UInt32(carry % BigUInt.base))
            carry /= BigUInt.base
        }
        result.normalize()
        return result
    }

    /// 除以小整数（向零截断，与 BigInteger.divide 语义一致）。
    public func divided(by divisor: Int) -> BigUInt {
        precondition(divisor > 0, "除数必须为正")
        if isZero { return .zero }
        var result = BigUInt.zero
        result.limbs = Array(repeating: 0, count: limbs.count)
        var remainder: UInt64 = 0
        let d = UInt64(divisor)
        for index in stride(from: limbs.count - 1, through: 0, by: -1) {
            let current = remainder * BigUInt.base + UInt64(limbs[index])
            result.limbs[index] = UInt32(current / d)
            remainder = current % d
        }
        result.normalize()
        return result
    }

    /// 二进制位长（与 BigInteger.bitLength 一致：最小二进制表示的位数，不含符号位）。
    public var bitLength: Int {
        var value = self
        var bits = 0
        while !value.isZero {
            value = value.divided(by: 2)
            bits += 1
        }
        return bits
    }

    /// 能否放进有符号 64 位整数；不能时返回 nil。
    public func toInt64() -> Int64? {
        guard bitLength <= 63 else { return nil }
        var value: UInt64 = 0
        for limb in limbs.reversed() {
            value = value * BigUInt.base + UInt64(limb)
        }
        guard value <= UInt64(Int64.max) else { return nil }
        return Int64(value)
    }

    public var toInt: Int? {
        guard let value = toInt64(), let converted = Int(exactly: value) else { return nil }
        return converted
    }

    private mutating func normalize() {
        while let last = limbs.last, last == 0 {
            limbs.removeLast()
        }
    }

    public static func == (lhs: BigUInt, rhs: BigUInt) -> Bool {
        lhs.limbs == rhs.limbs
    }

    public static func < (lhs: BigUInt, rhs: BigUInt) -> Bool {
        if lhs.limbs.count != rhs.limbs.count {
            return lhs.limbs.count < rhs.limbs.count
        }
        for index in stride(from: lhs.limbs.count - 1, through: 0, by: -1) where lhs.limbs[index] != rhs.limbs[index] {
            return lhs.limbs[index] < rhs.limbs[index]
        }
        return false
    }
}

public extension BigUInt {
    /// 组合数 C(n, k)，与 Android `WindowStrategyEngine.choose` 的逐步乘除顺序一致（每步整除）。
    static func choose(_ n: Int, _ k: Int) -> BigUInt {
        guard k >= 0, n >= 0, k <= n else { return .zero }
        var value = BigUInt.one
        let steps = min(k, n - k)
        if steps == 0 { return value }
        for index in 1...steps {
            value = value.multiplied(by: n - index + 1).divided(by: index)
        }
        return value
    }
}
