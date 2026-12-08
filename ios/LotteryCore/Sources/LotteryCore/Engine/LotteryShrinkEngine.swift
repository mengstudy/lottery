import Foundation

/// 复式缩水与旋转矩阵保奖计算引擎
public enum LotteryShrinkEngine {

    /// 旋转矩阵计算内部结果
    private struct WheelCoverageResult {
        let bets: [[Int]]
        let isComplete: Bool
        let coverageRatio: Float
    }

    /// 执行全量复式展开、条件过滤与旋转矩阵保奖缩水
    public static func executeShrink(
        selectedBalls: [Int],
        type: LotteryType,
        config: ShrinkFilterConfig,
        lastDrawReds: Set<Int> = [],
        historyRedSets: Set<Set<Int>> = [],
        checkCancellation: CancellationCheck = noCancellationCheck
    ) throws -> ShrinkResult {
        try checkNotCancelled(checkCancellation)
        let startTime = nowMs()
        let distinctPool = Array(Set(selectedBalls)).sorted()

        // 快乐8根据玩法配置动态取码(选一至选十)，组选3至少需2码，其它彩种按红球数
        let k: Int
        if type == .KL8 {
            k = config.kl8PlayType.pickCount
        } else if type.isDigit3Type && config.digit3PlayType == .GROUP_3 {
            k = 2
        } else {
            k = type.redCount
        }
        let titleText: String
        if type == .KL8 {
            titleText = "快乐8[\(config.kl8PlayType.title)]"
        } else if type.isDigit3Type {
            titleText = "\(type.title)[\(config.digit3PlayType.title)]"
        } else {
            titleText = type.title
        }

        // 1. 底池最少选号数校验
        if distinctPool.count < k {
            return ShrinkResult(
                selectedBalls: distinctPool,
                originalTotalBets: 0,
                filteredBets: [],
                filteredCount: 0,
                shrinkRatio: 0,
                originalCost: 0,
                filteredCost: 0,
                executionTimeMs: nowMs() - startTime,
                isStrictGuaranteed: false,
                coverageRatio: 0,
                warningMessage: "选号池号码不足：\(titleText) 至少需要选择 \(k) 个红球"
            )
        }

        // 2. 底池规模上限限制 (防 OOM 内存溢出安全熔断)
        let maxPoolSize: Int
        switch type {
        case .SSQ:
            maxPoolSize = 16 // C(16, 6) = 8,008
        case .DLT:
            maxPoolSize = 16 // C(16, 5) = 4,368
        case .KL8:
            maxPoolSize = 14 // C(14, 10) = 1,001 (安全控制贪心保奖计算在秒级内完成)
        case .FC3D, .PL3, .PL5:
            maxPoolSize = 10 // 0~9 共 10 码
        }
        if distinctPool.count > maxPoolSize {
            return ShrinkResult(
                selectedBalls: distinctPool,
                originalTotalBets: 0,
                filteredBets: [],
                filteredCount: 0,
                shrinkRatio: 0,
                originalCost: 0,
                filteredCost: 0,
                executionTimeMs: nowMs() - startTime,
                isStrictGuaranteed: false,
                coverageRatio: 0,
                warningMessage: "选号池超出安全上限：\(titleText) 最多支持选 \(maxPoolSize) 码，以防止组合数过大造成内存耗尽！"
            )
        }

        // 3. 生成全复式注数组合 (支持协同取消)
        let allCombinations: [[Int]]
        if type.isDigit3Type && config.digit3PlayType == .GROUP_3 {
            var group: [[Int]] = []
            for i in distinctPool.indices {
                for j in (i + 1)..<distinctPool.count {
                    try checkNotCancelled(checkCancellation)
                    let a = distinctPool[i]
                    let b = distinctPool[j]
                    group.append([a, a, b])
                    group.append([a, b, b])
                }
            }
            allCombinations = group
        } else {
            allCombinations = try generateCombinations(pool: distinctPool, k: k, checkCancellation: checkCancellation)
        }
        let originalTotal = allCombinations.count

        // 4. 多维度形态条件过滤
        let conditionFiltered = allCombinations.filter { bet in
            passesConditions(
                bet: bet,
                config: config,
                lastDrawReds: lastDrawReds,
                historyRedSets: historyRedSets
            )
        }

        // 核心修复：若条件过滤结果为空，直接返回无符合条件方案，严禁私自退回到未过滤集合！
        if conditionFiltered.isEmpty {
            return ShrinkResult(
                selectedBalls: distinctPool,
                originalTotalBets: originalTotal,
                filteredBets: [],
                filteredCount: 0,
                shrinkRatio: 100,
                originalCost: originalTotal * 2,
                filteredCost: 0,
                executionTimeMs: nowMs() - startTime,
                isStrictGuaranteed: false,
                coverageRatio: 0,
                warningMessage: "所选过滤条件过于苛刻，无任何组合满足条件"
            )
        }

        // 5. 旋转矩阵保奖缩水 (Wheeling System)
        var isStrictGuaranteed = true
        var coverageRatio: Float = 100
        var warningMsg: String? = nil
        let finalBets: [[Int]]
        switch config.wheelMode {
        case .NONE:
            finalBets = conditionFiltered
        case .WHEEL_MATCH_MINUS_1:
            let wheelResult = try applyGreedyCoveringWheel(
                candidateBets: conditionFiltered,
                pool: distinctPool,
                guaranteeM: max(1, k - 1),
                checkCancellation: checkCancellation
            )
            isStrictGuaranteed = wheelResult.isComplete
            coverageRatio = wheelResult.coverageRatio
            if !wheelResult.isComplete {
                warningMsg = brokenGuaranteeWarning(coverageRatio)
            }
            finalBets = wheelResult.bets
        case .WHEEL_MATCH_MINUS_2:
            let wheelResult = try applyGreedyCoveringWheel(
                candidateBets: conditionFiltered,
                pool: distinctPool,
                guaranteeM: max(1, k - 2),
                checkCancellation: checkCancellation
            )
            isStrictGuaranteed = wheelResult.isComplete
            coverageRatio = wheelResult.coverageRatio
            if !wheelResult.isComplete {
                warningMsg = brokenGuaranteeWarning(coverageRatio)
            }
            finalBets = wheelResult.bets
        }

        let filteredCount = finalBets.count
        let shrinkRatio: Float = originalTotal > 0
            ? Float(originalTotal - filteredCount) / Float(originalTotal) * 100
            : 0

        return ShrinkResult(
            selectedBalls: distinctPool,
            originalTotalBets: originalTotal,
            filteredBets: finalBets,
            filteredCount: filteredCount,
            shrinkRatio: shrinkRatio,
            originalCost: originalTotal * 2,
            filteredCost: filteredCount * 2,
            executionTimeMs: nowMs() - startTime,
            isStrictGuaranteed: isStrictGuaranteed,
            coverageRatio: coverageRatio,
            warningMessage: warningMsg
        )
    }

