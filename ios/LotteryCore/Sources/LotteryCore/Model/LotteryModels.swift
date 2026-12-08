import Foundation

/// 彩种定义。rawValue 必须与 Android 端 `LotteryType.name` 完全一致（落库与归档 JSON 依赖该值）。
public enum LotteryType: String, CaseIterable {
    case SSQ = "SSQ"
    case DLT = "DLT"
    case KL8 = "KL8"
    case FC3D = "FC3D"
    case PL3 = "PL3"
    case PL5 = "PL5"

    private struct Spec {
        let code: String
        let title: String
        let subtitle: String
        let maxRedNumber: Int
        let redCount: Int
        let maxBlueNumber: Int
        let blueCount: Int
        let dbName: String
        let minRedNumber: Int
    }

    private var spec: Spec {
        switch self {
        case .SSQ:
            return Spec(
                code: "ssq",
                title: "双色球",
                subtitle: "6红球 + 1蓝球",
                maxRedNumber: 33,
                redCount: 6,
                maxBlueNumber: 16,
                blueCount: 1,
                dbName: "lottery.db",
                minRedNumber: 1
            )
        case .DLT:
            return Spec(
                code: "dlt",
                title: "大乐透",
                subtitle: "5前区 + 2后区",
                maxRedNumber: 35,
                redCount: 5,
                maxBlueNumber: 12,
                blueCount: 2,
                dbName: "dlt_lottery.db",
                minRedNumber: 1
            )
        case .KL8:
            return Spec(
                code: "kl8",
                title: "快乐8",
                subtitle: "80选20号码",
                maxRedNumber: 80,
                redCount: 20,
                maxBlueNumber: 0,
                blueCount: 0,
                dbName: "kl8_lottery.db",
                minRedNumber: 1
            )
        case .FC3D:
            return Spec(
                code: "3d",
                title: "福彩3D",
                subtitle: "3位数字(0~9)",
                maxRedNumber: 9,
                redCount: 3,
                maxBlueNumber: 0,
                blueCount: 0,
                dbName: "fc3d_lottery.db",
                minRedNumber: 0
            )
        case .PL3:
            return Spec(
                code: "pl3",
                title: "排列3",
                subtitle: "3位数字(0~9)",
                maxRedNumber: 9,
                redCount: 3,
                maxBlueNumber: 0,
                blueCount: 0,
                dbName: "pl3_lottery.db",
                minRedNumber: 0
            )
        case .PL5:
            return Spec(
                code: "pl5",
                title: "排列5",
                subtitle: "5位数字(0~9)",
                maxRedNumber: 9,
                redCount: 5,
                maxBlueNumber: 0,
                blueCount: 0,
                dbName: "pl5_lottery.db",
                minRedNumber: 0
            )
        }
    }

    public var code: String { spec.code }
    public var title: String { spec.title }
    public var subtitle: String { spec.subtitle }
    public var maxRedNumber: Int { spec.maxRedNumber }
    public var redCount: Int { spec.redCount }
    public var maxBlueNumber: Int { spec.maxBlueNumber }
    public var blueCount: Int { spec.blueCount }
    public var dbName: String { spec.dbName }
    public var minRedNumber: Int { spec.minRedNumber }

    /// 红球/主号码合法范围
    public var redRange: ClosedRange<Int> { minRedNumber...maxRedNumber }

    /// 是否为数字排列型彩种（0~9、可重复、按位有序）
    public var isDigitType: Bool { self == .FC3D || self == .PL3 || self == .PL5 }

    /// 是否为3位数字玩法彩种（福彩3D / 排列3，支持直选、组选3、组选6）
    public var isDigit3Type: Bool { self == .FC3D || self == .PL3 }

    /// 是否使用体彩中心 Sporttery 接口
    public var isSportteryApi: Bool { self == .DLT || self == .PL3 || self == .PL5 }

