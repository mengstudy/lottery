import Foundation

/// 预测与选号策略的分类与校验规则。
/// 所有中文报错文案与 Android 端 `require(...) { "..." }` 逐字一致。
public enum PredictionRules {

    public static func inferPlay(_ type: LotteryType, _ reds: [Int]) -> Kl8PlayType? {
        if type == .KL8 {
            return Kl8PlayType.allCases.first { $0.pickCount == reds.count }
        }
        return nil
    }

    public static func classify(_ type: LotteryType, _ reds: [Int], _ blues: [Int]) -> PredictionKind {
        if type == .KL8 {
            return (1...10).contains(reds.count) ? .SINGLE : .REFERENCE
        }
        if reds.count == type.redCount && blues.count == type.blueCount { return .SINGLE }
        if reds.count >= type.redCount && blues.count >= type.blueCount { return .COMPOUND }
        return .REFERENCE
    }

    public static func validate(_ draft: PredictionDraft) throws {
        let type = draft.lotteryType
        try requireRule(!draft.redBalls.isEmpty, "请先选择红球")
        try requireRule(type == .KL8 || draft.kl8PlayType == nil, "当前彩种不支持快乐8玩法")
        try requireRule(type.isDigit3Type || draft.digit3PlayType == nil, "当前彩种不支持3位数字玩法")
        if type.isDigit3Type, draft.kind == .SINGLE, let play = draft.digit3PlayType {
            try requireRule(
                Digit3PlayType.availableFor(type).contains(play),
                "\(type.title)不支持\(play.title)玩法"
            )
            try requireRule(draft.blueBalls.isEmpty, "\(type.title)无蓝球")
            try requireRule(
                draft.redDanBalls.isEmpty && draft.blueDanBalls.isEmpty,
                "\(type.title)不支持胆码"
            )
            try requireRule(!draft.isDltAddition, "仅大乐透支持追加投注")
            try requireRule(
                play.matchesShape(reds: draft.redBalls),
                "单注号码形态不符合\(play.title)要求"
            )
            return
        }
        try requireRule(draft.redBalls.allSatisfy { type.redRange.contains($0) }, "红球超出范围")
        if !type.allowDuplicateRed || draft.kind == .COMPOUND {
            try requireRule(Set(draft.redBalls).count == draft.redBalls.count, "红球重复或超出范围")
        }
        try requireRule(
            Set(draft.blueBalls).count == draft.blueBalls.count
                && draft.blueBalls.allSatisfy { PredictionRules.isBlueInRange($0, type) },
            "蓝球重复或超出范围"
        )
        try requireRule(
            Set(draft.redDanBalls).count == draft.redDanBalls.count
                && draft.redDanBalls.allSatisfy { type.redRange.contains($0) },
            "红球胆码重复或超出范围"
        )
        try requireRule(
            Set(draft.blueDanBalls).count == draft.blueDanBalls.count
                && draft.blueDanBalls.allSatisfy { PredictionRules.isBlueInRange($0, type) },
            "蓝球胆码重复或超出范围"
        )
        try requireRule(
            Set(draft.redDanBalls).isDisjoint(with: Set(draft.redBalls)),
            "红球胆码与拖码不能重复"
        )
        try requireRule(
            Set(draft.blueDanBalls).isDisjoint(with: Set(draft.blueBalls)),
            "蓝球胆码与拖码不能重复"
        )
        try requireRule(!draft.isDltAddition || type == .DLT, "仅大乐透支持追加投注")
        switch draft.kind {
        case .SINGLE:
            let expected: Int
            if type == .KL8 {
                guard let play = draft.kl8PlayType else { throw RuleViolation("请选择快乐8玩法") }
                expected = play.pickCount
            } else {
                expected = type.redCount
            }
            try requireRule(
                draft.redBalls.count == expected && draft.blueBalls.count == type.blueCount,
                "单注号码数量与玩法不匹配"
            )
            try requireRule(
                draft.redDanBalls.isEmpty && draft.blueDanBalls.isEmpty,
                "单注不能包含胆码"
            )
        case .COMPOUND:
            let pick: Int
            if type == .KL8 {
                guard let play = draft.kl8PlayType else { throw RuleViolation("请选择复式玩法") }
                pick = play.pickCount
            } else {
                pick = type.redCount
            }
            try requireRule(
                draft.redBalls.count >= pick && draft.blueBalls.count >= type.blueCount,
                "复式池号码不足"
            )
            try requireRule(
                draft.redBalls.count > pick || draft.blueBalls.count > type.blueCount,
                "复式池应包含多于一注的号码"
            )
            try requireRule(
                draft.redDanBalls.isEmpty && draft.blueDanBalls.isEmpty,
                "复式不能包含胆码"
            )
        case .DAN_TUO:
            try requireRule(type == .SSQ || type == .DLT, "当前彩种不支持胆拖玩法")
            if type == .SSQ {
                try requireRule((1...5).contains(draft.redDanBalls.count), "双色球红球胆码须为 1~5 个")
                try requireRule(
                    draft.redDanBalls.count + draft.redBalls.count >= 7,
                    "双色球红球胆码与拖码之和须不少于 7 个"
                )
                try requireRule(
                    !draft.blueBalls.isEmpty && draft.blueDanBalls.isEmpty,
                    "双色球须至少选择 1 个蓝球，且不支持蓝球胆码"
                )
            } else {
                let hasRedDan = !draft.redDanBalls.isEmpty
                let hasBlueDan = !draft.blueDanBalls.isEmpty
                try requireRule(hasRedDan || hasBlueDan, "大乐透胆拖须至少选择前区或后区胆码")
                if hasRedDan {
                    try requireRule((1...4).contains(draft.redDanBalls.count), "大乐透前区胆码须为 1~4 个")
                    try requireRule(
                        draft.redDanBalls.count + draft.redBalls.count >= 6,
                        "大乐透前区胆码与拖码之和须不少于 6 个"
                    )
                } else {
                    try requireRule(draft.redBalls.count >= 5, "大乐透前区号码须不少于 5 个")
                }
                if hasBlueDan {
                    try requireRule(draft.blueDanBalls.count == 1, "大乐透后区胆码须为 1 个")
                    try requireRule(draft.blueBalls.count >= 2, "大乐透后区拖码须不少于 2 个")
                } else {
                    try requireRule(draft.blueBalls.count >= 2, "大乐透后区号码须不少于 2 个")
                }
            }
        case .REFERENCE:
            break
        case .LEGACY_UNCONFIRMED:
            // Kotlin `error("新记录必须明确注型")`：按业务规则错误抛出，文案保持一致。
            throw RuleViolation("新记录必须明确注型")
        }
    }