    /// 递归组合生成
    public static func generateCombinations(
        pool: [Int],
        k: Int,
        checkCancellation: CancellationCheck = noCancellationCheck
    ) throws -> [[Int]] {
        var result: [[Int]] = []
        var current: [Int] = []
        var count = 0

        func backtrack(start: Int) throws {
            if current.count == k {
                result.append(current)
                count += 1
                if count % 1000 == 0 {
                    try checkNotCancelled(checkCancellation)
                }
                return
            }
            for index in start..<pool.count {
                current.append(pool[index])
                try backtrack(start: index + 1)
                current.removeLast()
            }
        }

        try backtrack(start: 0)
        return result
    }

    /// 单注条件校验
    private static func passesConditions(
        bet: [Int],
        config: ShrinkFilterConfig,
        lastDrawReds: Set<Int>,
        historyRedSets: Set<Set<Int>>
    ) -> Bool {
        // 1. 和值过滤
        if config.enableSumFilter {
            let sum = bet.reduce(0, +)
            if sum < config.sumMin || sum > config.sumMax { return false }
        }

        // 2. 奇偶比过滤
        if config.enableOddEvenFilter {
            let oddCount = bet.filter { $0 % 2 != 0 }.count
            if !config.allowedOddCounts.contains(oddCount) { return false }
        }

        // 3. 连号对数过滤
        if config.enableConsecutiveFilter {
            var consecutivePairs = 0
            if bet.count >= 2 {
                for index in 0..<(bet.count - 1) where bet[index + 1] - bet[index] == 1 {
                    consecutivePairs += 1
                }
            }
            if !config.allowedConsecutiveCounts.contains(consecutivePairs) { return false }
        }

        // 4. 同尾号组数过滤
        if config.enableSameTailFilter {
            let tailGroups = Dictionary(grouping: bet) { $0 % 10 }
            let hasSameTail = tailGroups.values.contains { $0.count >= 2 }
            if config.requireSameTail && !hasSameTail { return false }
            if !config.requireSameTail && hasSameTail { return false }
        }

        // 5. 跨度过滤
        if config.enableSpanFilter && bet.count >= 2 {
            let span = bet[bet.count - 1] - bet[0]
            if span < config.spanMin || span > config.spanMax { return false }
        }

        // 6. 上期重号个数过滤
        if config.enableRepeatFilter && !lastDrawReds.isEmpty {
            let repeatCount = bet.filter { lastDrawReds.contains($0) }.count
            if !config.allowedRepeatCounts.contains(repeatCount) { return false }
        }

        // 7. 排除历史一等奖开出组合
        if config.enableExcludeHistory && !historyRedSets.isEmpty {
            if historyRedSets.contains(Set(bet)) { return false }
        }

        return true
    }

