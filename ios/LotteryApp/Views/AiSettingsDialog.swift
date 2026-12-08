import SwiftUI
import LotteryCore
import LotteryState

/// 模型编辑草稿（对应 Android `ModelEditorDraft`）。
private struct ModelEditorDraft: Equatable {
    var id: String
    var isNew: Bool
    var alias: String
    var provider: AiProvider
    var baseUrl: String
    var apiKey: String
    var modelName: String
    var temperature: Float
    var setAsDefault: Bool
    var setAsBackup: Bool
}

/// AI 大模型管理列表与配置弹窗（对应 Android `AiSettingsDialog`）。
/// 支持：只展示已添加的模型、新增/编辑/删除、指定默认模型与备用容灾模型（同模型互斥保护）。
/// 由 `MainContainerView` 以 `.sheet` 呈现，关闭时把 `state.showAiSettingsDialog` 置回 false。
struct AiSettingsDialog: View {
    @ObservedObject var adapter: LotteryViewModelAdapter

    @State private var editorDraft: ModelEditorDraft?
    @State private var deleteConfirmProfile: AiModelProfile?
    @State private var isKeyVisible = false

    private var state: LotteryUiState { adapter.state }
    private var registry: AiModelRegistryState { state.modelRegistry }

    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()
            dialogCard
                .padding(.horizontal, 20)
        }
        .alert("确认删除模型", isPresented: deleteConfirmPresented) {
            Button("取消", role: .cancel) { deleteConfirmProfile = nil }
            Button("删除", role: .destructive) { deleteConfirmed() }
        } message: {
            Text("确定删除「\(deleteConfirmProfile?.alias ?? "")」吗？其对应的本地加密密钥也会一并清理。")
        }
    }

    // MARK: - 弹窗骨架（对应 Material3 `AlertDialog`）

    private var dialogCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleRow
                .padding(.horizontal, 24)
                .padding(.top, 24)

            contentArea
                .padding(.horizontal, 24)
                .padding(.top, 16)

            buttonRow
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 24)
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: Color.black.opacity(0.22), radius: 18, x: 0, y: 8)
    }

    private var titleText: String {
        if let draft = editorDraft {
            return draft.isNew ? "添加 AI 模型" : "编辑 AI 模型"
        }
        return "AI 模型管理列表"
    }

    private var titleRow: some View {
        HStack(spacing: 8) {
            if editorDraft != nil {
                Button {
                    editorDraft = nil
                    isKeyVisible = false
                } label: {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 18))
                        .foregroundColor(AppColor.textPrimary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回列表")
            } else {
                Image(systemName: "cpu")
                    .font(.system(size: 20))
                    .foregroundColor(AppColor.redPrimary)
            }

            Text(titleText)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(AppColor.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            aiTextButton(title: "查看日志", fontSize: 12) { openLogs() }
        }
    }

    private var contentArea: some View {
        AiDialogScrollArea(maxHeight: 460) {
            if let draft = editorDraft {
                editorColumn(draft)
            } else {
                listColumn
            }
        }
    }

    private var buttonRow: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)

            if let draft = editorDraft {
                aiTextButton(title: "取消") {
                    editorDraft = nil
                    isKeyVisible = false
                }
                aiFilledButton(
                    title: "保存",
                    icon: "checkmark",
                    iconSize: 16,
                    isEnabled: !draft.baseUrl.isBlankText && !draft.modelName.isBlankText
                ) {
                    save(draft)
                }
            } else {
                aiTextButton(title: "关闭", icon: "xmark", iconSize: 16) {
                    adapter.send { await $0.setAiSettingsDialogVisible(false) }
                }
                aiFilledButton(title: "添加模型", icon: "plus", iconSize: 16) {
                    startNewDraft()
                }
            }
        }
    }

    // MARK: - 视图 1：模型管理列表

    private var listColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("只显示已添加的模型。主模型遇超时、429 限流或 5xx 故障时自动切换备用模型重试（同一模型不可同时作默认与备用）。")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)

            if registry.profiles.isEmpty {
                emptyProfilesBox
            } else {
                ForEach(registry.profiles, id: \.id) { profile in
                    ModelProfileCard(
                        profile: profile,
                        isDefault: profile.id == registry.defaultProfileId,
                        isBackup: profile.id == registry.backupProfileId,
                        isLoading: state.isAiLoading,
                        onSetDefault: { adapter.send { await $0.setDefaultModelProfile(profile.id) } },
                        onToggleBackup: {
                            let target = profile.id == registry.backupProfileId ? nil : profile.id
                            adapter.send { await $0.setBackupModelProfile(target) }
                        },
                        onTest: { testProfile(profile) },
                        onEdit: { editProfile(profile) },
                        onDelete: { deleteConfirmProfile = profile }
                    )
                }
            }

            if let testMessage = state.aiTestMessage, !testMessage.isBlankText {
                testMessageBox(testMessage)
            }

            if let errorMessage = state.aiError, !errorMessage.isBlankText {
                Text(errorMessage)
                    .font(.system(size: 12))
                    .foregroundColor(AppColor.redPrimary)
            }
        }
    }

    private var emptyProfilesBox: some View {
        Text("暂未添加任何模型配置，请点击下方「+ 添加模型」开始配置。")
            .font(.system(size: 12))
            .foregroundColor(AppColor.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(16)
            .background(Color(hex: 0xF8FAFC))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(AppColor.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - 视图 2：添加 / 编辑模型表单

    private func editorColumn(_ draft: ModelEditorDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("选择平台预设模板：")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppColor.textPrimary)

            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(AiProvider.allCases, id: \.rawValue) { provider in
                    providerChip(provider, draft: draft)
                }
            }

            Text(draft.provider.note)
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)

            DialogTextField(
                label: "显示名称 / 别名（可选）",
                placeholder: draft.modelName.isBlankText ? "例如：主力 DeepSeek" : draft.modelName,
                text: draftStringBinding(draft, \.alias)
            )

            DialogTextField(
                label: "Base URL (接口地址)",
                text: draftStringBinding(draft, \.baseUrl)
            )

            DialogTextField(
                label: "API Key (密钥，仅加密存本机)",
                text: draftStringBinding(draft, \.apiKey),
                isSecure: !isKeyVisible
            ) {
                Button { isKeyVisible.toggle() } label: {
                    Image(systemName: isKeyVisible ? "eye.slash" : "eye")
                        .font(.system(size: 18))
                        .foregroundColor(AppColor.textSecondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isKeyVisible ? "隐藏" : "显示")
            }

            DialogTextField(
                label: "Model Name (模型名称)",
                text: draftStringBinding(draft, \.modelName)
            )

            // 角色勾选（互斥同模型保护）
            roleRow(draft)

            testConnectionButton(draft)

            if let testMessage = state.aiTestMessage, !testMessage.isBlankText {
                testMessageBox(testMessage)
            }
        }
    }

    private func providerChip(_ provider: AiProvider, draft: ModelEditorDraft) -> some View {
        let isSelected = provider == draft.provider
        return Text(provider.title)
            .font(.system(size: 11, weight: isSelected ? .bold : .regular))
            .foregroundColor(isSelected ? Color.white : AppColor.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isSelected ? AppColor.redPrimary : Color(hex: 0xF1F5F9))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isSelected ? AppColor.redPrimary : AppColor.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture { selectProvider(provider, draft: draft) }
    }

    private func roleRow(_ draft: ModelEditorDraft) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                DialogCheckbox(isChecked: draft.setAsDefault) { checked in
                    var next = draft
                    next.setAsDefault = checked
                    next.setAsBackup = checked ? false : draft.setAsBackup
                    editorDraft = next
                }
                Text("设为默认模型")
                    .font(.system(size: 12))
                    .foregroundColor(AppColor.textPrimary)
            }

            HStack(spacing: 0) {
                DialogCheckbox(isChecked: draft.setAsBackup, isEnabled: !draft.setAsDefault) { checked in
                    var next = draft
                    next.setAsBackup = checked
                    editorDraft = next
                }
                Text("设为备用模型")
                    .font(.system(size: 12))
                    .foregroundColor(draft.setAsDefault ? AppColor.textSecondary : AppColor.textPrimary)
            }

            Spacer(minLength: 0)
        }
    }

    private func testConnectionButton(_ draft: ModelEditorDraft) -> some View {
        let isEnabled = !state.isAiLoading && !draft.baseUrl.isBlankText && !draft.apiKey.isBlankText
        let config = AiConfig(
            provider: draft.provider,
            baseUrl: draft.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines),
            apiKey: draft.apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            modelName: draft.modelName.trimmingCharacters(in: .whitespacesAndNewlines),
            temperature: draft.temperature
        )
        return Button {
            adapter.send { await $0.testAiConnection(config) }
        } label: {
            HStack(spacing: 0) {
                if state.isAiLoading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(AppColor.redPrimary)
                        .frame(width: 16, height: 16)
                    Spacer().frame(width: 8)
                    Text("正在测试连接...")
                        .font(.system(size: 12))
                } else {
                    Image(systemName: "network")
                        .font(.system(size: 16))
                    Spacer().frame(width: 6)
                    Text("测试接口连通性")
                        .font(.system(size: 12))
                }
            }
            .foregroundColor(isEnabled ? AppColor.redPrimary : AppColor.textPrimary.opacity(0.38))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(AppColor.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }

    private func testMessageBox(_ message: String) -> some View {
        let isSuccess = message.hasPrefix("✅")
        return Text(message)
            .font(.system(size: 12))
            .foregroundColor(isSuccess ? AppColor.greenPrimary : AppColor.redPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(isSuccess ? AppColor.greenLight : AppColor.redLight)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - 交互

    private func draftStringBinding(
        _ draft: ModelEditorDraft,
        _ keyPath: WritableKeyPath<ModelEditorDraft, String>
    ) -> Binding<String> {
        Binding(
            get: { draft[keyPath: keyPath] },
            set: { newValue in
                var next = draft
                next[keyPath: keyPath] = newValue
                editorDraft = next
            }
        )
    }

    private func selectProvider(_ provider: AiProvider, draft: ModelEditorDraft) {
        let autoAlias = (draft.alias.isBlankText || draft.alias == draft.provider.defaultModel)
            ? provider.defaultModel
            : draft.alias
        var next = draft
        next.provider = provider
        next.baseUrl = provider.defaultBaseUrl
        next.modelName = provider.defaultModel
        next.alias = autoAlias
        editorDraft = next
    }

    private func startNewDraft() {
        isKeyVisible = false
        let defaultTemplate = AiProvider.DEEPSEEK
        editorDraft = ModelEditorDraft(
            id: UUID().uuidString,
            isNew: true,
            alias: defaultTemplate.defaultModel,
            provider: defaultTemplate,
            baseUrl: defaultTemplate.defaultBaseUrl,
            apiKey: "",
            modelName: defaultTemplate.defaultModel,
            temperature: 0.7,
            setAsDefault: registry.profiles.isEmpty,
            setAsBackup: false
        )
    }

    private func testProfile(_ profile: AiModelProfile) {
        adapter.run({ try await $0.loadConfigForProfile(profile.id) }) { result in
            if case .success(let config) = result, let config {
                adapter.send { await $0.testAiConnection(config) }
            }
        }
    }

    private func editProfile(_ profile: AiModelProfile) {
        let isDefault = profile.id == registry.defaultProfileId
        let isBackup = profile.id == registry.backupProfileId
        adapter.run({ try await $0.loadConfigForProfile(profile.id) }) { result in
            var apiKey = ""
            if case .success(let config) = result, let config {
                apiKey = config.apiKey
            }
            isKeyVisible = false
            editorDraft = ModelEditorDraft(
                id: profile.id,
                isNew: false,
                alias: profile.alias,
                provider: profile.provider,
                baseUrl: profile.baseUrl,
                apiKey: apiKey,
                modelName: profile.modelName,
                temperature: profile.temperature,
                setAsDefault: isDefault,
                setAsBackup: isBackup
            )
        }
    }

    private func save(_ draft: ModelEditorDraft) {
        let alias = draft.alias.trimmingCharacters(in: .whitespacesAndNewlines)
        let modelName = draft.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = AiModelProfile(
            id: draft.id,
            alias: alias.isEmpty ? modelName : alias,
            provider: draft.provider,
            baseUrl: draft.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines),
            modelName: modelName,
            temperature: draft.temperature
        )
        let apiKey = draft.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let setAsDefault = draft.setAsDefault
        let setAsBackup = draft.setAsBackup
        adapter.send {
            await $0.upsertModelProfile(
                profile,
                apiKey: apiKey,
                setAsDefault: setAsDefault,
                setAsBackup: setAsBackup
            )
        }
        editorDraft = nil
        isKeyVisible = false
    }

    private var deleteConfirmPresented: Binding<Bool> {
        Binding(
            get: { deleteConfirmProfile != nil },
            set: { presented in
                if !presented { deleteConfirmProfile = nil }
            }
        )
    }

    private func deleteConfirmed() {
        if let target = deleteConfirmProfile {
            adapter.send { await $0.deleteModelProfile(target.id) }
        }
        deleteConfirmProfile = nil
    }

    /// iOS 上两个 `.sheet` 不能同时呈现，先收起当前弹窗再打开日志弹窗。
    private func openLogs() {
        adapter.send { vm in
            await vm.setAiSettingsDialogVisible(false)
            await vm.setLogDialogVisible(true)
        }
    }
}

