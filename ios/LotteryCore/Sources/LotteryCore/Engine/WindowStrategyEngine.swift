import Foundation

/// 窗口生成结果（对应 Android `WindowGeneration`）。
/// 策略文案随草稿一起落库，因此 `description(index:)` 的格式必须与 Android 逐字一致。
public struct WindowGeneration: Equatable {
    public let stats: WindowFrequencyStats
    public let strategy: WindowStrategy
    public let redCount: Int
    public let blueCount: Int
    public let seed: Int64
    public let bets: [GeneratedLotteryBet]

    public init(
        stats: WindowFrequencyStats,
        strategy: WindowStrategy,
        redCount: Int,
        blueCount: Int,
        seed: Int64,
        bets: [GeneratedLotteryBet]
    ) {
        self.stats = stats
        self.strategy = strategy
        self.redCount = redCount
        self.blueCount = blueCount
        self.seed = seed
        self.bets = bets
    }

    /// 每组（复式池）展开后的注数。参数非法时抛出与 Android 一致的业务错误。
    public var combinationsPerGroup: Int64 {
        get throws {
            try WindowStrategyEngine.combinationCount(type: stats.type, reds: redCount, blues: blueCount)
        }
    }

    public func description(index: Int) -> String {
        "频次v1/\(strategy.title)/\(stats.requestedPeriods)期(实\(stats.sampleCount))/\(stats.firstIssue)-\(stats.lastIssue)/\(redCount)+\(blueCount)/seed=\(seed)/组\(index + 1)"
    }
}

/// 本地描述性统计与可复现启发式；不涉及网络或预测模型。
public enum WindowStrategyEngine {

    private static func supported(_ type: LotteryType) throws {
        try requireRule(type.supportsWindowStrategy, "频次策略暂支持双色球和大乐透")
    }

    public static func analyze(
        type: LotteryType,
        records: [LotteryRecord],
        periods: Int,
        checkCancelled: CancellationCheck = noCancellationCheck
    ) throws -> WindowFrequencyStats {
        try supported(type)
        try requireRule((1...1000).contains(periods), "统计窗口须为1~1000期")
        var excluded = 0
        // 期号按数值去重（与 Kotlin `toBigInteger()` 键一致）；5~12 位数字必能放进 Int64。
        var unique = OrderedMap<Int64, LotteryRecord>()
        for record in records {
            try checkNotCancelled(checkCancelled)
            let issue = record.issue
            let validIssue = (5...12).contains(issue.utf16.count) && NumberFormat.isDigits(issue)
            let validBalls = record.redBalls.count == type.redCount
                && record.blueBalls.count == type.blueCount
                && Set(record.redBalls).count == type.redCount
                && record.redBalls.allSatisfy { (1...type.maxRedNumber).contains($0) }
                && Set(record.blueBalls).count == type.blueCount
                && record.blueBalls.allSatisfy { type.maxBlueNumber >= 1 && (1...type.maxBlueNumber).contains($0) }
            if !validIssue || !validBalls {
                excluded += 1
                continue
            }
            let issueValue = Int64(issue) ?? 0
            if let old = unique[issueValue] {
                try requireRule(
                    Set(old.redBalls) == Set(record.redBalls) && Set(old.blueBalls) == Set(record.blueBalls),
                    "同一期号存在不同开奖号码：\(record.issue)"
                )
                excluded += 1
            } else {
                unique[issueValue] = record
            }
        }
        try checkNotCancelled(checkCancelled)
        let selected = unique.pairs
            .sorted { $0.key > $1.key }
            .prefix(periods)
            .map { $0.value }
        try requireRule(!selected.isEmpty, "没有可分析的有效开奖记录，请先同步数据")

        var reds = OrderedMap<Int, Int>()
        for number in 1...type.maxRedNumber { reds[number] = 0 }
        var blues = OrderedMap<Int, Int>()
        if type.maxBlueNumber >= 1 {
            for number in 1...type.maxBlueNumber { blues[number] = 0 }
        }
        var sums: [Int] = []
        var binCounts: [Int: Int] = [:]
        var oddCounts: [Int: Int] = [:]
        var consecutiveCounts: [Int: Int] = [:]
        for record in selected {
            try checkNotCancelled(checkCancelled)
            for ball in record.redBalls { reds[ball] = (reds[ball] ?? 0) + 1 }
            for ball in record.blueBalls { blues[ball] = (blues[ball] ?? 0) + 1 }
            let sum = record.redBalls.reduce(0, +)
            sums.append(sum)
            let bin = ((sum - 1) / 20) * 20 + 1
            binCounts[bin, default: 0] += 1
            let odd = record.redBalls.filter { $0 % 2 != 0 }.count
            oddCounts[odd, default: 0] += 1
            let sortedReds = record.redBalls.sorted()
            var pairs = 0
            if sortedReds.count >= 2 {
                for index in 0..<(sortedReds.count - 1) where sortedReds[index + 1] == sortedReds[index] + 1 {
                    pairs += 1
                }
            }
            consecutiveCounts[pairs, default: 0] += 1
        }

        let mean = Double(sums.reduce(0, +)) / Double(sums.count)
        let orderedSums = sums.sorted()
        let median = (Double(orderedSums[(sums.count - 1) / 2]) + Double(orderedSums[sums.count / 2])) / 2
        var deviation = 0.0
        if sums.count >= 2 {
            let squared = sums.reduce(0.0) { $0 + (Double($1) - mean) * (Double($1) - mean) }
            deviation = (squared / Double(sums.count - 1)).squareRoot()
        }

        return WindowFrequencyStats(
            type: type,
            requestedPeriods: periods,
            sampleCount: selected.count,
            firstIssue: selected.last?.issue ?? "",
            lastIssue: selected.first?.issue ?? "",
            excludedCount: excluded,
            redFrequency: reds,
            blueFrequency: blues,
            sumMean: mean,
            sumMedian: median,
            sumStdDev: deviation,
            sumHistogram: sortedMap(binCounts),
            oddHistogram: sortedMap(oddCounts),
            consecutiveHistogram: sortedMap(consecutiveCounts)
        )
    }

