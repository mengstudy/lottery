import Foundation

/// 多模型管理列表核心存储实现（含旧版单配置自动迁移、凭据隔离与默认/备用互斥保护）。
/// 与 Android `AiModelRegistryStore` 逐条对应；`@Synchronized` 用可重入锁等价替换
/// （Kotlin 的 synchronized 可重入，NSLock 不可重入）。
public final class AiModelRegistryStore: AiSettingsStore {
    private static let keyMigrated = "model_registry_migrated"
    private static let keyProfilesJson = "model_profiles_json"
    private static let keyDefaultId = "model_default_id"
    private static let keyBackupId = "model_backup_id"

    private let prefs: AiPrefStorage
    private let vault: CredentialVault
    private let onWarn: (String) -> Void
    private let now: () -> Int64
    private let lock = NSRecursiveLock()

    public init(
        prefs: AiPrefStorage,
        vault: CredentialVault,
        onWarn: @escaping (String) -> Void = { _ in },
        now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
    ) {
        self.prefs = prefs
        self.vault = vault
        self.onWarn = onWarn
        self.now = now
    }

    private func profileScope(_ profileId: String, _ baseUrl: String) -> String {
        CredentialScope.id(provider: "PROFILE_\(profileId)", baseUrl: baseUrl)
    }

    private func ensureMigratedLocked() throws {
        if prefs.getBool(Self.keyMigrated, false) { return }

        // 兼容极早期明文密钥迁移
        if prefs.contains("ai_api_key") {
            let provider = AiProvider(rawValue: prefs.getString("ai_provider", AiProvider.DEEPSEEK.rawValue) ?? "") ?? .DEEPSEEK
            let url = prefs.getString("ai_base_url", provider.defaultBaseUrl) ?? provider.defaultBaseUrl
            let legacy = prefs.getString("ai_api_key", "") ?? ""
            if !legacy.isBlankText {
                try vault.write(CredentialScope.id(provider: provider.rawValue, baseUrl: url), legacy)
            }
            do {
                try prefs.update { $0.remove("ai_api_key") }
            } catch {
                throw RuleViolation("旧密钥迁移失败")
            }
        }

        let hasLegacyConfig = prefs.contains("ai_provider")
            || prefs.contains("ai_base_url")
            || prefs.contains("ai_model_name")

        if hasLegacyConfig {
            let provider = AiProvider(rawValue: prefs.getString("ai_provider", AiProvider.DEEPSEEK.rawValue) ?? "") ?? .DEEPSEEK
            let url = (prefs.getString("ai_base_url", provider.defaultBaseUrl) ?? provider.defaultBaseUrl)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let model = (prefs.getString("ai_model_name", provider.defaultModel) ?? provider.defaultModel)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let temp = prefs.getFloat("ai_temperature", 0.7)

            let oldKey = vault.read(CredentialScope.id(provider: provider.rawValue, baseUrl: url))
            if vault.recoveryRequired { onWarn("密钥无法解密，已清理损坏密文，请重新配置") }

            let id = UUID().uuidString
            if !oldKey.isBlankText, (try? CredentialScope.requireEndpoint(url)) != nil {
                try vault.write(profileScope(id, url), oldKey)
            }

            let profile = AiModelProfile(
                id: id,
                alias: model.isBlankText ? provider.defaultModel : model,
                provider: provider,
                baseUrl: url.isBlankText ? provider.defaultBaseUrl : url,
                modelName: model.isBlankText ? provider.defaultModel : model,
                temperature: temp,
                hasApiKey: !oldKey.isBlankText,
                updatedAtEpoch: now()
            )
            try saveRegistryStateLocked(
                AiModelRegistryState(profiles: [profile], defaultProfileId: id, backupProfileId: nil)
            )
        }

        do {
            try prefs.update { $0.putBool(Self.keyMigrated, true) }
        } catch {
            throw RuleViolation("迁移标记写入失败")
        }
    }

