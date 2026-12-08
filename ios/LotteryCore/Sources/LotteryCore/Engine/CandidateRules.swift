import Foundation

/// 候选池生成、AI 解析器与随机对照共用的同一套硬约束。
/// 任何一处口径变化都必须同时影响三侧，因此规则只在这里定义一次。
public struct CandidateRules: Equatable {
    public let type: LotteryType
    public let redCount: Int
    public let blueCount: Int
    public let hardStrategy: String?
    public let fusion: Bool
    public let otherPools: [[Int]]
    public let digit3PlayType: Digit3PlayType?

    public init(
        type: LotteryType,
        redCount: Int,
        blueCount: Int,
        hardStrategy: String? = nil,
        fusion: Bool = false,
        otherPools: [[Int]] = [],
        digit3PlayType: Digit3PlayType? = nil
    ) {
        self.type = type
        self.redCount = redCount
        self.blueCount = blueCount
        self.hardStrategy = hardStrategy
        self.fusion = fusion
        self.otherPools = otherPools
        self.digit3PlayType = digit3PlayType
    }

    /// 返回拒绝原因；nil 表示通过全部硬约束。
    public func rejection(reds: [Int], blues: [Int]) -> String? {
        if blues.contains(where: { !CandidateRules.inBlueRange($0, type.maxBlueNumber) }) { return "号码越界" }
        if Set(blues).count != blues.count { return "注内号码重复" }
        if blues.count != blueCount { return "单注号码数量不符" }
        if type.isDigit3Type, let play = digit3PlayType {
            if !play.matchesShape(reds: reds) { return "不符合\(play.title)形态" }
            if fusion && play.usesThreeDigitPool {
                let high = min(4, max(1, redCount - 1))
                if otherPools.contains(where: { other in
                    let overlap = reds.filter { other.contains($0) }.count
                    return !(1...high).contains(overlap)
                }) {
                    return "不满足他人号码重叠约束"
                }
            }
            return nil
        }
        if reds.contains(where: { !type.redRange.contains($0) }) { return "号码越界" }
        if !type.allowDuplicateRed && Set(reds).count != reds.count { return "注内号码重复" }
        if reds.count != redCount { return "单注号码数量不符" }
        if hardStrategy == "SEGMENT" {
            let rangeSpan = type.maxRedNumber - type.minRedNumber + 1
            let zones = (0...2).map { zone in
                reds.filter { (($0 - type.minRedNumber) * 3) / rangeSpan == zone }.count
            }
            if (zones.max() ?? 0) - (zones.min() ?? 0) > 1 { return "不满足分区均衡" }
        }
        if hardStrategy == "CONSECUTIVE" {
            let sorted = reds.sorted()
            let hasConsecutive = zip(sorted, sorted.dropFirst()).contains { pair in pair.1 == pair.0 + 1 }
            if !hasConsecutive { return "缺少连号" }
        }
        if fusion {
            let high: Int
            if type == .KL8 || type.isDigitType {
                high = min(4, max(1, redCount - 1))
            } else {
                high = 4
            }
            if otherPools.contains(where: { other in
                let overlap = reds.filter { other.contains($0) }.count
                return !(1...high).contains(overlap)
            }) {
                return "不满足他人号码重叠约束"
            }
        }
        return nil
    }

    /// 生成前的可行性预检：约束自相矛盾时直接抛错，绝不降级产出不合法的候选。
    public func requireFeasible() throws {
        try requireRule(hardStrategy != "CONSECUTIVE" || redCount >= 2, "当前玩法无法满足连号条件")
        if type.isDigit3Type, let play = digit3PlayType, !play.usesThreeDigitPool { return }
        if !fusion { return }
        let high: Int
        if type == .KL8 || type.isDigitType {
            high = min(4, max(1, redCount - 1))
        } else {
            high = 4
        }
        let totalNumbers = type.maxRedNumber - type.minRedNumber + 1
        for pool in otherPools {
            let size = Set(pool).filter { type.redRange.contains($0) }.count
            if type.allowDuplicateRed {
                try requireRule(size >= 1, "收集号码与重叠限制无法兼容，请调整样本或切换全盘模式")
            } else {
                try requireRule(
                    min(size, redCount) >= 1 && max(0, redCount - (totalNumbers - size)) <= high,
                    "收集号码与重叠限制无法兼容，请调整样本或切换全盘模式"
                )
            }
        }
        if redCount == 1 && !otherPools.isEmpty {
            var common = Set(otherPools[0])
            for pool in otherPools.dropFirst() {
                common.formIntersection(pool)
            }
            try requireRule(!common.isEmpty, "选一玩法与当前他人号码约束无共同候选")
        }
    }

    public static func from(r: AiRecommendationRequest) -> CandidateRules {
        let redCount = r.lotteryType == .KL8 ? r.kl8PlayType.pickCount : r.lotteryType.redCount
        var hardStrategy: String? = nil
        if let strategy = r.windowContext?.strategy {
            let name = strategy.rawValue
            if name == "SEGMENT" || name == "CONSECUTIVE" { hardStrategy = name }
        }
        let filtered = r.otherBets.filter { !$0.isEmpty }
        let otherPools: [[Int]]
        if filtered.isEmpty {
            otherPools = r.topOtherBalls.isEmpty ? [] : [r.topOtherBalls.map { $0.first }]
        } else {
            otherPools = filtered
        }
        return CandidateRules(
            type: r.lotteryType,
            redCount: redCount,
            blueCount: r.lotteryType.blueCount,
            hardStrategy: hardStrategy,
            fusion: r.mode == .HEART_FUSION,
            otherPools: otherPools,
            digit3PlayType: r.lotteryType.isDigit3Type ? r.digit3PlayType : nil
        )
    }

    /// Kotlin `(1..maxBlueNumber)` 在 maxBlueNumber 为 0 时是空区间；Swift 不允许构造 `1...0`。
    private static func inBlueRange(_ value: Int, _ maxBlueNumber: Int) -> Bool {
        maxBlueNumber >= 1 && (1...maxBlueNumber).contains(value)
    }
}
