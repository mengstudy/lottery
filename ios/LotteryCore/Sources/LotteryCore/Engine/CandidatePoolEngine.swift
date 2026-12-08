import Foundation

/// 候选池生成：策略族加权、分区/连号/重叠口径与稳定种子。
/// 候选顺序与 baseline 顺序都是归档数据，必须在同一种子下完全可复现。
public enum CandidatePoolEngine {

    public static func generate(
        r: AiRecommendationRequest,
        limit: Int,
        seed: Int64,
        check: CancellationCheck = noCancellationCheck
    ) throws -> CandidateSelectionContext {
        try requireRule((1...20).contains(limit) && (1...20).contains(r.betCount), "Failed requirement.")
        let rules = CandidateRules.from(r: r)
        try rules.requireFeasible()

        var rng = SeededRandomNumberGenerator(seed: seed)
        let families = WindowStrategy.allCases.filter { $0 != .CONSECUTIVE || rules.redCount >= 2 }

        var weights = OrderedMap<WindowStrategy, Double>()
        for family in families {
            if let stored = r.memoryContext?.weights[family.rawValue], stored.isFinite, stored > 0 {
                weights[family] = stored
            } else {
                weights[family] = 1.0
            }
        }

        var frequency = OrderedMap<Int, Int>()
        let hotNumbers = r.analysis.hotNumbers
        let warmNumbers = r.analysis.warmNumbers
        for number in rules.type.redRange {
            if let stored = r.windowContext?.stats.redFrequency[number] {
                frequency[number] = stored
            } else if hotNumbers.contains(number) {
                frequency[number] = 2
            } else if warmNumbers.contains(number) {
                frequency[number] = 1
            } else {
                frequency[number] = 0
            }
        }
        let frequencyLookup = Dictionary(uniqueKeysWithValues: frequency.pairs.map { ($0.key, $0.value) })

        var blueFrequency = OrderedMap<Int, Int>()
        if rules.type.maxBlueNumber >= 1 {
            for number in 1...rules.type.maxBlueNumber {
                blueFrequency[number] = r.windowContext?.stats.blueFrequency[number] ?? 0
            }
        }
        let blueFrequencyLookup = Dictionary(uniqueKeysWithValues: blueFrequency.pairs.map { ($0.key, $0.value) })

        // 候选去重与顺序都依赖插入顺序，必须用 OrderedMap。
        var pool = OrderedMap<Pair<[Int], [Int]>, LocalCandidate>()

        func weighted(_ values: [Int], _ count: Int, _ freq: [Int: Int], _ cold: Bool, _ allowDup: Bool) throws -> [Int] {
            var remaining = values
            var out: [Int] = []
            let maxValue = freq.values.max() ?? 0
            for _ in 0..<count {
                try checkNotCancelled(check)
                let probabilities = remaining.map { value -> Int in
                    let hits = freq[value] ?? 0
                    return cold ? maxValue - hits + 1 : hits + 1
                }
                var ticket = rng.nextInt(upperBound: probabilities.reduce(0, +))
                var chosen = probabilities.count - 1
                for index in probabilities.indices {
                    ticket -= probabilities[index]
                    if ticket < 0 {
                        chosen = index
                        break
                    }
                }
                if allowDup {
                    out.append(remaining[chosen])
                } else {
                    out.append(remaining.remove(at: chosen))
                }
            }
            return out
        }

        func pick(strategy: WindowStrategy) throws -> [Int] {
            let all = frequency.keys
            let n = rules.redCount
            let digit3Play = rules.digit3PlayType
            let cold = strategy == .COLD
            if rules.type.isDigit3Type, let play = digit3Play, !play.usesThreeDigitPool {
                switch play {
                case .ONE_D:
                    var slots = [-1, -1, -1]
                    // 索引先于取号求值，与 Kotlin 的赋值求值顺序保持一致。
                    let index = rng.nextInt(upperBound: 3)
                    let pickedOne = try weighted(all, 1, frequencyLookup, cold, false)
                    slots[index] = pickedOne[0]
                    return slots
                case .GUESS_1D:
                    return try weighted(all, 1, frequencyLookup, cold, false)
                case .TWO_D:
                    let skip = rng.nextInt(upperBound: 3)
                    var slots: [Int] = []
                    for index in 0..<3 {
                        if index == skip {
                            slots.append(-1)
                        } else {
                            let pickedOne = try weighted(all, 1, frequencyLookup, cold, false)
                            slots.append(pickedOne[0])
                        }
                    }
                    return slots
                case .GUESS_2D:
                    return try weighted(all, 2, frequencyLookup, cold, true).sorted()
                case .SUM:
                    let picked3 = try weighted(all, 3, frequencyLookup, cold, true)
                    return [min(max(picked3.reduce(0, +), 0), 27)]
                case .GUESS_BIG_SMALL, .GUESS_ODD_EVEN:
                    return [rng.nextInt(upperBound: 2)]
                case .GUESS_THREE_SAME, .TRACTOR:
                    return [1]
                default:
                    return []
                }
            }

            let allowDup = rules.type.allowDuplicateRed
                && digit3Play != .GROUP_6
                && digit3Play != .BAO_XUAN_6
            var picked: [Int]
            if rules.type.isDigit3Type && (digit3Play == .GROUP_3 || digit3Play == .BAO_XUAN_3) {
                let pair = try weighted(all, 2, frequencyLookup, cold, false)
                picked = [pair[0], pair[0], pair[1]]
            } else {
                switch strategy {
                case .HOT:
                    picked = try weighted(all, n, frequencyLookup, false, allowDup)
                case .COLD:
                    picked = try weighted(all, n, frequencyLookup, true, allowDup)
                case .BALANCED:
                    let ranked = all.sorted { lhs, rhs in
                        let left = frequencyLookup[lhs] ?? 0
                        let right = frequencyLookup[rhs] ?? 0
                        if left != right { return left > right }
                        return lhs < rhs
                    }
                    let half = ranked.count / 2
                    picked = try weighted(Array(ranked.prefix(half)), (n + 1) / 2, frequencyLookup, false, allowDup)
                        + weighted(Array(ranked.dropFirst(half)), n / 2, frequencyLookup, true, allowDup)
                case .SEGMENT:
                    let zoneCount = r.lotteryType == .KL8 ? 4 : 3
                    let extras = Array(Array(0..<zoneCount).shuffled(using: &rng).prefix(n % zoneCount))
                    var result: [Int] = []
                    for zone in 0..<zoneCount {
                        let zoneNumbers = all.filter { (($0 - rules.type.minRedNumber) * zoneCount) / all.count == zone }
                        let take = n / zoneCount + (extras.contains(zone) ? 1 : 0)
                        result += Array(zoneNumbers.shuffled(using: &rng).prefix(take))
                    }
                    picked = result
                case .CONSECUTIVE:
                    let first = rng.nextInt(
                        lowerBound: rules.type.minRedNumber,
                        upperBound: rules.type.maxRedNumber
                    )
                    let rest = Array(
                        all.filter { $0 != first && $0 != first + 1 }
                            .shuffled(using: &rng)
                            .prefix(n - 2)
                    )
                    picked = [first, first + 1] + rest
                }
            }
            let keepOrder = rules.type.keepRedOrder && digit3Play?.isOrderInsensitive != true
            return keepOrder ? picked.shuffled(using: &rng) : picked.sorted()
        }

        let desired = max(limit, r.betCount)
        let maxOverlap: Int
        if r.lotteryType == .KL8 || r.lotteryType.isDigitType {
            maxOverlap = min(4, max(1, rules.redCount - 1))
        } else {
            maxOverlap = 4
        }
        var overlapBuckets: [Int: Int] = [:]

        for attempt in 0..<4000 {
            try checkNotCancelled(check)
            if pool.count >= desired { break }
            let strategy: WindowStrategy
            if attempt < families.count {
                strategy = families[attempt]
            } else {
                var ticket = rng.nextDouble() * weights.values.reduce(0.0, +)
                var chosenFamily: WindowStrategy? = nil
                for family in families {
                    ticket -= weights[family] ?? 0
                    if ticket < 0 {
                        chosenFamily = family
                        break
                    }
                }
                strategy = chosenFamily ?? families[families.count - 1]
            }
            let reds = try pick(strategy: strategy)
            let blues: [Int]
            if rules.blueCount == 0 {
                blues = []
            } else {
                blues = try weighted(
                    blueFrequency.keys,
                    rules.blueCount,
                    blueFrequencyLookup,
                    strategy == .COLD,
                    false
                ).sorted()
            }
            if rules.rejection(reds: reds, blues: blues) != nil { continue }
            let key = Pair(reds, blues)
            if pool.has(key) { continue }

            let zones = r.lotteryType == .KL8 ? 4 : 3
            let rangeSpan = rules.type.maxRedNumber - rules.type.minRedNumber + 1
            let overlaps = rules.otherPools.map { other in reds.filter { other.contains($0) }.count }
            let maxO = overlaps.max() ?? 0
            let bucketCap = (rules.fusion && !rules.otherPools.isEmpty)
                ? max(2, (desired + maxOverlap - 1) / maxOverlap)
                : desired
            if attempt < 3500
                && rules.fusion
                && !rules.otherPools.isEmpty
                && (overlapBuckets[maxO] ?? 0) >= bucketCap {
                continue
            }
            overlapBuckets[maxO] = (overlapBuckets[maxO] ?? 0) + 1

            let id = "C" + NumberFormat.pad(pool.count + 1, width: 3)
            let sortedValid = reds.filter { $0 >= 0 }.sorted()
            pool[key] = LocalCandidate(
                id: id,
                strategy: strategy.rawValue,
                reds: reds,
                blues: blues,
                sum: reds.filter { $0 >= 0 }.reduce(0, +),
                odd: reds.filter { $0 >= 0 && $0 % 2 != 0 }.count,
                zones: (0..<zones).map { zone in
                    reds.filter { $0 >= 0 && (($0 - rules.type.minRedNumber) * zones) / rangeSpan == zone }.count
                },
                consecutive: zip(sortedValid, sortedValid.dropFirst()).filter { pair in pair.1 == pair.0 + 1 }.count,
                heartOverlap: reds.filter { r.userSelection.contains($0) }.count,
                minOtherOverlap: overlaps.min() ?? 0,
                maxOtherOverlap: overlaps.max() ?? 0
            )
        }

        let minRequired = (rules.type.isDigit3Type && rules.digit3PlayType?.usesThreeDigitPool == false)
            ? 1
            : r.betCount
        try requireRule(
            pool.count >= minRequired,
            "当前约束只找到\(pool.count)组合法候选，不足\(minRequired)组；请调整收集号码、玩法或模式"
        )

        let candidates = pool.values
        var orderRng = SeededRandomNumberGenerator(seed: StableSeed.int64("\(seed):pool-baseline"))
        let order = candidates.map { $0.id }.shuffledElements(using: &orderRng)
        return CandidateSelectionContext(
            seed: seed,
            candidates: candidates,
            baselineOrder: order,
            basis: r.windowContext != nil ? "FREQUENCY" : "OMISSION"
        )
    }
}
