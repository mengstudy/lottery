package com.lottery.analyzer.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lottery.analyzer.data.model.BlueSource
import com.lottery.analyzer.data.model.LotteryType
import com.lottery.analyzer.data.model.PredictionKind
import com.lottery.analyzer.data.model.PredictionRules
import com.lottery.analyzer.ui.theme.BluePrimary
import com.lottery.analyzer.ui.theme.RedPrimary
import com.lottery.analyzer.ui.theme.TextPrimary
import com.lottery.analyzer.ui.theme.TextSecondary
import com.lottery.analyzer.ui.viewmodel.LotteryViewModel

/**
 * 双色球 / 大乐透 复式、胆拖与大乐透追加投注选号卡片
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SsqDltPlayCard(
    lotteryType: LotteryType,
    viewModel: LotteryViewModel
) {
    if (lotteryType != LotteryType.SSQ && lotteryType != LotteryType.DLT) return

    var isDanTuo by remember(lotteryType) { mutableStateOf(false) }
    var isAddition by remember(lotteryType) { mutableStateOf(false) }
    var pickingRedDan by remember(lotteryType) { mutableStateOf(true) }
    var pickingBlueDan by remember(lotteryType) { mutableStateOf(false) }

    var redDans by remember(lotteryType) { mutableStateOf(emptySet<Int>()) }
    var redTuos by remember(lotteryType) { mutableStateOf(emptySet<Int>()) }
    var blueDans by remember(lotteryType) { mutableStateOf(emptySet<Int>()) }
    var blueTuos by remember(lotteryType) { mutableStateOf(emptySet<Int>()) }

    val maxRedDan = if (lotteryType == LotteryType.SSQ) 5 else 4
    val maxBlueDan = if (lotteryType == LotteryType.DLT) 1 else 0

    val activeRedDans = if (isDanTuo) redDans.sorted() else emptyList()
    val activeBlueDans = if (isDanTuo && maxBlueDan > 0) blueDans.sorted() else emptyList()
    val sortedRedTuos = redTuos.sorted()
    val sortedBlueTuos = blueTuos.sorted()

    val betCount = PredictionRules.countBets(
        type = lotteryType,
        redDans = activeRedDans,
        redTuos = sortedRedTuos,
        blueDans = activeBlueDans,
        blueTuos = sortedBlueTuos
    )
    val unitCost = if (lotteryType == LotteryType.DLT && isAddition) 3L else 2L

    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = Color.White),
        elevation = CardDefaults.cardElevation(defaultElevation = 2.dp)
    ) {
        Column(modifier = Modifier.padding(14.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = "${lotteryType.title} · 复式 / 胆拖选号台",
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Bold,
                    color = TextPrimary
                )
                if (betCount > 0) {
                    Text(
                        text = "$betCount 注 · ${betCount * unitCost} 元",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                        color = RedPrimary
                    )
                }
            }

            Spacer(modifier = Modifier.height(8.dp))

            // 玩法模式切换：复式 vs 胆拖 + 大乐透追加
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                ModeChip(
                    label = "复式投注",
                    selected = !isDanTuo,
                    onClick = { isDanTuo = false }
                )
                ModeChip(
                    label = "胆拖投注",
                    selected = isDanTuo,
                    onClick = { isDanTuo = true }
                )
                if (lotteryType == LotteryType.DLT) {
                    Spacer(modifier = Modifier.weight(1f))
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .clickable { isAddition = !isAddition }
                            .padding(end = 4.dp)
                    ) {
                        Checkbox(
                            checked = isAddition,
                            onCheckedChange = { isAddition = it }
                        )
                        Text(
                            text = "追加(+1元)",
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            color = if (isAddition) RedPrimary else TextSecondary
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.height(10.dp))

            // 红球选区标题与胆/拖切换
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = if (isDanTuo) {
                        "前区红球（红胆 ${redDans.size}/$maxRedDan，红拖 ${redTuos.size}）"
                    } else {
                        "前区红球（已选 ${redTuos.size} 个）"
                    },
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = TextPrimary
                )
                if (isDanTuo) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        ModeChip("选红胆", pickingRedDan) { pickingRedDan = true }
                        ModeChip("选红拖", !pickingRedDan) { pickingRedDan = false }
                    }
                }
            }

            Spacer(modifier = Modifier.height(6.dp))

            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                for (num in 1..lotteryType.maxRedNumber) {
                    val inDan = isDanTuo && num in redDans
                    val inTuo = num in redTuos
                    val bgColor = when {
                        inDan -> Color(0xFFD97706)
                        inTuo -> RedPrimary
                        else -> Color(0xFFF1F5F9)
                    }
                    val textColor = if (inDan || inTuo) Color.White else TextPrimary
                    Box(
                        modifier = Modifier
                            .size(30.dp)
                            .clip(CircleShape)
                            .background(bgColor)
                            .clickable {
                                if (!isDanTuo) {
                                    redTuos = if (inTuo) redTuos - num else redTuos + num
                                } else if (pickingRedDan) {
                                    if (inDan) {
                                        redDans = redDans - num
                                    } else if (redDans.size < maxRedDan) {
                                        redDans = redDans + num
                                        redTuos = redTuos - num
                                    }
                                } else {
                                    if (inTuo) {
                                        redTuos = redTuos - num
                                    } else {
                                        redTuos = redTuos + num
                                        redDans = redDans - num
                                    }
                                }
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = if (inDan) "${num}胆" else num.toString().padStart(2, '0'),
                            fontSize = if (inDan) 10.sp else 11.sp,
                            fontWeight = FontWeight.Bold,
                            color = textColor
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.height(10.dp))

            // 蓝球选区标题与大乐透后区胆/拖切换
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = if (isDanTuo && maxBlueDan > 0) {
                        "后区蓝球（蓝胆 ${blueDans.size}/$maxBlueDan，蓝拖 ${blueTuos.size}）"
                    } else {
                        "后区蓝球（已选 ${blueTuos.size} 个）"
                    },
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = TextPrimary
                )
                if (isDanTuo && maxBlueDan > 0) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        ModeChip("选蓝胆", pickingBlueDan) { pickingBlueDan = true }
                        ModeChip("选蓝拖", !pickingBlueDan) { pickingBlueDan = false }
                    }
                }
            }

            Spacer(modifier = Modifier.height(6.dp))

            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                for (num in 1..lotteryType.maxBlueNumber) {
                    val inDan = isDanTuo && maxBlueDan > 0 && num in blueDans
                    val inTuo = num in blueTuos
                    val bgColor = when {
                        inDan -> Color(0xFF7C3AED)
                        inTuo -> BluePrimary
                        else -> Color(0xFFF1F5F9)
                    }
                    val textColor = if (inDan || inTuo) Color.White else TextPrimary
                    Box(
                        modifier = Modifier
                            .size(30.dp)
                            .clip(CircleShape)
                            .background(bgColor)
                            .clickable {
                                if (!isDanTuo || maxBlueDan == 0) {
                                    blueTuos = if (inTuo) blueTuos - num else blueTuos + num
                                } else if (pickingBlueDan) {
                                    if (inDan) {
                                        blueDans = blueDans - num
                                    } else if (blueDans.size < maxBlueDan) {
                                        blueDans = blueDans + num
                                        blueTuos = blueTuos - num
                                    }
                                } else {
                                    if (inTuo) {
                                        blueTuos = blueTuos - num
                                    } else {
                                        blueTuos = blueTuos + num
                                        blueDans = blueDans - num
                                    }
                                }
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = if (inDan) "${num}胆" else num.toString().padStart(2, '0'),
                            fontSize = if (inDan) 10.sp else 11.sp,
                            fontWeight = FontWeight.Bold,
                            color = textColor
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.height(10.dp))

            val ruleHint = when {
                lotteryType == LotteryType.SSQ && isDanTuo ->
                    "双色球胆拖规则：红胆 1~5 个，红拖 ≥ 2 个且胆+拖 ≥ 7 个，蓝球 ≥ 1 个"
                lotteryType == LotteryType.SSQ ->
                    "双色球复式规则：红球 ≥ 6 个、蓝球 ≥ 1 个，且红+蓝 > 7 个"
                isDanTuo ->
                    "大乐透胆拖规则：前区 1~4 胆+拖 ≥ 6（若设后区胆 1 个则后区拖 ≥ 2 个）"
                else ->
                    "大乐透复式规则：前区 ≥ 5 个、后区 ≥ 2 个（支持勾选追加 +1元/注）"
            }
            Text(text = ruleHint, fontSize = 11.sp, color = TextSecondary)

            Spacer(modifier = Modifier.height(10.dp))

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                OutlinedButton(
                    onClick = {
                        redDans = emptySet()
                        redTuos = emptySet()
                        blueDans = emptySet()
                        blueTuos = emptySet()
                    },
                    shape = RoundedCornerShape(10.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Text("清空重选", fontSize = 13.sp)
                }

                Button(
                    onClick = {
                        val kind = when {
                            isDanTuo -> PredictionKind.DAN_TUO
                            betCount > 1L -> PredictionKind.COMPOUND
                            else -> PredictionKind.SINGLE
                        }
                        val strategyName = buildString {
                            append(if (isDanTuo) "自选胆拖" else if (betCount > 1L) "自选复式" else "自选单式")
                            if (lotteryType == LotteryType.DLT && isAddition) append("·追加")
                        }
                        viewModel.savePredictionRecord(
                            redBalls = sortedRedTuos,
                            blueBalls = sortedBlueTuos,
                            strategy = strategyName,
                            kind = kind,
                            blueSource = BlueSource.PROVIDED,
                            redDanBalls = activeRedDans,
                            blueDanBalls = activeBlueDans,
                            isDltAddition = lotteryType == LotteryType.DLT && isAddition
                        )
                    },
                    colors = ButtonDefaults.buttonColors(containerColor = RedPrimary),
                    shape = RoundedCornerShape(10.dp),
                    modifier = Modifier.weight(2f)
                ) {
                    Text("保存至预测记录", fontSize = 13.sp, fontWeight = FontWeight.Bold)
                }
            }
        }
    }
}

@Composable
private fun ModeChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit
) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(8.dp))
            .background(if (selected) BluePrimary else Color(0xFFF1F5F9))
            .border(1.dp, if (selected) BluePrimary else Color(0xFFE2E8F0), RoundedCornerShape(8.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 5.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = label,
            fontSize = 12.sp,
            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
            color = if (selected) Color.White else TextPrimary
        )
    }
}
