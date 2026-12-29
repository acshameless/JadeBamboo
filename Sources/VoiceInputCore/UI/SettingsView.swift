import AppKit
import SwiftUI

// MARK: - Root SwiftUI Atelier Settings View (Vienna Secession Emerald & Gold · Pure L10n)

public struct AtelierSettingsRootView: View {
    @ObservedObject public var vm: SettingsViewModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var confirmClearHistory = false
    @State private var confirmClearClipboard = false
    @State private var confirmResetProfile = false
    @State private var confirmEraseAll = false
    @State private var pendingDeleteModel: LocalWhisperModel? = nil
    @State private var expandedHistoryIDs: Set<UUID> = []

    public init(vm: SettingsViewModel) {
        self.vm = vm
    }

    private func t(_ key: String) -> String {
        L10n.t(key, lang: vm.uiLanguage)
    }

    // Palette harmonized directly with https://voice.shameless.top
    private var canvasBackground: Color {
        colorScheme == .dark
            ? Color(red: 9/255, green: 30/255, blue: 26/255)
            : Color(red: 245/255, green: 240/255, blue: 228/255)
    }

    private var cardSurface: Color {
        colorScheme == .dark
            ? Color(red: 14/255, green: 42/255, blue: 36/255)
            : Color(red: 252/255, green: 249/255, blue: 242/255)
    }

    private var surfaceTint: Color {
        colorScheme == .dark
            ? Color(red: 19/255, green: 52/255, blue: 45/255)
            : Color(red: 235/255, green: 227/255, blue: 209/255)
    }

    private var cardBorder: Color {
        colorScheme == .dark
            ? Color(red: 198/255, green: 154/255, blue: 75/255).opacity(0.28)
            : Color(red: 132/255, green: 96/255, blue: 30/255).opacity(0.22)
    }

    private var goldAccent: Color {
        colorScheme == .dark
            ? Color(red: 223/255, green: 186/255, blue: 114/255)
            : Color(red: 132/255, green: 96/255, blue: 30/255)
    }

    private let emerald = Color(red: 13/255, green: 53/255, blue: 46/255)
    private let emeraldDeep = Color(red: 8/255, green: 36/255, blue: 31/255)
    private let gold = Color(red: 198/255, green: 154/255, blue: 75/255)
    private let goldBright = Color(red: 223/255, green: 186/255, blue: 114/255)
    private let ivory = Color(red: 248/255, green: 243/255, blue: 232/255)
    private let statusGreen = Color(red: 47/255, green: 168/255, blue: 102/255)
    private var statusGreenText: Color {
        colorScheme == .dark
            ? Color(red: 47/255, green: 168/255, blue: 102/255)
            : Color(red: 22/255, green: 107/255, blue: 64/255) // 5.75:1 contrast on parchment
    }