    /// 体彩中心接口 gameNo 参数
    public var sportteryGameNo: String? {
        switch self {
        case .DLT: return "85"
        case .PL3: return "35"
        case .PL5: return "350133"
        default: return nil
        }
    }

    /// 是否支持窗口频次策略
    public var supportsWindowStrategy: Bool { self == .SSQ || self == .DLT }

    /// 单注内是否允许重复号码（如福彩3D/排列3/排列5）
    public var allowDuplicateRed: Bool { isDigitType }

    /// 是否保留开奖与投注的原始位序
    public var keepRedOrder: Bool { isDigitType }
}

/// 快乐8官方支持的10种单注玩法类型 (选一 至 选十)
public enum Kl8PlayType: String, CaseIterable {
    case XUAN_TEN = "XUAN_TEN"
    case XUAN_NINE = "XUAN_NINE"
    case XUAN_EIGHT = "XUAN_EIGHT"
    case XUAN_SEVEN = "XUAN_SEVEN"
    case XUAN_SIX = "XUAN_SIX"
    case XUAN_FIVE = "XUAN_FIVE"
    case XUAN_FOUR = "XUAN_FOUR"
    case XUAN_THREE = "XUAN_THREE"
    case XUAN_TWO = "XUAN_TWO"
    case XUAN_ONE = "XUAN_ONE"

    private struct Spec {
        let title: String
        let pickCount: Int
        let desc: String
    }

    private var spec: Spec {
        switch self {
        case .XUAN_TEN:
            return Spec(title: "选十", pickCount: 10, desc: "单注选10码，封顶500万，中0也中奖")
        case .XUAN_NINE:
            return Spec(title: "选九", pickCount: 9, desc: "单注选9码，最高30万，中0也中奖")
        case .XUAN_EIGHT:
            return Spec(title: "选八", pickCount: 8, desc: "单注选8码，最高5万，中0也中奖")
        case .XUAN_SEVEN:
            return Spec(title: "选七", pickCount: 7, desc: "单注选7码，最高8500元，中0也中奖")
        case .XUAN_SIX:
            return Spec(title: "选六", pickCount: 6, desc: "单注选6码，最高2880元，中3~6码有奖")
        case .XUAN_FIVE:
            return Spec(title: "选五", pickCount: 5, desc: "单注选5码，中5得1000元，高返奖首选")
        case .XUAN_FOUR:
            return Spec(title: "选四", pickCount: 4, desc: "单注选4码，中2~4码有奖")
        case .XUAN_THREE:
            return Spec(title: "选三", pickCount: 3, desc: "单注选3码，中2~3码有奖")
        case .XUAN_TWO:
            return Spec(title: "选二", pickCount: 2, desc: "单注选2码，中2得19元")
        case .XUAN_ONE:
            return Spec(title: "选一", pickCount: 1, desc: "单注选1码，中1得4.6元")
        }
    }

    public var title: String { spec.title }
    public var pickCount: Int { spec.pickCount }
    public var desc: String { spec.desc }
}

/// 福彩3D / 排列3 玩法类型
/// - 排列3 支持：直选、组选3、组选6
/// - 福彩3D 支持：全部 14 项官方单式玩法（对应规则第八条 13 类投注方式）
public enum Digit3PlayType: String, CaseIterable {
    case DIRECT = "DIRECT"
    case GROUP_3 = "GROUP_3"
    case GROUP_6 = "GROUP_6"
    case TONG_XUAN = "TONG_XUAN"
    case SUM = "SUM"
    case BAO_XUAN_3 = "BAO_XUAN_3"
    case BAO_XUAN_6 = "BAO_XUAN_6"
    case ONE_D = "ONE_D"
    case GUESS_1D = "GUESS_1D"
    case TWO_D = "TWO_D"
    case GUESS_2D = "GUESS_2D"
    case GUESS_BIG_SMALL = "GUESS_BIG_SMALL"
    case GUESS_THREE_SAME = "GUESS_THREE_SAME"
    case TRACTOR = "TRACTOR"
    case GUESS_ODD_EVEN = "GUESS_ODD_EVEN"

