package com.lottery.analyzer.data.db

import com.lottery.analyzer.data.model.AiModelProfile
import com.lottery.analyzer.data.model.AiProvider
import org.junit.Assert.*
import org.junit.Test

class AiModelRegistryStoreTest {
    private class MemoryPrefs : AiPrefStorage {
        val map = mutableMapOf<String, Any?>()
        override fun contains(key: String) = key in map
        override fun getString(key: String, defaultValue: String?) = map[key] as? String ?: defaultValue
        override fun getFloat(key: String, defaultValue: Float) = map[key] as? Float ?: defaultValue
        override fun getBoolean(key: String, defaultValue: Boolean) = map[key] as? Boolean ?: defaultValue
        override fun update(block: AiPrefEditor.() -> Unit): Boolean {
            val editor = object : AiPrefEditor {
                override fun putString(key: String, value: String?) = apply { if (value == null) map.remove(key) else map[key] = value }
                override fun putFloat(key: String, value: Float) = apply { map[key] = value }
                override fun putBoolean(key: String, value: Boolean) = apply { map[key] = value }
                override fun remove(key: String) = apply { map.remove(key) }
            }
            editor.block()
            return true
        }
    }

    private class PlainVaultStorage : SecretStorage {
        val secrets = mutableMapOf<String, String>()
        override fun get(key: String) = secrets[key]
        override fun put(key: String, value: String) { secrets[key] = value }
        override fun remove(key: String) { secrets.remove(key) }
    }

    private val passCipher = object : SecretCipher {
        override fun encrypt(value: String) = "enc:$value"
        override fun decrypt(value: String) = value.removePrefix("enc:")
    }

    @Test
    fun `fresh install has empty model list and adds models one by one`() {
        val prefs = MemoryPrefs()
        val vault = CredentialVault(PlainVaultStorage(), passCipher)
        val store = AiModelRegistryStore(prefs, vault)

        val empty = store.getModelRegistry()
        assertTrue(empty.profiles.isEmpty())
        assertNull(empty.defaultProfileId)
        assertNull(empty.backupProfileId)

        val first = AiModelProfile("p1", "主力DeepSeek", AiProvider.DEEPSEEK, AiProvider.DEEPSEEK.defaultBaseUrl, "deepseek-chat")
        val afterFirst = store.upsertModelProfile(first, apiKey = "sk-ds-1", setAsDefault = true)
        assertEquals(1, afterFirst.profiles.size)
        assertEquals("p1", afterFirst.defaultProfileId)
        assertEquals("sk-ds-1", store.getAiConfig().apiKey)
        assertNull(store.getBackupAiConfig())

        val second = AiModelProfile("p2", "星辰备用", AiProvider.TELEAI, AiProvider.TELEAI.defaultBaseUrl, "Xing4.1-Preview")
        val afterSecond = store.upsertModelProfile(second, apiKey = "sk-tele-2", setAsDefault = false, setAsBackup = true)
        assertEquals(2, afterSecond.profiles.size)
        assertEquals("p1", afterSecond.defaultProfileId)
        assertEquals("p2", afterSecond.backupProfileId)
        assertEquals("sk-tele-2", store.getBackupAiConfig()?.apiKey)
    }

    @Test
    fun `same model cannot be both default and backup`() {
        val prefs = MemoryPrefs()
        val vault = CredentialVault(PlainVaultStorage(), passCipher)
        val store = AiModelRegistryStore(prefs, vault)

        store.upsertModelProfile(
            AiModelProfile("p1", "模型1", AiProvider.DEEPSEEK, AiProvider.DEEPSEEK.defaultBaseUrl, "deepseek-chat"),
            apiKey = "k1", setAsDefault = true
        )
        store.upsertModelProfile(
            AiModelProfile("p2", "模型2", AiProvider.TELEAI, AiProvider.TELEAI.defaultBaseUrl, "Xing4.1-Preview"),
            apiKey = "k2", setAsBackup = true
        )

        // 当前默认模型不能直接设为备用
        assertThrows(IllegalArgumentException::class.java) {
            store.setBackupModelProfile("p1")
        }

        // 将当前备用模型设为默认时，自动解除其备用标记
        val switched = store.setDefaultModelProfile("p2")
        assertEquals("p2", switched.defaultProfileId)
        assertNull(switched.backupProfileId)
    }

    @Test
    fun `migrates legacy single config and encrypted key seamlessly`() {
        val prefs = MemoryPrefs().apply {
            map["ai_provider"] = AiProvider.SILICONFLOW.name
            map["ai_base_url"] = AiProvider.SILICONFLOW.defaultBaseUrl
            map["ai_model_name"] = "deepseek-ai/DeepSeek-V3"
            map["ai_temperature"] = 0.6f
        }
        val secretStorage = PlainVaultStorage()
        val vault = CredentialVault(secretStorage, passCipher)
        vault.write(CredentialScope.id(AiProvider.SILICONFLOW.name, AiProvider.SILICONFLOW.defaultBaseUrl), "sk-legacy-123")

        val store = AiModelRegistryStore(prefs, vault)
        val state = store.getModelRegistry()
        assertEquals(1, state.profiles.size)
        assertEquals(AiProvider.SILICONFLOW, state.profiles[0].provider)
        assertEquals("deepseek-ai/DeepSeek-V3", state.profiles[0].modelName)
        assertTrue(state.profiles[0].hasApiKey)
        assertEquals(state.profiles[0].id, state.defaultProfileId)
        assertEquals("sk-legacy-123", store.getAiConfig().apiKey)
    }
}
