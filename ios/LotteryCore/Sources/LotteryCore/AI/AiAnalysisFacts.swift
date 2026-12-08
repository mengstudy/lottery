import Foundation

public struct AiAnalysisFacts: Equatable {
    public let analysis: IssueAnalysis
    public let windowContext: AiWindowContext?

    public init(analysis: IssueAnalysis, windowContext: AiWindowContext? = nil) {
        self.analysis = analysis
        self.windowContext = windowContext
    }
}

/// 所有事实都来自同一份本地留存历史；可选截止期号仅用于离线历史回测。
public enum AiAnalysisFactsBuilder {

    public static func prepare(
        type: LotteryType,
        records: [LotteryRecord],
        targetIssue: String,
        options: AiWindowOptions,
        cutoffIssue: String? = nil,
        checkCancelled: CancellationCheck = noCancellationCheck
    ) throws -> AiAnalysisFacts {
        // 5~12 位纯数字期号必能放进 Int64，与 Kotlin 的 BigInteger 键等价。
        func issueValue(_ issue: String) -> Int64? {
            guard (5...12).contains(issue.utf16.count), NumberFormat.isDigits(issue) else { return nil }
            return Int64(issue)
        }

        var cutoff: Int64? = nil
        if let cutoffIssue {
            guard let value = issueValue(cutoffIssue) else { throw RuleViolation("分析截止期号无效") }
            cutoff = value
        }

        var filtered: [LotteryRecord] = []
        for record in records {
            try checkNotCancelled(checkCancelled)
            guard let issue = issueValue(record.issue) else {
                filtered.append(record)
                continue
            }
            if let cutoff, issue > cutoff { continue }
            filtered.append(record)
        }

        var valid: [LotteryRecord] = []
        for record in filtered {
            let ballsOk = record.redBalls.count == type.redCount
                && (type.allowDuplicateRed || Set(record.redBalls).count == type.redCount)
                && record.redBalls.allSatisfy { type.redRange.contains($0) }
                && record.blueBalls.count == type.blueCount
                && Set(record.blueBalls).count == type.blueCount
                && record.blueBalls.allSatisfy { inBlueRange($0, type.maxBlueNumber) }
            if issueValue(record.issue) != nil && ballsOk { valid.append(record) }
        }

        var byIssue = OrderedMap<Int64, [LotteryRecord]>()
        for record in valid {
            guard let key = issueValue(record.issue) else { continue }
            byIssue[key] = (byIssue[key] ?? []) + [record]
        }
        for group in byIssue.values {
            try checkNotCancelled(checkCancelled)
            guard let first = group.first else { continue }
            let sameReds: Bool
            if type.keepRedOrder {
                sameReds = group.allSatisfy { $0.redBalls == first.redBalls }
            } else {
                sameReds = group.allSatisfy { Set($0.redBalls) == Set(first.redBalls) }
            }
            try requireRule(
                sameReds && group.allSatisfy { Set($0.blueBalls) == Set(first.blueBalls) },
                "同一期号存在不同开奖号码"
            )
        }

        let asc = byIssue.pairs
            .sorted { $0.key < $1.key }
            .compactMap { pair -> LotteryRecord? in
                guard let first = pair.value.first else { return nil }
                return LotteryRecord(
                    issue: first.issue,
                    drawDate: first.drawDate,
                    redBalls: Array(first.redBalls),
                    blueBalls: Array(first.blueBalls),
                    region: first.region,
                    hasFuyunPrize: first.hasFuyunPrize
                )
            }

        guard let latest = asc.last else { throw RuleViolation("没有有效开奖记录，请先同步数据") }
        if let cutoff {
            try requireRule(issueValue(latest.issue) == cutoff, "找不到指定分析截止期")
        }
        if !targetIssue.isBlankText {
            guard let target = issueValue(targetIssue) else { throw RuleViolation("目标期号无效") }
            guard let latestValue = issueValue(latest.issue) else { throw RuleViolation("目标期号无效") }
            try requireRule(
                latestValue < target,
                "统计截止期必须早于目标期，不能使用目标期或之后的开奖数据"
            )
        }
        try checkNotCancelled(checkCancelled)

        // 只需要开奖前的最新遗漏状态，避免为每期历史保留一张映射。
        var redMissing = [Int](repeating: 0, count: type.maxRedNumber + 1)
        var blueMissing = [Int](repeating: 0, count: type.maxBlueNumber + 1)
        if asc.count >= 2 {
            for index in 0..<(asc.count - 1) {
                try checkNotCancelled(checkCancelled)
                let redSet = Set(asc[index].redBalls)
                let blueSet = Set(asc[index].blueBalls)
                for number in type.redRange {
                    redMissing[number] = redSet.contains(number) ? 0 : redMissing[number] + 1
                }
                if type.maxBlueNumber >= 1 {
                    for number in 1...type.maxBlueNumber {
                        blueMissing[number] = blueSet.contains(number) ? 0 : blueMissing[number] + 1
                    }
                }
            }
        }

        var redMap = OrderedMap<Int, Int>()
        for number in type.redRange { redMap[number] = redMissing[number] }
        var blueMap = OrderedMap<Int, Int>()
        if type.maxBlueNumber >= 1 {
            for number in 1...type.maxBlueNumber { blueMap[number] = blueMissing[number] }
        }
        let missing = MissingStat(issue: latest.issue, redMissing: redMap, blueMissing: blueMap)
        try checkNotCancelled(checkCancelled)

        let analysis = LotteryAnalysisEngine.analyze(record: latest, missingStat: missing, type: type)
        var window: AiWindowContext? = nil
        if options.enabled && type.supportsWindowStrategy {
            let stats = try WindowStrategyEngine.analyze(
                type: type,
                records: filtered,
                periods: options.periods,
                checkCancelled: checkCancelled
            )
            window = AiWindowContext(stats: stats, strategy: options.strategy)
        }
        try checkNotCancelled(checkCancelled)
        return AiAnalysisFacts(analysis: analysis, windowContext: window)
    }

    /// Kotlin `(1..maxBlueNumber)` 在 maxBlueNumber 为 0 时是空区间；Swift 不允许构造 `1...0`。
    private static func inBlueRange(_ value: Int, _ maxBlueNumber: Int) -> Bool {
        maxBlueNumber >= 1 && (1...maxBlueNumber).contains(value)
    }
}