    /// 基于贪心子集覆盖算法 (Greedy Set Cover) 的旋转矩阵保奖计算
    /// 并精确返回是否完全达成保奖及实际覆盖率
    private static func applyGreedyCoveringWheel(
        candidateBets: [[Int]],
        pool: [Int],
        guaranteeM: Int,
        checkCancellation: CancellationCheck = noCancellationCheck
    ) throws -> WheelCoverageResult {
        if candidateBets.isEmpty { return WheelCoverageResult(bets: [], isComplete: false, coverageRatio: 0) }

        try checkNotCancelled(checkCancellation)
        // 1. 生成大底中所有大小为 guaranteeM 的目标子集
        let allSubsetsM = try generateCombinations(pool: pool, k: guaranteeM, checkCancellation: checkCancellation)
        if allSubsetsM.isEmpty { return WheelCoverageResult(bets: candidateBets, isComplete: true, coverageRatio: 100) }

        let totalSubsets = allSubsetsM.count
        var uncoveredSubsets = Set(0..<totalSubsets)

        // 2. 预计算每个候选注所能覆盖的子集索引
        var subsetToIndex: [[Int]: Int] = [:]
        subsetToIndex.reserveCapacity(totalSubsets)
        for (index, subset) in allSubsetsM.enumerated() {
            subsetToIndex[subset] = index
        }
        var betCoverageMap: [Set<Int>] = []
        betCoverageMap.reserveCapacity(candidateBets.count)
        var betCounter = 0
        for bet in candidateBets {
            let subOfBet = try generateCombinations(pool: bet, k: guaranteeM, checkCancellation: checkCancellation)
            var coveredIndices = Set<Int>()
            for subset in subOfBet {
                if let index = subsetToIndex[subset] { coveredIndices.insert(index) }
            }
            betCoverageMap.append(coveredIndices)
            betCounter += 1
            if betCounter % 500 == 0 {
                try checkNotCancelled(checkCancellation)
            }
        }

        var selectedBets: [[Int]] = []
        // 候选注索引必须按升序遍历：Kotlin 的 LinkedHashSet 是插入序，Swift 的 Set 迭代序不稳定。
        var availableBetIndices = Array(0..<candidateBets.count)

        // 3. 贪心迭代：每次选取能够覆盖未覆盖子集最多的注 (每轮循环检查取消探针)
        var outerRound = 0
        while !uncoveredSubsets.isEmpty && !availableBetIndices.isEmpty {
            outerRound += 1
            if outerRound % 10 == 0 {
                try checkNotCancelled(checkCancellation)
            }
            var bestBetIndex = -1
            var maxGain = 0
            var innerCheck = 0
            for betIndex in availableBetIndices {
                innerCheck += 1
                if innerCheck % 2000 == 0 {
                    try checkNotCancelled(checkCancellation)
                }
                var gain = 0
                for subIndex in betCoverageMap[betIndex] where uncoveredSubsets.contains(subIndex) {
                    gain += 1
                }
                if gain > maxGain {
                    maxGain = gain
                    bestBetIndex = betIndex
                }
            }

            if bestBetIndex == -1 || maxGain == 0 {
                // 剩余子集无法被当前候选集合覆盖（发生破保）
                break
            }

            selectedBets.append(candidateBets[bestBetIndex])
            availableBetIndices.removeAll { $0 == bestBetIndex }
            uncoveredSubsets.subtract(betCoverageMap[bestBetIndex])
        }

        let coveredCount = totalSubsets - uncoveredSubsets.count
        let coverageRatio: Float = totalSubsets > 0 ? Float(coveredCount) / Float(totalSubsets) * 100 : 100
        return WheelCoverageResult(
            bets: selectedBets,
            isComplete: uncoveredSubsets.isEmpty,
            coverageRatio: coverageRatio
        )
    }

    private static func brokenGuaranteeWarning(_ coverageRatio: Float) -> String {
        "⚠️ 因过滤条件剔除了部分组合，旋转矩阵已破保 (实际保奖覆盖率: \(NumberFormat.fixed(Double(coverageRatio), fractionDigits: 1))%)"
    }

    private static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}