    /// 等价于 Kotlin 的 `sortedMapOf<Int, Int>()`：按键升序输出保序映射。
    private static func sortedMap(_ counts: [Int: Int]) -> OrderedMap<Int, Int> {
        var result = OrderedMap<Int, Int>()
        for key in counts.keys.sorted() {
            result[key] = counts[key]
        }
        return result
    }

    public static func combinationCount(type: LotteryType, reds: Int, blues: Int) throws -> Int64 {
        try supported(type)
        try requireRule(
            (type.redCount...type.maxRedNumber).contains(reds)
                && (type.blueCount...type.maxBlueNumber).contains(blues),
            "选号数量不合法"
        )
        // BigUInt.choose 与 Android 的逐步乘除顺序一致；两个因子都在 Int64 范围内时再相乘，
        // 超出 2^63（即 bitLength > 63）时抛出与 Android 相同的中文文案。
        guard let redWays = BigUInt.choose(reds, type.redCount).toInt64(),
              let blueWays = BigUInt.choose(blues, type.blueCount).toInt64() else {
            throw RuleViolation("组合注数超出可表示范围")
        }
        let (total, overflow) = redWays.multipliedReportingOverflow(by: blueWays)
        try requireRule(!overflow && total >= 0, "组合注数超出可表示范围")
        return total
    }

    public static func generate(
        stats: WindowFrequencyStats,
        strategy: WindowStrategy,
        redCount: Int,
        blueCount: Int,
        count: Int,
        seed: Int64,
        checkCancelled: CancellationCheck = noCancellationCheck
    ) throws -> WindowGeneration {
        try supported(stats.type)
        // 限制交互式复式池规模与尝试次数；永远不枚举复式注。
        try requireRule(
            (stats.type.redCount...16).contains(redCount) && (stats.type.blueCount...6).contains(blueCount),
            "红球最多16码，蓝球最多6码"
        )
        try requireRule((1...20).contains(count), "每次生成1~20组")
        var random = SeededRandomNumberGenerator(seed: seed)
        var bets = OrderedMap<Pair<[Int], [Int]>, GeneratedLotteryBet>()
        for _ in 0..<(count * 100) {
            try checkNotCancelled(checkCancelled)
            if bets.count == count {
                return WindowGeneration(
                    stats: stats,
                    strategy: strategy,
                    redCount: redCount,
                    blueCount: blueCount,
                    seed: seed,
                    bets: bets.values
                )
            }
            let reds = try pick(
                freq: stats.redFrequency,
                n: redCount,
                red: true,
                strategy: strategy,
                random: &random,
                checkCancelled: checkCancelled
            )
            let blues = try pick(
                freq: stats.blueFrequency,
                n: blueCount,
                red: false,
                strategy: strategy,
                random: &random,
                checkCancelled: checkCancelled
            )
            let draft = PredictionDraft(
                lotteryType: stats.type,
                redBalls: reds,
                blueBalls: blues,
                strategy: "频次策略",
                kind: PredictionRules.classify(stats.type, reds, blues),
                kl8PlayType: nil,
                blueSource: .GENERATED_CONFIRMED
            )
            try PredictionRules.validate(draft)
            bets[Pair(reds, blues)] = GeneratedLotteryBet(redBalls: reds, blueBalls: blues)
        }
        try requireRule(bets.count == count, "无法生成足够的不重复方案，请减少组数或调整参数")
        return WindowGeneration(
            stats: stats,
            strategy: strategy,
            redCount: redCount,
            blueCount: blueCount,
            seed: seed,
            bets: bets.values
        )
    }

