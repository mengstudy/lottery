package com.lottery.analyzer.data.db

import android.content.Context
import com.google.gson.Gson
import com.google.gson.JsonArray
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import com.lottery.analyzer.data.model.AiConfig
import com.lottery.analyzer.data.model.AiModelProfile
import com.lottery.analyzer.data.model.AiModelRegistryState
import com.lottery.analyzer.data.model.AiProvider
import com.lottery.analyzer.util.AppLogger
import java.util.UUID

interface AiSettingsStore {
    fun getAiConfig(): AiConfig
    fun saveAiConfig(config: AiConfig)
    fun selectProviderPreset(provider: AiProvider): AiConfig

    fun getModelRegistry(): AiModelRegistryState = AiModelRegistryState()
    fun getConfigForProfile(profileId: String): AiConfig? = null
    fun upsertModelProfile(
        profile: AiModelProfile,
        apiKey: String? = null,
        setAsDefault: Boolean = false,
        setAsBackup: Boolean = false
    ): AiModelRegistryState = getModelRegistry()

    fun deleteModelProfile(profileId: String): AiModelRegistryState = getModelRegistry()
    fun setDefaultModelProfile(profileId: String): AiModelRegistryState = getModelRegistry()
    fun setBackupModelProfile(profileId: String?): AiModelRegistryState = getModelRegistry()
    fun getBackupAiConfig(): AiConfig? = null
}

/**
 * 轻量键值对存储抽象，便于多模型列表逻辑在 JVM 单元测试中独立验证
 */
interface AiPrefStorage {
    fun contains(key: String): Boolean
    fun getString(key: String, defaultValue: String? = null): String?
    fun getFloat(key: String, defaultValue: Float): Float
    fun getBoolean(key: String, defaultValue: Boolean): Boolean
    fun update(block: AiPrefEditor.() -> Unit): Boolean
}

interface AiPrefEditor {
    fun putString(key: String, value: String?): AiPrefEditor
    fun putFloat(key: String, value: Float): AiPrefEditor
    fun putBoolean(key: String, value: Boolean): AiPrefEditor
    fun remove(key: String): AiPrefEditor
}

/**
 * 多模型管理列表核心存储实现（含旧版单配置自动迁移、Keystore 隔离与默认/备用互斥保护）
 */