    /// 计算双色球 / 大乐透复式或胆拖的总注数。
    /// 乘法使用 `&*`，与 Kotlin `Long` 的静默溢出行为保持一致（不因溢出而崩溃）。
    public static func countBets(
        type: LotteryType,
        redDans: [Int],
        redTuos: [Int],
        blueDans: [Int],
        blueTuos: [Int]
    ) -> Int64 {
        func comb(_ n: Int, _ k: Int) -> Int64 {
            if k < 0 || k > n { return 0 }
            if k == 0 || k == n { return 1 }
            var res: Int64 = 1
            let m = min(k, n - k)
            for i in 1...m {
                res = res &* Int64(n - i + 1) / Int64(i)
            }
            return res
        }
        let redWays = comb(redTuos.count, type.redCount - redDans.count)
        let blueWays = comb(blueTuos.count, type.blueCount - blueDans.count)
        return redWays &* blueWays
    }

    public static func validateTarget(_ issue: String) throws {
        try requireRule(
            (5...12).contains(issue.utf16.count) && NumberFormat.isDigits(issue),
            "请输入已核对的官方期号（5~12位数字）"
        )
    }

    public static func validate(_ record: PredictionRecord) throws {
        try validateTarget(record.targetIssue)
        try validate(
            PredictionDraft(
                lotteryType: record.lotteryType,
                redBalls: record.redBalls,
                blueBalls: record.blueBalls,
                strategy: record.strategy,
                kind: record.kind,
                kl8PlayType: record.kl8PlayType,
                blueSource: record.blueSource,
                digit3PlayType: record.digit3PlayType,
                redDanBalls: record.redDanBalls,
                blueDanBalls: record.blueDanBalls,
                isDltAddition: record.isDltAddition
            )
        )
    }

    /// 等价于 Kotlin 的 `it in 1..type.maxBlueNumber`：无蓝球彩种（maxBlueNumber == 0）时区间为空。
    /// 不能直接写 `1...type.maxBlueNumber`，Swift 的 `ClosedRange` 在下界大于上界时会崩溃。
    private static func isBlueInRange(_ number: Int, _ type: LotteryType) -> Bool {
        type.maxBlueNumber >= 1 && (1...type.maxBlueNumber).contains(number)
    }
}