/// 模型卡片（对应 Android `ModelProfileCard`）。
private struct ModelProfileCard: View {
    let profile: AiModelProfile
    let isDefault: Bool
    let isBackup: Bool
    let isLoading: Bool
    let onSetDefault: () -> Void
    let onToggleBackup: () -> Void
    let onTest: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    private var cardBackground: Color {
        if isDefault { return Color(hex: 0xFAF5FF) }
        if isBackup { return Color(hex: 0xF0FDF4) }
        return Color.white
    }

    private var cardBorder: Color {
        if isDefault { return AppColor.purplePrimary }
        if isBackup { return AppColor.greenPrimary }
        return AppColor.border
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(profile.alias)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(AppColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if isDefault {
                    RoleTag(text: "默认主模型", fg: AppColor.purplePrimary, bg: AppColor.purpleLight)
                }
                if isBackup {
                    RoleTag(text: "备用容灾", fg: AppColor.greenPrimary, bg: AppColor.greenLight)
                }
            }

            Text("\(profile.provider.title) · \(profile.modelName)")
                .font(.system(size: 11))
                .foregroundColor(AppColor.textSecondary)

            HStack(spacing: 4) {
                Text(profile.baseUrl)
                    .font(.system(size: 10))
                    .foregroundColor(AppColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(profile.hasApiKey ? "已配置密钥" : "未配置密钥")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(profile.hasApiKey ? AppColor.greenPrimary : AppColor.redPrimary)
            }

            Divider()
                .overlay(AppColor.border)

            FlowLayout(spacing: 6, lineSpacing: 4) {
                if !isDefault {
                    ActionChip(text: "设为默认", color: AppColor.purplePrimary, action: onSetDefault)
                }
                if !isDefault {
                    ActionChip(
                        text: isBackup ? "取消备用" : "设为备用",
                        color: isBackup ? AppColor.textSecondary : AppColor.greenPrimary,
                        action: onToggleBackup
                    )
                }
                if profile.hasApiKey && !isLoading {
                    ActionChip(text: "测试", color: AppColor.redPrimary, action: onTest)
                }
                iconButton(systemName: "pencil", label: "编辑", tint: AppColor.textSecondary, action: onEdit)
                iconButton(systemName: "trash", label: "删除", tint: AppColor.redPrimary, action: onDelete)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(cardBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 1, x: 0, y: 1)
    }

    private func iconButton(
        systemName: String,
        label: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15))
                .foregroundColor(tint)
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// 角色标签（对应 Android `RoleTag`）。
private struct RoleTag: View {
    let text: String
    let fg: Color
    let bg: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(bg)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

/// 操作小标签（对应 Android `ActionChip`）。
private struct ActionChip: View {
    let text: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(color.opacity(0.4), lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }
}

/// Material3 `OutlinedTextField` 的等价输入框：浮动标签 + 描边 + 可选尾部按钮。
private struct DialogTextField<Trailing: View>: View {
    let label: String
    var placeholder: String = ""
    @Binding var text: String
    var isSecure: Bool = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(AppColor.textSecondary.opacity(0.6), lineWidth: 1)
                .frame(height: 48)

            Text(label)
                .font(.system(size: 12))
                .foregroundColor(AppColor.textSecondary)
                .padding(.horizontal, 4)
                .background(Color.white)
                .offset(x: 10, y: -7)

            HStack(spacing: 4) {
                Group {
                    if isSecure {
                        SecureField("", text: $text)
                    } else {
                        TextField("", text: $text)
                    }
                }
                .font(.system(size: 14))
                .foregroundColor(AppColor.textPrimary)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .overlay(alignment: .leading) {
                    if text.isEmpty, !placeholder.isEmpty {
                        Text(placeholder)
                            .font(.system(size: 12))
                            .foregroundColor(AppColor.textSecondary.opacity(0.7))
                            .allowsHitTesting(false)
                    }
                }

                trailing
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .frame(height: 48, alignment: .top)
        }
        .frame(height: 48)
        .padding(.top, 6)
    }
}

extension DialogTextField where Trailing == EmptyView {
    init(
        label: String,
        placeholder: String = "",
        text: Binding<String>,
        isSecure: Bool = false
    ) {
        self.init(label: label, placeholder: placeholder, text: text, isSecure: isSecure) {
            EmptyView()
        }
    }
}

/// Material3 `Checkbox` 的等价勾选框。
private struct DialogCheckbox: View {
    let isChecked: Bool
    var isEnabled: Bool = true
    let onChange: (Bool) -> Void

    var body: some View {
        Button { onChange(!isChecked) } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .strokeBorder(isChecked ? AppColor.redPrimary : AppColor.textSecondary, lineWidth: 2)
                    .frame(width: 18, height: 18)

                if isChecked {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(AppColor.redPrimary)
                        .frame(width: 18, height: 18)
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                }
            }
            .frame(width: 18, height: 18)
            .padding(11)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.38)
    }
}