    /// 按频次加权不放回抽样。`cold` 为 true 时权重取 `max - 频次 + 1`。
    private static func weighted(
        pool: [Int],
        n: Int,
        freq: OrderedMap<Int, Int>,
        cold: Bool,
        random: inout SeededRandomNumberGenerator,
        checkCancelled: CancellationCheck
    ) throws -> [Int] {
        var available = pool
        var picked: [Int] = []
        let maxFrequency = freq.values.max() ?? 0
        for _ in 0..<n {
            try checkNotCancelled(checkCancelled)
            let weights = available.map { ball -> Int in
                let frequency = freq[ball] ?? 0
                return cold ? maxFrequency - frequency + 1 : frequency + 1
            }
            var ticket = random.nextInt(upperBound: weights.reduce(0, +))
            let index = weights.indices.first(where: { offset in
                ticket -= weights[offset]
                return ticket < 0
            })
            // ticket 恒小于权重之和，index 必然存在；保持与 Kotlin `first {}` 相同的终止条件。
            guard let found = index else { break }
            picked.append(available.remove(at: found))
        }
        return picked
    }

    private static func pick(
        freq: OrderedMap<Int, Int>,
        n: Int,
        red: Bool,
        strategy: WindowStrategy,
        random: inout SeededRandomNumberGenerator,
        checkCancelled: CancellationCheck
    ) throws -> [Int] {
        let pool = freq.keys.sorted()
        let picked: [Int]
        switch strategy {
        case .HOT:
            picked = try weighted(
                pool: pool, n: n, freq: freq, cold: false,
                random: &random, checkCancelled: checkCancelled
            )
        case .COLD:
            picked = try weighted(
                pool: pool, n: n, freq: freq, cold: true,
                random: &random, checkCancelled: checkCancelled
            )
        case .BALANCED:
            let ranked = pool.sorted { lhs, rhs in
                let left = freq[lhs] ?? 0
                let right = freq[rhs] ?? 0
                if left != right { return left > right }
                return lhs < rhs
            }
            let upper = Array(ranked.prefix(ranked.count / 2))
            let lower = Array(ranked.dropFirst(upper.count))
            let hotPart = try weighted(
                pool: upper, n: (n + 1) / 2, freq: freq, cold: false,
                random: &random, checkCancelled: checkCancelled
            )
            let coldPart = try weighted(
                pool: lower, n: n / 2, freq: freq, cold: true,
                random: &random, checkCancelled: checkCancelled
            )
            picked = hotPart + coldPart
        case .SEGMENT:
            // groupBy 的键顺序即号码升序下的首次出现顺序，分区恒为 0/1/2。
            var zoneKeys: [Int] = []
            var zones: [[Int]] = []
            for number in pool {
                let key = (number - 1) * 3 / pool.count
                if let index = zoneKeys.firstIndex(of: key) {
                    zones[index].append(number)
                } else {
                    zoneKeys.append(key)
                    zones.append([number])
                }
            }
            let extraZones = Array([0, 1, 2].shuffledElements(using: &random).prefix(n % 3))
            var flat: [Int] = []
            for (index, zone) in zones.enumerated() {
                let take = n / 3 + (extraZones.contains(index) ? 1 : 0)
                flat.append(contentsOf: zone.shuffledElements(using: &random).prefix(take))
            }
            picked = flat
        case .CONSECUTIVE:
            if red {
                let first = random.nextInt(lowerBound: 1, upperBound: pool.count)
                let rest = pool.filter { $0 != first && $0 != first + 1 }
                picked = [first, first + 1] + Array(rest.shuffledElements(using: &random).prefix(n - 2))
            } else {
                picked = Array(pool.shuffledElements(using: &random).prefix(n))
            }
        }
        return picked.sorted()
    }
}
