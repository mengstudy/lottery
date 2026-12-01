package com.lottery.analyzer.ui.components

import androidx.compose.foundation.BorderStroke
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.NetworkCheck
import androidx.compose.material.icons.filled.SmartToy
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.lottery.analyzer.data.model.AiConfig
import com.lottery.analyzer.data.model.AiModelProfile
import com.lottery.analyzer.data.model.AiModelRegistryState
import com.lottery.analyzer.data.model.AiProvider
import com.lottery.analyzer.ui.theme.BorderLight
import com.lottery.analyzer.ui.theme.GreenLight
import com.lottery.analyzer.ui.theme.GreenPrimary
import com.lottery.analyzer.ui.theme.PurpleLight
import com.lottery.analyzer.ui.theme.PurplePrimary
import com.lottery.analyzer.ui.theme.RedLight
import com.lottery.analyzer.ui.theme.RedPrimary
import com.lottery.analyzer.ui.theme.TextPrimary
import com.lottery.analyzer.ui.theme.TextSecondary
import kotlinx.coroutines.launch
import java.util.UUID

private data class ModelEditorDraft(
    val id: String,
    val isNew: Boolean,
    val alias: String,
    val provider: AiProvider,
    val baseUrl: String,
    val apiKey: String,
    val modelName: String,
    val temperature: Float,
    val setAsDefault: Boolean,
    val setAsBackup: Boolean
)