class AiModelRegistryStore(
    private val prefs: AiPrefStorage,
    private val vault: CredentialVault,
    private val onWarn: (String) -> Unit = {}
) : AiSettingsStore {

    companion object {
        private const val KEY_MIGRATED = "model_registry_migrated"
        private const val KEY_PROFILES_JSON = "model_profiles_json"
        private const val KEY_DEFAULT_ID = "model_default_id"
        private const val KEY_BACKUP_ID = "model_backup_id"
    }

    private val gson = Gson()

    private fun profileScope(profileId: String, baseUrl: String): String =
        CredentialScope.id("PROFILE_$profileId", baseUrl)

    @Synchronized
    private fun ensureMigratedLocked() {
        if (prefs.getBoolean(KEY_MIGRATED, false)) return

        // 兼容极早期明文密钥迁移
        if (prefs.contains("ai_api_key")) {
            val provider = runCatching {
                AiProvider.valueOf(prefs.getString("ai_provider", AiProvider.DEEPSEEK.name)!!)
            }.getOrDefault(AiProvider.DEEPSEEK)
            val url = prefs.getString("ai_base_url", provider.defaultBaseUrl) ?: provider.defaultBaseUrl
            val legacy = prefs.getString("ai_api_key", "").orEmpty()
            if (legacy.isNotBlank()) {
                vault.write(CredentialScope.id(provider.name, url), legacy)
            }
            check(prefs.update { remove("ai_api_key") }) { "旧密钥迁移失败" }
        }

        val hasLegacyConfig = prefs.contains("ai_provider") ||
            prefs.contains("ai_base_url") ||
            prefs.contains("ai_model_name")

        if (hasLegacyConfig) {
            val provider = runCatching {
                AiProvider.valueOf(prefs.getString("ai_provider", AiProvider.DEEPSEEK.name)!!)
            }.getOrDefault(AiProvider.DEEPSEEK)
            val url = (prefs.getString("ai_base_url", provider.defaultBaseUrl) ?: provider.defaultBaseUrl).trim()
            val model = (prefs.getString("ai_model_name", provider.defaultModel) ?: provider.defaultModel).trim()
            val temp = prefs.getFloat("ai_temperature", 0.7f)

            val oldKey = vault.read(CredentialScope.id(provider.name, url))
            if (vault.recoveryRequired) onWarn("密钥无法解密，已清理损坏密文，请重新配置")

            val id = UUID.randomUUID().toString()
            if (oldKey.isNotBlank() && runCatching { CredentialScope.requireEndpoint(url) }.isSuccess) {
                vault.write(profileScope(id, url), oldKey)
            }

            val profile = AiModelProfile(
                id = id,
                alias = model.ifBlank { provider.defaultModel },
                provider = provider,
                baseUrl = url.ifBlank { provider.defaultBaseUrl },
                modelName = model.ifBlank { provider.defaultModel },
                temperature = temp,
                hasApiKey = oldKey.isNotBlank(),
                updatedAtEpoch = System.currentTimeMillis()
            )
            saveRegistryStateLocked(
                AiModelRegistryState(
                    profiles = listOf(profile),
                    defaultProfileId = id,
                    backupProfileId = null
                )
            )
        }

        check(prefs.update { putBoolean(KEY_MIGRATED, true) }) { "迁移标记写入失败" }
    }

    @Synchronized
    override fun getModelRegistry(): AiModelRegistryState {
        ensureMigratedLocked()
        val raw = prefs.getString(KEY_PROFILES_JSON, null)
        val profiles = parseProfiles(raw).map { p ->
            val key = runCatching { vault.read(profileScope(p.id, p.baseUrl)) }.getOrDefault("")
            if (vault.recoveryRequired) onWarn("密钥无法解密，已清理损坏密文，请重新配置")
            p.copy(hasApiKey = key.isNotBlank())
        }
        val validIds = profiles.map { it.id }.toSet()
        val defaultId = prefs.getString(KEY_DEFAULT_ID, null)?.takeIf { it in validIds }
            ?: profiles.firstOrNull()?.id
        val backupId = prefs.getString(KEY_BACKUP_ID, null)
            ?.takeIf { it in validIds && it != defaultId }
        return AiModelRegistryState(profiles, defaultId, backupId)
    }

    @Synchronized
    override fun getConfigForProfile(profileId: String): AiConfig? {
        val state = getModelRegistry()
        val profile = state.profiles.firstOrNull { it.id == profileId } ?: return null
        val key = vault.read(profileScope(profile.id, profile.baseUrl))
        if (vault.recoveryRequired) onWarn("密钥无法解密，已清理损坏密文，请重新配置")
        return AiConfig(profile.provider, profile.baseUrl, key, profile.modelName, profile.temperature)
    }

    @Synchronized
    override fun getAiConfig(): AiConfig {
        val state = getModelRegistry()
        val profile = state.defaultProfile ?: return AiConfig()
        val key = vault.read(profileScope(profile.id, profile.baseUrl))
        if (vault.recoveryRequired) onWarn("密钥无法解密，已清理损坏密文，请重新配置")
        return AiConfig(profile.provider, profile.baseUrl, key, profile.modelName, profile.temperature)
    }

    @Synchronized
    override fun getBackupAiConfig(): AiConfig? {
        val state = getModelRegistry()
        val backup = state.backupProfile ?: return null
        val key = vault.read(profileScope(backup.id, backup.baseUrl))
        if (vault.recoveryRequired) onWarn("密钥无法解密，已清理损坏密文，请重新配置")
        if (key.isBlank()) return null
        return AiConfig(backup.provider, backup.baseUrl, key, backup.modelName, backup.temperature)
    }

    @Synchronized
    override fun upsertModelProfile(
        profile: AiModelProfile,
        apiKey: String?,
        setAsDefault: Boolean,
        setAsBackup: Boolean
    ): AiModelRegistryState {
        ensureMigratedLocked()
        CredentialScope.requireEndpoint(profile.baseUrl)
        val cleanModel = profile.modelName.trim()
        require(cleanModel.isNotBlank()) { "模型名称不能为空" }
        val cleanUrl = profile.baseUrl.trim()
        val cleanAlias = profile.alias.trim().ifBlank { cleanModel }

        val currentState = getModelRegistry()
        val existing = currentState.profiles.firstOrNull { it.id == profile.id }
        val id = profile.id.ifBlank { UUID.randomUUID().toString() }

        // 处理密钥写入与端点变更时的旧密钥迁移/清理
        val resolvedKey = when {
            apiKey != null -> apiKey.trim()
            existing != null -> vault.read(profileScope(existing.id, existing.baseUrl))
            else -> ""
        }
        if (existing != null && existing.baseUrl != cleanUrl) {
            vault.write(profileScope(existing.id, existing.baseUrl), "")
        }
        vault.write(profileScope(id, cleanUrl), resolvedKey)

        val savedProfile = profile.copy(
            id = id,
            alias = cleanAlias,
            baseUrl = cleanUrl,
            modelName = cleanModel,
            hasApiKey = resolvedKey.isNotBlank(),
            updatedAtEpoch = System.currentTimeMillis()
        )

        val updatedList = if (existing != null) {
            currentState.profiles.map { if (it.id == id) savedProfile else it }
        } else {
            currentState.profiles + savedProfile
        }

        // 计算默认与备用指针（严格同模型互斥保护）
        var newDefault = currentState.defaultProfileId
        var newBackup = currentState.backupProfileId

        if (setAsDefault || newDefault == null || newDefault !in updatedList.map { it.id }) {
            newDefault = id
        }
        if (setAsBackup) {
            require(id != newDefault) { "同一模型不能同时设为默认模型和备用模型" }
            newBackup = id
        }
        if (newBackup == newDefault) {
            newBackup = null
        }

        val nextState = AiModelRegistryState(updatedList, newDefault, newBackup)
        saveRegistryStateLocked(nextState)
        syncLegacyMirrorLocked(nextState)
        return nextState
    }

    @Synchronized
    override fun deleteModelProfile(profileId: String): AiModelRegistryState {
        val currentState = getModelRegistry()
        val target = currentState.profiles.firstOrNull { it.id == profileId } ?: return currentState
        vault.write(profileScope(target.id, target.baseUrl), "")

        val remaining = currentState.profiles.filterNot { it.id == profileId }
        val newDefault = if (currentState.defaultProfileId == profileId) {
            remaining.firstOrNull()?.id
        } else {
            currentState.defaultProfileId
        }
        val newBackup = if (currentState.backupProfileId == profileId || currentState.backupProfileId == newDefault) {
            null
        } else {
            currentState.backupProfileId
        }

        val nextState = AiModelRegistryState(remaining, newDefault, newBackup)
        saveRegistryStateLocked(nextState)
        syncLegacyMirrorLocked(nextState)
        return nextState
    }

    @Synchronized
    override fun setDefaultModelProfile(profileId: String): AiModelRegistryState {
        val currentState = getModelRegistry()
        require(currentState.profiles.any { it.id == profileId }) { "目标模型不存在" }
        // 同模型保护：若原为备用模型，设为默认时自动清除其备用标记
        val newBackup = if (currentState.backupProfileId == profileId) null else currentState.backupProfileId
        val nextState = currentState.copy(defaultProfileId = profileId, backupProfileId = newBackup)
        saveRegistryStateLocked(nextState)
        syncLegacyMirrorLocked(nextState)
        return nextState
    }

    @Synchronized
    override fun setBackupModelProfile(profileId: String?): AiModelRegistryState {
        val currentState = getModelRegistry()
        if (profileId == null) {
            val nextState = currentState.copy(backupProfileId = null)
            saveRegistryStateLocked(nextState)
            return nextState
        }
        require(currentState.profiles.any { it.id == profileId }) { "目标备用模型不存在" }
        require(profileId != currentState.defaultProfileId) { "当前默认模型不能同时设为备用模型，请先切换默认模型" }
        val nextState = currentState.copy(backupProfileId = profileId)
        saveRegistryStateLocked(nextState)
        return nextState
    }

    /**
     * 兼容旧版单模型保存入口：直接更新当前默认模型（若列表为空则创建一条）
     */
    @Synchronized
    override fun saveAiConfig(config: AiConfig) {
        val state = getModelRegistry()
        val currentDefault = state.defaultProfile
        val targetProfile = AiModelProfile(
            id = currentDefault?.id ?: UUID.randomUUID().toString(),
            alias = currentDefault?.alias ?: config.modelName.trim().ifBlank { config.provider.defaultModel },
            provider = config.provider,
            baseUrl = config.baseUrl,
            modelName = config.modelName,
            temperature = config.temperature
        )
        upsertModelProfile(targetProfile, apiKey = config.apiKey, setAsDefault = true)
    }

    @Synchronized
    override fun selectProviderPreset(provider: AiProvider): AiConfig {
        val current = getAiConfig()
        val config = AiConfig(
            provider = provider,
            baseUrl = provider.defaultBaseUrl,
            apiKey = current.apiKey,
            modelName = provider.defaultModel,
            temperature = current.temperature
        )
        saveAiConfig(config)
        return config
    }

    private fun saveRegistryStateLocked(state: AiModelRegistryState) {
        val arr = JsonArray()
        state.profiles.forEach { p ->
            arr.add(JsonObject().apply {
                addProperty("id", p.id)
                addProperty("alias", p.alias)
                addProperty("provider", p.provider.name)
                addProperty("baseUrl", p.baseUrl)
                addProperty("modelName", p.modelName)
                addProperty("temperature", p.temperature)
                addProperty("updatedAtEpoch", p.updatedAtEpoch)
            })
        }
        check(prefs.update {
            putString(KEY_PROFILES_JSON, gson.toJson(arr))
            if (state.defaultProfileId != null) putString(KEY_DEFAULT_ID, state.defaultProfileId) else remove(KEY_DEFAULT_ID)
            if (state.backupProfileId != null) putString(KEY_BACKUP_ID, state.backupProfileId) else remove(KEY_BACKUP_ID)
        }) { "模型列表保存失败" }
    }

    private fun syncLegacyMirrorLocked(state: AiModelRegistryState) {
        val def = state.defaultProfile
        check(prefs.update {
            if (def != null) {
                putString("ai_provider", def.provider.name)
                putString("ai_base_url", def.baseUrl)
                putString("ai_model_name", def.modelName)
                putFloat("ai_temperature", def.temperature)
            } else {
                remove("ai_provider").remove("ai_base_url").remove("ai_model_name").remove("ai_temperature")
            }
        }) { "默认模型同步失败" }
    }

    private fun parseProfiles(raw: String?): List<AiModelProfile> {
        if (raw.isNullOrBlank()) return emptyList()
        return runCatching {
            val arr = JsonParser.parseString(raw).asJsonArray
            arr.mapNotNull { el ->
                runCatching {
                    val obj = el.asJsonObject
                    val id = obj.get("id").asString
                    val provider = AiProvider.valueOf(obj.get("provider").asString)
                    val baseUrl = obj.get("baseUrl").asString
                    val modelName = obj.get("modelName").asString
                    val alias = obj.get("alias")?.asString?.takeIf { it.isNotBlank() } ?: modelName
                    val temp = obj.get("temperature")?.asFloat ?: 0.7f
                    val updated = obj.get("updatedAtEpoch")?.asLong ?: 0L
                    AiModelProfile(id, alias, provider, baseUrl, modelName, temp, false, updated)
                }.getOrNull()
            }
        }.getOrDefault(emptyList())
    }
}

