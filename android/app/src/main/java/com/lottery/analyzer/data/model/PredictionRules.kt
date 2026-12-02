package com.lottery.analyzer.data.model

object PredictionRules {
    fun inferPlay(type: LotteryType, reds: List<Int>): Kl8PlayType? =
        if (type == LotteryType.KL8) Kl8PlayType.values().firstOrNull { it.pickCount == reds.size } else null

    fun classify(type: LotteryType, reds: List<Int>, blues: List<Int>): PredictionKind {
        if (type == LotteryType.KL8) return if (reds.size in 1..10) PredictionKind.SINGLE else PredictionKind.REFERENCE
        return when {
            reds.size == type.redCount && blues.size == type.blueCount -> PredictionKind.SINGLE
            reds.size >= type.redCount && blues.size >= type.blueCount -> PredictionKind.COMPOUND
            else -> PredictionKind.REFERENCE
        }
    }

    fun validate(draft: PredictionDraft) {
        val type = draft.lotteryType
        require(draft.redBalls.isNotEmpty()) { "请先选择红球" }
        require(type == LotteryType.KL8 || draft.kl8PlayType == null) { "当前彩种不支持快乐8玩法" }
        require(type.isDigit3Type || draft.digit3PlayType == null) { "当前彩种不支持3位数字玩法" }
        if (type.isDigit3Type && draft.kind == PredictionKind.SINGLE && draft.digit3PlayType != null) {
            require(draft.digit3PlayType in Digit3PlayType.availableFor(type)) { "${type.title}不支持${draft.digit3PlayType.title}玩法" }
            require(draft.blueBalls.isEmpty()) { "${type.title}无蓝球" }
            require(draft.redDanBalls.isEmpty() && draft.blueDanBalls.isEmpty()) { "${type.title}不支持胆码" }
            require(!draft.isDltAddition) { "仅大乐透支持追加投注" }
            require(draft.digit3PlayType.matchesShape(draft.redBalls)) {
                "单注号码形态不符合${draft.digit3PlayType.title}要求"
            }
            return
        }
        require(draft.redBalls.all { it in type.redRange }) { "红球超出范围" }
        if (!type.allowDuplicateRed || draft.kind == PredictionKind.COMPOUND) {
            require(draft.redBalls.distinct().size == draft.redBalls.size) { "红球重复或超出范围" }
        }
        require(draft.blueBalls.distinct().size == draft.blueBalls.size && draft.blueBalls.all { it in 1..type.maxBlueNumber }) { "蓝球重复或超出范围" }
        require(draft.redDanBalls.distinct().size == draft.redDanBalls.size && draft.redDanBalls.all { it in type.redRange }) { "红球胆码重复或超出范围" }
        require(draft.blueDanBalls.distinct().size == draft.blueDanBalls.size && draft.blueDanBalls.all { it in 1..type.maxBlueNumber }) { "蓝球胆码重复或超出范围" }
        require((draft.redDanBalls intersect draft.redBalls.toSet()).isEmpty()) { "红球胆码与拖码不能重复" }
        require((draft.blueDanBalls intersect draft.blueBalls.toSet()).isEmpty()) { "蓝球胆码与拖码不能重复" }
        require(!draft.isDltAddition || type == LotteryType.DLT) { "仅大乐透支持追加投注" }
        when (draft.kind) {
            PredictionKind.SINGLE -> {
                val expected = if (type == LotteryType.KL8) requireNotNull(draft.kl8PlayType) { "请选择快乐8玩法" }.pickCount else type.redCount
                require(draft.redBalls.size == expected && draft.blueBalls.size == type.blueCount) { "单注号码数量与玩法不匹配" }
                require(draft.redDanBalls.isEmpty() && draft.blueDanBalls.isEmpty()) { "单注不能包含胆码" }
            }
            PredictionKind.COMPOUND -> {
                val pick = if (type == LotteryType.KL8) requireNotNull(draft.kl8PlayType) { "请选择复式玩法" }.pickCount else type.redCount
                require(draft.redBalls.size >= pick && draft.blueBalls.size >= type.blueCount) { "复式池号码不足" }
                require(draft.redBalls.size > pick || draft.blueBalls.size > type.blueCount) { "复式池应包含多于一注的号码" }
                require(draft.redDanBalls.isEmpty() && draft.blueDanBalls.isEmpty()) { "复式不能包含胆码" }
            }
            PredictionKind.DAN_TUO -> {
                require(type == LotteryType.SSQ || type == LotteryType.DLT) { "当前彩种不支持胆拖玩法" }
                if (type == LotteryType.SSQ) {
                    require(draft.redDanBalls.size in 1..5) { "双色球红球胆码须为 1~5 个" }
                    require(draft.redDanBalls.size + draft.redBalls.size >= 7) { "双色球红球胆码与拖码之和须不少于 7 个" }
                    require(draft.blueBalls.isNotEmpty() && draft.blueDanBalls.isEmpty()) { "双色球须至少选择 1 个蓝球，且不支持蓝球胆码" }
                } else {
                    val hasRedDan = draft.redDanBalls.isNotEmpty()
                    val hasBlueDan = draft.blueDanBalls.isNotEmpty()
                    require(hasRedDan || hasBlueDan) { "大乐透胆拖须至少选择前区或后区胆码" }
                    if (hasRedDan) {
                        require(draft.redDanBalls.size in 1..4) { "大乐透前区胆码须为 1~4 个" }
                        require(draft.redDanBalls.size + draft.redBalls.size >= 6) { "大乐透前区胆码与拖码之和须不少于 6 个" }
                    } else {
                        require(draft.redBalls.size >= 5) { "大乐透前区号码须不少于 5 个" }
                    }
                    if (hasBlueDan) {
                        require(draft.blueDanBalls.size == 1) { "大乐透后区胆码须为 1 个" }
                        require(draft.blueBalls.size >= 2) { "大乐透后区拖码须不少于 2 个" }
                    } else {
                        require(draft.blueBalls.size >= 2) { "大乐透后区号码须不少于 2 个" }
                    }
                }
            }
            PredictionKind.REFERENCE -> Unit
            PredictionKind.LEGACY_UNCONFIRMED -> error("新记录必须明确注型")
        }
    }

    /** 计算双色球 / 大乐透复式或胆拖的总注数 */
    fun countBets(type: LotteryType, redDans: List<Int>, redTuos: List<Int>, blueDans: List<Int>, blueTuos: List<Int>): Long {
        fun comb(n: Int, k: Int): Long {
            if (k < 0 || k > n) return 0L
            if (k == 0 || k == n) return 1L
            var res = 1L
            val m = minOf(k, n - k)
            for (i in 1..m) res = res * (n - i + 1) / i
            return res
        }
        val redWays = comb(redTuos.size, type.redCount - redDans.size)
        val blueWays = comb(blueTuos.size, type.blueCount - blueDans.size)
        return redWays * blueWays
    }

    fun validateTarget(issue: String) {
        require(issue.length in 5..12 && issue.all { it in '0'..'9' }) { "请输入已核对的官方期号（5~12位数字）" }
    }

    fun validate(record: PredictionRecord) {
        validateTarget(record.targetIssue)
        validate(PredictionDraft(record.lotteryType, record.redBalls, record.blueBalls, record.strategy, record.kind, record.kl8PlayType, record.blueSource, digit3PlayType = record.digit3PlayType, redDanBalls = record.redDanBalls, blueDanBalls = record.blueDanBalls, isDltAddition = record.isDltAddition))
    }
}