    public func getModelRegistry() throws -> AiModelRegistryState {
        lock.lock()
        defer { lock.unlock() }
        try ensureMigratedLocked()
        let raw = prefs.getString(Self.keyProfilesJson, nil)
        let profiles = parseProfiles(raw).map { profile -> AiModelProfile in
            let key = vault.read(profileScope(profile.id, profile.baseUrl))
            if vault.recoveryRequired { onWarn("密钥无法解密，已清理损坏密文，请重新配置") }
            return AiModelProfile(
                id: profile.id,
                alias: profile.alias,
                provider: profile.provider,
                baseUrl: profile.baseUrl,
                modelName: profile.modelName,
                temperature: profile.temperature,
                hasApiKey: !key.isBlankText,
                updatedAtEpoch: profile.updatedAtEpoch
            )
        }
        let validIds = Set(profiles.map { $0.id })
        let storedDefault = prefs.getString(Self.keyDefaultId, nil)
        let defaultId: String?
        if let storedDefault, validIds.contains(storedDefault) {
            defaultId = storedDefault
        } else {
            defaultId = profiles.first?.id
        }
        let storedBackup = prefs.getString(Self.keyBackupId, nil)
        let backupId: String?
        if let storedBackup, validIds.contains(storedBackup), storedBackup != defaultId {
            backupId = storedBackup
        } else {
            backupId = nil
        }
        return AiModelRegistryState(profiles: profiles, defaultProfileId: defaultId, backupProfileId: backupId)
    }

    public func getConfigForProfile(_ profileId: String) throws -> AiConfig? {
        lock.lock()
        defer { lock.unlock() }
        let state = try getModelRegistry()
        guard let profile = state.profiles.first(where: { $0.id == profileId }) else { return nil }
        let key = vault.read(profileScope(profile.id, profile.baseUrl))
        if vault.recoveryRequired { onWarn("密钥无法解密，已清理损坏密文，请重新配置") }
        return AiConfig(
            provider: profile.provider,
            baseUrl: profile.baseUrl,
            apiKey: key,
            modelName: profile.modelName,
            temperature: profile.temperature
        )
    }

    public func getAiConfig() throws -> AiConfig {
        lock.lock()
        defer { lock.unlock() }
        let state = try getModelRegistry()
        guard let profile = state.defaultProfile else { return AiConfig() }
        let key = vault.read(profileScope(profile.id, profile.baseUrl))
        if vault.recoveryRequired { onWarn("密钥无法解密，已清理损坏密文，请重新配置") }
        return AiConfig(
            provider: profile.provider,
            baseUrl: profile.baseUrl,
            apiKey: key,
            modelName: profile.modelName,
            temperature: profile.temperature
        )
    }

    public func getBackupAiConfig() throws -> AiConfig? {
        lock.lock()
        defer { lock.unlock() }
        let state = try getModelRegistry()
        guard let backup = state.backupProfile else { return nil }
        let key = vault.read(profileScope(backup.id, backup.baseUrl))
        if vault.recoveryRequired { onWarn("密钥无法解密，已清理损坏密文，请重新配置") }
        if key.isBlankText { return nil }
        return AiConfig(
            provider: backup.provider,
            baseUrl: backup.baseUrl,
            apiKey: key,
            modelName: backup.modelName,
            temperature: backup.temperature
        )
    }

