import Foundation

/// 发送请求与其无凭据归档共用的唯一提示词构造器。
/// 文案与 Android `AiPromptBuilder` 逐字一致，改动任何一句都会同时影响两端。
public enum AiPromptBuilder {

    public static func build(_ r: AiRecommendationRequest) -> AiPromptContent {
        var prompt = userPrompt(
            lotteryType: r.lotteryType,
            analysis: r.analysis,
            targetNextIssue: r.targetNextIssue,
            mode: r.mode,
            userSelection: r.userSelection,
            topOtherBalls: r.topOtherBalls,
            topOtherBlues: r.topOtherBlues,
            otherBets: r.otherBets,
            otherCompleteBets: r.otherCompleteBets,
            betCount: r.betCount,
            kl8PlayType: r.kl8PlayType,
            digit3PlayType: r.digit3PlayType,
            windowContext: r.windowContext,
            isSelectionMode: r.selectionContext != nil
        )
        if r.selectionContext != nil {
            prompt = prompt.substringBeforeText("\n请在 200 字内简述推演思路")
        }
        if let memory = r.memoryContext {
            prompt += "\n【逐期记忆摘要：仅截止\(memory.asOfIssue)，窗口\(memory.historyPeriods)期】\n"
                + "匹配当前规则的正式样本\(memory.formalIssues)期；观察记录\(memory.observationIssues)期不作为成绩证据。\n"
                + "历史请求\(memory.requestedGroups)组，校验保留\(memory.retainedGroups)组；这仅表示合规率。\n"
                + memory.formalSummary
                + "\n策略状态=\(memory.policyStatus)；配额=\(mapText(memory.weights))。不得把历史命中描述为下期中奖概率。\n"
        }
        guard let selection = r.selectionContext else {
            return AiPromptContent(
                system: system()
                    + "\n8. 请勿进行冗长的逐一验算思考，直接给出简明分析并务必完整输出【推荐第N注】与【策略总结】。",
                user: prompt
            )
        }
        let maxOverlap: Int
        if r.lotteryType == .KL8 {
            maxOverlap = min(4, max(1, r.kl8PlayType.pickCount - 1))
        } else if r.lotteryType.isDigitType {
            maxOverlap = min(4, max(1, r.lotteryType.redCount - 1))
        } else {
            maxOverlap = 4
        }
        var fusionLadderHint = ""
        if r.mode == .HEART_FUSION {
            switch r.betCount {
            case 5:
                fusionLadderHint = "\n【融合模式选号阶梯要求】：挑选的5个候选在【他人重】指标上必须呈现明显的阶梯差异（例如分别挑选他人重 \(maxOverlap) 码、\(max(1, maxOverlap - 1)) 码、\(max(1, maxOverlap - 2)) 码、1 码及 1~\(max(1, maxOverlap - 1)) 码的候选编号），严禁挑选他人重叠数完全相同的候选。"
            case 3:
                fusionLadderHint = "\n【融合模式选号阶梯要求】：挑选的3个候选在【他人重】指标上必须呈现明显的阶梯差异（例如分别挑选他人重 \(min(maxOverlap, 3)) 码、2 码、1 码的候选编号），各组他人重叠数必须各不相同。"
            default:
                fusionLadderHint = "\n【融合模式选号阶梯要求】：挑选的\(r.betCount)个候选在【他人重】指标上应尽量呈现阶梯梯度差异，避免各组他人重叠数完全相同。"
            }
        }
        var blueSelectionHint = ""
        if r.mode == .HEART_FUSION && r.lotteryType.maxBlueNumber > 0 {
            let blueAnalysis = analyzeOtherBlues(r.topOtherBlues, r.otherCompleteBets)
            var pairWarning = ""
            if r.lotteryType == .DLT && !blueAnalysis.topPairs.isEmpty {
                let pairsStr = blueAnalysis.topPairs
                    .map { "\(NumberFormat.two($0.first)) \(NumberFormat.two($0.second))" }
                    .joined(separator: "、")
                pairWarning = "避免挑选全盘复用他人最高频后区组合 [\(pairsStr)] 的候选；"
            }
            var singleWarning = ""
            if !blueAnalysis.topBlues.isEmpty {
                let bluesStr = blueAnalysis.topBlues.map { NumberFormat.two($0) }.joined(separator: ", ")
                singleWarning = "他人单码最高频蓝球 [\(bluesStr)] 建议结合历史记忆与遗漏层级梯队搭配，避免多注扎堆雷同；"
            }
            if !pairWarning.isEmpty || !singleWarning.isEmpty {
                blueSelectionHint = "\n【后区交叉防撞选号要求】：清醒认识他人数据为局部样本，\(pairWarning)\(singleWarning) 优先挑选后区组合差异化、兼顾防撞与大数趋势的候选编号。"
            }
        }
        let reasoningHint = "\n注意：所有候选均已提前计算好指标并通过合法校验，严禁在思考中枚举或穷举多组之间的组合、逐个重算指标或核对号码重叠，请直接单轮扫描对比后快速选出。"
        let targetPickCount = min(r.betCount, selection.candidates.count)
        let candidateLines = selection.candidates.map { candidate -> String in
            let redLabel = r.lotteryType.isDigit3Type
                ? r.digit3PlayType.formatBalls(reds: candidate.reds)
                : candidate.reds.map(String.init).joined(separator: " ")
            return "[\(candidate.id)] \(redLabel)"
                + (candidate.blues.isEmpty ? "" : " + " + candidate.blues.map(String.init).joined(separator: " "))
        }.joined(separator: "\n")
        let metricLines = selection.candidates.map { candidate in
            "[\(candidate.id)] \(candidate.strategy) 和\(candidate.sum) 奇\(candidate.odd):\(candidate.reds.count - candidate.odd) 区\(candidate.zones.map(String.init).joined(separator: ":")) 连\(candidate.consecutive) 心水重\(candidate.heartOverlap) 他人重\(candidate.minOtherOverlap)~\(candidate.maxOtherOverlap)"
        }.joined(separator: "\n")
        prompt = prompt
            + "\n【本地候选：只能选编号，不能改写号码】\n"
            + candidateLines
            + "\n"
            + metricLines
            + "\n在符合心水等软偏好的候选之间，优先降低已选各组的号码重叠，说明多样性取舍；不把多样性说成提高中奖概率。"
            + fusionLadderHint
            + blueSelectionHint
            + reasoningHint
            + "\n请选择\(targetPickCount)个不同编号，仅返回JSON：{\"candidate_ids\":[\"实际候选编号\"],\"explanation\":\"简短依据\",\"strategy_summary\":\"偏好总结\"}。数组必须使用上方真实编号。"
        let sysMsg = "你是候选编号选择器。只能从给定候选中选择编号，不得生成新号码或修改候选。禁止长篇推理过程、禁止穷举多组组合，遵守用户硬约束并只能引用提供的统计，直接单轮扫描指标并只输出纯JSON，不使用Markdown，不声称提高中奖概率。"
        return AiPromptContent(system: sysMsg, user: prompt)
    }

