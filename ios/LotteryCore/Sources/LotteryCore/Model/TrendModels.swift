import Foundation

/// 走势图单元格数据
public struct TrendCell: Equatable {
    public let number: Int
    public let isHit: Bool
    /// 开出时一般为0(或开出时遗漏)，未开出时为该期开奖前的遗漏值
    public let missing: Int

    public init(number: Int, isHit: Bool, missing: Int) {
        self.number = number
        self.isHit = isHit
        self.missing = missing
    }
}

/// 走势图单期行数据
public struct TrendRow: Equatable {
    public let issue: String
    public let drawDate: String
    /// 1..maxRedNumber 的所有单元格
    public let redCells: [TrendCell]
    /// 1..maxBlueNumber 的所有单元格
    public let blueCells: [TrendCell]
    public let sumValue: Int
    public let oddEvenRatio: String
    public let hitRedNumbers: [Int]
    public let hitBlueNumbers: [Int]

    /// 全参构造（命中号码可显式传入）。
    public init(
        issue: String,
        drawDate: String,
        redCells: [TrendCell],
        blueCells: [TrendCell],
        sumValue: Int,
        oddEvenRatio: String,
        hitRedNumbers: [Int],
        hitBlueNumbers: [Int]
    ) {
        self.issue = issue
        self.drawDate = drawDate
        self.redCells = redCells
        self.blueCells = blueCells
        self.sumValue = sumValue
        self.oddEvenRatio = oddEvenRatio
        self.hitRedNumbers = hitRedNumbers
        self.hitBlueNumbers = hitBlueNumbers
    }

    /// 等价于 Kotlin 的默认参数构造：命中号码由单元格推导。
    /// Swift 不允许默认参数引用同函数的其它参数，因此拆成重载构造。
    public init(
        issue: String,
        drawDate: String,
        redCells: [TrendCell],
        blueCells: [TrendCell],
        sumValue: Int,
        oddEvenRatio: String
    ) {
        self.init(
            issue: issue,
            drawDate: drawDate,
            redCells: redCells,
            blueCells: blueCells,
            sumValue: sumValue,
            oddEvenRatio: oddEvenRatio,
            hitRedNumbers: TrendRow.hitNumbers(of: redCells),
            hitBlueNumbers: TrendRow.hitNumbers(of: blueCells)
        )
    }

    private static func hitNumbers(of cells: [TrendCell]) -> [Int] {
        cells.filter { $0.isHit }.map { $0.number }.sorted()
    }
}

/// 单个号码的全局统计指标 (用于走势图底部统计栏)
public struct NumberTrendSummary: Equatable {
    public let number: Int
    public let isBlue: Bool
    /// 出现次数
    public let hitCount: Int
    /// 平均遗漏期数
    public let avgMissing: Float
    /// 最大遗漏期数
    public let maxMissing: Int
    /// 最大连出期数
    public let maxContinuous: Int
    /// 当前遗漏期数
    public let currentMissing: Int

    public init(
        number: Int,
        isBlue: Bool = false,
        hitCount: Int,
        avgMissing: Float,
        maxMissing: Int,
        maxContinuous: Int,
        currentMissing: Int
    ) {
        self.number = number
        self.isBlue = isBlue
        self.hitCount = hitCount
        self.avgMissing = avgMissing
        self.maxMissing = maxMissing
        self.maxContinuous = maxContinuous
        self.currentMissing = currentMissing
    }
}

/// 走势图完整矩阵数据包
public struct TrendMatrixData: Equatable {
    public let lotteryType: LotteryType
    /// 按期号排列 (支持倒序或升序)
    public let rows: [TrendRow]
    public let redSummaries: [NumberTrendSummary]
    public let blueSummaries: [NumberTrendSummary]

    public init(
        lotteryType: LotteryType,
        rows: [TrendRow],
        redSummaries: [NumberTrendSummary],
        blueSummaries: [NumberTrendSummary]
    ) {
        self.lotteryType = lotteryType
        self.rows = rows
        self.redSummaries = redSummaries
        self.blueSummaries = blueSummaries
    }
}
