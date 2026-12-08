import Foundation

/// 窗口频次提示词：只描述本地样本统计与用户策略偏好，绝不把频次说成下期概率。
public enum AiWindowPrompt {
    public static func build(_ context: AiWindowContext) -> String {
        let stats = context.stats
        var output = ""
        func line(_ text: String) { output += text + "\n" }

        line("【客观开奖频次：本地统计，非他人购买频次，非当前遗漏】")
        line("彩种=\(stats.type.title)；请求=\(stats.requestedPeriods)期；有效=\(stats.sampleCount)期；起止=\(stats.firstIssue)~\(stats.lastIssue)；排除无效/重复=\(stats.excludedCount)条。")
        line("红/前区号码:出现期数=" + stats.redFrequency.pairs.map { "\($0.key):\($0.value)" }.joined(separator: ","))
        line("蓝/后区号码:出现期数=" + stats.blueFrequency.pairs.map { "\($0.key):\($0.value)" }.joined(separator: ","))
        line("红/前区高频前8=" + stats.ranked().prefix(8).map(String.init).joined(separator: ","))
        line("红/前区低频前8=" + stats.ranked(cold: true).prefix(8).map(String.init).joined(separator: ","))
        line("同频按号码升序排列，不代表同频号码存在优劣。")
        line(
            "红/前区和值：均值=\(NumberFormat.fixed(stats.sumMean, fractionDigits: 2))，"
                + "中位数=\(NumberFormat.fixed(stats.sumMedian, fractionDigits: 2))，"
                + "样本标准差=\(NumberFormat.fixed(stats.sumStdDev, fractionDigits: 2))"
        )
        line("和值区间:期数=" + stats.sumHistogram.pairs.map { "\($0.key)~\($0.key + 19):\($0.value)" }.joined(separator: ","))
        line("红/前区奇数个数:期数=" + stats.oddHistogram.pairs.map { "\($0.key):\($0.value)" }.joined(separator: ","))
        line("红/前区连号相邻对数:期数=" + stats.consecutiveHistogram.pairs.map { "\($0.key):\($0.value)" }.joined(separator: ","))
        line("以上是样本描述，不能当作下一期概率或声称提高胜率。不要自行重算或虚构统计。")
        line("【用户历史频次策略】\(context.strategy.title)")
        line(strategyText(context.strategy, stats.type))
        line("仅生成合法单注，不得输出复式池；范围、数量、去重和上述硬约束将由本地核验。")
        return output
    }

    private static func strategyText(_ strategy: WindowStrategy, _ type: LotteryType) -> String {
        switch strategy {
        case .BALANCED:
            return "软偏好：参考高低频搭配，并兼顾遗漏和用户意图，不强制固定比例。"
        case .HOT:
            return "软偏好：适当偏重窗口出现次数较高的号码，不强制从前几名中选。"
        case .COLD:
            return "软偏好：适当偏重低频或零频号码，不把低频解释为即将补出。"
        case .CONSECUTIVE:
            return "硬约束：每注红/前区至少包含一对相邻号码；蓝/后区不要求连号。"
        case .SEGMENT:
            let zones = segmentZones(type.maxRedNumber)
            let zonesText = zones.map { "\($0.first!)~\($0.last!)" }.joined(separator: "、")
            return "硬约束：红/前区分三区=" + zonesText
                + "，每注三区选号数量最大值与最小值相差不超过1；蓝/后区无此配额。"
        }
    }

    /// 与 Kotlin `(1..max).groupBy { (it - 1) * 3 / max }.values` 等价：按首次出现顺序分组。
    private static func segmentZones(_ maxRedNumber: Int) -> [[Int]] {
        guard maxRedNumber >= 1 else { return [] }
        var groups: [[Int]] = []
        var indexByZone: [Int: Int] = [:]
        for number in 1...maxRedNumber {
            let zone = (number - 1) * 3 / maxRedNumber
            if let index = indexByZone[zone] {
                groups[index].append(number)
            } else {
                indexByZone[zone] = groups.count
                groups.append([number])
            }
        }
        return groups
    }
}
