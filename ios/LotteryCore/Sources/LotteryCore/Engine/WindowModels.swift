import Foundation

/// 窗口频次策略。rawValue 与 Android 端 `WindowStrategy.name` 完全一致。
/// 说明：本文件只承载 `AiModels` 依赖的数据类型（`WindowStrategy` / `WindowFrequencyStats`），
/// 引擎层移植 `WindowStrategyEngine.kt` 时不要再重复声明这两个类型。
public enum WindowStrategy: String, CaseIterable {
    case BALANCED = "BALANCED"
    case HOT = "HOT"
    case COLD = "COLD"
    case SEGMENT = "SEGMENT"
    case CONSECUTIVE = "CONSECUTIVE"

    public var title: String {
        switch self {
        case .BALANCED: return "冷热均衡"
        case .HOT: return "偏重高频"
        case .COLD: return "偏重低频"
        case .SEGMENT: return "分区均衡"
        case .CONSECUTIVE: return "包含连号"
        }
    }
}

/// 窗口期内的频次统计快照。频次映射使用 `OrderedMap`，保证归档 JSON 与展示顺序确定。
public struct WindowFrequencyStats: Equatable {
    public let type: LotteryType
    public let requestedPeriods: Int
    public let sampleCount: Int
    public let firstIssue: String
    public let lastIssue: String
    public let excludedCount: Int
    public let redFrequency: OrderedMap<Int, Int>
    public let blueFrequency: OrderedMap<Int, Int>
    public let sumMean: Double
    public let sumMedian: Double
    public let sumStdDev: Double
    public let sumHistogram: OrderedMap<Int, Int>
    public let oddHistogram: OrderedMap<Int, Int>
    public let consecutiveHistogram: OrderedMap<Int, Int>

    public init(
        type: LotteryType,
        requestedPeriods: Int,
        sampleCount: Int,
        firstIssue: String,
        lastIssue: String,
        excludedCount: Int,
        redFrequency: OrderedMap<Int, Int>,
        blueFrequency: OrderedMap<Int, Int>,
        sumMean: Double,
        sumMedian: Double,
        sumStdDev: Double,
        sumHistogram: OrderedMap<Int, Int>,
        oddHistogram: OrderedMap<Int, Int>,
        consecutiveHistogram: OrderedMap<Int, Int>
    ) {
        self.type = type
        self.requestedPeriods = requestedPeriods
        self.sampleCount = sampleCount
        self.firstIssue = firstIssue
        self.lastIssue = lastIssue
        self.excludedCount = excludedCount
        self.redFrequency = redFrequency
        self.blueFrequency = blueFrequency
        self.sumMean = sumMean
        self.sumMedian = sumMedian
        self.sumStdDev = sumStdDev
        self.sumHistogram = sumHistogram
        self.oddHistogram = oddHistogram
        self.consecutiveHistogram = consecutiveHistogram
    }

    /// 按频次排序的号码列表：`cold` 为 false 时频次降序，为 true 时频次升序；同频次按号码升序。
    public func ranked(blue: Bool = false, cold: Bool = false) -> [Int] {
        let frequency = blue ? blueFrequency : redFrequency
        return frequency.keys.sorted { lhs, rhs in
            let left = cold ? (frequency[lhs] ?? 0) : -(frequency[lhs] ?? 0)
            let right = cold ? (frequency[rhs] ?? 0) : -(frequency[rhs] ?? 0)
            if left != right { return left < right }
            return lhs < rhs
        }
    }
}
