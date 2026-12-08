import Foundation

public enum LotteryBetGenerator {

    /// 机选单注。Android 端使用 `kotlin.random.Random.Default`（不可复现），这里同样使用系统随机源。
    public static func generate(
        type: LotteryType,
        analysis: IssueAnalysis?,
        digit3PlayType: Digit3PlayType = .DIRECT
    ) -> GeneratedLotteryBet {
        let matching = analysis?.lotteryType == type ? analysis : nil
        let hotPool = (matching?.hotNumbers ?? []).shuffled()
        let warmPool = (matching?.warmNumbers ?? []).shuffled()
        let coldPool = (matching?.coldNumbers ?? []).shuffled()
        var pickedReds: [Int] = []
        switch type {
        case .SSQ:
            // 双色球6红：3热 + 2温 + 1冷
            pickedReds.append(contentsOf: hotPool.prefix(3))
            pickedReds.append(contentsOf: warmPool.prefix(2))
            pickedReds.append(contentsOf: coldPool.prefix(1))
        case .DLT:
            // 大乐透5红：2热 + 2温 + 1冷
            pickedReds.append(contentsOf: hotPool.prefix(2))
            pickedReds.append(contentsOf: warmPool.prefix(2))
            pickedReds.append(contentsOf: coldPool.prefix(1))
        case .KL8:
            // 快乐8选十：5热 + 3温 + 2冷
            pickedReds.append(contentsOf: hotPool.prefix(5))
            pickedReds.append(contentsOf: warmPool.prefix(3))
            pickedReds.append(contentsOf: coldPool.prefix(2))
        case .FC3D, .PL3:
            var weightedPool = hotPool + hotPool + warmPool + Array(type.redRange)
            if weightedPool.isEmpty { weightedPool = Array(type.redRange) }
            switch digit3PlayType {
            case .DIRECT, .TONG_XUAN:
                for _ in 0..<3 {
                    pickedReds.append(weightedPool.randomElement()!)
                }
                return GeneratedLotteryBet(redBalls: pickedReds, blueBalls: [])
            case .GROUP_3, .BAO_XUAN_3:
                let first = weightedPool.randomElement()!
                var secondPool = weightedPool.filter { $0 != first }
                if secondPool.isEmpty { secondPool = Array(type.redRange).filter { $0 != first } }
                let second = secondPool.randomElement()!
                let res = [first, first, second]
                return GeneratedLotteryBet(
                    redBalls: digit3PlayType == .BAO_XUAN_3 ? res.shuffled() : res.sorted(),
                    blueBalls: []
                )
            case .GROUP_6, .BAO_XUAN_6:
                var distinctPool: [Int] = []
                while distinctPool.count < 3 {
                    let candidate = weightedPool.randomElement()!
                    if !distinctPool.contains(candidate) { distinctPool.append(candidate) }
                }
                return GeneratedLotteryBet(
                    redBalls: digit3PlayType == .BAO_XUAN_6 ? distinctPool.shuffled() : distinctPool.sorted(),
                    blueBalls: []
                )
            case .ONE_D:
                let pos = Int.random(in: 0...2)
                var list = [-1, -1, -1]
                list[pos] = weightedPool.randomElement()!
                return GeneratedLotteryBet(redBalls: list, blueBalls: [])
            case .GUESS_1D:
                return GeneratedLotteryBet(redBalls: [weightedPool.randomElement()!], blueBalls: [])
            case .TWO_D:
                let skipPos = Int.random(in: 0...2)
                let list = (0..<3).map { index -> Int in
                    index == skipPos ? -1 : weightedPool.randomElement()!
                }
                return GeneratedLotteryBet(redBalls: list, blueBalls: [])
            case .GUESS_2D:
                let pair = [weightedPool.randomElement()!, weightedPool.randomElement()!].sorted()
                return GeneratedLotteryBet(redBalls: pair, blueBalls: [])
            case .SUM:
                let sum = weightedPool.randomElement()! + weightedPool.randomElement()! + weightedPool.randomElement()!
                return GeneratedLotteryBet(redBalls: [min(max(sum, 0), 27)], blueBalls: [])
            case .GUESS_BIG_SMALL, .GUESS_ODD_EVEN:
                return GeneratedLotteryBet(redBalls: [Int.random(in: 0...1)], blueBalls: [])
            case .GUESS_THREE_SAME, .TRACTOR:
                return GeneratedLotteryBet(redBalls: [1], blueBalls: [])
            }
        case .PL5:
            // 数字排列型按位生成：允许重复，保留位序
            var weightedPool = hotPool + hotPool + warmPool + Array(type.redRange)
            if weightedPool.isEmpty { weightedPool = Array(type.redRange) }
            for _ in 0..<type.redCount {
                pickedReds.append(weightedPool.randomElement()!)
            }
            return GeneratedLotteryBet(redBalls: pickedReds, blueBalls: [])
        }

        var unique: [Int] = []
        for ball in pickedReds where type.redRange.contains(ball) && !unique.contains(ball) {
            unique.append(ball)
        }
        pickedReds = unique
        // 补足所需红球个数
        let targetRedCount = type == .KL8 ? 10 : type.redCount
        while pickedReds.count < targetRedCount {
            let remain = Array(type.redRange).filter { !pickedReds.contains($0) }
            if !remain.isEmpty {
                pickedReds.append(remain.randomElement()!)
            } else {
                break
            }
        }

        // 蓝球随机生成
        var pickedBlues: [Int] = []
        switch type {
        case .SSQ:
            // 双色球 1 个蓝球 (1-16)
            pickedBlues.append(Int.random(in: 1...16))
        case .DLT:
            // 大乐透 2 个蓝球 (1-12，不重复)
            let bluePool = Array(1...12).shuffled()
            pickedBlues.append(contentsOf: bluePool.prefix(2))
        case .KL8, .FC3D, .PL3, .PL5:
            // 无蓝球
            break
        }

        return GeneratedLotteryBet(
            redBalls: pickedReds.sorted(),
            blueBalls: pickedBlues.sorted()
        )
    }
}