    public func upsertModelProfile(
        _ profile: AiModelProfile,
        apiKey: String? = nil,
        setAsDefault: Bool = false,
        setAsBackup: Bool = false
    ) throws -> AiModelRegistryState {
        lock.lock()
        defer { lock.unlock() }
        try ensureMigratedLocked()
        try CredentialScope.requireEndpoint(profile.baseUrl)
        let cleanModel = profile.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        try requireRule(!cleanModel.isBlankText, "模型名称不能为空")
        let cleanUrl = profile.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAlias = profile.alias.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAlias = trimmedAlias.isBlankText ? cleanModel : trimmedAlias

        let currentState = try getModelRegistry()
        let existing = currentState.profiles.first(where: { $0.id == profile.id })
        let id = profile.id.isBlankText ? UUID().uuidString : profile.id

        // 处理密钥写入与端点变更时的旧密钥迁移/清理
        let resolvedKey: String
        if let apiKey {
            resolvedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let existing {
            resolvedKey = vault.read(profileScope(existing.id, existing.baseUrl))
        } else {
            resolvedKey = ""
        }
        if let existing, existing.baseUrl != cleanUrl {
            try vault.write(profileScope(existing.id, existing.baseUrl), "")
        }
        try vault.write(profileScope(id, cleanUrl), resolvedKey)

        let savedProfile = AiModelProfile(
            id: id,
            alias: cleanAlias,
            provider: profile.provider,
            baseUrl: cleanUrl,
            modelName: cleanModel,
            temperature: profile.temperature,
            hasApiKey: !resolvedKey.isBlankText,
            updatedAtEpoch: now()
        )

        let updatedList: [AiModelProfile]
        if existing != nil {
            updatedList = currentState.profiles.map { $0.id == id ? savedProfile : $0 }
        } else {
            updatedList = currentState.profiles + [savedProfile]
        }

        // 计算默认与备用指针（严格同模型互斥保护）
        var newDefault = currentState.defaultProfileId
        var newBackup = currentState.backupProfileId
        let updatedIds = updatedList.map { $0.id }
        if setAsDefault || newDefault == nil || !updatedIds.contains(newDefault!) {
            newDefault = id
        }
        if setAsBackup {
            try requireRule(id != newDefault, "同一模型不能同时设为默认模型和备用模型")
            newBackup = id
        }
        if newBackup == newDefault {
            newBackup = nil
        }

        let nextState = AiModelRegistryState(profiles: updatedList, defaultProfileId: newDefault, backupProfileId: newBackup)
        try saveRegistryStateLocked(nextState)
        try syncLegacyMirrorLocked(nextState)
        return nextState
    }

    public func deleteModelProfile(_ profileId: String) throws -> AiModelRegistryState {
        lock.lock()
        defer { lock.unlock() }
        let currentState = try getModelRegistry()
        guard let target = currentState.profiles.first(where: { $0.id == profileId }) else { return currentState }
        try vault.write(profileScope(target.id, target.baseUrl), "")

        let remaining = currentState.profiles.filter { $0.id != profileId }
        let newDefault: String?
        if currentState.defaultProfileId == profileId {
            newDefault = remaining.first?.id
        } else {
            newDefault = currentState.defaultProfileId
        }
        let newBackup: String?
        if currentState.backupProfileId == profileId || currentState.backupProfileId == newDefault {
            newBackup = nil
        } else {
            newBackup = currentState.backupProfileId
        }

        let nextState = AiModelRegistryState(profiles: remaining, defaultProfileId: newDefault, backupProfileId: newBackup)
        try saveRegistryStateLocked(nextState)
        try syncLegacyMirrorLocked(nextState)
        return nextState
    }

    public func setDefaultModelProfile(_ profileId: String) throws -> AiModelRegistryState {
        lock.lock()
        defer { lock.unlock() }
        let currentState = try getModelRegistry()
        try requireRule(currentState.profiles.contains { $0.id == profileId }, "目标模型不存在")
        // 同模型保护：若原为备用模型，设为默认时自动清除其备用标记
        let newBackup = currentState.backupProfileId == profileId ? nil : currentState.backupProfileId
        let nextState = AiModelRegistryState(
            profiles: currentState.profiles,
            defaultProfileId: profileId,
            backupProfileId: newBackup
        )
        try saveRegistryStateLocked(nextState)
        try syncLegacyMirrorLocked(nextState)
        return nextState
    }

    public func setBackupModelProfile(_ profileId: String?) throws -> AiModelRegistryState {
        lock.lock()
        defer { lock.unlock() }
        let currentState = try getModelRegistry()
        guard let profileId else {
            let nextState = AiModelRegistryState(
                profiles: currentState.profiles,
                defaultProfileId: currentState.defaultProfileId,
                backupProfileId: nil
            )
            try saveRegistryStateLocked(nextState)
            return nextState
        }
        try requireRule(currentState.profiles.contains { $0.id == profileId }, "目标备用模型不存在")
        try requireRule(
            profileId != currentState.defaultProfileId,
            "当前默认模型不能同时设为备用模型，请先切换默认模型"
        )
        let nextState = AiModelRegistryState(
            profiles: currentState.profiles,
            defaultProfileId: currentState.defaultProfileId,
            backupProfileId: profileId
        )
        try saveRegistryStateLocked(nextState)
        return nextState
    }

    /// 兼容旧版单模型保存入口：直接更新当前默认模型（若列表为空则创建一条）。
    public func saveAiConfig(_ config: AiConfig) throws {
        lock.lock()
        defer { lock.unlock() }
        let state = try getModelRegistry()
        let currentDefault = state.defaultProfile
        let trimmedModel = config.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetProfile = AiModelProfile(
            id: currentDefault?.id ?? UUID().uuidString,
            alias: currentDefault?.alias ?? (trimmedModel.isBlankText ? config.provider.defaultModel : trimmedModel),
            provider: config.provider,
            baseUrl: config.baseUrl,
            modelName: config.modelName,
            temperature: config.temperature
        )
        _ = try upsertModelProfile(targetProfile, apiKey: config.apiKey, setAsDefault: true, setAsBackup: false)
    }

    public func selectProviderPreset(_ provider: AiProvider) throws -> AiConfig {
        lock.lock()
        defer { lock.unlock() }
        let current = try getAiConfig()
        let config = AiConfig(
            provider: provider,
            baseUrl: provider.defaultBaseUrl,
            apiKey: current.apiKey,
            modelName: provider.defaultModel,
            temperature: current.temperature
        )
        try saveAiConfig(config)
        return config
    }

    private func saveRegistryStateLocked(_ state: AiModelRegistryState) throws {
        let array: [JSONValue] = state.profiles.map { profile in
            .object(JSONObject([
                ("id", .string(profile.id)),
                ("alias", .string(profile.alias)),
                ("provider", .string(profile.provider.rawValue)),
                ("baseUrl", .string(profile.baseUrl)),
                ("modelName", .string(profile.modelName)),
                ("temperature", .number(Double(profile.temperature))),
                ("updatedAtEpoch", .integer(profile.updatedAtEpoch))
            ]))
        }
        let json = JSONWriter.string(from: .array(array))
        do {
            try prefs.update { editor in
                editor.putString(Self.keyProfilesJson, json)
                if let defaultId = state.defaultProfileId {
                    editor.putString(Self.keyDefaultId, defaultId)
                } else {
                    editor.remove(Self.keyDefaultId)
                }
                if let backupId = state.backupProfileId {
                    editor.putString(Self.keyBackupId, backupId)
                } else {
                    editor.remove(Self.keyBackupId)
                }
            }
        } catch {
            throw RuleViolation("模型列表保存失败")
        }
    }

    private func syncLegacyMirrorLocked(_ state: AiModelRegistryState) throws {
        let def = state.defaultProfile
        do {
            try prefs.update { editor in
                if let def {
                    editor.putString("ai_provider", def.provider.rawValue)
                    editor.putString("ai_base_url", def.baseUrl)
                    editor.putString("ai_model_name", def.modelName)
                    editor.putFloat("ai_temperature", def.temperature)
                } else {
                    editor.remove("ai_provider")
                    editor.remove("ai_base_url")
                    editor.remove("ai_model_name")
                    editor.remove("ai_temperature")
                }
            }
        } catch {
            throw RuleViolation("默认模型同步失败")
        }
    }

    private func parseProfiles(_ raw: String?) -> [AiModelProfile] {
        guard let raw, !raw.isBlankText else { return [] }
        guard let root = try? JSONParser.parse(raw), let array = root.asArray else { return [] }
        return array.compactMap { element -> AiModelProfile? in
            guard let object = element.asObject,
                  let id = object["id"]?.asString,
                  let providerRaw = object["provider"]?.asString,
                  let provider = AiProvider(rawValue: providerRaw),
                  let baseUrl = object["baseUrl"]?.asString,
                  let modelName = object["modelName"]?.asString else { return nil }
            let alias = object["alias"]?.asString.flatMap { $0.isBlankText ? nil : $0 } ?? modelName
            let temperature = Float(object["temperature"]?.asDouble ?? 0.7)
            let updatedAt = object["updatedAtEpoch"]?.asInt64 ?? 0
            return AiModelProfile(
                id: id,
                alias: alias,
                provider: provider,
                baseUrl: baseUrl,
                modelName: modelName,
                temperature: temperature,
                hasApiKey: false,
                updatedAtEpoch: updatedAt
            )
        }
    }
}