class AiConfigPreferences(context: Context) : AiSettingsStore {
    private val prefs = context.applicationContext.getSharedPreferences("ai_lottery_preferences", Context.MODE_PRIVATE)
    private val secrets = context.applicationContext.getSharedPreferences("ai_lottery_credentials", Context.MODE_PRIVATE)

    private val prefStorage = object : AiPrefStorage {
        override fun contains(key: String) = prefs.contains(key)
        override fun getString(key: String, defaultValue: String?) = prefs.getString(key, defaultValue)
        override fun getFloat(key: String, defaultValue: Float) = prefs.getFloat(key, defaultValue)
        override fun getBoolean(key: String, defaultValue: Boolean) = prefs.getBoolean(key, defaultValue)
        override fun update(block: AiPrefEditor.() -> Unit): Boolean {
            val editor = prefs.edit()
            val wrapper = object : AiPrefEditor {
                override fun putString(key: String, value: String?) = apply { editor.putString(key, value) }
                override fun putFloat(key: String, value: Float) = apply { editor.putFloat(key, value) }
                override fun putBoolean(key: String, value: Boolean) = apply { editor.putBoolean(key, value) }
                override fun remove(key: String) = apply { editor.remove(key) }
            }
            wrapper.block()
            return editor.commit()
        }
    }

