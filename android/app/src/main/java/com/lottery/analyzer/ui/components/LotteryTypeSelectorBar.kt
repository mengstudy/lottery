package com.lottery.analyzer.ui.components

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lottery.analyzer.data.model.LotteryType
import com.lottery.analyzer.ui.theme.BluePrimary
import com.lottery.analyzer.ui.theme.GreenPrimary
import com.lottery.analyzer.ui.theme.OrangePrimary
import com.lottery.analyzer.ui.theme.PurplePrimary
import com.lottery.analyzer.ui.theme.RedPrimary
import com.lottery.analyzer.ui.theme.TextPrimary
import com.lottery.analyzer.ui.theme.TextSecondary

@Composable
fun LotteryTypeSelectorBar(
    currentType: LotteryType,
    onSelectType: (LotteryType) -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(Color.White)
            .padding(3.dp),
        horizontalArrangement = Arrangement.spacedBy(3.dp)
    ) {
        LotteryType.values().forEach { type ->
            val isSelected = type == currentType
            val activeColor = when (type) {
                LotteryType.SSQ -> RedPrimary
                LotteryType.DLT -> BluePrimary
                LotteryType.KL8 -> OrangePrimary
                LotteryType.FC3D -> GreenPrimary
                LotteryType.PL3 -> Color(0xFF00897B)
                LotteryType.PL5 -> PurplePrimary
            }

            val bgColor by animateColorAsState(
                targetValue = if (isSelected) activeColor else Color.Transparent,
                animationSpec = tween(durationMillis = 200),
                label = "typeBgColor"
            )

            val textColor by animateColorAsState(
                targetValue = if (isSelected) Color.White else TextPrimary,
                animationSpec = tween(durationMillis = 200),
                label = "typeTextColor"
            )

            val subTextColor by animateColorAsState(
                targetValue = if (isSelected) Color.White.copy(alpha = 0.85f) else TextSecondary,
                animationSpec = tween(durationMillis = 200),
                label = "typeSubTextColor"
            )

            Box(
                modifier = Modifier
                    .weight(1f)
                    .then(
                        if (isSelected) {
                            Modifier.shadow(elevation = 3.dp, shape = RoundedCornerShape(9.dp))
                        } else Modifier
                    )
                    .clip(RoundedCornerShape(9.dp))
                    .background(bgColor)
                    .clickable { onSelectType(type) }
                    .padding(horizontal = 2.dp, vertical = 6.dp),
                contentAlignment = Alignment.Center
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(
                            modifier = Modifier
                                .size(4.dp)
                                .clip(CircleShape)
                                .background(if (isSelected) Color.White else activeColor)
                        )
                        Spacer(modifier = Modifier.width(2.dp))
                        Text(
                            text = type.title,
                            fontSize = 11.sp,
                            maxLines = 1,
                            softWrap = false,
                            fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Medium,
                            color = textColor
                        )
                    }

                    Spacer(modifier = Modifier.height(1.dp))

                    Text(
                        text = when (type) {
                            LotteryType.SSQ -> "6+1"
                            LotteryType.DLT -> "5+2"
                            LotteryType.KL8 -> "80选20"
                            LotteryType.FC3D -> "3位"
                            LotteryType.PL3 -> "3位"
                            LotteryType.PL5 -> "5位"
                        },
                        fontSize = 9.sp,
                        maxLines = 1,
                        softWrap = false,
                        color = subTextColor
                    )
                }
            }
        }
    }
}
