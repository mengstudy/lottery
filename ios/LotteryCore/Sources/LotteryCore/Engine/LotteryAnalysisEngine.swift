import Foundation

public enum LotteryAnalysisEngine {

    /// 计算所有历史期次的遗漏值。
    /// - Parameter ascRecords: 必须按开奖日期和期号升序排列的记录。
    /// - Returns: 期号 -> 开奖前遗漏快照。仅用于按键查询，不承载业务顺序。
    public static func calculateAllMissingStats(
        ascRecords: [LotteryRecord],
        type: LotteryType
    ) -> [String: MissingStat] {
        if ascRecords.isEmpty { return [:] }

        var redMissingCounter = OrderedMap<Int, Int>()
        for number in type.redRange { redMissingCounter[number] = 0 }
        var blueMissingCounter = OrderedMap<Int, Int>()
        if type.maxBlueNumber > 0 {
            for number in 1...type.maxBlueNumber { blueMissingCounter[number] = 0 }
        }

        var result: [String: MissingStat] = [:]
        result.reserveCapacity(ascRecords.count)

        for record in ascRecords {
            // 开奖前的遗漏快照
            let stat = MissingStat(
                issue: record.issue,
                redMissing: redMissingCounter,
                blueMissing: blueMissingCounter
            )
            result[record.issue] = stat

            // 更新红球遗漏：开出的号码重置为 0，未开出的号码 +1
            let drawnRedSet = Set(record.redBalls)
            for number in type.redRange {
                if drawnRedSet.contains(number) {
                    redMissingCounter[number] = 0
                } else {
                    redMissingCounter[number] = (redMissingCounter[number] ?? 0) + 1
                }
            }

            // 更新蓝球遗漏
            if type.maxBlueNumber > 0 {
                let drawnBlueSet = Set(record.blueBalls)
                for number in 1...type.maxBlueNumber {
                    if drawnBlueSet.contains(number) {
                        blueMissingCounter[number] = 0
                    } else {
                        blueMissingCounter[number] = (blueMissingCounter[number] ?? 0) + 1
                    }
                }
            }
        }

        return result
    }

