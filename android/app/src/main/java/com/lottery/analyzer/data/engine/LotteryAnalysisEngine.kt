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

        val hitReds = (prediction.redDanBalls + prediction.redBalls).filter { it in actualRedSet }.distinct().sorted()
        val hitBlues = (prediction.blueDanBalls + prediction.blueBalls).filter { it in actualBlueSet }.distinct().sorted()

        val rCount = hitReds.size
        val bCount = hitBlues.size

        val draft = com.lottery.analyzer.data.model.PredictionDraft(
            prediction.lotteryType, prediction.redBalls, prediction.blueBalls, prediction.strategy,
            prediction.kind, prediction.kl8PlayType, prediction.blueSource,
            digit3PlayType = prediction.digit3PlayType,
            redDanBalls = prediction.redDanBalls,
            blueDanBalls = prediction.blueDanBalls,
            isDltAddition = prediction.isDltAddition
        )
        val invalid = runCatching { com.lottery.analyzer.data.model.PredictionRules.validate(draft) }.exceptionOrNull()
        if (invalid == null && (prediction.lotteryType == LotteryType.SSQ || prediction.lotteryType == LotteryType.DLT) &&
            (prediction.kind == com.lottery.analyzer.data.model.PredictionKind.COMPOUND || prediction.kind == com.lottery.analyzer.data.model.PredictionKind.DAN_TUO)
        ) {
            return verifySsqOrDltMultiBet(prediction, actualDraw, actualRedSet, actualBlueSet, hitReds, hitBlues)
        }
        if (prediction.kind != com.lottery.analyzer.data.model.PredictionKind.SINGLE || invalid != null) {
            val reason = when (prediction.kind) {
                com.lottery.analyzer.data.model.PredictionKind.REFERENCE -> "参考池仅显示命中，不判定单注奖级"
                com.lottery.analyzer.data.model.PredictionKind.COMPOUND -> "复式池需展开为单注核验，不按单注判奖"
                com.lottery.analyzer.data.model.PredictionKind.DAN_TUO -> "胆拖方案校验未通过，无法算奖"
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
                    rCount == 3 && bCount == 0 && actualDraw.hasFuyunPrize -> { summary = "✨ 福运奖 (命中3红，单注5元)"; isWon = true }
                    else -> summary = "未中奖 (命中 $rCount+$bCount)"
                }
            }
            LotteryType.DLT -> {
                val addTag = if (prediction.isDltAddition) "[追加]" else ""
                when {
                    rCount == 5 && bCount == 2 -> { summary = "🎉 一等奖$addTag (命中5+2)"; isWon = true }
                    rCount == 5 && bCount == 1 -> { summary = "🎉 二等奖$addTag (命中5+1)"; isWon = true }
                    (rCount == 5 && bCount == 0) || (rCount == 4 && bCount == 2) -> { summary = "🎉 三等奖 (命中 $rCount+$bCount)"; isWon = true }
                    rCount == 4 && bCount == 1 -> { summary = "✨ 四等奖 (命中4+1)"; isWon = true }
                    (rCount == 4 && bCount == 0) || (rCount == 3 && bCount == 2) -> { summary = "✨ 五等奖 (命中 $rCount+$bCount)"; isWon = true }
                    (rCount == 3 && bCount == 1) || (rCount == 2 && bCount == 2) -> { summary = "✨ 六等奖 (命中 $rCount+$bCount)"; isWon = true }
                    (rCount == 3 && bCount == 0) || (rCount == 2 && bCount == 1) || (rCount == 1 && bCount == 2) || (rCount == 0 && bCount == 2) -> {
                        summary = "✨ 七等奖 (命中 $rCount+$bCount)"; isWon = true
                    }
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
                val positionalHits = predReds.size.let { if (it == 3 && actualReds.size == 3) predReds.zip(actualReds).count { (a, b) -> a == b } else 0 }
                val isGroupMatch = predReds.size == 3 && predReds.sorted() == actualReds.sorted()
                val distinctActual = actualReds.distinct().size
                val actualSum = actualReds.sum()
                val matchCount = predReds.count { it >= 0 && it in actualRedSet }
                when (prediction.digit3PlayType) {
                    com.lottery.analyzer.data.model.Digit3PlayType.DIRECT -> {
                        if (positionalHits == 3) {
                            summary = "🎉 直选全中！(单注1040元)"; isWon = true
                        } else {
                            summary = "直选未中奖 (按位命中 $positionalHits 个，包含 $matchCount 个数字)"
                        }
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.GROUP_3 -> {
                        if (isGroupMatch && distinctActual == 2) {
                            summary = "🎉 组选3中奖！(单注346元)"; isWon = true
                        } else {
                            summary = "组选3未中奖 (开奖为${drawShapeLabel(distinctActual)}，匹配 $matchCount 个数字)"
                        }
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.GROUP_6 -> {
                        if (isGroupMatch && distinctActual == 3) {
                            summary = "🎉 组选6中奖！(单注173元)"; isWon = true
                        } else {
                            summary = "组选6未中奖 (开奖为${drawShapeLabel(distinctActual)}，匹配 $matchCount 个数字)"
                        }
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.TONG_XUAN -> when (positionalHits) {
                        3 -> { summary = "🎉 通选1中奖！(单注470元)"; isWon = true }
                        2 -> { summary = "✨ 通选2中奖！(按位中2位，单注21元)"; isWon = true }
                        else -> summary = "通选未中奖 (按位命中 $positionalHits 位)"
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.SUM -> {
                        val pickedSum = predReds.firstOrNull() ?: -1
                        if (pickedSum == actualSum) {
                            val prize = fc3dSumPrize(actualSum)
                            summary = "🎉 和数中奖！(和值 $actualSum，单注${prize}元)"; isWon = true
                        } else {
                            summary = "和数未中奖 (预测和值 $pickedSum，开奖和值 $actualSum)"
                        }
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.BAO_XUAN_3 -> when {
                        distinctActual == 2 && positionalHits == 3 -> { summary = "🎉 包选3全中！(单注693元)"; isWon = true }
                        distinctActual == 2 && isGroupMatch -> { summary = "✨ 包选3组中！(单注173元)"; isWon = true }
                        else -> summary = "包选3未中奖 (开奖为${drawShapeLabel(distinctActual)})"
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.BAO_XUAN_6 -> when {
                        distinctActual == 3 && positionalHits == 3 -> { summary = "🎉 包选6全中！(单注606元)"; isWon = true }
                        distinctActual == 3 && isGroupMatch -> { summary = "✨ 包选6组中！(单注86元)"; isWon = true }
                        else -> summary = "包选6未中奖 (开奖为${drawShapeLabel(distinctActual)})"
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.ONE_D -> {
                        val hit = predReds.size == 3 && actualReds.size == 3 &&
                            predReds.indices.any { idx -> predReds[idx] in 0..9 && predReds[idx] == actualReds[idx] }
                        if (hit) {
                            summary = "🎉 1D猜中！(单注10元)"; isWon = true
                        } else {
                            summary = "1D未中奖"
                        }
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.GUESS_1D -> {
                        val d = predReds.firstOrNull() ?: -1
                        val count = actualReds.count { it == d }
                        when (count) {
                            1 -> { summary = "✨ 猜1D中1个！(单注2元)"; isWon = true }
                            2 -> { summary = "🎉 猜1D中2个！(单注12元)"; isWon = true }
                            3 -> { summary = "🎉 猜1D中3个！(单注230元)"; isWon = true }
                            else -> summary = "猜1D未中奖 (数字 $d 未开出)"
                        }
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.TWO_D -> {
                        val hit = predReds.size == 3 && actualReds.size == 3 &&
                            predReds.indices.filter { predReds[it] in 0..9 }.let { idxs ->
                                idxs.size == 2 && idxs.all { predReds[it] == actualReds[it] }
                            }
                        if (hit) {
                            summary = "🎉 2D猜中！(单注104元)"; isWon = true
                        } else {
                            summary = "2D未中奖"
                        }
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.GUESS_2D -> {
                        if (predReds.size == 2) {
                            val (d1, d2) = predReds
                            if (d1 == d2) {
                                if (actualReds.count { it == d1 } >= 2) {
                                    summary = "🎉 猜2D两同号中奖！(单注37元)"; isWon = true
                                } else {
                                    summary = "猜2D两同号未中奖"
                                }
                            } else {
                                if (d1 in actualReds && d2 in actualReds) {
                                    summary = "✨ 猜2D两不同号中奖！(单注19元)"; isWon = true
                                } else {
                                    summary = "猜2D两不同号未中奖"
                                }
                            }
                        } else summary = "猜2D记录无效"
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.GUESS_BIG_SMALL -> {
                        val pickBig = predReds.firstOrNull() == 1
                        val hit = (pickBig && actualSum in 19..27) || (!pickBig && actualSum in 0..8)
                        if (hit) {
                            summary = "🎉 猜大小中奖！(和值$actualSum，单注6元)"; isWon = true
                        } else {
                            summary = "猜大小未中奖 (开奖和值 $actualSum)"
                        }
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.GUESS_THREE_SAME -> {
                        if (distinctActual == 1) {
                            summary = "🎉 猜三同中奖！(豹子${actualReds.joinToString("")}，单注104元)"; isWon = true
                        } else {
                            summary = "猜三同未中奖 (开奖非豹子)"
                        }
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.TRACTOR -> {
                        val isTractor = actualReds.size == 3 && (
                            (actualReds[1] - actualReds[0] == 1 && actualReds[2] - actualReds[1] == 1) ||
                                (actualReds[0] - actualReds[1] == 1 && actualReds[1] - actualReds[2] == 1)
                            )
                        if (isTractor) {
                            summary = "🎉 拖拉机中奖！(顺子${actualReds.joinToString("")}，单注65元)"; isWon = true
                        } else {
                            summary = "拖拉机未中奖 (开奖非连续顺子)"
                        }
                    }
                    com.lottery.analyzer.data.model.Digit3PlayType.GUESS_ODD_EVEN -> {
                        val pickOdd = predReds.firstOrNull() == 1
                        val hit = (pickOdd && actualReds.all { it % 2 != 0 }) || (!pickOdd && actualReds.all { it % 2 == 0 })
                        if (hit) {
                            summary = "🎉 猜奇偶中奖！(单注8元)"; isWon = true
                        } else {
                            summary = "猜奇偶未中奖"
                        }
                    }
                    null -> when {
                        positionalHits == 3 -> { summary = "🎉 直选全中！(单注1040元)"; isWon = true }
                        isGroupMatch && distinctActual == 2 -> { summary = "🎉 组选3中奖！(单注346元)"; isWon = true }
                        isGroupMatch && distinctActual == 3 -> { summary = "🎉 组选6中奖！(单注173元)"; isWon = true }
                        else -> summary = "未中奖 (按位命中 $positionalHits 个，包含 $matchCount 个数字)"
                    }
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

    private fun verifySsqOrDltMultiBet(
        prediction: com.lottery.analyzer.data.model.PredictionRecord,
        actualDraw: LotteryRecord,
        actualRedSet: Set<Int>,
        actualBlueSet: Set<Int>,
        hitReds: List<Int>,
        hitBlues: List<Int>
    ): com.lottery.analyzer.data.model.PredictionVerificationResult {
        val type = prediction.lotteryType
        fun comb(n: Int, k: Int): Long {
            if (k < 0 || k > n) return 0L
            if (k == 0 || k == n) return 1L
            var res = 1L
            val m = minOf(k, n - k)
            for (i in 1..m) res = res * (n - i + 1) / i
            return res
        }

        val redDans = prediction.redDanBalls
        val redTuos = prediction.redBalls
        val blueDans = prediction.blueDanBalls
        val blueTuos = prediction.blueBalls

        val redDanHit = redDans.count { it in actualRedSet }
        val redTuoHit = redTuos.count { it in actualRedSet }
        val redTuoMiss = redTuos.size - redTuoHit
        val redPickFromTuo = type.redCount - redDans.size

        val blueDanHit = blueDans.count { it in actualBlueSet }
        val blueTuoHit = blueTuos.count { it in actualBlueSet }
        val blueTuoMiss = blueTuos.size - blueTuoHit
        val bluePickFromTuo = type.blueCount - blueDans.size

        val prizeCounts = linkedMapOf<String, Long>()
        for (rt in 0..minOf(redPickFromTuo, redTuoHit)) {
            val redWays = comb(redTuoHit, rt) * comb(redTuoMiss, redPickFromTuo - rt)
            if (redWays == 0L) continue
            val rHit = redDanHit + rt
            for (bt in 0..minOf(bluePickFromTuo, blueTuoHit)) {
                val blueWays = comb(blueTuoHit, bt) * comb(blueTuoMiss, bluePickFromTuo - bt)
                if (blueWays == 0L) continue
                val bHit = blueDanHit + bt
                val ways = redWays * blueWays
                val label = if (type == LotteryType.SSQ) {
                    when {
                        rHit == 6 && bHit == 1 -> "一等奖"
                        rHit == 6 && bHit == 0 -> "二等奖"
                        rHit == 5 && bHit == 1 -> "三等奖"
                        (rHit == 5 && bHit == 0) || (rHit == 4 && bHit == 1) -> "四等奖"
                        (rHit == 4 && bHit == 0) || (rHit == 3 && bHit == 1) -> "五等奖"
                        bHit == 1 -> "六等奖"
                        rHit == 3 && bHit == 0 && actualDraw.hasFuyunPrize -> "福运奖"
                        else -> null
                    }
                } else {
                    when {
                        rHit == 5 && bHit == 2 -> "一等奖"
                        rHit == 5 && bHit == 1 -> "二等奖"
                        (rHit == 5 && bHit == 0) || (rHit == 4 && bHit == 2) -> "三等奖"
                        rHit == 4 && bHit == 1 -> "四等奖"
                        (rHit == 4 && bHit == 0) || (rHit == 3 && bHit == 2) -> "五等奖"
                        (rHit == 3 && bHit == 1) || (rHit == 2 && bHit == 2) -> "六等奖"
                        (rHit == 3 && bHit == 0) || (rHit == 2 && bHit == 1) || (rHit == 1 && bHit == 2) || (rHit == 0 && bHit == 2) -> "七等奖"
                        else -> null
                    }
                }
                if (label != null) {
                    prizeCounts[label] = (prizeCounts[label] ?: 0L) + ways
                }
            }
        }

        val totalBets = comb(redTuos.size, redPickFromTuo) * comb(blueTuos.size, bluePickFromTuo)
        val totalWonBets = prizeCounts.values.sum()
        val addTag = if (type == LotteryType.DLT && prediction.isDltAddition) "[追加]" else ""
        val prizeOrder = listOf("一等奖", "二等奖", "三等奖", "四等奖", "五等奖", "六等奖", "七等奖", "福运奖")
        val orderedPrizes = prizeCounts.entries.sortedBy { entry ->
            prizeOrder.indexOf(entry.key).let { if (it >= 0) it else Int.MAX_VALUE }
        }
        val summary = if (totalWonBets > 0L) {
            val detail = orderedPrizes.joinToString("、") { "${it.key}×${it.value}注" }
            "🎉 ${prediction.kind.title}$addTag 共${totalBets}注，中${totalWonBets}注 ($detail)"
        } else {
            "${prediction.kind.title}$addTag 共${totalBets}注未中奖（命中 ${hitReds.size}+${hitBlues.size}）"
        }

        return com.lottery.analyzer.data.model.PredictionVerificationResult(
            record = prediction,
            isDrawn = true,
            actualRecord = actualDraw,
            hitRedBalls = hitReds,
            hitBlueBalls = hitBlues,
            resultSummary = summary,
            isWon = totalWonBets > 0L
        )
    }

    private fun drawShapeLabel(distinctCount: Int): String = when (distinctCount) {
        1 -> "豹子"
        2 -> "组三"
        else -> "组六"
    }

    private fun fc3dSumPrize(sum: Int): Int = when (sum) {
        0, 27 -> 1040
        1, 26 -> 345
        2, 25 -> 172
        3, 24 -> 104
        4, 23 -> 69
        5, 22 -> 49
        6, 21 -> 37
        7, 20 -> 29
        8, 19 -> 23
        9, 18 -> 19
        10, 17 -> 16
        11, 16 -> 15
        12, 15 -> 15
        13, 14 -> 14
        else -> 0
    }
}