    private val vault = CredentialVault(object : SecretStorage {
        override fun get(key: String) = secrets.getString(key, null)
        override fun put(key: String, value: String) { check(secrets.edit().putString(key, value).commit()) { "密钥保存失败" } }
        override fun remove(key: String) { check(secrets.edit().remove(key).commit()) { "密钥清理失败" } }
    }, KeystoreSecretCipher())

    private val delegate = AiModelRegistryStore(prefStorage, vault) { msg ->
        AppLogger.w("AiConfigPreferences", msg)
    }

    override fun getAiConfig() = delegate.getAiConfig()
    override fun saveAiConfig(config: AiConfig) = delegate.saveAiConfig(config)
    override fun selectProviderPreset(provider: AiProvider) = delegate.selectProviderPreset(provider)
    override fun getModelRegistry() = delegate.getModelRegistry()
    override fun getConfigForProfile(profileId: String) = delegate.getConfigForProfile(profileId)
    override fun upsertModelProfile(profile: AiModelProfile, apiKey: String?, setAsDefault: Boolean, setAsBackup: Boolean) =
        delegate.upsertModelProfile(profile, apiKey, setAsDefault, setAsBackup)
    override fun deleteModelProfile(profileId: String) = delegate.deleteModelProfile(profileId)
    override fun setDefaultModelProfile(profileId: String) = delegate.setDefaultModelProfile(profileId)
    override fun setBackupModelProfile(profileId: String?) = delegate.setBackupModelProfile(profileId)
    override fun getBackupAiConfig() = delegate.getBackupAiConfig()
}