    /// 单期深度分析
    public static func analyze(
        record: LotteryRecord,
        missingStat: MissingStat?,
        type: LotteryType
    ) -> IssueAnalysis {
        let redBalls = type.keepRedOrder ? record.redBalls : record.redBalls.sorted()
        let sortedReds = record.redBalls.sorted()
        let blueBalls = record.blueBalls.sorted()

        // 1. 奇偶比
        let oddCount = redBalls.filter { $0 % 2 != 0 }.count
        let evenCount = redBalls.count - oddCount
        let oddEvenRatio = "\(oddCount):\(evenCount)"

        // 2. 区间比
        let zoneRatio: String
        switch type {
        case .SSQ:
            let z1 = redBalls.filter { (1...11).contains($0) }.count
            let z2 = redBalls.filter { (12...22).contains($0) }.count
            let z3 = redBalls.filter { (23...33).contains($0) }.count
            zoneRatio = "\(z1):\(z2):\(z3)"
        case .DLT:
            let z1 = redBalls.filter { (1...12).contains($0) }.count
            let z2 = redBalls.filter { (13...24).contains($0) }.count
            let z3 = redBalls.filter { (25...35).contains($0) }.count
            zoneRatio = "\(z1):\(z2):\(z3)"
        case .KL8:
            let z1 = redBalls.filter { (1...20).contains($0) }.count
            let z2 = redBalls.filter { (21...40).contains($0) }.count
            let z3 = redBalls.filter { (41...60).contains($0) }.count
            let z4 = redBalls.filter { (61...80).contains($0) }.count
            zoneRatio = "\(z1):\(z2):\(z3):\(z4)"
        case .FC3D, .PL3, .PL5:
            let z1 = redBalls.filter { (0...2).contains($0) }.count
            let z2 = redBalls.filter { (3...6).contains($0) }.count
            let z3 = redBalls.filter { (7...9).contains($0) }.count
            zoneRatio = "\(z1):\(z2):\(z3)"
        }

        // 3. 和值与跨度
        let sumValue = redBalls.reduce(0, +)
        let spanValue = sortedReds.isEmpty ? 0 : sortedReds[sortedReds.count - 1] - sortedReds[0]

        // 4. 连号与同尾号
        var consecutivePairs: [String] = []
        if sortedReds.count >= 2 {
            for index in 0..<(sortedReds.count - 1) where sortedReds[index + 1] - sortedReds[index] == 1 {
                consecutivePairs.append("\(NumberFormat.two(sortedReds[index]))-\(NumberFormat.two(sortedReds[index + 1]))")
            }
        }

        var tailMap = OrderedMap<Int, [Int]>()
        for ball in redBalls {
            let tail = ball % 10
            tailMap[tail] = (tailMap[tail] ?? []) + [ball]
        }
        var sameTailPairs = OrderedMap<Int, [Int]>()
        for pair in tailMap.pairs where pair.value.count >= 2 {
            sameTailPairs[pair.key] = pair.value
        }

        // 5. 遗漏值详情
        let redMissing = missingStat?.redMissing ?? OrderedMap<Int, Int>()
        let blueMissing = missingStat?.blueMissing ?? OrderedMap<Int, Int>()
        let redMissingValues = redBalls.map { redMissing[$0] ?? 0 }
        let blueMissingValues = blueBalls.map { blueMissing[$0] ?? 0 }
        let maxRedMissing = redMissingValues.max() ?? 0
        let missingSum = redMissingValues.reduce(0, +)

        // 6. 开出号码遗漏分组 (0~9+)
        var currentDrawnGroups = OrderedMap<String, [Int]>()
        for (index, ball) in redBalls.enumerated() {
            let missing = index < redMissingValues.count ? redMissingValues[index] : 0
            let levelKey = missing >= 9 ? "9+" : String(missing)
            currentDrawnGroups[levelKey] = (currentDrawnGroups[levelKey] ?? []) + [ball]
        }

        // 7. 本期全盘 0~9+ 遗漏层级分布
        let allMissingGroups = calculateGroupLevels(
            missingMap: redMissing,
            numberRange: type.redRange,
            hitNumbers: redBalls
        )

        // 8. 下一期遗漏层级模拟预测 (本期开出置 0，未开出 +1)
        var simulatedNextMissing = OrderedMap<Int, Int>()
        let drawnRedSet = Set(redBalls)
        for number in type.redRange {
            if drawnRedSet.contains(number) {
                simulatedNextMissing[number] = 0
            } else {
                simulatedNextMissing[number] = (redMissing[number] ?? 0) + 1
            }
        }
        let nextSimulatedGroups = calculateGroupLevels(
            missingMap: simulatedNextMissing,
            numberRange: type.redRange,
            hitNumbers: [] // 下期预测无命中球
        )

        // 9. 冷温热分类
        var hotList: [Int] = []
        var warmList: [Int] = []
        var coldList: [Int] = []
        for number in type.redRange {
            let miss = redMissing[number] ?? 0
            if miss <= 4 {
                hotList.append(number)
            } else if (5...9).contains(miss) {
                warmList.append(number)
            } else {
                coldList.append(number)
            }
        }

        return IssueAnalysis(
            lotteryType: type,
            issue: record.issue,
            drawDate: record.drawDate,
            redBalls: redBalls,
            blueBalls: blueBalls,
            oddEvenRatio: oddEvenRatio,
            zoneRatio: zoneRatio,
            sumValue: sumValue,
            spanValue: spanValue,
            consecutivePairs: consecutivePairs,
            sameTailPairs: sameTailPairs,
            redMissingValues: redMissingValues,
            blueMissingValues: blueMissingValues,
            maxRedMissing: maxRedMissing,
            missingSum: missingSum,
            currentDrawnGroups: currentDrawnGroups,
            allMissingGroups: allMissingGroups,
            nextSimulatedGroups: nextSimulatedGroups,
            hotNumbers: hotList,
            warmNumbers: warmList,
            coldNumbers: coldList
        )
    }

