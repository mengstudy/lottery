import Foundation

/// 全景网格走势图与统计指标计算引擎
public enum TrendMatrixEngine {

    /// 生成全景网格走势图数据
    /// - Parameters:
    ///   - ascRecords: 升序排列的历史记录 (日期从旧到新)
    ///   - missingMap: 每一期开奖前的遗漏快照
    ///   - type: 彩种
    ///   - limit: 期数限制 (如 30、50、100 期)
    ///   - descOrder: 行是否倒序呈现 (最新期在最上面)
    public static func buildTrendMatrix(
        ascRecords: [LotteryRecord],
        missingMap: [String: MissingStat],
        type: LotteryType,
        limit: Int = 30,
        descOrder: Bool = true
    ) -> TrendMatrixData {
        if ascRecords.isEmpty {
            return TrendMatrixData(lotteryType: type, rows: [], redSummaries: [], blueSummaries: [])
        }

        let targetAsc = Array(ascRecords.suffix(limit))
        let maxBlue = type.maxBlueNumber

        // 1. 生成单期行数据
        let rowsAsc = targetAsc.map { record -> TrendRow in
            let redSet = Set(record.redBalls)
            let blueSet = Set(record.blueBalls)
            let stat = missingMap[record.issue]

            let redCells = type.redRange.map { number -> TrendCell in
                let isHit = redSet.contains(number)
                let miss = isHit ? 0 : (stat?.redMissing[number] ?? 0)
                return TrendCell(number: number, isHit: isHit, missing: miss)
            }

            let blueCells: [TrendCell]
            if maxBlue > 0 {
                blueCells = (1...maxBlue).map { number -> TrendCell in
                    let isHit = blueSet.contains(number)
                    let miss = isHit ? 0 : (stat?.blueMissing[number] ?? 0)
                    return TrendCell(number: number, isHit: isHit, missing: miss)
                }
            } else {
                blueCells = []
            }

            let oddCount = record.redBalls.filter { $0 % 2 != 0 }.count
            let evenCount = record.redBalls.count - oddCount

            return TrendRow(
                issue: record.issue,
                drawDate: record.drawDate,
                redCells: redCells,
                blueCells: blueCells,
                sumValue: record.redBalls.reduce(0, +),
                oddEvenRatio: "\(oddCount):\(evenCount)"
            )
        }

        // 2. 统计指标计算 (出现次数、平均遗漏、最大遗漏、最大连出、当前遗漏)
        let redSummaries = type.redRange.map { number in
            calculateSummary(
                number: number,
                isBlue: false,
                ascRecords: targetAsc,
                missingMap: missingMap
            )
        }

        let blueSummaries: [NumberTrendSummary]
        if maxBlue > 0 {
            blueSummaries = (1...maxBlue).map { number in
                calculateSummary(
                    number: number,
                    isBlue: true,
                    ascRecords: targetAsc,
                    missingMap: missingMap
                )
            }
        } else {
            blueSummaries = []
        }

        let finalRows = descOrder ? Array(rowsAsc.reversed()) : rowsAsc

        return TrendMatrixData(
            lotteryType: type,
            rows: finalRows,
            redSummaries: redSummaries,
            blueSummaries: blueSummaries
        )
    }

    private static func calculateSummary(
        number: Int,
        isBlue: Bool,
        ascRecords: [LotteryRecord],
        missingMap: [String: MissingStat]
    ) -> NumberTrendSummary {
        var hitCount = 0
        var maxMissing = 0
        var maxContinuous = 0
        var currentContinuous = 0
        var currentMissing = 0

        let totalPeriods = ascRecords.count
        for index in ascRecords.indices {
            let record = ascRecords[index]
            let isHit = isBlue ? record.blueBalls.contains(number) : record.redBalls.contains(number)

            if isHit {
                hitCount += 1
                currentContinuous += 1
                if currentContinuous > maxContinuous {
                    maxContinuous = currentContinuous
                }
            } else {
                currentContinuous = 0
            }

            let stat = missingMap[record.issue]
            let miss = isBlue ? (stat?.blueMissing[number] ?? 0) : (stat?.redMissing[number] ?? 0)
            if miss > maxMissing {
                maxMissing = miss
            }

            if index == ascRecords.count - 1 {
                currentMissing = isHit ? 0 : miss + 1
                if currentMissing > maxMissing {
                    maxMissing = currentMissing
                }
            }
        }

        let avgMissing: Float
        if hitCount > 0 {
            avgMissing = Float(totalPeriods - hitCount) / Float(hitCount + 1)
        } else {
            avgMissing = Float(totalPeriods)
        }

        // kotlin.math.round 映射到 Math.rint（四舍六入五成双），因此用 toNearestOrEven 而不是默认的 awayFromZero。
        let safeAvgMissing = (avgMissing * 10).rounded(.toNearestOrEven) / 10

        return NumberTrendSummary(
            number: number,
            isBlue: isBlue,
            hitCount: hitCount,
            avgMissing: safeAvgMissing,
            maxMissing: maxMissing,
            maxContinuous: maxContinuous,
            currentMissing: currentMissing
        )
    }
}
