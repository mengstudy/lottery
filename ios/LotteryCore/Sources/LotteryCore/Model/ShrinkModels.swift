import Foundation

/// 旋转矩阵保奖模式
public enum WheelGuaranteeMode: String, CaseIterable {
    case NONE = "NONE"
    case WHEEL_MATCH_MINUS_1 = "WHEEL_MATCH_MINUS_1"
    case WHEEL_MATCH_MINUS_2 = "WHEEL_MATCH_MINUS_2"

    private struct Spec {
        let title: String
        let subtitle: String
        let desc: String
    }

    private var spec: Spec {
        switch self {
        case .NONE:
            return Spec(
                title: "不使用旋转矩阵",
                subtitle: "全复式常规过滤",
                desc: "对所选号码的所有组合进行条件过滤，不做保奖稀疏压缩"
            )
        case .WHEEL_MATCH_MINUS_1:
            return Spec(
                title: "中 N 保 N-1 (保高阶奖)",
                subtitle: "中6保5 / 中5保4",
                desc: "若选号池中包含全部开奖红球，确保至少有一注命中 5 个红球(双色球)或 4 个前区(大乐透)，注数大幅精简"
            )
        case .WHEEL_MATCH_MINUS_2:
            return Spec(
                title: "中 N 保 N-2 (经济普及型)",
                subtitle: "中6保4 / 中5保3",
                desc: "以极少注数进行防守型投注，确保只要大底命中全部开奖球，必有注数命中保底奖级"
            )
        }
    }

    public var title: String { spec.title }
    public var subtitle: String { spec.subtitle }
    public var desc: String { spec.desc }
}

/// 缩水过滤配置参数
public struct ShrinkFilterConfig: Equatable {
    // 1. 和值过滤
    public let enableSumFilter: Bool
    public let sumMin: Int
    public let sumMax: Int

    // 2. 奇偶比过滤 (保留选中的奇数个数，例如双色球选 2, 3, 4 代表保留 2:4, 3:3, 4:2)
    public let enableOddEvenFilter: Bool
    public let allowedOddCounts: Set<Int>

    // 3. 连号对数过滤 (例如 0代表无连号，1代表1对连号，2代表2对连号或三连号)
    public let enableConsecutiveFilter: Bool
    public let allowedConsecutiveCounts: Set<Int>

    // 4. 同尾号组数过滤 (如至少有一组同尾号)
    public let enableSameTailFilter: Bool
    public let requireSameTail: Bool

    // 5. 跨度范围过滤 (最大红球 - 最小红球)
    public let enableSpanFilter: Bool
    public let spanMin: Int
    public let spanMax: Int

    // 6. 上期重号过滤 (与上一期开奖红球重复的个数)
    public let enableRepeatFilter: Bool
    public let allowedRepeatCounts: Set<Int>

    // 7. 历史开奖一等奖排除 (排除历史曾开出过完全一致的 6 码红球)
    public let enableExcludeHistory: Bool

    // 8. 旋转矩阵保奖模式
    public let wheelMode: WheelGuaranteeMode

    // 9. 快乐8所选玩法 (选一 至 选十，默认选十)
    public let kl8PlayType: Kl8PlayType

    // 10. 福彩3D / 排列3 玩法 (直选 / 组选3 / 组选6)
    public let digit3PlayType: Digit3PlayType

    public init(
        enableSumFilter: Bool = false,
        sumMin: Int = 80,
        sumMax: Int = 120,
        enableOddEvenFilter: Bool = false,
        allowedOddCounts: Set<Int> = [2, 3, 4],
        enableConsecutiveFilter: Bool = false,
        allowedConsecutiveCounts: Set<Int> = [0, 1],
        enableSameTailFilter: Bool = false,
        requireSameTail: Bool = true,
        enableSpanFilter: Bool = false,
        spanMin: Int = 18,
        spanMax: Int = 30,
        enableRepeatFilter: Bool = false,
        allowedRepeatCounts: Set<Int> = [1, 2],
        enableExcludeHistory: Bool = true,
        wheelMode: WheelGuaranteeMode = .NONE,
        kl8PlayType: Kl8PlayType = .XUAN_TEN,
        digit3PlayType: Digit3PlayType = .DIRECT
    ) {
        self.enableSumFilter = enableSumFilter
        self.sumMin = sumMin
        self.sumMax = sumMax
        self.enableOddEvenFilter = enableOddEvenFilter
        self.allowedOddCounts = allowedOddCounts
        self.enableConsecutiveFilter = enableConsecutiveFilter
        self.allowedConsecutiveCounts = allowedConsecutiveCounts
        self.enableSameTailFilter = enableSameTailFilter
        self.requireSameTail = requireSameTail
        self.enableSpanFilter = enableSpanFilter
        self.spanMin = spanMin
        self.spanMax = spanMax
        self.enableRepeatFilter = enableRepeatFilter
        self.allowedRepeatCounts = allowedRepeatCounts
        self.enableExcludeHistory = enableExcludeHistory
        self.wheelMode = wheelMode
        self.kl8PlayType = kl8PlayType
        self.digit3PlayType = digit3PlayType
    }
}

/// 缩水计算结果
public struct ShrinkResult: Equatable {
    public let selectedBalls: [Int]
    public let originalTotalBets: Int
    public let filteredBets: [[Int]]
    public let filteredCount: Int
    /// 缩水率 (0~100%)
    public let shrinkRatio: Float
    /// 原复式金额 (元)
    public let originalCost: Int
    /// 缩水后金额 (元)
    public let filteredCost: Int
    /// 计算耗时 (毫秒)
    public let executionTimeMs: Int64
    /// 是否达成数学意义上的严格保奖
    public let isStrictGuaranteed: Bool
    /// 实际保奖覆盖率 (0~100%)
    public let coverageRatio: Float
    /// 告警提示 (如已破保警告或规模提示)
    public let warningMessage: String?

    public init(
        selectedBalls: [Int],
        originalTotalBets: Int,
        filteredBets: [[Int]],
        filteredCount: Int,
        shrinkRatio: Float,
        originalCost: Int,
        filteredCost: Int,
        executionTimeMs: Int64,
        isStrictGuaranteed: Bool = true,
        coverageRatio: Float = 100,
        warningMessage: String? = nil
    ) {
        self.selectedBalls = selectedBalls
        self.originalTotalBets = originalTotalBets
        self.filteredBets = filteredBets
        self.filteredCount = filteredCount
        self.shrinkRatio = shrinkRatio
        self.originalCost = originalCost
        self.filteredCost = filteredCost
        self.executionTimeMs = executionTimeMs
        self.isStrictGuaranteed = isStrictGuaranteed
        self.coverageRatio = coverageRatio
        self.warningMessage = warningMessage
    }
}
