package com.lottery.analyzer.data.engine

import com.lottery.analyzer.data.model.*

object LotteryBetGenerator {
    fun generate(
        type: LotteryType,
        analysis: IssueAnalysis?,
        digit3PlayType: Digit3PlayType = Digit3PlayType.DIRECT
    ): GeneratedLotteryBet {
        val matching = analysis?.takeIf { it.lotteryType == type }
        val hotPool = (matching?.hotNumbers ?: emptyList()).shuffled()
        val warmPool = (matching?.warmNumbers ?: emptyList()).shuffled()
        val coldPool = (matching?.coldNumbers ?: emptyList()).shuffled()
        val pickedReds = mutableListOf<Int>()
        when (type) {
            LotteryType.SSQ -> {
                // 双色球6红：3热 + 2温 + 1冷
                pickedReds.addAll(hotPool.take(3))
                pickedReds.addAll(warmPool.take(2))
                pickedReds.addAll(coldPool.take(1))
            }
            LotteryType.DLT -> {
                // 大乐透5红：2热 + 2温 + 1冷
                pickedReds.addAll(hotPool.take(2))
                pickedReds.addAll(warmPool.take(2))
                pickedReds.addAll(coldPool.take(1))
            }
            LotteryType.KL8 -> {
                // 快乐8选十：5热 + 3温 + 2冷
                pickedReds.addAll(hotPool.take(5))
                pickedReds.addAll(warmPool.take(3))
                pickedReds.addAll(coldPool.take(2))
            }
            LotteryType.FC3D, LotteryType.PL3 -> {
                val weightedPool = (hotPool + hotPool + warmPool + type.redRange.toList()).ifEmpty { type.redRange.toList() }
                when (digit3PlayType) {
                    Digit3PlayType.DIRECT, Digit3PlayType.TONG_XUAN -> {
                        repeat(3) { pickedReds.add(weightedPool.random()) }
                        return GeneratedLotteryBet(redBalls = pickedReds, blueBalls = emptyList())
                    }
                    Digit3PlayType.GROUP_3, Digit3PlayType.BAO_XUAN_3 -> {
                        val first = weightedPool.random()
                        val secondPool = weightedPool.filter { it != first }.ifEmpty { type.redRange.filter { it != first } }
                        val second = secondPool.random()
                        val res = listOf(first, first, second)
                        return GeneratedLotteryBet(
                            redBalls = if (digit3PlayType == Digit3PlayType.BAO_XUAN_3) res.shuffled() else res.sorted(),
                            blueBalls = emptyList()
                        )
                    }
                    Digit3PlayType.GROUP_6, Digit3PlayType.BAO_XUAN_6 -> {
                        val distinctPool = mutableListOf<Int>()
                        while (distinctPool.size < 3) {
                            val candidate = weightedPool.random()
                            if (candidate !in distinctPool) distinctPool.add(candidate)
                        }
                        return GeneratedLotteryBet(
                            redBalls = if (digit3PlayType == Digit3PlayType.BAO_XUAN_6) distinctPool.shuffled() else distinctPool.sorted(),
                            blueBalls = emptyList()
                        )
                    }
                    Digit3PlayType.ONE_D -> {
                        val pos = (0..2).random()
                        val list = MutableList(3) { -1 }
                        list[pos] = weightedPool.random()
                        return GeneratedLotteryBet(redBalls = list, blueBalls = emptyList())
                    }
                    Digit3PlayType.GUESS_1D -> {
                        return GeneratedLotteryBet(redBalls = listOf(weightedPool.random()), blueBalls = emptyList())
                    }
                    Digit3PlayType.TWO_D -> {
                        val skipPos = (0..2).random()
                        val list = List(3) { idx -> if (idx == skipPos) -1 else weightedPool.random() }
                        return GeneratedLotteryBet(redBalls = list, blueBalls = emptyList())
                    }
                    Digit3PlayType.GUESS_2D -> {
                        val pair = listOf(weightedPool.random(), weightedPool.random()).sorted()
                        return GeneratedLotteryBet(redBalls = pair, blueBalls = emptyList())
                    }
                    Digit3PlayType.SUM -> {
                        val s = (weightedPool.random() + weightedPool.random() + weightedPool.random()).coerceIn(0, 27)
                        return GeneratedLotteryBet(redBalls = listOf(s), blueBalls = emptyList())
                    }
                    Digit3PlayType.GUESS_BIG_SMALL, Digit3PlayType.GUESS_ODD_EVEN -> {
                        return GeneratedLotteryBet(redBalls = listOf((0..1).random()), blueBalls = emptyList())
                    }
                    Digit3PlayType.GUESS_THREE_SAME, Digit3PlayType.TRACTOR -> {
                        return GeneratedLotteryBet(redBalls = listOf(1), blueBalls = emptyList())
                    }
                }
            }
            LotteryType.PL5 -> {
                // 数字排列型按位生成：允许重复，保留位序
                val weightedPool = (hotPool + hotPool + warmPool + type.redRange.toList()).ifEmpty { type.redRange.toList() }
                repeat(type.redCount) {
                    pickedReds.add(weightedPool.random())
                }
                return GeneratedLotteryBet(
                    redBalls = pickedReds,
                    blueBalls = emptyList()
                )
            }
        }

        val unique = pickedReds.filter { it in type.redRange }.distinct()
        pickedReds.clear()
        pickedReds.addAll(unique)
        // 补足所需红球个数
        val targetRedCount = if (type == LotteryType.KL8) 10 else type.redCount
        while (pickedReds.size < targetRedCount) {
            val remain = type.redRange.filter { it !in pickedReds }
            if (remain.isNotEmpty()) {
                pickedReds.add(remain.random())
            } else break
        }

        // 蓝球随机生成
        val pickedBlues = mutableListOf<Int>()
        when (type) {
            LotteryType.SSQ -> {
                // 双色球 1 个蓝球 (1-16)
                pickedBlues.add((1..16).random())
            }
            LotteryType.DLT -> {
                // 大乐透 2 个蓝球 (1-12，不重复)
                val bluePool = (1..12).shuffled()
                pickedBlues.addAll(bluePool.take(2))
            }
            LotteryType.KL8, LotteryType.FC3D, LotteryType.PL3, LotteryType.PL5 -> {
                // 无蓝球
            }
        }

        return GeneratedLotteryBet(
            redBalls = pickedReds.sorted(),
            blueBalls = pickedBlues.sorted()
        )
    }
}
