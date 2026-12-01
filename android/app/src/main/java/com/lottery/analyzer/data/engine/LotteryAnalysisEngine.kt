package com.lottery.analyzer.data.engine

import com.lottery.analyzer.data.model.IssueAnalysis
import com.lottery.analyzer.data.model.LotteryRecord
import com.lottery.analyzer.data.model.LotteryType
import com.lottery.analyzer.data.model.MissingGroupLevel
import com.lottery.analyzer.data.model.MissingStat

object LotteryAnalysisEngine {

    /**
     * 计算所有历史期次的遗漏值
     * @param ascRecords 必须按开奖日期和期号升序排列的记录
     */
    fun calculateAllMissingStats(
        ascRecords: List<LotteryRecord>,
        type: LotteryType
    ): Map<String, MissingStat> {
        if (ascRecords.isEmpty()) return emptyMap()

        val redMissingCounter = type.redRange.associateWith { 0 }.toMutableMap()
        val blueMissingCounter = if (type.maxBlueNumber > 0) {
            (1..type.maxBlueNumber).associateWith { 0 }.toMutableMap()
        } else {
            mutableMapOf()
        }

        val resultMap = HashMap<String, MissingStat>(ascRecords.size)

        for (record in ascRecords) {
            // 开奖前的遗漏快照
            val stat = MissingStat(
                issue = record.issue,
                redMissing = redMissingCounter.toMap(),
                blueMissing = blueMissingCounter.toMap()
            )
            resultMap[record.issue] = stat

            // 更新红球遗漏：开出的号码重置为0，未开出的号码 +1
            val drawnRedSet = record.redBalls.toSet()
            for (num in type.redRange) {
                if (num in drawnRedSet) {
                    redMissingCounter[num] = 0
                } else {
                    redMissingCounter[num] = (redMissingCounter[num] ?: 0) + 1
                }
            }

            // 更新蓝球遗漏
            if (type.maxBlueNumber > 0) {
                val drawnBlueSet = record.blueBalls.toSet()
                for (num in 1..type.maxBlueNumber) {
                    if (num in drawnBlueSet) {
                        blueMissingCounter[num] = 0
                    } else {
                        blueMissingCounter[num] = (blueMissingCounter[num] ?: 0) + 1
                    }
                }
            }
        }

        return resultMap
    }