    private static func system() -> String {
        """
        你是帮助整理彩票开奖统计和选号偏好的分析助手。
        请基于用户提供的历史开奖数据、形态指标、0~9+各层遗漏号码池以及他人偏好，进行严谨客观的推演。
        【执行要求】：
        1. 声明彩票开奖属于随机事件，推演分析仅基于统计学形态与离散数学偏好，请理性购彩。
        2. 论述逻辑请务必【简明扼要，直奔主题】（建议控制在 200 字以内），重点说明奇偶比、和值及 0~9+ 遗漏层级的动态平衡。
        3. 融合模式按本次任务列明的他人单注交集范围执行；它是用户的差异化偏好，不代表改变中奖概率。
        4. 随后严格输出标准结构的推荐号码，确保格式严格对齐如下：
           【推荐第1注】红球: 02 08 15 21 26 30 + 蓝球: 06
           【推荐第2注】红球: 05 12 18 23 27 33 + 蓝球: 14
           若是快乐8（无蓝球）：
           【推荐第1注】红球: 03 08 15 22 29 35 48 57 66 79
        5. 最后附带一句话【策略总结】概括本次选号的核心偏好（如：心水为胆+防撞号微重合2码+温冷回补等）。
        6. 历史开奖频次、当前遗漏、用户心水、他人选号频次是不同维度，不可互相替代。历史出现率不等于下期中奖概率，不得声称提高胜率。
        7. 每注必须是当前彩种合法单注，无越界、无重复；本次分区或连号硬约束必须满足。若约束无法兼容，请说明原因，不得伪造统计或修改约束。
        """
    }