    private struct Spec {
        let title: String
        let desc: String
        let fc3dOnly: Bool
    }

    private var spec: Spec {
        switch self {
        case .DIRECT:
            return Spec(title: "直选", desc: "百十个位按位全中，单注固定奖金1040元", fc3dOnly: false)
        case .GROUP_3:
            return Spec(title: "组选3", desc: "两位相同(AAB)不限顺序，单注固定奖金346元", fc3dOnly: false)
        case .GROUP_6:
            return Spec(title: "组选6", desc: "三位各不相同(ABC)不限顺序，单注固定奖金173元", fc3dOnly: false)
        case .TONG_XUAN:
            return Spec(title: "通选", desc: "按位全中470元，任意两位按位相同21元", fc3dOnly: true)
        case .SUM:
            return Spec(title: "和数", desc: "猜3位数字之和(0~27)，最高1040元/最低14元", fc3dOnly: true)
        case .BAO_XUAN_3:
            return Spec(title: "包选3", desc: "两位相同(AAB)：全中693元，组中173元", fc3dOnly: true)
        case .BAO_XUAN_6:
            return Spec(title: "包选6", desc: "三位各异(ABC)：全中606元，组中86元", fc3dOnly: true)
        case .ONE_D:
            return Spec(title: "1D", desc: "指定百/十/个位中1个位置，猜中10元", fc3dOnly: true)
        case .GUESS_1D:
            return Spec(title: "猜1D", desc: "猜1个数字：中1个2元、中2个12元、中3个230元", fc3dOnly: true)
        case .TWO_D:
            return Spec(title: "2D", desc: "指定百/十/个位中2个位置按位相同，猜中104元", fc3dOnly: true)
        case .GUESS_2D:
            return Spec(title: "猜2D", desc: "不定位猜2个数字：两同号37元、两不同号19元", fc3dOnly: true)
        case .GUESS_BIG_SMALL:
            return Spec(title: "猜大小", desc: "和值大(19~27)或小(0~8)，猜中6元", fc3dOnly: true)
        case .GUESS_THREE_SAME:
            return Spec(title: "猜三同", desc: "开奖为三个相同数字(豹子)即中104元", fc3dOnly: true)
        case .TRACTOR:
            return Spec(title: "拖拉机", desc: "开奖为升序或降序连续排列(890等除外)即中65元", fc3dOnly: true)
        case .GUESS_ODD_EVEN:
            return Spec(title: "猜奇偶", desc: "开奖三位全奇或全偶且性质相符即中8元", fc3dOnly: true)
        }
    }

    public var title: String { spec.title }
    public var desc: String { spec.desc }
    public var fc3dOnly: Bool { spec.fc3dOnly }

    /// 是否为不限顺序的组选类玩法（需排序去重保存）
    public var isOrderInsensitive: Bool {
        self == .GROUP_3 || self == .GROUP_6 || self == .GUESS_2D
    }

    /// 是否仍采用 3 个 0~9 球常规形态（用于区分非3球玩法）
    public var usesThreeDigitPool: Bool {
        self == .DIRECT || self == .GROUP_3 || self == .GROUP_6
            || self == .TONG_XUAN || self == .BAO_XUAN_3 || self == .BAO_XUAN_6
    }