    /**
     * 单期深度分析
     */
    fun analyze(
        record: LotteryRecord,
        missingStat: MissingStat?,
        type: LotteryType
    ): IssueAnalysis {
        val redBalls = if (type.keepRedOrder) record.redBalls else record.redBalls.sorted()
        val sortedReds = record.redBalls.sorted()
        val blueBalls = record.blueBalls.sorted()

        // 1. 奇偶比
        val oddCount = redBalls.count { it % 2 != 0 }
        val evenCount = redBalls.size - oddCount
        val oddEvenRatio = "$oddCount:$evenCount"

        // 2. 区间比
        val zoneRatio = when (type) {
            LotteryType.SSQ -> {
                val z1 = redBalls.count { it in 1..11 }
                val z2 = redBalls.count { it in 12..22 }
                val z3 = redBalls.count { it in 23..33 }
                "$z1:$z2:$z3"
            }
            LotteryType.DLT -> {
                val z1 = redBalls.count { it in 1..12 }
                val z2 = redBalls.count { it in 13..24 }
                val z3 = redBalls.count { it in 25..35 }
                "$z1:$z2:$z3"
            }
            LotteryType.KL8 -> {
                val z1 = redBalls.count { it in 1..20 }
                val z2 = redBalls.count { it in 21..40 }
                val z3 = redBalls.count { it in 41..60 }
                val z4 = redBalls.count { it in 61..80 }
                "$z1:$z2:$z3:$z4"
            }
            LotteryType.FC3D, LotteryType.PL3, LotteryType.PL5 -> {
                val z1 = redBalls.count { it in 0..2 }
                val z2 = redBalls.count { it in 3..6 }
                val z3 = redBalls.count { it in 7..9 }
                "$z1:$z2:$z3"
            }
        }

        // 3. 和值与跨度
        val sumValue = redBalls.sum()
        val spanValue = if (sortedReds.isNotEmpty()) sortedReds.last() - sortedReds.first() else 0

        // 4. 连号与同尾号
        val consecutivePairs = mutableListOf<String>()
        for (i in 0 until sortedReds.size - 1) {
            if (sortedReds[i + 1] - sortedReds[i] == 1) {
                consecutivePairs.add(String.format("%02d-%02d", sortedReds[i], sortedReds[i + 1]))
            }
        }

        val tailMap = redBalls.groupBy { it % 10 }
        val sameTailPairs = tailMap.filter { it.value.size >= 2 }

        // 5. 遗漏值详情
        val redMissingValues = redBalls.map { missingStat?.redMissing?.get(it) ?: 0 }
        val blueMissingValues = blueBalls.map { missingStat?.blueMissing?.get(it) ?: 0 }
        val maxRedMissing = redMissingValues.maxOrNull() ?: 0
        val missingSum = redMissingValues.sum()

        // 6. 开出号码遗漏分组 (0~9+)
        val currentDrawnGroups = mutableMapOf<String, MutableList<Int>>()
        for (i in redBalls.indices) {
            val ball = redBalls[i]
            val missing = redMissingValues.getOrElse(i) { 0 }
            val levelKey = if (missing >= 9) "9+" else missing.toString()
            currentDrawnGroups.computeIfAbsent(levelKey) { mutableListOf() }.add(ball)
        }

        // 7. 本期全盘 0~9+ 遗漏层级分布
        val allMissingGroups = calculateGroupLevels(
            missingMap = missingStat?.redMissing ?: emptyMap(),
            numberRange = type.redRange,
            hitNumbers = redBalls
        )

        // 8. 下一期遗漏层级模拟预测 (本期开出置0，未开出+1)
        val simulatedNextMissing = HashMap<Int, Int>()
        val drawnRedSet = redBalls.toSet()
        for (num in type.redRange) {
            if (num in drawnRedSet) {
                simulatedNextMissing[num] = 0
            } else {
                val currentMiss = missingStat?.redMissing?.get(num) ?: 0
                simulatedNextMissing[num] = currentMiss + 1
            }
        }
        val nextSimulatedGroups = calculateGroupLevels(
            missingMap = simulatedNextMissing,
            numberRange = type.redRange,
            hitNumbers = emptyList() // 下期预测无命中球
        )

        // 9. 冷温热分类
        val hotList = mutableListOf<Int>()
        val warmList = mutableListOf<Int>()
        val coldList = mutableListOf<Int>()

        for (num in type.redRange) {
            val miss = missingStat?.redMissing?.get(num) ?: 0
            when {
                miss <= 4 -> hotList.add(num)
                miss in 5..9 -> warmList.add(num)
                else -> coldList.add(num)
            }
        }

        return IssueAnalysis(
            lotteryType = type,
            issue = record.issue,
            drawDate = record.drawDate,
            redBalls = redBalls,
            blueBalls = blueBalls,
            oddEvenRatio = oddEvenRatio,
            zoneRatio = zoneRatio,
            sumValue = sumValue,
            spanValue = spanValue,
            consecutivePairs = consecutivePairs,
            sameTailPairs = sameTailPairs,
            redMissingValues = redMissingValues,
            blueMissingValues = blueMissingValues,
            maxRedMissing = maxRedMissing,
            missingSum = missingSum,
            currentDrawnGroups = currentDrawnGroups,
            allMissingGroups = allMissingGroups,
            nextSimulatedGroups = nextSimulatedGroups,
            hotNumbers = hotList,
            warmNumbers = warmList,
            coldNumbers = coldList
        )
    }