    public var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(gold.opacity(0.45))
                .frame(width: 1)
            detailCanvas
        }
        .frame(minWidth: 760, idealWidth: 840, maxWidth: .infinity, minHeight: 560, idealHeight: 640, maxHeight: .infinity)
        .background(canvasBackground)
        .alert(t("confirm_clear_history_t"), isPresented: $confirmClearHistory) {
            Button(t("btn_cancel"), role: .cancel) {}
            Button(t("btn_clear"), role: .destructive) { vm.clearHistory() }
        } message: { Text(t("confirm_clear_history_m")) }
        .alert(t("confirm_clear_clip_t"), isPresented: $confirmClearClipboard) {
            Button(t("btn_cancel"), role: .cancel) {}
            Button(t("btn_clear"), role: .destructive) { vm.clearClipboardHistory() }
        }
        .alert(t("confirm_reset_profile_t"), isPresented: $confirmResetProfile) {
            Button(t("btn_cancel"), role: .cancel) {}
            Button(t("btn_reset"), role: .destructive) { vm.resetLocalVoiceProfile() }
        }
        .alert(t("confirm_erase_all_t"), isPresented: $confirmEraseAll) {
            Button(t("btn_cancel"), role: .cancel) {}
            Button(t("btn_delete"), role: .destructive) { vm.eraseAllLocalData() }
        } message: { Text(t("confirm_erase_all_m")) }
        .alert(
            t("confirm_delete_model_t"),
            isPresented: Binding(get: { pendingDeleteModel != nil }, set: { if !$0 { pendingDeleteModel = nil } }),
            presenting: pendingDeleteModel
        ) { model in
            Button(t("btn_cancel"), role: .cancel) {}
            Button(t("btn_delete"), role: .destructive) { vm.deleteLocalModel(model) }
        } message: { model in
            Text("\(model.displayName) (\(model.sizeDescription))")
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                Group {
                    if let appIcon = NSApp.applicationIconImage {
                        Image(nsImage: appIcon)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(emeraldDeep)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(goldBright.opacity(0.70), lineWidth: 1)
                                )
                            HStack(spacing: 2.5) {
                                ForEach([7.0, 13.0, 18.0, 12.0, 8.0], id: \.self) { h in
                                    Capsule()
                                        .fill(goldBright)
                                        .frame(width: 2.4, height: h)
                                }
                            }
                        }
                    }
                }
                .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 1) {
                    Text(t("brand_name"))
                        .font(.system(size: 16.5, weight: .bold, design: .serif))
                        .foregroundColor(ivory)
                    Text(t("brand_sub"))
                        .font(.system(size: 9.5, weight: .medium))
                        .tracking(1.2)
                        .foregroundColor(goldBright.opacity(0.85))
                }
            }
            .padding(.top, 42)
            .padding(.horizontal, 18)
            .padding(.bottom, 14)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundColor(ivory.opacity(0.6))
                TextField(t("sidebar_search"), text: $vm.settingsSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.caption)
                    .foregroundColor(ivory)
                    .onSubmit { vm.jumpToMatchingSetting() }
                    .onChange(of: vm.settingsSearchQuery) { _, _ in vm.jumpToMatchingSetting() }
                    .accessibilityLabel(t("sidebar_search"))
                if !vm.settingsSearchQuery.isEmpty {
                    Button { vm.settingsSearchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption2)
                            .foregroundColor(ivory.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t("a11y_clear_field"))
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(emeraldDeep.opacity(0.85)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(gold.opacity(0.28), lineWidth: 0.75))
            .padding(.horizontal, 12)
            .padding(.bottom, 12)

            VStack(spacing: 5) {
                ForEach(SettingsViewModel.SidebarTab.allCases) { tab in
                    sidebarButton(for: tab)
                }
            }
            .padding(.horizontal, 12)

            Spacer()

            VStack(alignment: .leading, spacing: 7) {
                Rectangle()
                    .fill(gold.opacity(0.28))
                    .frame(height: 1)
                    .padding(.bottom, 4)

                HStack(spacing: 7) {
                    Circle()
                        .fill(vm.allRequiredPermissionsGranted ? statusGreen : Color.orange)
                        .frame(width: 7, height: 7)
                    Text(vm.activeEngineBadgeText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(ivory)
                    Spacer()
                    Text(vm.hotkey.shortLabel)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(goldBright)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(emeraldDeep))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(gold.opacity(0.45), lineWidth: 0.75))
                }

                let langSummary: String = {
                    let src = localizedLangLabel(vm.language)
                    if vm.targetOutputLanguage == .sameAsSpoken {
                        return src
                    }
                    return "\(src) → \(vm.targetOutputLanguage.localizedLabel)"
                }()
                Text("\(langSummary)  ·  \(vm.llmEnabled ? t("sidebar_ai_on") : t("sidebar_direct"))")
                    .font(.system(size: 10.5))
                    .foregroundColor(ivory.opacity(0.62))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 18)
        }
        .frame(width: 204)
        .background(emerald)
    }

    private func sidebarButton(for tab: SettingsViewModel.SidebarTab) -> some View {
        let isSelected = (vm.selectedTab == tab)
        let title: String = {
            switch tab {
            case .speech: return t("tab_engine")
            case .llm: return t("tab_ai")
            case .history: return t("tab_inbox")
            case .general: return t("tab_prefs")
            }
        }()
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                vm.selectedTab = tab
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(isSelected ? emeraldDeep : goldBright.opacity(0.9))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? emeraldDeep : ivory.opacity(0.92))
                Spacer()
                if tab == .llm && vm.llmEnabled {
                    Circle().fill(statusGreen).frame(width: 6, height: 6)
                } else if tab == .general && !vm.allRequiredPermissionsGranted {
                    Circle().fill(Color.orange).frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? goldBright : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Detail Canvas

    @ViewBuilder
    private var detailCanvas: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                switch vm.selectedTab {
                case .speech:
                    voiceEngineView
                case .llm:
                    aiAndCommandsView
                case .history:
                    inboxView
                case .general:
                    preferencesView
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 28)
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Tab 1: Voice Engine

    private var voiceEngineView: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionHeader(
                eyebrow: t("engine_eyebrow"),
                title: t("engine_title"),
                subtitle: t("engine_sub")
            )

            HStack(spacing: 8) {
                ForEach(SettingsViewModel.EngineCategory.allCases) { category in
                    let isSelected = (vm.selectedEngineCategory == category)
                    let isCategoryActive: Bool = {
                        switch category {
                        case .onDevice: return vm.activeEngine == .localWhisper || vm.activeEngine == .localQwen3 || vm.activeEngine == .appleSpeech
                        case .cloudAPI: return vm.isCloudAPIActive
                        case .lanNode: return vm.isLANNodeActive
                        }
                    }()
                    let catTitle: String = {
                        switch category {
                        case .onDevice: return t("cat_ondevice")
                        case .cloudAPI: return t("cat_cloud")
                        case .lanNode: return t("cat_lan")
                        }
                    }()
                    let catSub: String = {
                        switch category {
                        case .onDevice: return t("cat_ondevice_sub")
                        case .cloudAPI: return t("cat_cloud_sub")
                        case .lanNode: return t("cat_lan_sub")
                        }
                    }()
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            vm.selectedEngineCategory = category
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(catTitle)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(isSelected ? goldBright : .primary)
                                Text(catSub)
                                    .font(.system(size: 10.5))
                                    .foregroundColor(isSelected ? ivory.opacity(0.72) : .secondary)
                            }
                            Spacer()
                            if isCategoryActive {
                                Circle().fill(statusGreen).frame(width: 7, height: 7)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isSelected ? emerald : cardSurface))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(isSelected ? goldBright : cardBorder, lineWidth: isSelected ? 1.25 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            switch vm.selectedEngineCategory {
            case .onDevice:
                onDeviceEnginesView
            case .cloudAPI:
                cloudAPIEngineView
            case .lanNode:
                lanNodeEngineView
            }

            if !vm.asrStatusMessage.isEmpty {
                statusBanner(
                    text: vm.asrStatusMessage,
                    isLoading: vm.isTestingASR || vm.isInstallingRuntime || vm.isInstallingQwen3,
                    isSuccess: vm.asrStatusIsSuccess,
                    isError: vm.asrStatusIsError
                )
            }
        }
    }

    private var onDeviceEnginesView: some View {
        VStack(spacing: 12) {
            if LocalQwen3ASRService.isAppleSilicon {
                atelierCard(highlighted: vm.isLocalQwen3Active) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(t("qwen3_local_title"))
                                    .font(.system(size: 15, weight: .semibold, design: .serif))
                                tagPill("MLX · 400 MB")
                            }
                            Text(t("qwen3_local_sub"))
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if vm.isLocalQwen3Active {
                            activeBadge
                        } else if vm.qwen3RuntimeInstalled {
                            primaryButton(t("btn_activate")) { vm.activateLocalQwen3() }
                        } else {
                            primaryButton(
                                vm.isInstallingQwen3 ? t("qwen3_local_installing") : t("qwen3_local_install"),
                                disabled: vm.isInstallingQwen3
                            ) {
                                vm.installLocalQwen3Runtime()
                            }
                        }
                    }
                }
            }

            atelierCard(highlighted: vm.isLocalWhisperActive) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(t("local_whisper_title"))
                                    .font(.system(size: 15, weight: .semibold, design: .serif))
                                tagPill(t("local_whisper_tag"))
                            }
                            Text(t("local_whisper_sub"))
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if vm.isLocalWhisperActive { activeBadge }
                    }

                    Divider()

                    HStack {
                        Image(systemName: vm.runtimeAvailable ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundColor(vm.runtimeAvailable ? statusGreen : .orange)
                        Text(vm.runtimeAvailable ? t("runtime_ready") : t("runtime_missing"))
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        if !vm.runtimeAvailable {
                            Button(vm.isInstallingRuntime ? "…" : t("runtime_install")) {
                                vm.installLocalRuntime()
                            }
                            .controlSize(.small)
                            .disabled(vm.isInstallingRuntime)
                        }
                    }

                    HStack(spacing: 10) {
                        Text(t("lbl_mirror"))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .frame(width: 56, alignment: .leading)
                        Picker(t("lbl_mirror"), selection: Binding(
                            get: { vm.downloadSource },
                            set: { vm.selectDownloadSource($0) }
                        )) {
                            Text("ModelScope").tag(ModelDownloadSource.modelScope)
                            Text("HF-Mirror").tag(ModelDownloadSource.hfMirror)
                            Text("Hugging Face").tag(ModelDownloadSource.huggingFace)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .accessibilityLabel(t("lbl_mirror"))
                    }

                    VStack(spacing: 8) {
                        ForEach(vm.localModelCatalog) { model in
                            let installed = vm.isLocalModelInstalled(model)
                            let active = vm.isLocalModelActive(model)
                            let downloading = (vm.downloadingLocalModelID == model.id)

                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .center, spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(model.displayName)
                                                .font(.system(size: 12.5, weight: .semibold))
                                            tagPill(model.sizeDescription)
                                        }
                                        Text(localizedModelDesc(model))
                                            .font(.system(size: 11))
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    if downloading {
                                        Button(t("btn_cancel")) { vm.downloadOrCancelLocalModel(model) }
                                            .controlSize(.small)
                                    } else if installed {
                                        Button(role: .destructive) { pendingDeleteModel = model } label: {
                                            Image(systemName: "trash")
                                        }
                                        .controlSize(.small)
                                        .accessibilityLabel(t("a11y_delete_model"))
                                        primaryButton(active ? t("btn_active") : t("btn_activate"), disabled: active) {
                                            vm.activateLocalWhisper(model: model)
                                        }
                                    } else {
                                        Button(t("btn_download")) { vm.downloadOrCancelLocalModel(model) }
                                            .controlSize(.small)
                                    }
                                }
                                if downloading {
                                    ProgressView(value: vm.downloadProgress).tint(goldAccent)
                                    Text(vm.downloadStatusText)
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)
                                }
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 8).fill(surfaceTint.opacity(active ? 0.65 : 0.35)))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(active ? gold.opacity(0.75) : cardBorder, lineWidth: active ? 1.2 : 0.8)
                            )
                        }
                    }
                }
            }

            atelierCard(highlighted: vm.activeEngine == .appleSpeech) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(t("apple_title"))
                                .font(.system(size: 15, weight: .semibold, design: .serif))
                            tagPill(t("apple_tag"))
                        }
                        Text(t("apple_sub"))
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if vm.activeEngine == .appleSpeech {
                        activeBadge
                    } else {
                        Button(t("btn_activate")) { vm.switchToAppleSpeech() }
                            .controlSize(.small)
                    }
                }
            }
        }
    }

    private func localizedLangLabel(_ lang: RecognitionLanguage) -> String {
        switch lang {
        case .auto: return t("lang_auto")
        case .chinese: return t("rec_lang_zh")
        case .chineseTraditional: return t("rec_lang_zh_tw")
        case .english: return t("rec_lang_en")
        case .japanese: return t("rec_lang_ja")
        case .korean: return t("rec_lang_ko")
        case .french: return t("rec_lang_fr")
        }
    }

    private func localizedModelDesc(_ model: LocalWhisperModel) -> String {
        switch model.id {
        case "large-v3-turbo-q5_0": return t("model_desc_turbo")
        case "small-q5_1": return t("model_desc_small")
        case "large-v3-q5_0": return t("model_desc_large")
        default: return model.detailDescription
        }
    }

    private var cloudAPIEngineView: some View {
        atelierCard(highlighted: vm.isCloudAPIActive) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t("cloud_title"))
                            .font(.system(size: 15, weight: .semibold, design: .serif))
                        Text(t("cloud_sub"))
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if vm.isCloudAPIActive { activeBadge }
                }

                Divider()

                HStack(spacing: 6) {
                    Text(t("lbl_provider"))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .frame(width: 64, alignment: .leading)
                    ForEach([ASRProviderPreset.dashScope, .siliconFlow, .groq, .openAI, .custom], id: \.rawValue) { preset in
                        let label: String = {
                            switch preset {
                            case .dashScope: return "Qwen3-ASR"
                            case .siliconFlow: return "SenseVoice"
                            case .groq: return "Groq"
                            case .openAI: return "OpenAI"
                            default: return t("lbl_custom")
                            }
                        }()
                        chipButton(title: label, selected: vm.cloudPreset == preset) {
                            vm.selectCloudPreset(preset)
                        }
                    }
                }

                if vm.cloudPreset == .custom {
                    HStack(spacing: 8) {
                        Text(t("lbl_base_url"))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .frame(width: 64, alignment: .leading)
                        TextField("https://api.example.com/v1", text: $vm.cloudBaseURL)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel(t("lbl_base_url"))
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(t("lbl_model"))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .frame(width: 64, alignment: .leading)
                        TextField("qwen3-asr-flash", text: $vm.cloudModel)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel(t("lbl_model"))
                    }
                    HStack(spacing: 6) {
                        Spacer().frame(width: 64)
                        ForEach(vm.cloudPreset.suggestedModels, id: \.self) { m in
                            chipButton(title: m, selected: vm.cloudModel == m) {
                                vm.cloudModel = m
                            }
                        }
                    }
                }

                secretKeyRow(
                    label: t("lbl_api_key"),
                    placeholder: "sk-…",
                    text: $vm.cloudAPIKey,
                    revealed: $vm.showCloudKey,
                    labelWidth: 64
                )

                HStack {
                    Spacer()
                    Button(t("btn_test")) { vm.testCloudASR() }
                        .disabled(vm.isTestingASR)
                    primaryButton(vm.isCloudAPIActive ? t("btn_save") : t("btn_save_activate")) {
                        vm.saveAndActivateCloudASR()
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private var lanNodeEngineView: some View {
        atelierCard(highlighted: vm.isLANNodeActive) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(t("lan_title"))
                                .font(.system(size: 15, weight: .semibold, design: .serif))
                            tagPill("LAN · Bonjour")
                        }
                        Text(t("lan_sub"))
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if vm.isLANNodeActive { activeBadge }
                }

                Divider()

                HStack(spacing: 8) {
                    Text(t("lbl_base_url"))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .frame(width: 64, alignment: .leading)
                    TextField("http://192.168.1.50:8080/v1", text: $vm.lanBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel(t("lbl_base_url"))
                    Button(vm.isScanningLAN ? t("scanning_lan") : t("scan_lan")) {
                        vm.scanLANNodes()
                    }
                    .controlSize(.small)
                    .disabled(vm.isScanningLAN)
                }

                if !vm.discoveredLANNodes.isEmpty {
                    HStack(spacing: 6) {
                        Spacer().frame(width: 64)
                        ForEach(vm.discoveredLANNodes) { node in
                            chipButton(title: "\(node.name) (\(node.host))", selected: vm.lanBaseURL == node.baseURL) {
                                vm.selectLANNode(node)
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    Text(t("lbl_model"))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .frame(width: 64, alignment: .leading)
                    TextField("whisper-1", text: $vm.lanModel)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel(t("lbl_model"))
                }

                secretKeyRow(
                    label: t("lbl_token"),
                    placeholder: "lan",
                    text: $vm.lanAPIKey,
                    revealed: $vm.showLANKey,
                    labelWidth: 64
                )

                HStack {
                    Spacer()
                    Button(t("btn_test")) { vm.testLANASR() }
                        .disabled(vm.isTestingASR)
                    primaryButton(vm.isLANNodeActive ? t("btn_save") : t("btn_save_activate")) {
                        vm.saveAndActivateLANASR()
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    // MARK: - Tab 2: AI & Commands

    private var aiAndCommandsView: some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionHeader(
                eyebrow: t("ai_eyebrow"),
                title: t("ai_title"),
                subtitle: t("ai_sub")
            )

            atelierCard(highlighted: vm.llmEnabled) {
                VStack(alignment: .leading, spacing: 12) {
                    prefToggle(
                        title: t("ai_toggle_title"),
                        subtitle: t("ai_toggle_sub"),
                        isOn: Binding(get: { vm.llmEnabled }, set: { vm.toggleLLMEnabled($0) })
                    )

                    Divider()

                    HStack(spacing: 6) {
                        Text(t("lbl_provider"))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .frame(width: 68, alignment: .leading)
                        ForEach(LLMProviderPreset.allCases, id: \.rawValue) { preset in
                            let label = (preset == .custom)
                                ? t("lbl_custom")
                                : (preset.title.components(separatedBy: " ").first ?? preset.title)
                            chipButton(title: label, selected: vm.llmPreset == preset) {
                                vm.selectLLMPreset(preset)
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        Text(t("lbl_base_url"))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .frame(width: 68, alignment: .leading)
                        TextField(AppSettings.defaultBaseURL, text: $vm.llmBaseURL)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel(t("lbl_base_url"))
                    }

                    secretKeyRow(
                        label: t("lbl_api_key"),
                        placeholder: "sk-…",
                        text: $vm.llmAPIKey,
                        revealed: $vm.showLLMKey,
                        labelWidth: 68
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(t("lbl_model"))
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .frame(width: 68, alignment: .leading)
                            TextField(AppSettings.defaultModel, text: $vm.llmModel)
                                .textFieldStyle(.roundedBorder)
                                .accessibilityLabel(t("lbl_model"))
                        }
                        HStack(spacing: 6) {
                            Spacer().frame(width: 68)
                            ForEach(vm.llmPreset.suggestedModels, id: \.self) { suggested in
                                chipButton(title: suggested, selected: vm.llmModel == suggested) {
                                    vm.llmModel = suggested
                                }
                            }
                        }
                    }

                    HStack {
                        if vm.llmPromptTokensTotal > 0 || vm.llmCompletionTokensTotal > 0 {
                            Text(String(format: t("ai_usage_fmt"), vm.llmPromptTokensTotal, vm.llmCompletionTokensTotal))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button(t("btn_test")) { vm.testLLMConnection() }
                            .disabled(vm.isTestingLLM)
                        primaryButton(t("btn_save")) { vm.saveLLMSettings() }
                    }
                    .padding(.top, 2)

                    if !vm.llmStatusMessage.isEmpty {
                        statusBanner(
                            text: vm.llmStatusMessage,
                            isLoading: vm.isTestingLLM,
                            isSuccess: vm.llmStatusIsSuccess,
                            isError: vm.llmStatusIsError
                        )
                    }

                    Divider()

                    HStack(spacing: 8) {
                        Text(t("menu_target_lang"))
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Picker(t("menu_target_lang"), selection: Binding(
                            get: { vm.targetOutputLanguage },
                            set: { vm.selectTargetOutputLanguage($0) }
                        )) {
                            ForEach(TargetOutputLanguage.allCases, id: \.rawValue) { target in
                                Text(target.localizedLabel).tag(target)
                            }
                        }
                        .labelsHidden()
                        .accessibilityLabel(t("menu_target_lang"))
                        .frame(width: 140)
                        .controlSize(.small)
                    }

                    Divider()

                    prefToggle(
                        title: t("ai_privacy_title"),
                        subtitle: t("ai_privacy_sub"),
                        isOn: Binding(get: { vm.sendVoiceProfileToLLM }, set: { vm.setSendVoiceProfileToLLM($0) })
                    )
                }
            }

            atelierCard(highlighted: false) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 18))
                        .foregroundColor(goldAccent)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(t("cmd_title"))
                                .font(.system(size: 13.5, weight: .semibold))
                            tagPill(t("cmd_tag"))
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(t("cmd_step1"))
                            Text(t("cmd_step2"))
                            Text(t("cmd_step3"))
                        }
                        .font(.system(size: 11.5))
                        .foregroundColor(.primary.opacity(0.85))
                        Text(t("cmd_prereq"))
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                            .padding(.top, 2)
                    }
                }
            }
        }
    }

    // MARK: - Tab 3: Inbox & Clipboard

    private var inboxView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom) {
                sectionHeader(
                    eyebrow: t("inbox_eyebrow"),
                    title: t("inbox_title"),
                    subtitle: t("inbox_sub")
                )
                Spacer()
                if vm.inboxSegment == .transcripts {
                    HStack(spacing: 8) {
                        // Custom editable history limit control (20..1000) styled in Atelier theme
                        HStack(spacing: 5) {
                            Text(t("inbox_limit_label"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.secondary)
                            Button { vm.setHistoryLimit(vm.historyLimit - 20) } label: {
                                Image(systemName: "minus")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .frame(width: 20, height: 20)
                            }
                            .buttonStyle(.plain)
                            .foregroundColor(goldBright)
                            TextField("100", text: $vm.historyLimitText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .multilineTextAlignment(.center)
                                .frame(width: 42)
                                .onSubmit { vm.commitHistoryLimitText() }
                                .accessibilityLabel(t("inbox_limit_label"))
                            Button { vm.setHistoryLimit(vm.historyLimit + 20) } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .frame(width: 20, height: 20)
                            }
                            .buttonStyle(.plain)
                            .foregroundColor(goldBright)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(cardSurface))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(cardBorder, lineWidth: 1))

                        if !vm.historyRecords.isEmpty {
                            Button(t("btn_export")) { vm.exportDictationHistory() }
                                .controlSize(.small)
                            Button(t("btn_clear"), role: .destructive) { confirmClearHistory = true }
                                .controlSize(.small)
                        }
                    }
                } else if vm.inboxSegment == .clipboard && !vm.clipboardRecords.isEmpty {
                    Button(t("btn_clear"), role: .destructive) { confirmClearClipboard = true }
                        .controlSize(.small)
                }
            }

            atelierSegmentedBar(
                items: [
                    (SettingsViewModel.InboxSegment.transcripts, "\(t("inbox_seg_tx")) (\(vm.historyRecords.count))"),
                    (SettingsViewModel.InboxSegment.clipboard, "\(t("inbox_seg_clip")) (\(vm.clipboardRecords.count))")
                ],
                selection: $vm.inboxSegment
            )

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField(vm.inboxSegment == .transcripts ? t("inbox_search_tx") : t("inbox_search_clip"), text: $vm.historySearch)
                    .textFieldStyle(.plain)
                    .accessibilityLabel(vm.inboxSegment == .transcripts ? t("inbox_search_tx") : t("inbox_search_clip"))
                if !vm.historySearch.isEmpty {
                    Button { vm.historySearch = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t("a11y_clear_field"))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(cardSurface))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(cardBorder, lineWidth: 1))

            if vm.inboxSegment == .transcripts {
                if vm.filteredHistory.isEmpty {
                    emptyStateCard(icon: "waveform.and.mic", title: t("inbox_empty_tx"), subtitle: "")
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(vm.filteredHistory) { record in
                            let isExpanded = expandedHistoryIDs.contains(record.id)
                            atelierCard(highlighted: false) {
                                HStack(alignment: .top, spacing: 10) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(record.text)
                                            .font(.callout)
                                            .lineLimit(isExpanded ? nil : 4)
                                            .textSelection(.enabled)
                                        if record.text.count > 180 {
                                            Button(isExpanded ? t("lbl_less") : t("lbl_more")) {
                                                if isExpanded { expandedHistoryIDs.remove(record.id) }
                                                else { expandedHistoryIDs.insert(record.id) }
                                            }
                                            .buttonStyle(.plain)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundColor(goldAccent)
                                        }
                                        if record.hasDistinctRawText, let raw = record.rawText {
                                            Text("\(t("btn_raw")): \(raw)")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                                .lineLimit(isExpanded ? nil : 2)
                                        }
                                        HStack(spacing: 7) {
                                            Text(record.timestamp.formatted(date: .abbreviated, time: .shortened))
                                            if let app = record.sourceAppName, !app.isEmpty {
                                                Text("•")
                                                Text(app).foregroundColor(.primary.opacity(0.75))
                                            }
                                            Text("•")
                                            Text(record.engineLabel)
                                            Text("•")
                                            Text("\(record.latencyMs) ms").foregroundColor(goldAccent)
                                        }
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    HStack(spacing: 4) {
                                        if record.hasDistinctRawText {
                                            Button(t("btn_raw")) { vm.copyRawHistoryRecord(record) }
                                                .controlSize(.small)
                                        }
                                        Button { vm.copyHistoryRecord(record) } label: {
                                            Image(systemName: vm.copiedRecordID == record.id ? "checkmark" : "doc.on.doc")
                                                .foregroundColor(vm.copiedRecordID == record.id ? statusGreenText : .primary)
                                        }
                                        .controlSize(.small)
                                        .accessibilityLabel(t("a11y_copy_item"))
                                        Button { vm.deleteHistoryRecord(record.id) } label: {
                                            Image(systemName: "trash")
                                        }
                                        .controlSize(.small)
                                        .accessibilityLabel(t("a11y_delete_item"))
                                    }
                                }
                            }
                        }
                    }
                }
            } else {
                if vm.filteredClipboardHistory.isEmpty {
                    emptyStateCard(icon: "doc.on.clipboard", title: t("inbox_empty_clip"), subtitle: "")
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(vm.filteredClipboardHistory) { item in
                            atelierCard(highlighted: false) {
                                HStack(alignment: .top, spacing: 10) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(item.text)
                                            .font(.callout)
                                            .lineLimit(3)
                                            .textSelection(.enabled)
                                        HStack(spacing: 7) {
                                            Text(item.timestamp.formatted(date: .abbreviated, time: .shortened))
                                            Text("•")
                                            Text(item.sourceLabel).foregroundColor(goldAccent)
                                        }
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    HStack(spacing: 4) {
                                        Button { vm.copyClipboardRecord(item) } label: {
                                            Image(systemName: vm.copiedClipboardID == item.id ? "checkmark" : "arrow.uturn.left.circle")
                                                .foregroundColor(vm.copiedClipboardID == item.id ? statusGreenText : .primary)
                                        }
                                        .controlSize(.small)
                                        .accessibilityLabel(t("a11y_restore_clip"))
                                        Button { vm.deleteClipboardRecord(item.id) } label: {
                                            Image(systemName: "trash")
                                        }
                                        .controlSize(.small)
                                        .accessibilityLabel(t("a11y_delete_item"))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 4: Preferences

    private var preferencesView: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                sectionHeader(
                    eyebrow: t("prefs_eyebrow"),
                    title: t("prefs_title"),
                    subtitle: t("prefs_sub")
                )
                Spacer()
                HStack(spacing: 6) {
                    Text(t("ui_lang_label"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.secondary)
                    Picker(t("ui_lang_label"), selection: Binding(
                        get: { vm.uiLanguage },
                        set: { vm.selectUILanguage($0) }
                    )) {
                        ForEach(AppUILanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(t("ui_lang_label"))
                    .frame(width: 124)
                }
                .padding(.top, 14)
            }

            atelierSegmentedBar(
                items: [
                    (SettingsViewModel.PreferencesSegment.trigger, t("seg_trigger")),
                    (SettingsViewModel.PreferencesSegment.profile, t("seg_profile")),
                    (SettingsViewModel.PreferencesSegment.permissions, t("seg_perms"))
                ],
                selection: $vm.preferencesSegment
            )

            switch vm.preferencesSegment {
            case .trigger:
                triggerAndAudioPrefsView
            case .profile:
                voiceProfilePrefsView
            case .permissions:
                permissionsPrefsView
            }
        }
    }

    private var triggerAndAudioPrefsView: some View {
        VStack(spacing: 14) {
            atelierCard(highlighted: false) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        eyebrowLabel(t("hotkey_eyebrow"))
                        Spacer()
                        Button {
                            vm.toggleRecordCustomHotkey()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: vm.isRecordingCustomKey ? "dot.radiowaves.left.and.right" : "keyboard.badge.eye")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(vm.isRecordingCustomKey ? t("btn_detecting_key") : t("btn_auto_detect_key"))
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(vm.isRecordingCustomKey ? Color.orange.opacity(0.18) : emerald)
                            )
                            .foregroundColor(vm.isRecordingCustomKey ? Color.orange : goldBright)
                            .overlay(
                                Capsule().stroke(vm.isRecordingCustomKey ? Color.orange : gold.opacity(0.65), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    HStack(spacing: 8) {
                        ForEach(PushToTalkKey.presets, id: \.rawValue) { key in
                            let selected = (vm.hotkey == key && !vm.isRecordingCustomKey)
                            Button { vm.selectHotkey(key) } label: {
                                VStack(spacing: 4) {
                                    Text(key.shortLabel).font(.system(size: 13.5, weight: .bold))
                                    Text(key == .fn ? t("hotkey_globe") : t("menu_hold")).font(.system(size: 10)).opacity(0.75)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 10).fill(selected ? emerald : surfaceTint.opacity(0.55)))
                                .foregroundColor(selected ? goldBright : .primary)
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? goldBright : cardBorder, lineWidth: selected ? 1.5 : 1))
                            }
                            .buttonStyle(.plain)
                        }

                        // Interactive Custom Keycap Recorder
                        let customSelected = (vm.hotkey == .custom)
                        Button { vm.toggleRecordCustomHotkey() } label: {
                            VStack(spacing: 4) {
                                Text(vm.isRecordingCustomKey
                                     ? t("hotkey_recording")
                                     : (vm.customHotkey?.label ?? t("hotkey_custom")))
                                    .font(.system(size: vm.isRecordingCustomKey ? 11.5 : 13.5, weight: .bold))
                                    .lineLimit(1)
                                Text(t("hotkey_custom")).font(.system(size: 10)).opacity(0.75)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 10).fill((customSelected || vm.isRecordingCustomKey) ? emerald : surfaceTint.opacity(0.55)))
                            .foregroundColor((customSelected || vm.isRecordingCustomKey) ? goldBright : .primary)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(vm.isRecordingCustomKey ? Color.orange : (customSelected ? goldBright : cardBorder), lineWidth: (customSelected || vm.isRecordingCustomKey) ? 1.5 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                    Text(t("hotkey_tip"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    if !vm.hotkeyDetectedMessage.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill").foregroundColor(statusGreenText)
                            Text(vm.hotkeyDetectedMessage)
                                .font(.caption)
                                .foregroundColor(statusGreenText)
                        }
                    }
                    if !vm.hotkeyRejectionMessage.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.red)
                            Text(vm.hotkeyRejectionMessage)
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                }
            }

            atelierCard(highlighted: false) {
                VStack(alignment: .leading, spacing: 12) {
                    eyebrowLabel(t("delivery_eyebrow"))
                    prefToggle(
                        title: t("pref_launch_login_t"),
                        subtitle: t("pref_launch_login_s"),
                        isOn: Binding(get: { vm.launchAtLogin }, set: { vm.setLaunchAtLogin($0) })
                    )
                    Divider()
                    prefToggle(
                        title: t("pref_auto_enter_t"),
                        subtitle: t("pref_auto_enter_s"),
                        isOn: Binding(get: { vm.autoPressEnter }, set: { vm.setAutoPressEnter($0) })
                    )
                    Divider()
                    prefToggle(
                        title: t("pref_smart_app_t"),
                        subtitle: t("pref_smart_app_s"),
                        isOn: Binding(get: { vm.smartAppProfilesEnabled }, set: { vm.setSmartAppProfiles($0) })
                    )
                    Divider()
                    prefToggle(
                        title: t("pref_punct_t"),
                        subtitle: t("pref_punct_s"),
                        isOn: Binding(get: { vm.smartPunctuationEnabled }, set: { vm.setSmartPunctuation($0) })
                    )
                    Divider()
                    prefToggle(
                        title: t("pref_save_history_t"),
                        subtitle: t("pref_save_history_s"),
                        isOn: Binding(get: { vm.saveDictationHistory }, set: { vm.setSaveDictationHistory($0) })
                    )
                    Divider()
                    prefToggle(
                        title: t("pref_clip_t"),
                        subtitle: t("pref_clip_s"),
                        isOn: Binding(get: { vm.captureSystemClipboardHistory }, set: { vm.setCaptureSystemClipboardHistory($0) })
                    )
                    Divider()
                    prefToggle(
                        title: t("pref_draft_pad_t"),
                        subtitle: t("pref_draft_pad_s"),
                        isOn: Binding(get: { vm.showDraftPadOnSuccess }, set: { vm.setShowDraftPadOnSuccess($0) })
                    )
                    Divider()
                    prefToggle(
                        title: t("pref_sound_t"),
                        subtitle: t("pref_sound_s"),
                        isOn: Binding(get: { vm.soundFeedbackEnabled }, set: { vm.setSoundFeedback($0) })
                    )
                }
            }
        }
    }

    private var voiceProfilePrefsView: some View {
        atelierCard(highlighted: false) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    eyebrowLabel(t("profile_eyebrow"))
                    Spacer()
                    if vm.learnedDictationCount > 0 || vm.voiceprintSamplesCount > 0 || vm.accentProfile != .standard {
                        Button(t("btn_reset")) { confirmResetProfile = true }
                            .controlSize(.small)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(t("vocab_label"))
                        .font(.system(size: 12, weight: .medium))
                    TextField("Voice, Cloudflare, Qwen3-ASR, DeepSeek", text: Binding(
                        get: { vm.customVocabulary },
                        set: { vm.saveCustomVocabulary($0) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel(t("vocab_label"))
                }

                if !vm.learnedTerms.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(t("learned_terms_label"))
                            .font(.caption.weight(.medium))
                            .foregroundColor(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 6)], alignment: .leading, spacing: 6) {
                            ForEach(vm.learnedTerms, id: \.self) { term in
                                Button { vm.removeLearnedTerm(term) } label: {
                                    HStack(spacing: 4) {
                                        Text(term).lineLimit(1)
                                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                    }
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3.5)
                                    .background(Capsule().fill(surfaceTint))
                                    .foregroundColor(.primary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(t("btn_delete")) \(term)")
                            }
                        }
                    }
                }

                HStack(spacing: 8) {
                    Text(t("accent_label"))
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 96, alignment: .leading)
                    Picker(t("accent_label"), selection: Binding(
                        get: { vm.accentProfile },
                        set: { vm.selectAccentProfile($0) }
                    )) {
                        ForEach(AccentProfile.allCases, id: \.rawValue) { profile in
                            Text(profile.displayName).tag(profile)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(t("accent_label"))
                }

                Divider()

                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(t("vp_title")).font(.system(size: 12.5, weight: .medium))
                            Text(vm.voiceprintSamplesCount >= 3
                                 ? "\(t("btn_active")) (\(vm.voiceprintSamplesCount))"
                                 : "\(vm.voiceprintSamplesCount)/3")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(vm.voiceprintSamplesCount >= 3 ? statusGreenText : goldAccent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill((vm.voiceprintSamplesCount >= 3 ? statusGreen : goldAccent).opacity(0.14)))
                        }
                        Text(t("vp_sub"))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 12)
                    atelierSwitch(
                        label: t("vp_title"),
                        isOn: Binding(
                            get: { vm.voiceprintFilterEnabled },
                            set: { vm.setVoiceprintFilterEnabled($0) }
                        )
                    )
                }
            }
        }
    }

    private var permissionsPrefsView: some View {
        VStack(spacing: 14) {
            atelierCard(highlighted: false) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        eyebrowLabel(t("perms_eyebrow"))
                        Spacer()
                        Button(t("btn_refresh")) { vm.refreshPermissions() }.controlSize(.small)
                    }
                    permissionRow(
                        title: t("perm_ax_t"),
                        subtitle: t("perm_ax_s"),
                        granted: vm.axGranted,
                        anchor: "Privacy_Accessibility",
                        promptAX: true
                    )
                    Divider()
                    permissionRow(
                        title: t("perm_mic_t"),
                        subtitle: t("perm_mic_s"),
                        granted: vm.micGranted,
                        anchor: "Privacy_Microphone",
                        promptAX: false
                    )
                    Divider()
                    permissionRow(
                        title: t("perm_sr_t"),
                        subtitle: t("perm_sr_s"),
                        granted: vm.speechGranted,
                        anchor: "Privacy_SpeechRecognition",
                        promptAX: false
                    )
                }
            }

            atelierCard(highlighted: false) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text("\(t("brand_name")) \(UpdateChecker.versionWithCommit)")
                                .font(.system(size: 13.5, weight: .semibold))
                            tagPill("GitHub")
                        }
                        switch vm.updateStatus {
                        case .idle:
                            Text(t("update_sub")).font(.system(size: 11)).foregroundColor(.secondary)
                        case .checking:
                            Text(t("checking_updates")).font(.system(size: 11)).foregroundColor(.secondary)
                        case .upToDate(let v, let commit):
                            Text("\(t("up_to_date")) (v\(v) · \(commit))").font(.system(size: 11)).foregroundColor(statusGreenText)
                        case .updateAvailable(let latest, let commit, _, _):
                            Text("v\(latest)\(commit.map { " (\($0))" } ?? "")").font(.system(size: 11, weight: .semibold)).foregroundColor(goldAccent)
                        case .failed(let msg):
                            Text(msg).font(.system(size: 11)).foregroundColor(.red)
                        }
                    }
                    Spacer()
                    if case .updateAvailable(_, _, let url, _) = vm.updateStatus {
                        primaryButton(t("open_release")) { vm.openUpdateRelease(url) }
                    } else {
                        Button(t("check_updates_btn")) { vm.checkForUpdates() }
                            .controlSize(.small)
                            .disabled(vm.updateStatus == .checking)
                    }
                }
            }

            atelierCard(highlighted: false) {
                VStack(alignment: .leading, spacing: 10) {
                    eyebrowLabel(t("diag_eyebrow"))
                    HStack(spacing: 10) {
                        Button(t("btn_copy_diag")) { vm.copyRedactedDiagnostics() }
                            .controlSize(.small)
                        Spacer()
                        Button(t("btn_erase_all"), role: .destructive) { confirmEraseAll = true }
                            .controlSize(.small)
                    }
                    if !vm.diagnosticsStatusMessage.isEmpty {
                        Text(vm.diagnosticsStatusMessage)
                            .font(.caption)
                            .foregroundColor(statusGreenText)
                    }
                }
            }
        }
    }

    // MARK: - Reusable Atelier Components

    private func sectionHeader(eyebrow: String, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            eyebrowLabel(eyebrow)
            Text(title).font(.system(size: 24, weight: .bold, design: .serif))
            Text(subtitle).font(.system(size: 12.5)).foregroundColor(.secondary)
        }
    }

    private func eyebrowLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .tracking(1.4)
            .foregroundColor(goldAccent)
    }

    private func atelierCard<Content: View>(highlighted: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if highlighted {
                Rectangle().fill(gold).frame(height: 2)
            }
            content().padding(16)
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(cardSurface))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(highlighted ? gold.opacity(0.65) : cardBorder, lineWidth: highlighted ? 1.25 : 1)
        )
    }

    private var activeBadge: some View {
        Text(t("btn_active"))
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(statusGreenText)
            .padding(.horizontal, 9)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(statusGreen.opacity(0.14)))
    }

    private func tagPill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(goldAccent)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(gold.opacity(0.14)))
    }

    private func primaryButton(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(disabled ? .secondary : goldBright)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Capsule().fill(disabled ? Color.secondary.opacity(0.15) : emerald))
                .overlay(Capsule().stroke(disabled ? Color.clear : gold.opacity(0.55), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func prefToggle(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .medium))
                Text(subtitle).font(.system(size: 11)).foregroundColor(.secondary)
            }
            Spacer(minLength: 12)
            atelierSwitch(label: title, isOn: isOn)
        }
    }

    /// Custom Atelier toggle switch — immune to macOS inactive-window greying,
    /// with Reduce Motion support and full localized VoiceOver accessibility semantics.
    private func atelierSwitch(label: String, isOn: Binding<Bool>) -> some View {
        Button {
            if reduceMotion {
                isOn.wrappedValue.toggle()
            } else {
                withAnimation(.spring(response: 0.2, dampingFraction: 0.8)) {
                    isOn.wrappedValue.toggle()
                }
            }
        } label: {
            ZStack(alignment: isOn.wrappedValue ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(isOn.wrappedValue ? statusGreen : Color.primary.opacity(0.18))
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(
                                isOn.wrappedValue ? goldBright.opacity(0.55) : cardBorder,
                                lineWidth: 1
                            )
                    )
                    .frame(width: 40, height: 22)

                Circle()
                    .fill(Color.white)
                    .shadow(color: Color.black.opacity(0.25), radius: 1.5, x: 0, y: 1)
                    .frame(width: 18, height: 18)
                    .padding(2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOn.wrappedValue ? t("a11y_on") : t("a11y_off"))
    }

    private func emptyStateCard(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 28))
                .foregroundColor(goldAccent.opacity(0.75))
            Text(title).font(.system(size: 13.5, weight: .medium))
            if !subtitle.isEmpty {
                Text(subtitle).font(.system(size: 11.5)).foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .background(RoundedRectangle(cornerRadius: 12).fill(cardSurface))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardBorder, lineWidth: 1))
    }

    private func secretKeyRow(
        label: String,
        placeholder: String,
        text: Binding<String>,
        revealed: Binding<Bool>,
        labelWidth: CGFloat = 64
    ) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .frame(width: labelWidth, alignment: .leading)

            Group {
                if revealed.wrappedValue {
                    TextField(placeholder, text: text)
                } else {
                    SecureField(placeholder, text: text)
                }
            }
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel(label)

            Button { revealed.wrappedValue.toggle() } label: {
                Image(systemName: revealed.wrappedValue ? "eye.slash" : "eye")
            }
            .controlSize(.small)
            .accessibilityLabel(t("a11y_show_secret"))

            Button { text.wrappedValue = "" } label: {
                Image(systemName: "xmark.circle")
            }
            .controlSize(.small)
            .accessibilityLabel(t("a11y_clear_field"))
        }
    }

    private func atelierSegmentedBar<T: Hashable>(
        items: [(T, String)],
        selection: Binding<T>
    ) -> some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.0) { item in
                let active = (selection.wrappedValue == item.0)
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        selection.wrappedValue = item.0
                    }
                } label: {
                    Text(item.1)
                        .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7.5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(active ? goldBright : Color.clear)
                        )
                        .foregroundColor(active ? emeraldDeep : .primary.opacity(0.78))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3.5)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(cardBorder, lineWidth: 1)
        )
    }

    private func chipButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? emerald : surfaceTint.opacity(0.65))
                )
                .foregroundColor(selected ? goldBright : .primary)
        }
        .buttonStyle(.plain)
    }

    private func permissionRow(
        title: String,
        subtitle: String,
        granted: Bool,
        anchor: String,
        promptAX: Bool
    ) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 15))
                .foregroundColor(granted ? statusGreen : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(subtitle).font(.system(size: 11)).foregroundColor(.secondary)
            }
            Spacer()
            if granted {
                Text(t("lbl_granted")).font(.system(size: 11, weight: .medium)).foregroundColor(statusGreenText)
            } else {
                Button(t("btn_open_settings")) { vm.onOpenPrivacy?(anchor, promptAX) }
                    .controlSize(.small)
            }
        }
    }

    private func statusBanner(text: String, isLoading: Bool, isSuccess: Bool, isError: Bool) -> some View {
        HStack(spacing: 8) {
            if isLoading {
                ProgressView().controlSize(.small)
            } else if isSuccess {
                Image(systemName: "checkmark.circle.fill").foregroundColor(statusGreenText)
            } else if isError {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.red)
            }
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(isError ? .red : (isSuccess ? statusGreenText : .secondary))
                .textSelection(.enabled)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isError ? Color.red.opacity(0.08) : (isSuccess ? statusGreen.opacity(0.10) : cardSurface))
        )
    }
}