    private static func userPrompt(
        lotteryType: LotteryType,
        analysis: IssueAnalysis,
        targetNextIssue: String,
        mode: AiAnalysisMode,
        userSelection: Set<Int>,
        topOtherBalls: [Pair<Int, Int>],
        topOtherBlues: [Pair<Int, Int>] = [],
        otherBets: [[Int]] = [],
        otherCompleteBets: [Pair<[Int], [Int]>] = [],
        betCount: Int,
        kl8PlayType: Kl8PlayType = .XUAN_TEN,
        digit3PlayType: Digit3PlayType = .DIRECT,
        windowContext: AiWindowContext? = nil,
        isSelectionMode: Bool = false
    ) -> String {
        var sb = ""
        func line(_ text: String) { sb += text + "\n" }

        let maxOverlap: Int
        if lotteryType == .KL8 {
            maxOverlap = min(4, max(1, kl8PlayType.pickCount - 1))
        } else if lotteryType.isDigitType {
            maxOverlap = min(4, max(1, lotteryType.redCount - 1))
        } else {
            maxOverlap = 4
        }

        if lotteryType == .KL8 {
            line("【彩种与玩法】: 快乐8 - \(kl8PlayType.title) (单注选 \(kl8PlayType.pickCount) 码，\(kl8PlayType.desc))")
        } else if lotteryType.isDigit3Type {
            line("【彩种与玩法】: \(lotteryType.title) - \(digit3PlayType.title) (\(digit3PlayType.desc))")
        } else {
            line("【彩种】: \(lotteryType.title) (\(lotteryType.subtitle))")
        }
        line("【分析基准期】: 第 \(analysis.issue) 期 (开奖日: \(analysis.drawDate))")
        line("【下期目标期号】: \(targetNextIssue.isBlankText ? "待用户核对官方期号，不能自行编造" : targetNextIssue)")
        line("【最新开出号码】:")
        line("  红球: " + analysis.redBalls.map { NumberFormat.two($0) }.joined(separator: " "))
        if !analysis.blueBalls.isEmpty {
            line("  蓝球: " + analysis.blueBalls.map { NumberFormat.two($0) }.joined(separator: " "))
        }
        line("【形态统计指标】:")
        line("  和值: \(analysis.sumValue) | 跨度: \(analysis.spanValue) | 奇偶比: \(analysis.oddEvenRatio) | 区间比: \(analysis.zoneRatio)")
        if !analysis.consecutivePairs.isEmpty {
            line("  连号: " + analysis.consecutivePairs.joined(separator: ", "))
        }
        line("  冷温热分布: 热号(\(analysis.hotNumbers.count)个), 温号(\(analysis.warmNumbers.count)个), 冷号(\(analysis.coldNumbers.count)个)")

        line("\n【下期目标期 0~9+ 遗漏层级模拟分布】:")
        for group in analysis.nextSimulatedGroups {
            let balls = group.allNumbers.map { NumberFormat.two($0) }.joined(separator: " ")
            let label: String
            switch group.level {
            case "0": label = "0层 (重号候选)"
            case "1": label = "1层 (活跃号)"
            case "9+": label = "9+层 (深冷号)"
            default: label = "\(group.level)层"
            }
            line("  \(label): [\(group.allNumbers.count)码] \(balls)")
        }

        if !userSelection.isEmpty {
            line("\n【用户当前自选心水红球】:")
            line("  " + userSelection.sorted().map { NumberFormat.two($0) }.joined(separator: " ")
                + " (共\(userSelection.count)个)")
        }

        let hasCompleteBets = !otherCompleteBets.isEmpty
        if hasCompleteBets || !otherBets.isEmpty {
            let totalBetsCount = hasCompleteBets ? otherCompleteBets.count : otherBets.count
            line("\n【工具箱他人收集号码池 (共\(totalBetsCount)注，1行1注)】:")
            if hasCompleteBets {
                for (index, bet) in otherCompleteBets.enumerated() {
                    let redStr = bet.first.map { NumberFormat.two($0) }.joined(separator: " ")
                    let blueStr = bet.second.isEmpty
                        ? ""
                        : " + 蓝球: " + bet.second.map { NumberFormat.two($0) }.joined(separator: " ")
                    line("  他人第\(index + 1)注: 红球: \(redStr)\(blueStr)")
                }
            } else {
                for (index, bet) in otherBets.enumerated() {
                    let lineStr = bet.map { NumberFormat.two($0) }.joined(separator: " ")
                    line("  他人第\(index + 1)注: \(lineStr)")
                }
            }
            if !topOtherBalls.isEmpty {
                let rankList = topOtherBalls.prefix(10)
                    .map { "\(NumberFormat.two($0.first))(\($0.second)次)" }
                    .joined(separator: ", ")
                line("  他人红球高频热度榜 Top 10: \(rankList)")
            }
            if !topOtherBlues.isEmpty {
                let blueRankList = topOtherBlues.prefix(6)
                    .map { "\(NumberFormat.two($0.first))(\($0.second)次)" }
                    .joined(separator: ", ")
                line("  他人蓝球高频热度榜: \(blueRankList)")
            }
        } else if !topOtherBalls.isEmpty {
            let otherBallsList = topOtherBalls.map { $0.first }
            let rankList = topOtherBalls.prefix(10)
                .map { "\(NumberFormat.two($0.first))(\($0.second)次)" }
                .joined(separator: ", ")
            let allOtherPoolStr = otherBallsList.sorted().map { NumberFormat.two($0) }.joined(separator: " ")
            line("\n【工具箱他人收集号码池 (频次排行榜)】:")
            line("  高频红球排行 Top 10: \(rankList)")
            line("  他人红球全集池 (\(otherBallsList.count)码): \(allOtherPoolStr)")
            if !topOtherBlues.isEmpty {
                let blueRankList = topOtherBlues.prefix(6)
                    .map { "\(NumberFormat.two($0.first))(\($0.second)次)" }
                    .joined(separator: ", ")
                line("  高频蓝球排行: \(blueRankList)")
            }
        }

        if let windowContext {
            line(AiWindowPrompt.build(windowContext))
        }

        line("\n【本次任务模式】: \(mode.title)")
        switch mode {
        case .FULL_RECOMMEND:
            if isSelectionMode {
                line("请综合历史形态走势、冷温热平衡与 0~9+ 遗漏层级分布，从下方【本地候选】中挑选 \(betCount) 个最契合的方案编号。")
            } else {
                line("请综合历史形态走势、冷温热平衡与 0~9+ 遗漏层级分布，精简分析后为下期生成 \(betCount) 注推荐号码。")
            }
        case .HEART_FUSION:
            line("请执行【心水与他人频次融合推演】，严格遵循以下规则生成 \(betCount) 注方案：")
            line("1. 【心水胆码核心】：以用户自选的心水红球作为核心骨架与优先保留号码。")
            if !otherBets.isEmpty {
                line("2. 【严格防撞号与阶梯式重叠约束（核心原则：各注必须呈现阶梯梯度，杜绝同质化）】：")
                line("   - 重点避开上面列出的他人每一注号码（1行1注），严禁整注雷同或高度撞车！")
                line("   - 所推荐的各注号码，与上述他人已购号码的重复红球数量【严禁每注都一样】，必须呈现鲜明的阶梯梯度分布：")
                switch betCount {
                case 5:
                    line("     * 推荐5注阶梯配额：第1注重复 \(maxOverlap) 码（深度融合高频共识）；第2注重复 \(max(1, maxOverlap - 1)) 码（适度参考热温平衡）；第3注重复 \(max(1, maxOverlap - 2)) 码（轻微防撞）；第4注重复 1 码（极限防冷门）；第5注在 1~\(max(1, maxOverlap - 1)) 码中任选一个梯队。")
                case 3:
                    line("     * 推荐3注阶梯配额：第1注重复 \(min(maxOverlap, 3)) 码（或 \(maxOverlap) 码）；第2注重复 2 码；第3注重复 1 码。3注之间的他人重复码数必须各不相同！")
                default:
                    line("     * 推荐 \(betCount) 注阶梯配额：请在 1~\(maxOverlap) 码区间内，为各注错开分配不同的重复红球数量（如交错采用 \(maxOverlap)、\(max(1, maxOverlap - 1))、\(max(1, maxOverlap - 2))、1 码等），尽量避免多注重合数量完全相同！")
                }
                line("   - 每注与他人单注的重复度必须严格控制在 1 ~ \(maxOverlap) 码之间！")
                line("3. 【其余号码补充】：除根据上述阶梯配额借鉴对应数量的他人号码与心水球外，其余空缺号码必须从他人未涉足的优质 0~9+ 遗漏层级（如活跃温号、深冷回补号）中精选补齐，确保组合兼顾热度与独特性！")
            } else if !topOtherBalls.isEmpty {
                line("2. 【严格防撞号与阶梯式重叠约束 (1-\(maxOverlap) 码)】：所推荐的各注号码与他人号码的重叠数必须严格控制在 1 ~ \(maxOverlap) 码之间，且各注之间应尽量呈现阶梯梯度差异，严禁每注机械式重复相同数量的红球！")
                line("3. 其余号码从他人未选的优质 0~9+ 遗漏层级中补充。")
            } else {
                line("2. 结合下期 0~9+ 遗漏层级与冷热号轮动，补齐其余红蓝球。")
            }
            if lotteryType.maxBlueNumber > 0
                && (!topOtherBlues.isEmpty || otherCompleteBets.contains { !$0.second.isEmpty }) {
                let blueAnalysis = analyzeOtherBlues(topOtherBlues, otherCompleteBets)
                line("4. 【他人蓝球/后区与历史大数交叉博弈指导（核心防撞与大势平衡）】：")
                line("   - 局部样本边界认知：清醒认识到他人收集仅为局部有限样本，严禁孤立盲目对号码进行一刀切绝对拉黑；")
                line("   - 三维交叉印证原则：必须结合【客观开奖频次】、【0~9+遗漏分布】与【逐期记忆历史中奖检验】进行交叉研判：")
                if lotteryType == .DLT && !blueAnalysis.topPairs.isEmpty {
                    let pairsStr = blueAnalysis.topPairs
                        .map { "\(NumberFormat.two($0.first)) \(NumberFormat.two($0.second))" }
                        .joined(separator: "、")
                    line("   - 大乐透后区组合防扎堆：他人出现组合最多的后区对子为 [\(pairsStr)]（各出现 \(blueAnalysis.maxPairFreq) 次），反映了局部大众抱团惯性；所推荐的各注严禁全部复用该大热组合对子，至少 60%~80% 方案应采用‘次热+冷温遗漏回补’的全新搭配，杜绝全网撞车！")
                }
                if !blueAnalysis.topBlues.isEmpty {
                    let bluesStr = blueAnalysis.topBlues.map { NumberFormat.two($0) }.joined(separator: ", ")
                    line("   - 单码避热与防空对冲：他人单码最高频蓝球为 [\(bluesStr)]（出现 \(blueAnalysis.maxBlueFreq) 次）。若其在历史客观大数中本属冷态，坚决顺势剔除；若其与历史大热回补趋势重合，多注方案中采取阶梯对冲（多数方案避开以防撞车，保留个别方案兼顾大势防空）。")
                }
            }
        case .DIAGNOSE_SELECTION:
            if isSelectionMode {
                line("请对用户当前自选的心水号码进行全方位健康度诊断，并从下方【本地候选】中挑选 \(betCount) 个最契合的参考方案编号。")
            } else {
                line("请对用户当前自选的心水号码进行全方位健康度诊断（分析和值、奇偶比、连号及遗漏层级结构是否合理），随后给出 \(betCount) 注微调优化方案。")
            }
        }

        line("\n请在 200 字内简述推演思路，随后立即输出标准格式推荐号码与一句话【策略总结】。")
        return sb
    }