    /// 校验编码后的 redBalls 是否合法
    public func matchesShape(reds: [Int]) -> Bool {
        switch self {
        case .DIRECT, .TONG_XUAN:
            return reds.count == 3 && reds.allSatisfy { (0...9).contains($0) }
        case .GROUP_3, .BAO_XUAN_3:
            return reds.count == 3 && reds.allSatisfy { (0...9).contains($0) } && Set(reds).count == 2
        case .GROUP_6, .BAO_XUAN_6:
            return reds.count == 3 && reds.allSatisfy { (0...9).contains($0) } && Set(reds).count == 3
        case .ONE_D:
            return reds.count == 3
                && reds.filter { (0...9).contains($0) }.count == 1
                && reds.filter { $0 == -1 }.count == 2
        case .GUESS_1D:
            return reds.count == 1 && (0...9).contains(reds[0])
        case .TWO_D:
            return reds.count == 3
                && reds.filter { (0...9).contains($0) }.count == 2
                && reds.filter { $0 == -1 }.count == 1
        case .GUESS_2D:
            return reds.count == 2 && reds.allSatisfy { (0...9).contains($0) }
        case .SUM:
            return reds.count == 1 && (0...27).contains(reds[0])
        case .GUESS_BIG_SMALL, .GUESS_ODD_EVEN:
            return reds.count == 1 && (0...1).contains(reds[0])
        case .GUESS_THREE_SAME, .TRACTOR:
            return reds.count == 1 && reds[0] == 1
        }
    }

    /// 将内部编码格式化为可读文本
    public func formatBalls(reds: [Int]) -> String {
        switch self {
        case .ONE_D, .TWO_D:
            return reds.map { $0 < 0 ? "*" : String($0) }.joined(separator: " ")
        case .SUM:
            return "和值 \(reds.first ?? 0)"
        case .GUESS_BIG_SMALL:
            return reds.first == 1 ? "大 (19~27)" : "小 (0~8)"
        case .GUESS_ODD_EVEN:
            return reds.first == 1 ? "全奇" : "全偶"
        case .GUESS_THREE_SAME:
            return "猜三同 (豹子)"
        case .TRACTOR:
            return "拖拉机 (顺子)"
        default:
            return reds.map { String($0) }.joined(separator: " ")
        }
    }

    public static func availableFor(_ type: LotteryType) -> [Digit3PlayType] {
        switch type {
        case .FC3D:
            return Digit3PlayType.allCases
        case .PL3:
            return Digit3PlayType.allCases.filter { !$0.fc3dOnly }
        default:
            return []
        }
    }
}

/// 通用开奖记录实体
public struct LotteryRecord: Equatable {
    public let issue: String
    public let drawDate: String
    public let redBalls: [Int]
    public let blueBalls: [Int]
    public let region: String
    public let hasFuyunPrize: Bool

    public init(
        issue: String,
        drawDate: String,
        redBalls: [Int],
        blueBalls: [Int] = [],
        region: String = "",
        hasFuyunPrize: Bool = false
    ) {
        self.issue = issue
        self.drawDate = drawDate
        self.redBalls = redBalls
        self.blueBalls = blueBalls
        self.region = region
        self.hasFuyunPrize = hasFuyunPrize
    }
}

/// 某一期的遗漏统计对象（开奖前状态）
public struct MissingStat: Equatable {
    public let issue: String
    /// 号码 -> 遗漏期数
    public let redMissing: OrderedMap<Int, Int>
    public let blueMissing: OrderedMap<Int, Int>

    public init(
        issue: String,
        redMissing: OrderedMap<Int, Int>,
        blueMissing: OrderedMap<Int, Int> = OrderedMap()
    ) {
        self.issue = issue
        self.redMissing = redMissing
        self.blueMissing = blueMissing
    }
}

/// 遗漏层级分组数据（如 0层、1层...9+层）
public struct MissingGroupLevel: Equatable {
    /// "0", "1", ... "9+"
    public let level: String
    /// 处于该遗漏层级的所有号码
    public let allNumbers: [Int]
    /// 本期命中/开出的号码
    public let hitNumbers: [Int]

    public init(level: String, allNumbers: [Int], hitNumbers: [Int]) {
        self.level = level
        self.allNumbers = allNumbers
        self.hitNumbers = hitNumbers
    }
}