    private static func calculateGroupLevels(
        missingMap: OrderedMap<Int, Int>,
        numberRange: ClosedRange<Int>,
        hitNumbers: [Int]
    ) -> [MissingGroupLevel] {
        let hitSet = Set(hitNumbers)
        let levelKeys = (0...8).map { String($0) } + ["9+"]
        var bucketMap = OrderedMap<String, [Int]>()
        for key in levelKeys { bucketMap[key] = [] }

        for number in numberRange {
            let miss = missingMap[number] ?? 0
            let key = miss >= 9 ? "9+" : String(miss)
            bucketMap[key] = (bucketMap[key] ?? []) + [number]
        }

        return levelKeys.map { level in
            let allInLevel = bucketMap[level] ?? []
            let hitInLevel = allInLevel.filter { hitSet.contains($0) }
            return MissingGroupLevel(
                level: level,
                allNumbers: allInLevel.sorted(),
                hitNumbers: hitInLevel.sorted()
            )
        }
    }

    /// 比对核验预测记录与实际开奖
    public static func verifyPrediction(
        prediction: PredictionRecord,
        actualDraw: LotteryRecord?
    ) -> PredictionVerificationResult {
        guard let actualDraw else {
            return PredictionVerificationResult(
                record: prediction,
                isDrawn: false,
                resultSummary: "⏳ 待开奖 (等待最新开奖数据更新)"
            )
        }

        let actualRedSet = Set(actualDraw.redBalls)
        let actualBlueSet = Set(actualDraw.blueBalls)

        let hitReds = Array(Set((prediction.redDanBalls + prediction.redBalls).filter { actualRedSet.contains($0) })).sorted()
        let hitBlues = Array(Set((prediction.blueDanBalls + prediction.blueBalls).filter { actualBlueSet.contains($0) })).sorted()

        let rCount = hitReds.count
        let bCount = hitBlues.count

        let draft = PredictionDraft(
            lotteryType: prediction.lotteryType,
            redBalls: prediction.redBalls,
            blueBalls: prediction.blueBalls,
            strategy: prediction.strategy,
            kind: prediction.kind,
            kl8PlayType: prediction.kl8PlayType,
            blueSource: prediction.blueSource,
            digit3PlayType: prediction.digit3PlayType,
            redDanBalls: prediction.redDanBalls,
            blueDanBalls: prediction.blueDanBalls,
            isDltAddition: prediction.isDltAddition
        )
        var invalid = false
        do {
            try PredictionRules.validate(draft)
        } catch {
            invalid = true
        }
        if !invalid
            && (prediction.lotteryType == .SSQ || prediction.lotteryType == .DLT)
            && (prediction.kind == .COMPOUND || prediction.kind == .DAN_TUO) {
            return verifySsqOrDltMultiBet(
                prediction: prediction,
                actualDraw: actualDraw,
                actualRedSet: actualRedSet,
                actualBlueSet: actualBlueSet,
                hitReds: hitReds,
                hitBlues: hitBlues
            )
        }
        if prediction.kind != .SINGLE || invalid {
            let reason: String
            switch prediction.kind {
            case .REFERENCE:
                reason = "参考池仅显示命中，不判定单注奖级"
            case .COMPOUND:
                reason = "复式池需展开为单注核验，不按单注判奖"
            case .DAN_TUO:
                reason = "胆拖方案校验未通过，无法算奖"
            case .LEGACY_UNCONFIRMED:
                reason = "旧记录类型待确认，仅显示命中"
            case .SINGLE:
                reason = "记录号码与玩法不匹配，无法判奖"
            }
            return PredictionVerificationResult(
                record: prediction,
                isDrawn: true,
                actualRecord: actualDraw,
                hitRedBalls: hitReds,
                hitBlueBalls: hitBlues,
                resultSummary: "\(reason)（命中 \(rCount)+\(bCount)）",
                isWon: false
            )
        }

        var summary = ""
        var isWon = false

        switch prediction.lotteryType {
        case .SSQ:
            if rCount == 6 && bCount == 1 {
                summary = "🎉 一等奖 (命中6红+1蓝)"; isWon = true
            } else if rCount == 6 && bCount == 0 {
                summary = "🎉 二等奖 (命中6红)"; isWon = true
            } else if rCount == 5 && bCount == 1 {
                summary = "🎉 三等奖 (命中5红+1蓝)"; isWon = true
            } else if (rCount == 5 && bCount == 0) || (rCount == 4 && bCount == 1) {
                summary = "✨ 四等奖 (命中 \(rCount)+\(bCount))"; isWon = true
            } else if (rCount == 4 && bCount == 0) || (rCount == 3 && bCount == 1) {
                summary = "✨ 五等奖 (命中 \(rCount)+\(bCount))"; isWon = true
            } else if bCount == 1 {
                summary = "✨ 六等奖 (命中蓝球)"; isWon = true
            } else if rCount == 3 && bCount == 0 && actualDraw.hasFuyunPrize {
                summary = "✨ 福运奖 (命中3红，单注5元)"; isWon = true
            } else {
                summary = "未中奖 (命中 \(rCount)+\(bCount))"
            }
        case .DLT:
            let addTag = prediction.isDltAddition ? "[追加]" : ""
            if rCount == 5 && bCount == 2 {
                summary = "🎉 一等奖\(addTag) (命中5+2)"; isWon = true
            } else if rCount == 5 && bCount == 1 {
                summary = "🎉 二等奖\(addTag) (命中5+1)"; isWon = true
            } else if (rCount == 5 && bCount == 0) || (rCount == 4 && bCount == 2) {
                summary = "🎉 三等奖 (命中 \(rCount)+\(bCount))"; isWon = true
            } else if rCount == 4 && bCount == 1 {
                summary = "✨ 四等奖 (命中4+1)"; isWon = true
            } else if (rCount == 4 && bCount == 0) || (rCount == 3 && bCount == 2) {
                summary = "✨ 五等奖 (命中 \(rCount)+\(bCount))"; isWon = true
            } else if (rCount == 3 && bCount == 1) || (rCount == 2 && bCount == 2) {
                summary = "✨ 六等奖 (命中 \(rCount)+\(bCount))"; isWon = true
            } else if (rCount == 3 && bCount == 0) || (rCount == 2 && bCount == 1)
                || (rCount == 1 && bCount == 2) || (rCount == 0 && bCount == 2) {
                summary = "✨ 七等奖 (命中 \(rCount)+\(bCount))"; isWon = true
            } else {
                summary = "未中奖 (命中 \(rCount)+\(bCount))"
            }
        case .KL8:
            // 快乐8根据单注红球选球数自动识别玩法 (选一至选十) 进行精准核验
            let pickedCount = prediction.redBalls.count
            switch pickedCount {
            case 10:
                switch rCount {
                case 10: summary = "🎉 选十中十！(浮动最高500万)"; isWon = true
                case 9: summary = "🎉 选十中九！(单注8000元)"; isWon = true
                case 8: summary = "✨ 选十中八！(单注720元)"; isWon = true
                case 7: summary = "✨ 选十中七！(单注80元)"; isWon = true
                case 6: summary = "✨ 选十中六！(单注5元)"; isWon = true
                case 5: summary = "✨ 选十中五！(单注3元)"; isWon = true
                case 0: summary = "✨ 选十中零！(全不中2元)"; isWon = true
                default: summary = "选十未中奖 (命中 \(rCount) 码)"
                }
            case 9:
                switch rCount {
                case 9: summary = "🎉 选九中九！(单注30万元)"; isWon = true
                case 8: summary = "🎉 选九中八！(单注2000元)"; isWon = true
                case 7: summary = "✨ 选九中七！(单注225元)"; isWon = true
                case 6: summary = "✨ 选九中六！(单注22元)"; isWon = true
                case 5: summary = "✨ 选九中五！(单注5元)"; isWon = true
                case 4: summary = "✨ 选九中四！(单注3元)"; isWon = true
                case 0: summary = "✨ 选九中零！(全不中2元)"; isWon = true
                default: summary = "选九未中奖 (命中 \(rCount) 码)"
                }
            case 8:
                switch rCount {
                case 8: summary = "🎉 选八中八！(单注5万元)"; isWon = true
                case 7: summary = "✨ 选八中七！(单注800元)"; isWon = true
                case 6: summary = "✨ 选八中六！(单注80元)"; isWon = true
                case 5: summary = "✨ 选八中五！(单注10元)"; isWon = true
                case 4: summary = "✨ 选八中四！(单注3元)"; isWon = true
                case 0: summary = "✨ 选八中零！(全不中2元)"; isWon = true
                default: summary = "选八未中奖 (命中 \(rCount) 码)"
                }
            case 7:
                switch rCount {
                case 7: summary = "🎉 选七中七！(单注8500元)"; isWon = true
                case 6: summary = "✨ 选七中六！(单注300元)"; isWon = true
                case 5: summary = "✨ 选七中五！(单注30元)"; isWon = true
                case 4: summary = "✨ 选七中四！(单注4元)"; isWon = true
                case 0: summary = "✨ 选七中零！(全不中2元)"; isWon = true
                default: summary = "选七未中奖 (命中 \(rCount) 码)"
                }
            case 6:
                switch rCount {
                case 6: summary = "🎉 选六中六！(单注2880元)"; isWon = true
                case 5: summary = "✨ 选六中五！(单注30元)"; isWon = true
                case 4: summary = "✨ 选六中四！(单注10元)"; isWon = true
                case 3: summary = "✨ 选六中三！(单注3元)"; isWon = true
                default: summary = "选六未中奖 (命中 \(rCount) 码)"
                }
            case 5:
                switch rCount {
                case 5: summary = "🎉 选五中五！(单注1000元)"; isWon = true
                case 4: summary = "✨ 选五中四！(单注20元)"; isWon = true
                case 3: summary = "✨ 选五中三！(单注5元)"; isWon = true
                default: summary = "选五未中奖 (命中 \(rCount) 码)"
                }
            case 4:
                switch rCount {
                case 4: summary = "🎉 选四中四！(单注93元)"; isWon = true
                case 3: summary = "✨ 选四中三！(单注5元)"; isWon = true
                case 2: summary = "✨ 选四中二！(单注3元)"; isWon = true
                default: summary = "选四未中奖 (命中 \(rCount) 码)"
                }
            case 3:
                switch rCount {
                case 3: summary = "🎉 选三中三！(单注52元)"; isWon = true
                case 2: summary = "✨ 选三中二！(单注3元)"; isWon = true
                default: summary = "选三未中奖 (命中 \(rCount) 码)"
                }
            case 2:
                switch rCount {
                case 2: summary = "🎉 选二中二！(单注19元)"; isWon = true
                default: summary = "选二未中奖 (命中 \(rCount) 码)"
                }
            case 1:
                switch rCount {
                case 1: summary = "🎉 选一中一！(单注4.6元)"; isWon = true
                default: summary = "选一未中奖 (命中 0 码)"
                }
            default:
                summary = "命中 \(rCount) 码"
            }
        case .FC3D, .PL3:
            let predReds = prediction.redBalls
            let actualReds = actualDraw.redBalls
            var positionalHits = 0
            if predReds.count == 3 && actualReds.count == 3 {
                positionalHits = zip(predReds, actualReds).filter { $0 == $1 }.count
            }
            let isGroupMatch = predReds.count == 3 && predReds.sorted() == actualReds.sorted()
            let distinctActual = Set(actualReds).count
            let actualSum = actualReds.reduce(0, +)
            let matchCount = predReds.filter { $0 >= 0 && actualRedSet.contains($0) }.count
            switch prediction.digit3PlayType {
            case .some(.DIRECT):
                if positionalHits == 3 {
                    summary = "🎉 直选全中！(单注1040元)"; isWon = true
                } else {
                    summary = "直选未中奖 (按位命中 \(positionalHits) 个，包含 \(matchCount) 个数字)"
                }
            case .some(.GROUP_3):
                if isGroupMatch && distinctActual == 2 {
                    summary = "🎉 组选3中奖！(单注346元)"; isWon = true
                } else {
                    summary = "组选3未中奖 (开奖为\(drawShapeLabel(distinctActual))，匹配 \(matchCount) 个数字)"
                }
            case .some(.GROUP_6):
                if isGroupMatch && distinctActual == 3 {
                    summary = "🎉 组选6中奖！(单注173元)"; isWon = true
                } else {
                    summary = "组选6未中奖 (开奖为\(drawShapeLabel(distinctActual))，匹配 \(matchCount) 个数字)"
                }
            case .some(.TONG_XUAN):
                switch positionalHits {
                case 3: summary = "🎉 通选1中奖！(单注470元)"; isWon = true
                case 2: summary = "✨ 通选2中奖！(按位中2位，单注21元)"; isWon = true
                default: summary = "通选未中奖 (按位命中 \(positionalHits) 位)"
                }
            case .some(.SUM):
                let pickedSum = predReds.first ?? -1
                if pickedSum == actualSum {
                    let prize = fc3dSumPrize(actualSum)
                    summary = "🎉 和数中奖！(和值 \(actualSum)，单注\(prize)元)"; isWon = true
                } else {
                    summary = "和数未中奖 (预测和值 \(pickedSum)，开奖和值 \(actualSum))"
                }
            case .some(.BAO_XUAN_3):
                if distinctActual == 2 && positionalHits == 3 {
                    summary = "🎉 包选3全中！(单注693元)"; isWon = true
                } else if distinctActual == 2 && isGroupMatch {
                    summary = "✨ 包选3组中！(单注173元)"; isWon = true
                } else {
                    summary = "包选3未中奖 (开奖为\(drawShapeLabel(distinctActual)))"
                }
            case .some(.BAO_XUAN_6):
                if distinctActual == 3 && positionalHits == 3 {
                    summary = "🎉 包选6全中！(单注606元)"; isWon = true
                } else if distinctActual == 3 && isGroupMatch {
                    summary = "✨ 包选6组中！(单注86元)"; isWon = true
                } else {
                    summary = "包选6未中奖 (开奖为\(drawShapeLabel(distinctActual)))"
                }
            case .some(.ONE_D):
                var hit = false
                if predReds.count == 3 && actualReds.count == 3 {
                    hit = predReds.indices.contains(where: { index in
                        (0...9).contains(predReds[index]) && predReds[index] == actualReds[index]
                    })
                }
                if hit {
                    summary = "🎉 1D猜中！(单注10元)"; isWon = true
                } else {
                    summary = "1D未中奖"
                }
            case .some(.GUESS_1D):
                let digit = predReds.first ?? -1
                let count = actualReds.filter { $0 == digit }.count
                switch count {
                case 1: summary = "✨ 猜1D中1个！(单注2元)"; isWon = true
                case 2: summary = "🎉 猜1D中2个！(单注12元)"; isWon = true
                case 3: summary = "🎉 猜1D中3个！(单注230元)"; isWon = true
                default: summary = "猜1D未中奖 (数字 \(digit) 未开出)"
                }
            case .some(.TWO_D):
                var hit = false
                if predReds.count == 3 && actualReds.count == 3 {
                    let indices = predReds.indices.filter { (0...9).contains(predReds[$0]) }
                    hit = indices.count == 2 && indices.allSatisfy { predReds[$0] == actualReds[$0] }
                }
                if hit {
                    summary = "🎉 2D猜中！(单注104元)"; isWon = true
                } else {
                    summary = "2D未中奖"
                }
            case .some(.GUESS_2D):
                if predReds.count == 2 {
                    let first = predReds[0]
                    let second = predReds[1]
                    if first == second {
                        if actualReds.filter({ $0 == first }).count >= 2 {
                            summary = "🎉 猜2D两同号中奖！(单注37元)"; isWon = true
                        } else {
                            summary = "猜2D两同号未中奖"
                        }
                    } else {
                        if actualReds.contains(first) && actualReds.contains(second) {
                            summary = "✨ 猜2D两不同号中奖！(单注19元)"; isWon = true
                        } else {
                            summary = "猜2D两不同号未中奖"
                        }
                    }
                } else {
                    summary = "猜2D记录无效"
                }
            case .some(.GUESS_BIG_SMALL):
                let pickBig = predReds.first == 1
                let hit = (pickBig && (19...27).contains(actualSum))
                    || (!pickBig && (0...8).contains(actualSum))
                if hit {
                    summary = "🎉 猜大小中奖！(和值\(actualSum)，单注6元)"; isWon = true
                } else {
                    summary = "猜大小未中奖 (开奖和值 \(actualSum))"
                }
            case .some(.GUESS_THREE_SAME):
                if distinctActual == 1 {
                    summary = "🎉 猜三同中奖！(豹子\(actualReds.map { String($0) }.joined())，单注104元)"; isWon = true
                } else {
                    summary = "猜三同未中奖 (开奖非豹子)"
                }
            case .some(.TRACTOR):
                var isTractor = false
                if actualReds.count == 3 {
                    isTractor = (actualReds[1] - actualReds[0] == 1 && actualReds[2] - actualReds[1] == 1)
                        || (actualReds[0] - actualReds[1] == 1 && actualReds[1] - actualReds[2] == 1)
                }
                if isTractor {
                    summary = "🎉 拖拉机中奖！(顺子\(actualReds.map { String($0) }.joined())，单注65元)"; isWon = true
                } else {
                    summary = "拖拉机未中奖 (开奖非连续顺子)"
                }
            case .some(.GUESS_ODD_EVEN):
                let pickOdd = predReds.first == 1
                let hit = (pickOdd && actualReds.allSatisfy { $0 % 2 != 0 })
                    || (!pickOdd && actualReds.allSatisfy { $0 % 2 == 0 })
                if hit {
                    summary = "🎉 猜奇偶中奖！(单注8元)"; isWon = true
                } else {
                    summary = "猜奇偶未中奖"
                }
            case .none:
                if positionalHits == 3 {
                    summary = "🎉 直选全中！(单注1040元)"; isWon = true
                } else if isGroupMatch && distinctActual == 2 {
                    summary = "🎉 组选3中奖！(单注346元)"; isWon = true
                } else if isGroupMatch && distinctActual == 3 {
                    summary = "🎉 组选6中奖！(单注173元)"; isWon = true
                } else {
                    summary = "未中奖 (按位命中 \(positionalHits) 个，包含 \(matchCount) 个数字)"
                }
            }
        case .PL5:
            let predReds = prediction.redBalls
            let actualReds = actualDraw.redBalls
            let positionalHits = zip(predReds, actualReds).filter { $0 == $1 }.count
            if positionalHits == 5 {
                summary = "🎉 一等奖 (直选全中，单注10万元)"
                isWon = true
            } else {
                summary = "未中奖 (按位命中 \(positionalHits) 个，包含 \(predReds.filter { actualRedSet.contains($0) }.count) 个数字)"
            }
        }

        return PredictionVerificationResult(
            record: prediction,
            isDrawn: true,
            actualRecord: actualDraw,
            hitRedBalls: hitReds,
            hitBlueBalls: hitBlues,
            resultSummary: summary,
            isWon: isWon
        )
    }

