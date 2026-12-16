package com.lottery.analyzer.data.ai

import com.lottery.analyzer.data.model.*

/** Single prompt builder used both for the sent request and its credential-free archive. */
object AiPromptBuilder {
    fun build(r: AiRecommendationRequest): AiPromptContent {
        var prompt=userPrompt(r.lotteryType,r.analysis,r.targetNextIssue,r.mode,r.userSelection,r.topOtherBalls,
            r.topOtherBlues,r.otherBets,r.otherCompleteBets,r.betCount,r.kl8PlayType,r.digit3PlayType,r.windowContext, r.selectionContext != null)
        if(r.selectionContext!=null)prompt=prompt.substringBefore("\n请在 200 字内简述推演思路")
        r.memoryContext?.let { memory ->
            prompt+="\n【逐期记忆摘要：仅截止${memory.asOfIssue}，窗口${memory.historyPeriods}期】\n"+
                "匹配当前规则的正式样本${memory.formalIssues}期；观察记录${memory.observationIssues}期不作为成绩证据。\n"+
                "历史请求${memory.requestedGroups}组，校验保留${memory.retainedGroups}组；这仅表示合规率。\n"+
                memory.formalSummary+"\n策略状态=${memory.policyStatus}；配额=${memory.weights}。不得把历史命中描述为下期中奖概率。\n"
        }
        val selection=r.selectionContext
        if (selection == null) {
            if (r.mode == AiAnalysisMode.LOCAL_RECOMMEND_FUSION) {
                val reference = requireNotNull(r.localReferenceContext) { "本地融合模式缺少本地候选快照" }
                val zones = if (r.lotteryType == LotteryType.KL8) 4 else 3
                prompt += "\n【本地推荐参考池：可借鉴、拆分或重新组合；不可篡改下面标注的事实指标】\n"
                prompt += reference.candidates.joinToString("\n") { candidate ->
                    val reds = if (r.lotteryType.isDigit3Type) r.digit3PlayType.formatBalls(candidate.reds) else candidate.reds.joinToString(" ")
                    val numbers = "[${candidate.id}] $reds" + if (candidate.blues.isNotEmpty()) " + ${candidate.blues.joinToString(" ")}" else ""
                    val metrics = "策略=${candidate.strategy} 和${candidate.sum} 奇${candidate.odd}:${candidate.reds.count { it >= 0 } - candidate.odd} " +
                        "区${candidate.zones.take(zones).joinToString(":")} 连${candidate.consecutive} 心水重${candidate.heartOverlap} " +
                        "他人重${candidate.minOtherOverlap}~${candidate.maxOtherOverlap}"
                    "$numbers | $metrics"
                }
                val maxOverlap = when {
                    r.lotteryType == LotteryType.KL8 -> minOf(4, maxOf(1, r.kl8PlayType.pickCount - 1))
                    r.lotteryType.isDigitType -> minOf(4, maxOf(1, r.lotteryType.redCount - 1))
                    else -> 4
                }
                prompt += "\n【融合规则】以用户心水为优先软偏好，参考本地候选的组合与已计算指标，并结合他人号码频次作差异化选择。"
                prompt += "他人数据只是用户提供的局部样本，不代表开奖概率；不得编造统计、不得声称提高中奖率。"
                if (r.otherBets.isNotEmpty() || r.topOtherBalls.isNotEmpty()) {
                    prompt += "每注与每条他人红球样本的重合数须为1~$maxOverlap；尽量让多注重合度有差异。"
                }
                prompt += "允许生成与参考池不同的新组合，不要求输出候选编号；但只能输出符合当前彩种和玩法的标准单注。\n"
                prompt += "请直接输出简短说明、${r.betCount}注推荐（格式遵循上文【推荐第N注】）及【策略总结】。所有硬规则由本地校验，不能通过校验的方案会被剔除。"
                return AiPromptContent(
                    system() + "\n8. 本地候选是参考输入而非可选编号白名单。可重新组合号码，但不能改写数据事实；简明作答并完整输出【推荐第N注】与【策略总结】。",
                    prompt
                )
            }
            return AiPromptContent(
                system() + "\n8. 请勿进行冗长的逐一验算思考，直接给出简明分析并务必完整输出【推荐第N注】与【策略总结】。",
                prompt
            )
        }
        val maxOverlap = when {
            r.lotteryType == LotteryType.KL8 -> minOf(4, maxOf(1, r.kl8PlayType.pickCount - 1))
            r.lotteryType.isDigitType -> minOf(4, maxOf(1, r.lotteryType.redCount - 1))
            else -> 4
        }
        val fusionLadderHint = if (r.mode == AiAnalysisMode.HEART_FUSION) {
            when (r.betCount) {
                5 -> "\n【融合模式选号阶梯要求】：挑选的5个候选在【他人重】指标上必须呈现明显的阶梯差异（例如分别挑选他人重 $maxOverlap 码、${maxOf(1, maxOverlap - 1)} 码、${maxOf(1, maxOverlap - 2)} 码、1 码及 1~${maxOf(1, maxOverlap - 1)} 码的候选编号），严禁挑选他人重叠数完全相同的候选。"
                3 -> "\n【融合模式选号阶梯要求】：挑选的3个候选在【他人重】指标上必须呈现明显的阶梯差异（例如分别挑选他人重 ${minOf(maxOverlap, 3)} 码、2 码、1 码的候选编号），各组他人重叠数必须各不相同。"
                else -> "\n【融合模式选号阶梯要求】：挑选的${r.betCount}个候选在【他人重】指标上应尽量呈现阶梯梯度差异，避免各组他人重叠数完全相同。"
            }
        } else ""
        val blueSelectionHint = if (r.mode == AiAnalysisMode.HEART_FUSION && r.lotteryType.maxBlueNumber > 0) {
            val blueAnalysis = analyzeOtherBlues(r.topOtherBlues, r.otherCompleteBets)
            val pairWarning = if (r.lotteryType == LotteryType.DLT && blueAnalysis.topPairs.isNotEmpty()) {
                val pairsStr = blueAnalysis.topPairs.joinToString("、") { "${String.format("%02d %02d", it.first, it.second)}" }
                "避免挑选全盘复用他人最高频后区组合 [${pairsStr}] 的候选；"
            } else ""
            val singleWarning = if (blueAnalysis.topBlues.isNotEmpty()) {
                val bluesStr = blueAnalysis.topBlues.joinToString(", ") { String.format("%02d", it) }
                "他人单码最高频蓝球 [${bluesStr}] 建议结合历史记忆与遗漏层级梯队搭配，避免多注扎堆雷同；"
            } else ""
            if (pairWarning.isNotEmpty() || singleWarning.isNotEmpty()) {
                "\n【后区交叉防撞选号要求】：清醒认识他人数据为局部样本，$pairWarning$singleWarning 优先挑选后区组合差异化、兼顾防撞与大数趋势的候选编号。"
            } else ""
        } else ""
        val reasoningHint = "\n注意：所有候选均已提前计算好指标并通过合法校验，严禁在思考中枚举或穷举多组之间的组合、逐个重算指标或核对号码重叠，请直接单轮扫描对比后快速选出。"
        val targetPickCount = minOf(r.betCount, selection.candidates.size)
        prompt=prompt+"\n【本地候选：只能选编号，不能改写号码】\n"+selection.candidates.joinToString("\n") {
            val redLabel = if (r.lotteryType.isDigit3Type) r.digit3PlayType.formatBalls(it.reds) else it.reds.joinToString(" ")
            "[${it.id}] $redLabel"+if(it.blues.isNotEmpty())" + ${it.blues.joinToString(" ")}" else ""
        }+"\n"+selection.candidates.joinToString("\n") {
            "[${it.id}] ${it.strategy} 和${it.sum} 奇${it.odd}:${it.reds.size-it.odd} 区${it.zones.joinToString(":")} 连${it.consecutive} 心水重${it.heartOverlap} 他人重${it.minOtherOverlap}~${it.maxOtherOverlap}"
        }+"\n在符合心水等软偏好的候选之间，优先降低已选各组的号码重叠，说明多样性取舍；不把多样性说成提高中奖概率。"+
            fusionLadderHint+
            blueSelectionHint+
            reasoningHint+
            "\n请选择${targetPickCount}个不同编号，仅返回JSON：{\"candidate_ids\":[\"实际候选编号\"],\"explanation\":\"简短依据\",\"strategy_summary\":\"偏好总结\"}。数组必须使用上方真实编号。"
        val sysMsg = "你是候选编号选择器。只能从给定候选中选择编号，不得生成新号码或修改候选。禁止长篇推理过程、禁止穷举多组组合，遵守用户硬约束并只能引用提供的统计，直接单轮扫描指标并只输出纯JSON，不使用Markdown，不声称提高中奖概率。"
        return AiPromptContent(sysMsg, prompt)
    }
    private fun system(): String = """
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
            """.trimIndent()