    private fun calculateGroupLevels(
        missingMap: Map<Int, Int>,
        numberRange: IntRange,
        hitNumbers: List<Int>
    ): List<MissingGroupLevel> {
        val hitSet = hitNumbers.toSet()
        val levelKeys = (0..8).map { it.toString() } + listOf("9+")
        val bucketMap = levelKeys.associateWith { mutableListOf<Int>() }

        for (num in numberRange) {
            val miss = missingMap[num] ?: 0
            val key = if (miss >= 9) "9+" else miss.toString()
            bucketMap[key]?.add(num)
        }

        return levelKeys.map { level ->
            val allInLevel = bucketMap[level] ?: emptyList()
            val hitInLevel = allInLevel.filter { it in hitSet }
            MissingGroupLevel(
                level = level,
                allNumbers = allInLevel.sorted(),
                hitNumbers = hitInLevel.sorted()
            )
        }
    }

    /**
     * 比对核验预测记录与实际开奖
     */
    fun verifyPrediction(
        prediction: com.lottery.analyzer.data.model.PredictionRecord,
        actualDraw: LotteryRecord?
    ): com.lottery.analyzer.data.model.PredictionVerificationResult {
        if (actualDraw == null) {
            return com.lottery.analyzer.data.model.PredictionVerificationResult(
                record = prediction,
                isDrawn = false,
                resultSummary = "⏳ 待开奖 (等待最新开奖数据更新)"
            )
        }

        val actualRedSet = actualDraw.redBalls.toSet()
        val actualBlueSet = actualDraw.blueBalls.toSet()

        val hitReds = prediction.redBalls.filter { it in actualRedSet }.sorted()
        val hitBlues = prediction.blueBalls.filter { it in actualBlueSet }.sorted()

        val rCount = hitReds.size
        val bCount = hitBlues.size

        val draft = com.lottery.analyzer.data.model.PredictionDraft(
            prediction.lotteryType, prediction.redBalls, prediction.blueBalls, prediction.strategy,
            prediction.kind, prediction.kl8PlayType, prediction.blueSource
        )
        val invalid = runCatching { com.lottery.analyzer.data.model.PredictionRules.validate(draft) }.exceptionOrNull()
        if (prediction.kind != com.lottery.analyzer.data.model.PredictionKind.SINGLE || invalid != null) {
            val reason = when (prediction.kind) {
                com.lottery.analyzer.data.model.PredictionKind.REFERENCE -> "参考池仅显示命中，不判定单注奖级"
                com.lottery.analyzer.data.model.PredictionKind.COMPOUND -> "复式池需展开为单注核验，不按单注判奖"
                com.lottery.analyzer.data.model.PredictionKind.LEGACY_UNCONFIRMED -> "旧记录类型待确认，仅显示命中"
                else -> "记录号码与玩法不匹配，无法判奖"
            }
            return com.lottery.analyzer.data.model.PredictionVerificationResult(
                record = prediction, isDrawn = true, actualRecord = actualDraw,
                hitRedBalls = hitReds, hitBlueBalls = hitBlues,
                resultSummary = "$reason（命中 $rCount+$bCount）", isWon = false
            )
        }


        var summary = ""
        var isWon = false

        when (prediction.lotteryType) {
            LotteryType.SSQ -> {
                when {
                    rCount == 6 && bCount == 1 -> { summary = "🎉 一等奖 (命中6红+1蓝)"; isWon = true }
                    rCount == 6 && bCount == 0 -> { summary = "🎉 二等奖 (命中6红)"; isWon = true }
                    rCount == 5 && bCount == 1 -> { summary = "🎉 三等奖 (命中5红+1蓝)"; isWon = true }
                    (rCount == 5 && bCount == 0) || (rCount == 4 && bCount == 1) -> { summary = "✨ 四等奖 (命中 $rCount+$bCount)"; isWon = true }
                    (rCount == 4 && bCount == 0) || (rCount == 3 && bCount == 1) -> { summary = "✨ 五等奖 (命中 $rCount+$bCount)"; isWon = true }
                    bCount == 1 -> { summary = "✨ 六等奖 (命中蓝球)"; isWon = true }
                    else -> summary = "未中奖 (命中 $rCount+$bCount)"
                }
            }
            LotteryType.DLT -> {
                when {
                    rCount == 5 && bCount == 2 -> { summary = "🎉 一等奖 (命中5+2)"; isWon = true }
                    rCount == 5 && bCount == 1 -> { summary = "🎉 二等奖 (命中5+1)"; isWon = true }
                    rCount == 5 && bCount == 0 -> { summary = "🎉 三等奖 (命中5+0)"; isWon = true }
                    rCount == 4 && bCount == 2 -> { summary = "✨ 四等奖 (命中4+2)"; isWon = true }
                    rCount == 4 && bCount == 1 -> { summary = "✨ 五等奖 (命中4+1)"; isWon = true }
                    rCount == 3 && bCount == 2 -> { summary = "✨ 六等奖 (命中3+2)"; isWon = true }
                    rCount == 4 && bCount == 0 -> { summary = "✨ 七等奖 (命中4+0)"; isWon = true }
                    (rCount == 3 && bCount == 1) || (rCount == 2 && bCount == 2) -> { summary = "✨ 八等奖 (命中 $rCount+$bCount)"; isWon = true }
                    (rCount == 3 && bCount == 0) || (rCount == 1 && bCount == 2) || (rCount == 2 && bCount == 1) || (rCount == 0 && bCount == 2) -> { summary = "✨ 九等奖 (命中 $rCount+$bCount)"; isWon = true }
                    else -> summary = "未中奖 (命中 $rCount+$bCount)"
                }
            }
            LotteryType.KL8 -> {
                // 快乐8根据单注红球选球数自动识别玩法 (选一至选十) 进行精准核验
                val pickedCount = prediction.redBalls.size
                when (pickedCount) {
                    10 -> when (rCount) {
                        10 -> { summary = "🎉 选十中十！(浮动最高500万)"; isWon = true }
                        9 -> { summary = "🎉 选十中九！(单注8000元)"; isWon = true }
                        8 -> { summary = "✨ 选十中八！(单注720元)"; isWon = true }
                        7 -> { summary = "✨ 选十中七！(单注80元)"; isWon = true }
                        6 -> { summary = "✨ 选十中六！(单注5元)"; isWon = true }
                        5 -> { summary = "✨ 选十中五！(单注3元)"; isWon = true }
                        0 -> { summary = "✨ 选十中零！(全不中2元)"; isWon = true }
                        else -> summary = "选十未中奖 (命中 $rCount 码)"
                    }
                    9 -> when (rCount) {
                        9 -> { summary = "🎉 选九中九！(单注30万元)"; isWon = true }
                        8 -> { summary = "🎉 选九中八！(单注2000元)"; isWon = true }
                        7 -> { summary = "✨ 选九中七！(单注225元)"; isWon = true }
                        6 -> { summary = "✨ 选九中六！(单注22元)"; isWon = true }
                        5 -> { summary = "✨ 选九中五！(单注5元)"; isWon = true }
                        4 -> { summary = "✨ 选九中四！(单注3元)"; isWon = true }
                        0 -> { summary = "✨ 选九中零！(全不中2元)"; isWon = true }
                        else -> summary = "选九未中奖 (命中 $rCount 码)"
                    }
                    8 -> when (rCount) {
                        8 -> { summary = "🎉 选八中八！(单注5万元)"; isWon = true }
                        7 -> { summary = "✨ 选八中七！(单注800元)"; isWon = true }
                        6 -> { summary = "✨ 选八中六！(单注80元)"; isWon = true }
                        5 -> { summary = "✨ 选八中五！(单注10元)"; isWon = true }
                        4 -> { summary = "✨ 选八中四！(单注3元)"; isWon = true }
                        0 -> { summary = "✨ 选八中零！(全不中2元)"; isWon = true }
                        else -> summary = "选八未中奖 (命中 $rCount 码)"
                    }
                    7 -> when (rCount) {
                        7 -> { summary = "🎉 选七中七！(单注8500元)"; isWon = true }
                        6 -> { summary = "✨ 选七中六！(单注300元)"; isWon = true }
                        5 -> { summary = "✨ 选七中五！(单注30元)"; isWon = true }
                        4 -> { summary = "✨ 选七中四！(单注4元)"; isWon = true }
                        0 -> { summary = "✨ 选七中零！(全不中2元)"; isWon = true }
                        else -> summary = "选七未中奖 (命中 $rCount 码)"
                    }
                    6 -> when (rCount) {
                        6 -> { summary = "🎉 选六中六！(单注2880元)"; isWon = true }
                        5 -> { summary = "✨ 选六中五！(单注30元)"; isWon = true }
                        4 -> { summary = "✨ 选六中四！(单注10元)"; isWon = true }
                        3 -> { summary = "✨ 选六中三！(单注3元)"; isWon = true }
                        else -> summary = "选六未中奖 (命中 $rCount 码)"
                    }
                    5 -> when (rCount) {
                        5 -> { summary = "🎉 选五中五！(单注1000元)"; isWon = true }
                        4 -> { summary = "✨ 选五中四！(单注20元)"; isWon = true }
                        3 -> { summary = "✨ 选五中三！(单注3元)"; isWon = true }
                        else -> summary = "选五未中奖 (命中 $rCount 码)"
                    }
                    4 -> when (rCount) {
                        4 -> { summary = "🎉 选四中四！(单注93元)"; isWon = true }
                        3 -> { summary = "✨ 选四中三！(单注5元)"; isWon = true }
                        2 -> { summary = "✨ 选四中二！(单注3元)"; isWon = true }
                        else -> summary = "选四未中奖 (命中 $rCount 码)"
                    }
                    3 -> when (rCount) {
                        3 -> { summary = "🎉 选三中三！(单注52元)"; isWon = true }
                        2 -> { summary = "✨ 选三中二！(单注3元)"; isWon = true }
                        else -> summary = "选三未中奖 (命中 $rCount 码)"
                    }
                    2 -> when (rCount) {
                        2 -> { summary = "🎉 选二中二！(单注19元)"; isWon = true }
                        else -> summary = "选二未中奖 (命中 $rCount 码)"
                    }
                    1 -> when (rCount) {
                        1 -> { summary = "🎉 选一中一！(单注4.6元)"; isWon = true }
                        else -> summary = "选一未中奖 (命中 0 码)"
                    }
                    else -> {
                        summary = "命中 $rCount 码"
                    }
                }
            }
            LotteryType.FC3D, LotteryType.PL3 -> {
                val predReds = prediction.redBalls
                val actualReds = actualDraw.redBalls
                val positionalHits = predReds.zip(actualReds).count { (a, b) -> a == b }
                val isGroupMatch = predReds.sorted() == actualReds.sorted()
                val distinctActual = actualReds.distinct().size
                when {
                    positionalHits == 3 -> { summary = "🎉 直选全中！(单注1040元)"; isWon = true }
                    isGroupMatch && distinctActual == 2 -> { summary = "🎉 组选3中奖！(单注346元)"; isWon = true }
                    isGroupMatch && distinctActual == 3 -> { summary = "🎉 组选6中奖！(单注173元)"; isWon = true }
                    else -> summary = "未中奖 (按位命中 $positionalHits 个，包含 ${predReds.count { it in actualRedSet }} 个数字)"
                }
            }
            LotteryType.PL5 -> {
                val predReds = prediction.redBalls
                val actualReds = actualDraw.redBalls
                val positionalHits = predReds.zip(actualReds).count { (a, b) -> a == b }
                if (positionalHits == 5) {
                    summary = "🎉 一等奖 (直选全中，单注10万元)"
                    isWon = true
                } else {
                    summary = "未中奖 (按位命中 $positionalHits 个，包含 ${predReds.count { it in actualRedSet }} 个数字)"
                }
            }
        }

        return com.lottery.analyzer.data.model.PredictionVerificationResult(
            record = prediction,
            isDrawn = true,
            actualRecord = actualDraw,
            hitRedBalls = hitReds,
            hitBlueBalls = hitBlues,
            resultSummary = summary,
            isWon = isWon
        )
    }
}