/// 单期深度分析结果对象
public struct IssueAnalysis: Equatable {
    public let lotteryType: LotteryType
    public let issue: String
    public let drawDate: String
    public let redBalls: [Int]
    public let blueBalls: [Int]
    // 统计指标
    /// 奇偶比，如 "3:3"
    public let oddEvenRatio: String
    /// 区间比，如 "2:2:2" 或 "5:5:5:5"
    public let zoneRatio: String
    /// 和值
    public let sumValue: Int
    /// 跨度 (最大红球 - 最小红球)
    public let spanValue: Int
    /// 连号，如 ["07-08", "21-22"]
    public let consecutivePairs: [String]
    /// 同尾号，如 3 -> [03, 13, 23]
    public let sameTailPairs: OrderedMap<Int, [Int]>
    // 遗漏情况
    /// 本期红球开出时各自遗漏
    public let redMissingValues: [Int]
    /// 本期蓝球开出时各自遗漏
    public let blueMissingValues: [Int]
    /// 最大红球遗漏
    public let maxRedMissing: Int
    /// 遗漏总和
    public let missingSum: Int
    // 遗漏层级分组
    /// 开出号码归属的层级
    public let currentDrawnGroups: OrderedMap<String, [Int]>
    /// 本期所有号码的层级分布及命中情况
    public let allMissingGroups: [MissingGroupLevel]
    /// 下一期遗漏层级预测分布
    public let nextSimulatedGroups: [MissingGroupLevel]
    // 冷热号
    /// 热号 (<=4)
    public let hotNumbers: [Int]
    /// 温号 (5-9)
    public let warmNumbers: [Int]
    /// 冷号 (>=10)
    public let coldNumbers: [Int]

    public init(
        lotteryType: LotteryType,
        issue: String,
        drawDate: String,
        redBalls: [Int],
        blueBalls: [Int],
        oddEvenRatio: String,
        zoneRatio: String,
        sumValue: Int,
        spanValue: Int,
        consecutivePairs: [String],
        sameTailPairs: OrderedMap<Int, [Int]>,
        redMissingValues: [Int],
        blueMissingValues: [Int],
        maxRedMissing: Int,
        missingSum: Int,
        currentDrawnGroups: OrderedMap<String, [Int]>,
        allMissingGroups: [MissingGroupLevel],
        nextSimulatedGroups: [MissingGroupLevel],
        hotNumbers: [Int],
        warmNumbers: [Int],
        coldNumbers: [Int]
    ) {
        self.lotteryType = lotteryType
        self.issue = issue
        self.drawDate = drawDate
        self.redBalls = redBalls
        self.blueBalls = blueBalls
        self.oddEvenRatio = oddEvenRatio
        self.zoneRatio = zoneRatio
        self.sumValue = sumValue
        self.spanValue = spanValue
        self.consecutivePairs = consecutivePairs
        self.sameTailPairs = sameTailPairs
        self.redMissingValues = redMissingValues
        self.blueMissingValues = blueMissingValues
        self.maxRedMissing = maxRedMissing
        self.missingSum = missingSum
        self.currentDrawnGroups = currentDrawnGroups
        self.allMissingGroups = allMissingGroups
        self.nextSimulatedGroups = nextSimulatedGroups
        self.hotNumbers = hotNumbers
        self.warmNumbers = warmNumbers
        self.coldNumbers = coldNumbers
    }
}

/// 他人号码频次统计结果
public struct FrequencyAnalysisResult: Equatable {
    /// 解析出的有效组数
    public let validGroupsCount: Int
    /// 红球号码 -> 出现次数
    public let frequencyMap: OrderedMap<Int, Int>
    /// 红球按频次降序
    public let sortedByFreq: [Pair<Int, Int>]
    /// 每行解析出的具体注数红球列表 (兼容旧逻辑)
    public let parsedBets: [[Int]]
    /// 蓝球号码 -> 出现次数
    public let blueFrequencyMap: OrderedMap<Int, Int>
    /// 蓝球按频次降序
    public let sortedBluesByFreq: [Pair<Int, Int>]
    /// 每行解析出的完整(红球, 蓝球)列表
    public let parsedCompleteBets: [Pair<[Int], [Int]>]
    public let validationIssues: [String]
    public let rejectedRows: Int
    public let parserVersion: String