    private fun userPrompt(
        lotteryType: LotteryType,
        analysis: IssueAnalysis,
        targetNextIssue: String,
        mode: AiAnalysisMode,
        userSelection: Set<Int>,
        topOtherBalls: List<Pair<Int, Int>>,
        topOtherBlues: List<Pair<Int, Int>> = emptyList(),
        otherBets: List<List<Int>> = emptyList(),
        otherCompleteBets: List<Pair<List<Int>, List<Int>>> = emptyList(),
        betCount: Int,
        kl8PlayType: Kl8PlayType = Kl8PlayType.XUAN_TEN,
        digit3PlayType: Digit3PlayType = Digit3PlayType.DIRECT,
        windowContext: AiWindowContext? = null,
        isSelectionMode: Boolean = false
    ): String {
        val sb = StringBuilder()
        val maxOverlap = when {
            lotteryType == LotteryType.KL8 -> minOf(4, maxOf(1, kl8PlayType.pickCount - 1))
            lotteryType.isDigitType -> minOf(4, maxOf(1, lotteryType.redCount - 1))
            else -> 4
        }
        when {
            lotteryType == LotteryType.KL8 -> {
                sb.appendLine("【彩种与玩法】: 快乐8 - ${kl8PlayType.title} (单注选 ${kl8PlayType.pickCount} 码，${kl8PlayType.desc})")
            }
            lotteryType.isDigit3Type -> {
                sb.appendLine("【彩种与玩法】: ${lotteryType.title} - ${digit3PlayType.title} (${digit3PlayType.desc})")
            }
            else -> {
                sb.appendLine("【彩种】: ${lotteryType.title} (${lotteryType.subtitle})")
            }
        }
        sb.appendLine("【分析基准期】: 第 ${analysis.issue} 期 (开奖日: ${analysis.drawDate})")
        sb.appendLine("【下期目标期号】: ${targetNextIssue.ifBlank { "待用户核对官方期号，不能自行编造" }}")
        sb.appendLine("【最新开出号码】:")
        sb.append("  红球: ").appendLine(analysis.redBalls.joinToString(" ") { String.format("%02d", it) })
        if (analysis.blueBalls.isNotEmpty()) {
            sb.append("  蓝球: ").appendLine(analysis.blueBalls.joinToString(" ") { String.format("%02d", it) })
        }
        sb.appendLine("【形态统计指标】:")
        sb.appendLine("  和值: ${analysis.sumValue} | 跨度: ${analysis.spanValue} | 奇偶比: ${analysis.oddEvenRatio} | 区间比: ${analysis.zoneRatio}")
        if (analysis.consecutivePairs.isNotEmpty()) {
            sb.appendLine("  连号: ${analysis.consecutivePairs.joinToString(", ")}")
        }
        sb.appendLine("  冷温热分布: 热号(${analysis.hotNumbers.size}个), 温号(${analysis.warmNumbers.size}个), 冷号(${analysis.coldNumbers.size}个)")

        sb.appendLine("\n【下期目标期 0~9+ 遗漏层级模拟分布】:")
        for (group in analysis.nextSimulatedGroups) {
            val balls = group.allNumbers.joinToString(" ") { String.format("%02d", it) }
            val label = when (group.level) {
                "0" -> "0层 (重号候选)"
                "1" -> "1层 (活跃号)"
                "9+" -> "9+层 (深冷号)"
                else -> "${group.level}层"
            }
            sb.appendLine("  $label: [${group.allNumbers.size}码] $balls")
        }

        if (userSelection.isNotEmpty()) {
            sb.appendLine("\n【用户当前自选心水红球】:")
            sb.appendLine("  " + userSelection.sorted().joinToString(" ") { String.format("%02d", it) } + " (共${userSelection.size}个)")
        }

        val hasCompleteBets = otherCompleteBets.isNotEmpty()
        if (hasCompleteBets || otherBets.isNotEmpty()) {
            val totalBetsCount = if (hasCompleteBets) otherCompleteBets.size else otherBets.size
            sb.appendLine("\n【工具箱他人收集号码池 (共${totalBetsCount}注，1行1注)】:")
            if (hasCompleteBets) {
                otherCompleteBets.forEachIndexed { idx, (reds, blues) ->
                    val redStr = reds.joinToString(" ") { String.format("%02d", it) }
                    val blueStr = if (blues.isNotEmpty()) " + 蓝球: " + blues.joinToString(" ") { String.format("%02d", it) } else ""
                    sb.appendLine("  他人第${idx + 1}注: 红球: $redStr$blueStr")
                }
            } else {
                otherBets.forEachIndexed { idx, bet ->
                    val lineStr = bet.joinToString(" ") { String.format("%02d", it) }
                    sb.appendLine("  他人第${idx + 1}注: $lineStr")
                }
            }
            if (topOtherBalls.isNotEmpty()) {
                val rankList = topOtherBalls.take(10).joinToString(", ") { "${String.format("%02d", it.first)}(${it.second}次)" }
                sb.appendLine("  他人红球高频热度榜 Top 10: $rankList")
            }
            if (topOtherBlues.isNotEmpty()) {
                val blueRankList = topOtherBlues.take(6).joinToString(", ") { "${String.format("%02d", it.first)}(${it.second}次)" }
                sb.appendLine("  他人蓝球高频热度榜: $blueRankList")
            }
        } else if (topOtherBalls.isNotEmpty()) {
            val otherBallsList = topOtherBalls.map { it.first }
            val rankList = topOtherBalls.take(10).joinToString(", ") { "${String.format("%02d", it.first)}(${it.second}次)" }
            val allOtherPoolStr = otherBallsList.sorted().joinToString(" ") { String.format("%02d", it) }
            sb.appendLine("\n【工具箱他人收集号码池 (频次排行榜)】:")
            sb.appendLine("  高频红球排行 Top 10: $rankList")
            sb.appendLine("  他人红球全集池 (${otherBallsList.size}码): $allOtherPoolStr")
            if (topOtherBlues.isNotEmpty()) {
                val blueRankList = topOtherBlues.take(6).joinToString(", ") { "${String.format("%02d", it.first)}(${it.second}次)" }
                sb.appendLine("  高频蓝球排行: $blueRankList")
            }
        }

        windowContext?.let { sb.appendLine(AiWindowPrompt.build(it)) }

        sb.appendLine("\n【本次任务模式】: ${mode.title}")
        when (mode) {
            AiAnalysisMode.FULL_RECOMMEND -> {
                if (isSelectionMode) {
                    sb.appendLine("请综合历史形态走势、冷温热平衡与 0~9+ 遗漏层级分布，从下方【本地候选】中挑选 $betCount 个最契合的方案编号。")
                } else {
                    sb.appendLine("请综合历史形态走势、冷温热平衡与 0~9+ 遗漏层级分布，精简分析后为下期生成 $betCount 注推荐号码。")
                }
            }
            AiAnalysisMode.HEART_FUSION -> {
                sb.appendLine("请执行【心水与他人频次融合推演】，严格遵循以下规则生成 $betCount 注方案：")
                sb.appendLine("1. 【心水胆码核心】：以用户自选的心水红球作为核心骨架与优先保留号码。")
                if (otherBets.isNotEmpty()) {
                    sb.appendLine("2. 【严格防撞号与阶梯式重叠约束（核心原则：各注必须呈现阶梯梯度，杜绝同质化）】：")
                    sb.appendLine("   - 重点避开上面列出的他人每一注号码（1行1注），严禁整注雷同或高度撞车！")
                    sb.appendLine("   - 所推荐的各注号码，与上述他人已购号码的重复红球数量【严禁每注都一样】，必须呈现鲜明的阶梯梯度分布：")
                    when (betCount) {
                        5 -> {
                            sb.appendLine("     * 推荐5注阶梯配额：第1注重复 $maxOverlap 码（深度融合高频共识）；第2注重复 ${maxOf(1, maxOverlap - 1)} 码（适度参考热温平衡）；第3注重复 ${maxOf(1, maxOverlap - 2)} 码（轻微防撞）；第4注重复 1 码（极限防冷门）；第5注在 1~${maxOf(1, maxOverlap - 1)} 码中任选一个梯队。")
                        }
                        3 -> {
                            sb.appendLine("     * 推荐3注阶梯配额：第1注重复 ${minOf(maxOverlap, 3)} 码（或 $maxOverlap 码）；第2注重复 2 码；第3注重复 1 码。3注之间的他人重复码数必须各不相同！")
                        }
                        else -> {
                            sb.appendLine("     * 推荐 $betCount 注阶梯配额：请在 1~$maxOverlap 码区间内，为各注错开分配不同的重复红球数量（如交错采用 $maxOverlap、${maxOf(1, maxOverlap - 1)}、${maxOf(1, maxOverlap - 2)}、1 码等），尽量避免多注重合数量完全相同！")
                        }
                    }
                    sb.appendLine("   - 每注与他人单注的重复度必须严格控制在 1 ~ $maxOverlap 码之间！")
                    sb.appendLine("3. 【其余号码补充】：除根据上述阶梯配额借鉴对应数量的他人号码与心水球外，其余空缺号码必须从他人未涉足的优质 0~9+ 遗漏层级（如活跃温号、深冷回补号）中精选补齐，确保组合兼顾热度与独特性！")
                } else if (topOtherBalls.isNotEmpty()) {
                    sb.appendLine("2. 【严格防撞号与阶梯式重叠约束 (1-$maxOverlap 码)】：所推荐的各注号码与他人号码的重叠数必须严格控制在 1 ~ $maxOverlap 码之间，且各注之间应尽量呈现阶梯梯度差异，严禁每注机械式重复相同数量的红球！")
                    sb.appendLine("3. 其余号码从他人未选的优质 0~9+ 遗漏层级中补充。")
                } else {
                    sb.appendLine("2. 结合下期 0~9+ 遗漏层级与冷热号轮动，补齐其余红蓝球。")
                }
                if (lotteryType.maxBlueNumber > 0 && (topOtherBlues.isNotEmpty() || otherCompleteBets.any { it.second.isNotEmpty() })) {
                    val blueAnalysis = analyzeOtherBlues(topOtherBlues, otherCompleteBets)
                    sb.appendLine("4. 【他人蓝球/后区与历史大数交叉博弈指导（核心防撞与大势平衡）】：")
                    sb.appendLine("   - 局部样本边界认知：清醒认识到他人收集仅为局部有限样本，严禁孤立盲目对号码进行一刀切绝对拉黑；")
                    sb.appendLine("   - 三维交叉印证原则：必须结合【客观开奖频次】、【0~9+遗漏分布】与【逐期记忆历史中奖检验】进行交叉研判：")
                    if (lotteryType == LotteryType.DLT && blueAnalysis.topPairs.isNotEmpty()) {
                        val pairsStr = blueAnalysis.topPairs.joinToString("、") { "${String.format("%02d %02d", it.first, it.second)}" }
                        sb.appendLine("   - 大乐透后区组合防扎堆：他人出现组合最多的后区对子为 [${pairsStr}]（各出现 ${blueAnalysis.maxPairFreq} 次），反映了局部大众抱团惯性；所推荐的各注严禁全部复用该大热组合对子，至少 60%~80% 方案应采用‘次热+冷温遗漏回补’的全新搭配，杜绝全网撞车！")
                    }
                    if (blueAnalysis.topBlues.isNotEmpty()) {
                        val bluesStr = blueAnalysis.topBlues.joinToString(", ") { String.format("%02d", it) }
                        sb.appendLine("   - 单码避热与防空对冲：他人单码最高频蓝球为 [${bluesStr}]（出现 ${blueAnalysis.maxBlueFreq} 次）。若其在历史客观大数中本属冷态，坚决顺势剔除；若其与历史大热回补趋势重合，多注方案中采取阶梯对冲（多数方案避开以防撞车，保留个别方案兼顾大势防空）。")
                    }
                }
            }
            AiAnalysisMode.DIAGNOSE_SELECTION -> {
                if (isSelectionMode) {
                    sb.appendLine("请对用户当前自选的心水号码进行全方位健康度诊断，并从下方【本地候选】中挑选 $betCount 个最契合的参考方案编号。")
                } else {
                    sb.appendLine("请对用户当前自选的心水号码进行全方位健康度诊断（分析和值、奇偶比、连号及遗漏层级结构是否合理），随后给出 $betCount 注微调优化方案。")
                }
            }
            AiAnalysisMode.LOCAL_RECOMMEND_FUSION -> {
                sb.appendLine("本次本地推荐将在后续单独提供。请结合心水、他人号码频次及历史事实，为下期重新组合 $betCount 注，不要把局部他人频次解释为中奖概率。")
            }
        }

        sb.appendLine("\n请在 200 字内简述推演思路，随后立即输出标准格式推荐号码与一句话【策略总结】。")
        return sb.toString()
    }

    private data class OtherBlueAnalysis(
        val topBlues: List<Int>,
        val maxBlueFreq: Int,
        val topPairs: List<Pair<Int, Int>>,
        val maxPairFreq: Int
    )

    private fun analyzeOtherBlues(
        topOtherBlues: List<Pair<Int, Int>>,
        otherCompleteBets: List<Pair<List<Int>, List<Int>>>
    ): OtherBlueAnalysis {
        val maxBlueFreq = topOtherBlues.maxOfOrNull { it.second } ?: 0
        val topBlues = if (maxBlueFreq > 0) topOtherBlues.filter { it.second == maxBlueFreq }.map { it.first } else emptyList()
        val pairCounts = otherCompleteBets
            .map { it.second.sorted() }
            .filter { it.size == 2 }
            .groupingBy { it[0] to it[1] }
            .eachCount()
        val maxPairFreq = pairCounts.values.maxOrNull() ?: 0
        val topPairs = if (maxPairFreq > 1) pairCounts.filter { it.value == maxPairFreq }.keys.toList() else emptyList()
        return OtherBlueAnalysis(topBlues, maxBlueFreq, topPairs, maxPairFreq)
    }

}