    private struct OtherBlueAnalysis {
        let topBlues: [Int]
        let maxBlueFreq: Int
        let topPairs: [Pair<Int, Int>]
        let maxPairFreq: Int
    }

    private static func analyzeOtherBlues(
        _ topOtherBlues: [Pair<Int, Int>],
        _ otherCompleteBets: [Pair<[Int], [Int]>]
    ) -> OtherBlueAnalysis {
        let maxBlueFreq = topOtherBlues.map { $0.second }.max() ?? 0
        let topBlues = maxBlueFreq > 0
            ? topOtherBlues.filter { $0.second == maxBlueFreq }.map { $0.first }
            : []
        // 保序统计：后区对子的展示顺序必须可复现。
        var pairCounts = OrderedMap<Pair<Int, Int>, Int>()
        for bet in otherCompleteBets {
            let blues = bet.second.sorted()
            guard blues.count == 2 else { continue }
            let key = Pair(blues[0], blues[1])
            pairCounts[key] = (pairCounts[key] ?? 0) + 1
        }
        let maxPairFreq = pairCounts.values.max() ?? 0
        let topPairs = maxPairFreq > 1
            ? pairCounts.pairs.filter { $0.value == maxPairFreq }.map { $0.key }
            : []
        return OtherBlueAnalysis(
            topBlues: topBlues,
            maxBlueFreq: maxBlueFreq,
            topPairs: topPairs,
            maxPairFreq: maxPairFreq
        )
    }

    /// 等价于 Kotlin `Map.toString()`：`{k=v, k2=v2}`，顺序即插入顺序。
    private static func mapText(_ weights: OrderedMap<String, Double>) -> String {
        "{" + weights.pairs.map { "\($0.key)=\($0.value)" }.joined(separator: ", ") + "}"
    }
}