    public init(
        validGroupsCount: Int,
        frequencyMap: OrderedMap<Int, Int>,
        sortedByFreq: [Pair<Int, Int>],
        parsedBets: [[Int]] = [],
        blueFrequencyMap: OrderedMap<Int, Int> = OrderedMap(),
        sortedBluesByFreq: [Pair<Int, Int>] = [],
        parsedCompleteBets: [Pair<[Int], [Int]>] = [],
        validationIssues: [String] = [],
        rejectedRows: Int = 0,
        parserVersion: String = "collected-v1"
    ) {
        self.validGroupsCount = validGroupsCount
        self.frequencyMap = frequencyMap
        self.sortedByFreq = sortedByFreq
        self.parsedBets = parsedBets
        self.blueFrequencyMap = blueFrequencyMap
        self.sortedBluesByFreq = sortedBluesByFreq
        self.parsedCompleteBets = parsedCompleteBets
        self.validationIssues = validationIssues
        self.rejectedRows = rejectedRows
        self.parserVersion = parserVersion
    }
}

/// 心水号码在遗漏层级的穿透分布
public struct HeartBallLevelDistribution: Equatable {
    public let level: String
    public let matchedBalls: [Int]

    public init(level: String, matchedBalls: [Int]) {
        self.level = level
        self.matchedBalls = matchedBalls
    }
}

/// 用户保存的预测与选号策略记录实体
public enum PredictionKind: String, CaseIterable {
    case SINGLE = "SINGLE"
    case COMPOUND = "COMPOUND"
    case DAN_TUO = "DAN_TUO"
    case REFERENCE = "REFERENCE"
    case LEGACY_UNCONFIRMED = "LEGACY_UNCONFIRMED"

    public var title: String {
        switch self {
        case .SINGLE: return "单注"
        case .COMPOUND: return "复式池"
        case .DAN_TUO: return "胆拖"
        case .REFERENCE: return "参考池"
        case .LEGACY_UNCONFIRMED: return "旧记录·类型待确认"
        }
    }
}

public enum BlueSource: String, CaseIterable {
    case PROVIDED = "PROVIDED"
    case GENERATED_CONFIRMED = "GENERATED_CONFIRMED"
    case NONE = "NONE"
    case LEGACY_UNKNOWN = "LEGACY_UNKNOWN"

    public var title: String {
        switch self {
        case .PROVIDED: return "方案号码"
        case .GENERATED_CONFIRMED: return "机选补全"
        case .NONE: return "无蓝球"
        case .LEGACY_UNKNOWN: return "来源待确认"
        }
    }
}

public struct PredictionDraft: Equatable {
    public let lotteryType: LotteryType
    public let redBalls: [Int]
    public let blueBalls: [Int]
    public let strategy: String
    public let kind: PredictionKind
    public let kl8PlayType: Kl8PlayType?
    public let blueSource: BlueSource
    public let archiveParentEntryId: String?
    public let digit3PlayType: Digit3PlayType?
    public let redDanBalls: [Int]
    public let blueDanBalls: [Int]
    public let isDltAddition: Bool

    public init(
        lotteryType: LotteryType,
        redBalls: [Int],
        blueBalls: [Int],
        strategy: String,
        kind: PredictionKind,
        kl8PlayType: Kl8PlayType?,
        blueSource: BlueSource,
        archiveParentEntryId: String? = nil,
        digit3PlayType: Digit3PlayType? = nil,
        redDanBalls: [Int] = [],
        blueDanBalls: [Int] = [],
        isDltAddition: Bool = false
    ) {
        self.lotteryType = lotteryType
        self.redBalls = redBalls
        self.blueBalls = blueBalls
        self.strategy = strategy
        self.kind = kind
        self.kl8PlayType = kl8PlayType
        self.blueSource = blueSource
        self.archiveParentEntryId = archiveParentEntryId
        self.digit3PlayType = digit3PlayType
        self.redDanBalls = redDanBalls
        self.blueDanBalls = blueDanBalls
        self.isDltAddition = isDltAddition
    }
}

