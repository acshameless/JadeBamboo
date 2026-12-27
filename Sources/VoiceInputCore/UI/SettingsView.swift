import AppKit
import SwiftUI

// MARK: - Root SwiftUI Atelier Settings View (Vienna Secession Emerald & Gold · Pure L10n)

public struct AtelierSettingsRootView: View {
    @ObservedObject public var vm: SettingsViewModel
    @Environment(\.colorScheme) private var colorScheme

    public init(vm: SettingsViewModel) {
        self.vm = vm
    }

    private func t(_ key: String) -> String {
        L10n.t(key, lang: vm.uiLanguage)
    }

    // Palette harmonized directly with https://jadebamboo.shameless.top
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

    public var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(gold.opacity(0.45))
                .frame(width: 1)
            detailCanvas
        }
        .frame(width: 820, height: 616)
        .background(canvasBackground)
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
            .padding(.bottom, 26)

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
                        .fill((vm.axGranted && vm.micGranted) ? statusGreen : Color.orange)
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
                } else if tab == .general && (!vm.axGranted || !vm.micGranted) {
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

            VStack(alignment: .leading, spacing: 8) {
                eyebrowLabel(t("rec_lang_eyebrow"))
                HStack(spacing: 6) {
                    ForEach(RecognitionLanguage.allCases, id: \.rawValue) { lang in
                        let selected = (vm.language == lang)
                        Button {
                            vm.selectLanguage(lang)
                        } label: {
                            Text(localizedLangLabel(lang))
                                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(selected ? emerald : cardSurface))
                                .foregroundColor(selected ? goldBright : .primary)
                                .overlay(Capsule().stroke(selected ? gold.opacity(0.75) : cardBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                eyebrowLabel(t("target_lang_eyebrow"))
                HStack(spacing: 6) {
                    ForEach(TargetOutputLanguage.allCases, id: \.rawValue) { target in
                        let selected = (vm.targetOutputLanguage == target)
                        Button {
                            vm.selectTargetOutputLanguage(target)
                        } label: {
                            Text(target.localizedLabel)
                                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(selected ? emerald : cardSurface))
                                .foregroundColor(selected ? goldBright : .primary)
                                .overlay(Capsule().stroke(selected ? gold.opacity(0.75) : cardBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if vm.targetOutputLanguage != .sameAsSpoken && !AppSettings.shared.isLLMConfigured {
                    HStack(spacing: 8) {
                        Text(t("target_lang_need_llm"))
                            .font(.system(size: 11))
                            .foregroundColor(goldAccent)
                        Button(t("target_lang_go_llm")) {
                            vm.selectedTab = .llm
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(goldBright)
                    }
                }
            }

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
                        Picker("", selection: Binding(
                            get: { vm.downloadSource },
                            set: { vm.selectDownloadSource($0) }
                        )) {
                            Text("ModelScope").tag(ModelDownloadSource.modelScope)
                            Text("HF-Mirror").tag(ModelDownloadSource.hfMirror)
                            Text("Hugging Face").tag(ModelDownloadSource.huggingFace)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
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
                                        Button(role: .destructive) { vm.deleteLocalModel(model) } label: {
                                            Image(systemName: "trash")
                                        }
                                        .controlSize(.small)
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
        case .english: return t("rec_lang_en")
        case .japanese: return t("rec_lang_ja")
        case .korean: return t("rec_lang_ko")
        case .french: return t("rec_lang_fr")
        }
    }

    private func localizedModelDesc(_ model: LocalWhisperModel) -> String {
        guard vm.uiLanguage == .zhHans else { return model.detailDescription }
        switch model.id {
        case "large-v3-turbo-q5_0": return "推荐 · 速度与精准兼得（中/英/日/韩/法）"
        case "small-q5_1": return "轻巧极速 · 内存占用低，老机型流畅"
        case "large-v3-q5_0": return "最高精度 · 重口音与复杂术语表现最佳"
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
                            default: return vm.uiLanguage == .zhHans ? "自定义" : "Custom"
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
                prefToggle(
                    title: t("ai_toggle_title"),
                    subtitle: t("ai_toggle_sub"),
                    isOn: Binding(get: { vm.llmEnabled }, set: { vm.toggleLLMEnabled($0) })
                )
            }

            atelierCard(highlighted: false) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        Text(t("lbl_provider"))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .frame(width: 68, alignment: .leading)
                        ForEach(LLMProviderPreset.allCases, id: \.rawValue) { preset in
                            let label = (preset == .custom && vm.uiLanguage == .zhHans)
                                ? "自定义"
                                : (preset.title.components(separatedBy: " ").first ?? preset.title)
                            chipButton(title: label, selected: vm.llmPreset == preset) {
                                vm.selectLLMPreset(preset)
                            }
                        }
                    }

                    Divider()

                    HStack(spacing: 8) {
                        Text(t("lbl_base_url"))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .frame(width: 68, alignment: .leading)
                        TextField(AppSettings.defaultBaseURL, text: $vm.llmBaseURL)
                            .textFieldStyle(.roundedBorder)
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
                        Spacer()
                        Button(t("btn_test")) { vm.testLLMConnection() }
                            .disabled(vm.isTestingLLM)
                        primaryButton(t("btn_save")) { vm.saveLLMSettings() }
                    }
                    .padding(.top, 2)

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

            if !vm.llmStatusMessage.isEmpty {
                statusBanner(
                    text: vm.llmStatusMessage,
                    isLoading: vm.isTestingLLM,
                    isSuccess: vm.llmStatusIsSuccess,
                    isError: vm.llmStatusIsError
                )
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
                if vm.inboxSegment == 0 {
                    HStack(spacing: 8) {
                        Picker("", selection: Binding(
                            get: { vm.historyLimit },
                            set: { vm.setHistoryLimit($0) }
                        )) {
                            Text("50").tag(50)
                            Text("100").tag(100)
                            Text("200").tag(200)
                            Text("500").tag(500)
                        }
                        .labelsHidden()
                        .frame(width: 72)
                        .controlSize(.small)

                        if !vm.historyRecords.isEmpty {
                            Button(t("btn_clear"), role: .destructive) { vm.clearHistory() }
                                .controlSize(.small)
                        }
                    }
                } else if vm.inboxSegment == 1 && !vm.clipboardRecords.isEmpty {
                    Button(t("btn_clear"), role: .destructive) { vm.clearClipboardHistory() }
                        .controlSize(.small)
                }
            }

            Picker("", selection: $vm.inboxSegment) {
                Text("\(t("inbox_seg_tx")) (\(vm.historyRecords.count))").tag(0)
                Text("\(t("inbox_seg_clip")) (\(vm.clipboardRecords.count))").tag(1)
            }
            .pickerStyle(.segmented)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                TextField(vm.inboxSegment == 0 ? t("inbox_search_tx") : t("inbox_search_clip"), text: $vm.historySearch)
                    .textFieldStyle(.plain)
                if !vm.historySearch.isEmpty {
                    Button { vm.historySearch = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).fill(cardSurface))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(cardBorder, lineWidth: 1))

            if vm.inboxSegment == 0 {
                if vm.filteredHistory.isEmpty {
                    emptyStateCard(icon: "waveform.and.mic", title: t("inbox_empty_tx"), subtitle: t("hotkey_tip"))
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(vm.filteredHistory) { record in
                            atelierCard(highlighted: false) {
                                HStack(alignment: .top, spacing: 10) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(record.text)
                                            .font(.system(size: 13))
                                            .textSelection(.enabled)
                                        if record.hasDistinctRawText, let raw = record.rawText {
                                            Text("\(t("btn_raw")): \(raw)")
                                                .font(.system(size: 11))
                                                .foregroundColor(.secondary)
                                                .lineLimit(2)
                                        }
                                        HStack(spacing: 7) {
                                            Text(record.timestamp, style: .time)
                                            if let app = record.sourceAppName, !app.isEmpty {
                                                Text("•")
                                                Text(app).foregroundColor(.primary.opacity(0.75))
                                            }
                                            Text("•")
                                            Text(record.engineLabel)
                                            Text("•")
                                            Text("\(record.latencyMs) ms").foregroundColor(goldAccent)
                                        }
                                        .font(.system(size: 10.5))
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
                                                .foregroundColor(vm.copiedRecordID == record.id ? statusGreen : .primary)
                                        }
                                        .controlSize(.small)
                                        Button { vm.deleteHistoryRecord(record.id) } label: {
                                            Image(systemName: "trash")
                                        }
                                        .controlSize(.small)
                                    }
                                }
                            }
                        }
                    }
                }
            } else {
                if vm.filteredClipboardHistory.isEmpty {
                    emptyStateCard(icon: "doc.on.clipboard", title: t("inbox_empty_clip"), subtitle: t("inbox_sub"))
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(vm.filteredClipboardHistory) { item in
                            atelierCard(highlighted: false) {
                                HStack(alignment: .top, spacing: 10) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(item.text)
                                            .font(.system(size: 12.5))
                                            .lineLimit(3)
                                            .textSelection(.enabled)
                                        HStack(spacing: 7) {
                                            Text(item.timestamp, style: .time)
                                            Text("•")
                                            Text(item.sourceLabel).foregroundColor(goldAccent)
                                        }
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    HStack(spacing: 4) {
                                        Button { vm.copyClipboardRecord(item) } label: {
                                            Image(systemName: vm.copiedClipboardID == item.id ? "checkmark" : "arrow.uturn.left.circle")
                                                .foregroundColor(vm.copiedClipboardID == item.id ? statusGreen : .primary)
                                        }
                                        .controlSize(.small)
                                        Button { vm.deleteClipboardRecord(item.id) } label: {
                                            Image(systemName: "trash")
                                        }
                                        .controlSize(.small)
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
                    Picker("", selection: Binding(
                        get: { vm.uiLanguage },
                        set: { vm.selectUILanguage($0) }
                    )) {
                        ForEach(AppUILanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 124)
                }
                .padding(.top, 14)
            }

            Picker("", selection: $vm.preferencesSegment) {
                Text(t("seg_trigger")).tag(0)
                Text(t("seg_profile")).tag(1)
                Text(t("seg_perms")).tag(2)
            }
            .pickerStyle(.segmented)

            switch vm.preferencesSegment {
            case 0:
                triggerAndAudioPrefsView
            case 1:
                voiceProfilePrefsView
            default:
                permissionsPrefsView
            }
        }
    }

    private var triggerAndAudioPrefsView: some View {
        VStack(spacing: 14) {
            atelierCard(highlighted: false) {
                VStack(alignment: .leading, spacing: 10) {
                    eyebrowLabel(t("hotkey_eyebrow"))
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
                }
            }

            atelierCard(highlighted: false) {
                VStack(alignment: .leading, spacing: 12) {
                    eyebrowLabel(t("delivery_eyebrow"))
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
                        title: t("pref_clip_t"),
                        subtitle: t("pref_clip_s"),
                        isOn: Binding(get: { vm.captureSystemClipboardHistory }, set: { vm.setCaptureSystemClipboardHistory($0) })
                    )
                    Divider()
                    prefToggle(
                        title: t("pref_preview_t"),
                        subtitle: t("pref_preview_s"),
                        isOn: Binding(get: { vm.provisionalPreviewEnabled }, set: { vm.setProvisionalPreview($0) })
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
                        Button(t("btn_reset")) { vm.resetLocalVoiceProfile() }
                            .controlSize(.small)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(t("vocab_label"))
                        .font(.system(size: 12, weight: .medium))
                    TextField("VoiceInput, Cloudflare, Qwen3-ASR, DeepSeek", text: Binding(
                        get: { vm.customVocabulary },
                        set: { vm.saveCustomVocabulary($0) }
                    ))
                    .textFieldStyle(.roundedBorder)
                }

                HStack(spacing: 8) {
                    Text(t("accent_label"))
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 96, alignment: .leading)
                    Picker("", selection: Binding(
                        get: { vm.accentProfile },
                        set: { vm.selectAccentProfile($0) }
                    )) {
                        ForEach(AccentProfile.allCases, id: \.rawValue) { profile in
                            Text(profile.displayName).tag(profile)
                        }
                    }
                    .labelsHidden()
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
                                .foregroundColor(vm.voiceprintSamplesCount >= 3 ? statusGreen : goldAccent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill((vm.voiceprintSamplesCount >= 3 ? statusGreen : goldAccent).opacity(0.14)))
                        }
                        Text(t("vp_sub"))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 12)
                    atelierSwitch(isOn: Binding(
                        get: { vm.voiceprintFilterEnabled },
                        set: { vm.setVoiceprintFilterEnabled($0) }
                    ))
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
                            Text("\(t("up_to_date")) (v\(v) · \(commit))").font(.system(size: 11)).foregroundColor(statusGreen)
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
            .foregroundColor(statusGreen)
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
            atelierSwitch(isOn: isOn)
        }
    }

    /// Custom Atelier toggle switch — immune to macOS inactive-window greying,
    /// with unmistakable jade-green ON track, dark translucent OFF track, and crisp alignment.
    private func atelierSwitch(isOn: Binding<Bool>) -> some View {
        Button {
            withAnimation(.spring(response: 0.2, dampingFraction: 0.8)) {
                isOn.wrappedValue.toggle()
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
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOn.wrappedValue ? "On" : "Off")
    }

    private func emptyStateCard(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 28))
                .foregroundColor(goldAccent.opacity(0.75))
            Text(title).font(.system(size: 13.5, weight: .medium))
            Text(subtitle).font(.system(size: 11.5)).foregroundColor(.secondary)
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

            Button { revealed.wrappedValue.toggle() } label: {
                Image(systemName: revealed.wrappedValue ? "eye.slash" : "eye")
            }
            .controlSize(.small)

            Button { text.wrappedValue = "" } label: {
                Image(systemName: "xmark.circle")
            }
            .controlSize(.small)
        }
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
                Text(t("lbl_granted")).font(.system(size: 11, weight: .medium)).foregroundColor(statusGreen)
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
                Image(systemName: "checkmark.circle.fill").foregroundColor(statusGreen)
            } else if isError {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.red)
            }
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(isError ? .red : (isSuccess ? statusGreen : .secondary))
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