/**
 * AI 大模型管理列表与配置弹窗
 * 支持：只展示已添加的模型、新增/编辑/删除、指定默认模型与备用容灾模型（同模型互斥保护）
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun AiSettingsDialog(
    registry: AiModelRegistryState,
    isLoading: Boolean,
    testMessage: String?,
    errorMessage: String? = null,
    onDismiss: () -> Unit,
    onSaveProfile: (profile: AiModelProfile, apiKey: String?, setAsDefault: Boolean, setAsBackup: Boolean) -> Unit,
    onDeleteProfile: (profileId: String) -> Unit,
    onSetDefault: (profileId: String) -> Unit,
    onSetBackup: (profileId: String?) -> Unit,
    onTestConnection: (AiConfig) -> Unit,
    onLoadProfileConfig: suspend (profileId: String) -> AiConfig?,
    onViewLogs: (() -> Unit)? = null
) {
    val scope = rememberCoroutineScope()
    var editorDraft by remember { mutableStateOf<ModelEditorDraft?>(null) }
    var deleteConfirmProfile by remember { mutableStateOf<AiModelProfile?>(null) }
    var isKeyVisible by remember { mutableStateOf(false) }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                if (editorDraft != null) {
                    IconButton(
                        onClick = { editorDraft = null; isKeyVisible = false },
                        modifier = Modifier.size(28.dp)
                    ) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回列表")
                    }
                } else {
                    Icon(
                        imageVector = Icons.Default.SmartToy,
                        contentDescription = null,
                        tint = MaterialTheme.colorScheme.primary
                    )
                }
                Text(
                    text = when {
                        editorDraft?.isNew == true -> "添加 AI 模型"
                        editorDraft != null -> "编辑 AI 模型"
                        else -> "AI 模型管理列表"
                    },
                    fontWeight = FontWeight.Bold,
                    fontSize = 16.sp,
                    modifier = Modifier.weight(1f)
                )
                if (onViewLogs != null) {
                    TextButton(onClick = onViewLogs) {
                        Text("查看日志", fontSize = 12.sp)
                    }
                }
            }
        },
        text = {
            val draft = editorDraft
            if (draft == null) {
                // ==================== 视图 1：模型管理列表 ====================
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 460.dp)
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Text(
                        text = "只显示已添加的模型。主模型遇超时、429 限流或 5xx 故障时自动切换备用模型重试（同一模型不可同时作默认与备用）。",
                        fontSize = 11.sp,
                        color = TextSecondary
                    )

                    if (registry.profiles.isEmpty()) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(10.dp))
                                .background(Color(0xFFF8FAFC))
                                .border(1.dp, BorderLight, RoundedCornerShape(10.dp))
                                .padding(16.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = "暂未添加任何模型配置，请点击下方「+ 添加模型」开始配置。",
                                fontSize = 12.sp,
                                color = TextSecondary
                            )
                        }
                    } else {
                        registry.profiles.forEach { profile ->
                            val isDefault = profile.id == registry.defaultProfileId
                            val isBackup = profile.id == registry.backupProfileId
                            ModelProfileCard(
                                profile = profile,
                                isDefault = isDefault,
                                isBackup = isBackup,
                                isLoading = isLoading,
                                onSetDefault = { onSetDefault(profile.id) },
                                onToggleBackup = {
                                    onSetBackup(if (isBackup) null else profile.id)
                                },
                                onTest = {
                                    scope.launch {
                                        val cfg = onLoadProfileConfig(profile.id)
                                        if (cfg != null) onTestConnection(cfg)
                                    }
                                },
                                onEdit = {
                                    scope.launch {
                                        val cfg = onLoadProfileConfig(profile.id)
                                        isKeyVisible = false
                                        editorDraft = ModelEditorDraft(
                                            id = profile.id,
                                            isNew = false,
                                            alias = profile.alias,
                                            provider = profile.provider,
                                            baseUrl = profile.baseUrl,
                                            apiKey = cfg?.apiKey.orEmpty(),
                                            modelName = profile.modelName,
                                            temperature = profile.temperature,
                                            setAsDefault = isDefault,
                                            setAsBackup = isBackup
                                        )
                                    }
                                },
                                onDelete = { deleteConfirmProfile = profile }
                            )
                        }
                    }

                    if (!testMessage.isNullOrBlank()) {
                        val isSuccess = testMessage.startsWith("✅")
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(8.dp))
                                .background(if (isSuccess) GreenLight else RedLight)
                                .padding(10.dp)
                        ) {
                            Text(
                                text = testMessage,
                                fontSize = 12.sp,
                                color = if (isSuccess) GreenPrimary else RedPrimary
                            )
                        }
                    }

                    if (!errorMessage.isNullOrBlank()) {
                        Text(text = errorMessage, fontSize = 12.sp, color = RedPrimary)
                    }
                }
            } else {
                // ==================== 视图 2：添加 / 编辑模型表单 ====================
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 460.dp)
                        .verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Text(
                        text = "选择平台预设模板：",
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = TextPrimary
                    )

                    FlowRow(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        AiProvider.values().forEach { provider ->
                            val isSelected = provider == draft.provider
                            val bgColor = if (isSelected) MaterialTheme.colorScheme.primary else Color(0xFFF1F5F9)
                            val textColor = if (isSelected) Color.White else TextPrimary
                            val borderColor = if (isSelected) MaterialTheme.colorScheme.primary else BorderLight

                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(bgColor)
                                    .border(1.dp, borderColor, RoundedCornerShape(8.dp))
                                    .clickable {
                                        val autoAlias = if (draft.alias.isBlank() || draft.alias == draft.provider.defaultModel) {
                                            provider.defaultModel
                                        } else draft.alias
                                        editorDraft = draft.copy(
                                            provider = provider,
                                            baseUrl = provider.defaultBaseUrl,
                                            modelName = provider.defaultModel,
                                            alias = autoAlias
                                        )
                                    }
                                    .padding(horizontal = 10.dp, vertical = 6.dp)
                            ) {
                                Text(
                                    text = provider.title,
                                    fontSize = 11.sp,
                                    fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Normal,
                                    color = textColor
                                )
                            }
                        }
                    }

                    Text(text = draft.provider.note, fontSize = 11.sp, color = TextSecondary)

                    OutlinedTextField(
                        value = draft.alias,
                        onValueChange = { editorDraft = draft.copy(alias = it) },
                        label = { Text("显示名称 / 别名（可选）", fontSize = 12.sp) },
                        placeholder = { Text(draft.modelName.ifBlank { "例如：主力 DeepSeek" }, fontSize = 12.sp) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )

                    OutlinedTextField(
                        value = draft.baseUrl,
                        onValueChange = { editorDraft = draft.copy(baseUrl = it) },
                        label = { Text("Base URL (接口地址)", fontSize = 12.sp) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )

                    OutlinedTextField(
                        value = draft.apiKey,
                        onValueChange = { editorDraft = draft.copy(apiKey = it) },
                        label = { Text("API Key (密钥，仅加密存本机)", fontSize = 12.sp) },
                        singleLine = true,
                        visualTransformation = if (isKeyVisible) VisualTransformation.None else PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                        trailingIcon = {
                            IconButton(onClick = { isKeyVisible = !isKeyVisible }) {
                                Icon(
                                    imageVector = if (isKeyVisible) Icons.Default.VisibilityOff else Icons.Default.Visibility,
                                    contentDescription = if (isKeyVisible) "隐藏" else "显示"
                                )
                            }
                        },
                        modifier = Modifier.fillMaxWidth()
                    )

                    OutlinedTextField(
                        value = draft.modelName,
                        onValueChange = { editorDraft = draft.copy(modelName = it) },
                        label = { Text("Model Name (模型名称)", fontSize = 12.sp) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )

                    // 角色勾选（互斥同模型保护）
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Checkbox(
                                checked = draft.setAsDefault,
                                onCheckedChange = { checked ->
                                    editorDraft = draft.copy(
                                        setAsDefault = checked,
                                        setAsBackup = if (checked) false else draft.setAsBackup
                                    )
                                }
                            )
                            Text("设为默认模型", fontSize = 12.sp)
                        }

                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Checkbox(
                                checked = draft.setAsBackup,
                                enabled = !draft.setAsDefault,
                                onCheckedChange = { checked ->
                                    editorDraft = draft.copy(setAsBackup = checked)
                                }
                            )
                            Text(
                                text = "设为备用模型",
                                fontSize = 12.sp,
                                color = if (draft.setAsDefault) TextSecondary else TextPrimary
                            )
                        }
                    }

                    OutlinedButton(
                        onClick = {
                            onTestConnection(
                                AiConfig(
                                    provider = draft.provider,
                                    baseUrl = draft.baseUrl.trim(),
                                    apiKey = draft.apiKey.trim(),
                                    modelName = draft.modelName.trim(),
                                    temperature = draft.temperature
                                )
                            )
                        },
                        enabled = !isLoading && draft.baseUrl.isNotBlank() && draft.apiKey.isNotBlank(),
                        modifier = Modifier.fillMaxWidth(),
                        shape = RoundedCornerShape(8.dp)
                    ) {
                        if (isLoading) {
                            CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp)
                            Spacer(modifier = Modifier.width(8.dp))
                            Text("正在测试连接...", fontSize = 12.sp)
                        } else {
                            Icon(imageVector = Icons.Default.NetworkCheck, contentDescription = null, modifier = Modifier.size(16.dp))
                            Spacer(modifier = Modifier.width(6.dp))
                            Text("测试接口连通性", fontSize = 12.sp)
                        }
                    }

                    if (!testMessage.isNullOrBlank()) {
                        val isSuccess = testMessage.startsWith("✅")
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(8.dp))
                                .background(if (isSuccess) GreenLight else RedLight)
                                .padding(10.dp)
                        ) {
                            Text(
                                text = testMessage,
                                fontSize = 12.sp,
                                color = if (isSuccess) GreenPrimary else RedPrimary
                            )
                        }
                    }
                }
            }
        },
        confirmButton = {
            val draft = editorDraft
            if (draft == null) {
                Button(
                    onClick = {
                        isKeyVisible = false
                        val defaultTemplate = AiProvider.DEEPSEEK
                        editorDraft = ModelEditorDraft(
                            id = UUID.randomUUID().toString(),
                            isNew = true,
                            alias = defaultTemplate.defaultModel,
                            provider = defaultTemplate,
                            baseUrl = defaultTemplate.defaultBaseUrl,
                            apiKey = "",
                            modelName = defaultTemplate.defaultModel,
                            temperature = 0.7f,
                            setAsDefault = registry.profiles.isEmpty(),
                            setAsBackup = false
                        )
                    }
                ) {
                    Icon(imageVector = Icons.Default.Add, contentDescription = null, modifier = Modifier.size(16.dp))
                    Spacer(modifier = Modifier.width(4.dp))
                    Text("添加模型")
                }
            } else {
                Button(
                    onClick = {
                        val profile = AiModelProfile(
                            id = draft.id,
                            alias = draft.alias.trim().ifBlank { draft.modelName.trim() },
                            provider = draft.provider,
                            baseUrl = draft.baseUrl.trim(),
                            modelName = draft.modelName.trim(),
                            temperature = draft.temperature
                        )
                        onSaveProfile(profile, draft.apiKey.trim(), draft.setAsDefault, draft.setAsBackup)
                        editorDraft = null
                        isKeyVisible = false
                    },
                    enabled = draft.baseUrl.isNotBlank() && draft.modelName.isNotBlank(),
                    colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.primary)
                ) {
                    Icon(imageVector = Icons.Default.Check, contentDescription = null, modifier = Modifier.size(16.dp))
                    Spacer(modifier = Modifier.width(4.dp))
                    Text("保存")
                }
            }
        },
        dismissButton = {
            val draft = editorDraft
            if (draft == null) {
                TextButton(onClick = onDismiss) {
                    Icon(imageVector = Icons.Default.Close, contentDescription = null, modifier = Modifier.size(16.dp))
                    Spacer(modifier = Modifier.width(4.dp))
                    Text("关闭")
                }
            } else {
                TextButton(onClick = { editorDraft = null; isKeyVisible = false }) {
                    Text("取消")
                }
            }
        }
    )

    deleteConfirmProfile?.let { target ->
        AlertDialog(
            onDismissRequest = { deleteConfirmProfile = null },
            title = { Text("确认删除模型") },
            text = { Text("确定删除「${target.alias}」吗？其对应的本地加密密钥也会一并清理。") },
            confirmButton = {
                TextButton(
                    onClick = {
                        onDeleteProfile(target.id)
                        deleteConfirmProfile = null
                    }
                ) { Text("删除", color = RedPrimary) }
            },
            dismissButton = {
                TextButton(onClick = { deleteConfirmProfile = null }) { Text("取消") }
            }
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ModelProfileCard(
    profile: AiModelProfile,
    isDefault: Boolean,
    isBackup: Boolean,
    isLoading: Boolean,
    onSetDefault: () -> Unit,
    onToggleBackup: () -> Unit,
    onTest: () -> Unit,
    onEdit: () -> Unit,
    onDelete: () -> Unit
) {
    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(10.dp),
        colors = CardDefaults.cardColors(
            containerColor = when {
                isDefault -> Color(0xFFFAF5FF)
                isBackup -> Color(0xFFF0FDF4)
                else -> Color.White
            }
        ),
        border = BorderStroke(
            1.dp,
            when {
                isDefault -> PurplePrimary
                isBackup -> GreenPrimary
                else -> BorderLight
            }
        )
    ) {
        Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = profile.alias,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold,
                    color = TextPrimary,
                    modifier = Modifier.weight(1f)
                )
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    if (isDefault) {
                        RoleTag("默认主模型", PurplePrimary, PurpleLight)
                    }
                    if (isBackup) {
                        RoleTag("备用容灾", GreenPrimary, GreenLight)
                    }
                }
            }

            Text(
                text = "${profile.provider.title} · ${profile.modelName}",
                fontSize = 11.sp,
                color = TextSecondary
            )
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = profile.baseUrl,
                    fontSize = 10.sp,
                    color = TextSecondary,
                    modifier = Modifier.weight(1f)
                )
                Text(
                    text = if (profile.hasApiKey) "已配置密钥" else "未配置密钥",
                    fontSize = 10.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (profile.hasApiKey) GreenPrimary else RedPrimary
                )
            }

            HorizontalDivider(color = BorderLight)

            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                if (!isDefault) {
                    ActionChip(text = "设为默认", color = PurplePrimary, onClick = onSetDefault)
                }
                if (!isDefault) {
                    ActionChip(
                        text = if (isBackup) "取消备用" else "设为备用",
                        color = if (isBackup) TextSecondary else GreenPrimary,
                        onClick = onToggleBackup
                    )
                }
                if (profile.hasApiKey && !isLoading) {
                    ActionChip(text = "测试", color = MaterialTheme.colorScheme.primary, onClick = onTest)
                }
                IconButton(onClick = onEdit, modifier = Modifier.size(26.dp)) {
                    Icon(Icons.Default.Edit, contentDescription = "编辑", tint = TextSecondary, modifier = Modifier.size(15.dp))
                }
                IconButton(onClick = onDelete, modifier = Modifier.size(26.dp)) {
                    Icon(Icons.Default.Delete, contentDescription = "删除", tint = RedPrimary, modifier = Modifier.size(15.dp))
                }
            }
        }
    }
}

@Composable
private fun RoleTag(text: String, fg: Color, bg: Color) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(4.dp))
            .background(bg)
            .padding(horizontal = 6.dp, vertical = 2.dp)
    ) {
        Text(text = text, fontSize = 10.sp, fontWeight = FontWeight.Bold, color = fg)
    }
}

@Composable
private fun ActionChip(text: String, color: Color, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(6.dp))
            .border(1.dp, color.copy(alpha = 0.4f), RoundedCornerShape(6.dp))
            .clickable { onClick() }
            .padding(horizontal = 8.dp, vertical = 3.dp)
    ) {
        Text(text = text, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = color)
    }
}