/// 内容滚动区：按内容高度自适应，超过 `maxHeight` 时内部滚动（等价于 `heightIn(max = 460.dp)`）。
private struct AiDialogScrollArea<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder var content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView(showsIndicators: true) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: AiDialogContentHeightKey.self, value: proxy.size.height)
                    }
                )
        }
        .frame(height: contentHeight <= 0 ? maxHeight : min(contentHeight, maxHeight))
        .onPreferenceChange(AiDialogContentHeightKey.self) { height in
            contentHeight = height
        }
    }
}

private struct AiDialogContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Material3 `TextButton` 等价按钮。
private func aiTextButton(
    title: String,
    icon: String? = nil,
    iconSize: CGFloat = 16,
    fontSize: CGFloat = 14,
    action: @escaping () -> Void
) -> some View {
    Button(action: action) {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: iconSize))
            }
            Text(title)
                .font(.system(size: fontSize))
        }
        .foregroundColor(AppColor.redPrimary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
    .buttonStyle(.plain)
}

/// Material3 `Button` 等价按钮。
private func aiFilledButton(
    title: String,
    icon: String,
    iconSize: CGFloat,
    isEnabled: Bool = true,
    action: @escaping () -> Void
) -> some View {
    Button(action: action) {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: iconSize))
            Text(title)
                .font(.system(size: 14))
        }
        .foregroundColor(isEnabled ? Color.white : AppColor.textPrimary.opacity(0.38))
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
        .background(isEnabled ? AppColor.redPrimary : AppColor.textPrimary.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
    .buttonStyle(.plain)
    .disabled(!isEnabled)
}