public struct PredictionRecord: Equatable {
    public let id: Int64
    public let lotteryType: LotteryType
    public let targetIssue: String
    public let redBalls: [Int]
    public let blueBalls: [Int]
    public let strategy: String
    public let createdAt: String
    public let note: String
    public let kind: PredictionKind
    public let kl8PlayType: Kl8PlayType?
    public let blueSource: BlueSource
    public let createdAtEpoch: Int64
    public let archiveEntryId: String?
    public let archiveParentEntryId: String?
    public let collectionSnapshot: CollectionSnapshot?
    public let archiveEditedAtEpoch: Int64?
    public let digit3PlayType: Digit3PlayType?
    public let redDanBalls: [Int]
    public let blueDanBalls: [Int]
    public let isDltAddition: Bool

    public init(
        id: Int64 = 0,
        lotteryType: LotteryType,
        targetIssue: String,
        redBalls: [Int],
        blueBalls: [Int] = [],
        strategy: String,
        createdAt: String,
        note: String = "",
        kind: PredictionKind = .LEGACY_UNCONFIRMED,
        kl8PlayType: Kl8PlayType? = nil,
        blueSource: BlueSource = .LEGACY_UNKNOWN,
        createdAtEpoch: Int64 = 0,
        archiveEntryId: String? = nil,
        archiveParentEntryId: String? = nil,
        collectionSnapshot: CollectionSnapshot? = nil,
        archiveEditedAtEpoch: Int64? = nil,
        digit3PlayType: Digit3PlayType? = nil,
        redDanBalls: [Int] = [],
        blueDanBalls: [Int] = [],
        isDltAddition: Bool = false
    ) {
        self.id = id
        self.lotteryType = lotteryType
        self.targetIssue = targetIssue
        self.redBalls = redBalls
        self.blueBalls = blueBalls
        self.strategy = strategy
        self.createdAt = createdAt
        self.note = note
        self.kind = kind
        self.kl8PlayType = kl8PlayType
        self.blueSource = blueSource
        self.createdAtEpoch = createdAtEpoch
        self.archiveEntryId = archiveEntryId
        self.archiveParentEntryId = archiveParentEntryId
        self.collectionSnapshot = collectionSnapshot
        self.archiveEditedAtEpoch = archiveEditedAtEpoch
        self.digit3PlayType = digit3PlayType
        self.redDanBalls = redDanBalls
        self.blueDanBalls = blueDanBalls
        self.isDltAddition = isDltAddition
    }
}

/// 预测记录与实际开奖的比对核验结果
public struct PredictionVerificationResult: Equatable {
    public let record: PredictionRecord
    public let isDrawn: Bool
    public let actualRecord: LotteryRecord?
    public let hitRedBalls: [Int]
    public let hitBlueBalls: [Int]
    public let resultSummary: String
    public let isWon: Bool

    public init(
        record: PredictionRecord,
        isDrawn: Bool,
        actualRecord: LotteryRecord? = nil,
        hitRedBalls: [Int] = [],
        hitBlueBalls: [Int] = [],
        resultSummary: String = "",
        isWon: Bool = false
    ) {
        self.record = record
        self.isDrawn = isDrawn
        self.actualRecord = actualRecord
        self.hitRedBalls = hitRedBalls
        self.hitBlueBalls = hitBlueBalls
        self.resultSummary = resultSummary
        self.isWon = isWon
    }
}

public struct GeneratedLotteryBet: Equatable {
    public let redBalls: [Int]
    public let blueBalls: [Int]

    public init(redBalls: [Int], blueBalls: [Int]) {
        self.redBalls = redBalls
        self.blueBalls = blueBalls
    }
}