    private static func verifySsqOrDltMultiBet(
        prediction: PredictionRecord,
        actualDraw: LotteryRecord,
        actualRedSet: Set<Int>,
        actualBlueSet: Set<Int>,
        hitReds: [Int],
        hitBlues: [Int]
    ) -> PredictionVerificationResult {
        let type = prediction.lotteryType

        let redDans = prediction.redDanBalls
        let redTuos = prediction.redBalls
        let blueDans = prediction.blueDanBalls
        let blueTuos = prediction.blueBalls

        let redDanHit = redDans.filter { actualRedSet.contains($0) }.count
        let redTuoHit = redTuos.filter { actualRedSet.contains($0) }.count
        let redTuoMiss = redTuos.count - redTuoHit
        let redPickFromTuo = type.redCount - redDans.count

        let blueDanHit = blueDans.filter { actualBlueSet.contains($0) }.count
        let blueTuoHit = blueTuos.filter { actualBlueSet.contains($0) }.count
        let blueTuoMiss = blueTuos.count - blueTuoHit
        let bluePickFromTuo = type.blueCount - blueDans.count

        var prizeCounts = OrderedMap<String, Int64>()
        for rt in 0...min(redPickFromTuo, redTuoHit) {
            let redWays = comb(redTuoHit, rt) &* comb(redTuoMiss, redPickFromTuo - rt)
            if redWays == 0 { continue }
            let rHit = redDanHit + rt
            for bt in 0...min(bluePickFromTuo, blueTuoHit) {
                let blueWays = comb(blueTuoHit, bt) &* comb(blueTuoMiss, bluePickFromTuo - bt)
                if blueWays == 0 { continue }
                let bHit = blueDanHit + bt
                let ways = redWays &* blueWays
                let label: String?
                if type == .SSQ {
                    if rHit == 6 && bHit == 1 {
                        label = "一等奖"
                    } else if rHit == 6 && bHit == 0 {
                        label = "二等奖"
                    } else if rHit == 5 && bHit == 1 {
                        label = "三等奖"
                    } else if (rHit == 5 && bHit == 0) || (rHit == 4 && bHit == 1) {
                        label = "四等奖"
                    } else if (rHit == 4 && bHit == 0) || (rHit == 3 && bHit == 1) {
                        label = "五等奖"
                    } else if bHit == 1 {
                        label = "六等奖"
                    } else if rHit == 3 && bHit == 0 && actualDraw.hasFuyunPrize {
                        label = "福运奖"
                    } else {
                        label = nil
                    }
                } else {
                    if rHit == 5 && bHit == 2 {
                        label = "一等奖"
                    } else if rHit == 5 && bHit == 1 {
                        label = "二等奖"
                    } else if (rHit == 5 && bHit == 0) || (rHit == 4 && bHit == 2) {
                        label = "三等奖"
                    } else if rHit == 4 && bHit == 1 {
                        label = "四等奖"
                    } else if (rHit == 4 && bHit == 0) || (rHit == 3 && bHit == 2) {
                        label = "五等奖"
                    } else if (rHit == 3 && bHit == 1) || (rHit == 2 && bHit == 2) {
                        label = "六等奖"
                    } else if (rHit == 3 && bHit == 0) || (rHit == 2 && bHit == 1)
                        || (rHit == 1 && bHit == 2) || (rHit == 0 && bHit == 2) {
                        label = "七等奖"
                    } else {
                        label = nil
                    }
                }
                if let label {
                    prizeCounts[label] = (prizeCounts[label] ?? 0) + ways
                }
            }
        }

        let totalBets = comb(redTuos.count, redPickFromTuo) &* comb(blueTuos.count, bluePickFromTuo)
        let totalWonBets = prizeCounts.values.reduce(0, +)
        let addTag = (type == .DLT && prediction.isDltAddition) ? "[追加]" : ""
        let prizeOrder = ["一等奖", "二等奖", "三等奖", "四等奖", "五等奖", "六等奖", "七等奖", "福运奖"]
        // 等价于 Kotlin 的稳定 sortedBy：同序位保持插入顺序。
        let orderedPrizes = prizeCounts.pairs.enumerated()
            .sorted { lhs, rhs in
                let left = prizeOrder.firstIndex(of: lhs.element.key) ?? Int.max
                let right = prizeOrder.firstIndex(of: rhs.element.key) ?? Int.max
                if left != right { return left < right }
                return lhs.offset < rhs.offset
            }
            .map { $0.element }
        let summary: String
        if totalWonBets > 0 {
            let detail = orderedPrizes.map { "\($0.key)×\($0.value)注" }.joined(separator: "、")
            summary = "🎉 \(prediction.kind.title)\(addTag) 共\(totalBets)注，中\(totalWonBets)注 (\(detail))"
        } else {
            summary = "\(prediction.kind.title)\(addTag) 共\(totalBets)注未中奖（命中 \(hitReds.count)+\(hitBlues.count)）"
        }

        return PredictionVerificationResult(
            record: prediction,
            isDrawn: true,
            actualRecord: actualDraw,
            hitRedBalls: hitReds,
            hitBlueBalls: hitBlues,
            resultSummary: summary,
            isWon: totalWonBets > 0
        )
    }

    /// 与 Kotlin `Long` 的静默溢出行为保持一致：使用 `&*` 而不是 trap。
    private static func comb(_ n: Int, _ k: Int) -> Int64 {
        if k < 0 || k > n { return 0 }
        if k == 0 || k == n { return 1 }
        var res: Int64 = 1
        let m = min(k, n - k)
        for i in 1...m {
            res = res &* Int64(n - i + 1) / Int64(i)
        }
        return res
    }

    private static func drawShapeLabel(_ distinctCount: Int) -> String {
        switch distinctCount {
        case 1: return "豹子"
        case 2: return "组三"
        default: return "组六"
        }
    }

    private static func fc3dSumPrize(_ sum: Int) -> Int {
        switch sum {
        case 0, 27: return 1040
        case 1, 26: return 345
        case 2, 25: return 172
        case 3, 24: return 104
        case 4, 23: return 69
        case 5, 22: return 49
        case 6, 21: return 37
        case 7, 20: return 29
        case 8, 19: return 23
        case 9, 18: return 19
        case 10, 17: return 16
        case 11, 16: return 15
        case 12, 15: return 15
        case 13, 14: return 14
        default: return 0
        }
    }
}
