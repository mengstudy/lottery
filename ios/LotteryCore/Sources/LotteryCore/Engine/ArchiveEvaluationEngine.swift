import Foundation

/// 随机对照基线的采样结果。samples 为 0 时 red/blue 为 nil，表示没有可用的对照样本。
public struct BaselineResult: Equatable {
    public let red: Double?
    public let blue: Double?
    public let samples: Int

    public init(red: Double?, blue: Double?, samples: Int) {
        self.red = red
        self.blue = blue
        self.samples = samples
    }
}

/// 归档评估：基线采样、命中数与约束基准。
public enum ArchiveEvaluationEngine {
    public static let VERSION = "eval-v1"

    public static func revision(type: LotteryType, draw: LotteryRecord) -> String {
        StableSeed.hex(
            "\(type.rawValue)|\(draw.issue)|\(draw.drawDate)|\(draw.redBalls.sorted())|\(draw.blueBalls.sorted())"
        )
    }

    public static func hits(numbers: [Int], actual: [Int]) -> Int {
        numbers.filter { actual.contains($0) }.count
    }

    /// 采样只依赖冻结的形态/规则/种子；实际开奖仅用于打分。
    public static func baseline(
        rules: CandidateRules,
        seed: Int64,
        draw: LotteryRecord,
        constrained: Bool,
        check: CancellationCheck = noCancellationCheck
    ) throws -> BaselineResult {
        var rng = SeededRandomNumberGenerator(seed: seed)
        var samples = 0
        var red = 0.0
        var blue = 0.0
        let limit = constrained ? 4096 : 64
        let redRange = Array(rules.type.redRange)
        let blueRange: [Int] = rules.type.maxBlueNumber >= 1 ? Array(1...rules.type.maxBlueNumber) : []

        for _ in 0..<limit {
            try checkNotCancelled(check)
            if samples == 64 { break }
            let reds: [Int]
            if rules.type.allowDuplicateRed {
                var picked: [Int] = []
                for _ in 0..<rules.redCount {
                    picked.append(redRange[rng.nextInt(upperBound: redRange.count)])
                }
                reds = picked
            } else {
                reds = Array(redRange.shuffled(using: &rng).prefix(rules.redCount))
            }
            let blues = Array(blueRange.shuffled(using: &rng).prefix(rules.blueCount))
            if constrained && rules.rejection(reds: reds, blues: blues) != nil { continue }
            red += Double(hits(numbers: reds, actual: draw.redBalls))
            blue += Double(hits(numbers: blues, actual: draw.blueBalls))
            samples += 1
        }

        return BaselineResult(
            red: samples == 0 ? nil : red / Double(samples),
            blue: samples == 0 ? nil : blue / Double(samples),
            samples: samples
        )
    }
}

/// 自适应策略权重：证据不足时保持均匀分布，证据充分时按受限步长调整。
public enum AdaptivePolicyEngine {

    public static func uniform(families: [String]) -> OrderedMap<String, Double> {
        let value = 1.0 / Double(families.count)
        var result = OrderedMap<String, Double>()
        for family in families {
            result[family] = value
        }
        return result
    }

    /// 分数是按期归一化后的超额命中数（[-2,2]），不是独立注样本。
    public static func proposed(scores: [String: [Double]], families: [String]) -> OrderedMap<String, Double> {
        var evidence = OrderedMap<String, Double>()
        for name in families {
            let values = scores[name] ?? []
            if values.count < 30 {
                evidence[name] = 0.0
            } else {
                let mean = values.reduce(0.0, +) / Double(values.count)
                let margin = 4.0 * sqrt(log(2.0 * Double(families.count) / 0.05) / (2.0 * Double(values.count)))
                evidence[name] = max(0.0, mean - margin)
            }
        }

        var transformed = OrderedMap<String, Double>()
        for (name, value) in evidence {
            transformed[name] = exp(min(2.0, value))
        }
        let total = transformed.values.reduce(0.0, +)

        var result = OrderedMap<String, Double>()
        for (name, value) in transformed {
            result[name] = 0.1 + (1.0 - 0.1 * Double(families.count)) * value / total
        }
        return result
    }

    public static func bounded(
        previous: OrderedMap<String, Double>,
        target: OrderedMap<String, Double>
    ) -> OrderedMap<String, Double> {
        // 凸组合步长保证归一化与探索度，并把每次变化限制在 5 个百分点以内。
        var maxDelta = 0.0
        for name in target.keys {
            let delta = abs((target[name] ?? 0) - (previous[name] ?? 0))
            if delta > maxDelta { maxDelta = delta }
        }
        let step = maxDelta <= 0.05 ? 1.0 : 0.05 / maxDelta

        var result = OrderedMap<String, Double>()
        for (name, value) in target {
            let base = previous[name] ?? 0
            result[name] = base + (value - base) * step
        }
        return result
    }
}
