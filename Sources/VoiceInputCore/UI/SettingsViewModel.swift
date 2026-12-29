import AppKit
import Carbon
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// Observable state bridge backing the native SwiftUI Atelier Settings window.
/// Syncs bidirectionally with `AppSettings`, `LocalASRModelManager`, and macOS permission states.
@MainActor
public final class SettingsViewModel: ObservableObject {
    public enum SidebarTab: String, CaseIterable, Identifiable {
        case speech = "Voice Engine"
        case llm = "AI & Commands"
        case history = "Inbox"
        case general = "Preferences"

        public var id: String { rawValue }
        public var icon: String {
            switch self {
            case .speech: return "waveform.and.mic"
            case .llm: return "sparkles"
            case .history: return "tray.full"
            case .general: return "slider.horizontal.3"
            }
        }
    }

    public enum EngineCategory: Int, CaseIterable, Identifiable {
        case onDevice = 0
        case cloudAPI = 1
        case lanNode = 2

        public var id: Int { rawValue }
    }

    public enum PreferencesSegment: Int, CaseIterable, Identifiable {
        case trigger = 0
        case profile = 1
        case permissions = 2

        public var id: Int { rawValue }
    }

    public enum InboxSegment: Int, CaseIterable, Identifiable {
        case transcripts = 0
        case clipboard = 1

        public var id: Int { rawValue }
    }

    @Published public var selectedTab: SidebarTab = .speech {
        didSet {
            if selectedTab != oldValue {
                stopRecordingCustomKey()
            }
        }
    }
    @Published public var selectedEngineCategory: EngineCategory = .onDevice
    @Published public var preferencesSegment: PreferencesSegment = .trigger {
        didSet {
            if preferencesSegment != oldValue {
                stopRecordingCustomKey()
            }
        }
    }
    @Published public var settingsSearchQuery: String = ""

    // Shared settings state
    @Published public var uiLanguage: AppUILanguage = .defaultLanguage
    @Published public var activeEngine: ASREngine = .appleSpeech
    @Published public var language: RecognitionLanguage = .auto
    @Published public var targetOutputLanguage: TargetOutputLanguage = .sameAsSpoken
    @Published public var hotkey: PushToTalkKey = .fn
    @Published public var customHotkey: CustomHotkeyConfig? = nil
    @Published public var isRecordingCustomKey: Bool = false
    @Published public var hotkeyRejectionMessage: String = ""
    @Published public var hotkeyDetectedMessage: String = ""
    @Published public var historyLimitText: String = "100"
    @Published public var downloadSource: ModelDownloadSource = .defaultSource
    @Published public var updateStatus: UpdateCheckStatus = .idle

    // Local Whisper state (supports all 3 curated on-device models)
    @Published public var selectedLocalModelID: String = AppSettings.defaultLocalWhisperModelID
    @Published public var runtimeAvailable: Bool = LocalASRModelManager.isRuntimeAvailable
    @Published public var isInstallingRuntime: Bool = false
    @Published public var qwen3RuntimeInstalled: Bool = LocalQwen3ASRService.isRuntimeInstalled
    @Published public var isInstallingQwen3: Bool = false
    @Published public var installedLocalModelIDs: Set<String> = []
    @Published public var downloadingLocalModelID: String? = nil
    @Published public var downloadProgress: Double = 0
    @Published public var downloadStatusText: String = ""

    // Unified Cloud API fields (Qwen3-ASR / SiliconFlow / Groq / OpenAI / Custom)
    @Published public var cloudPreset: ASRProviderPreset = .dashScope
    @Published public var cloudBaseURL: String = "https://dashscope.aliyuncs.com/compatible-mode/v1"
    @Published public var cloudAPIKey: String = ""
    @Published public var cloudModel: String = "qwen3-asr-flash"
    @Published public var showCloudKey: Bool = false

    // Dedicated LAN Node fields (blank by default to prevent accidental LAN audio exfiltration, JD4-004)
    @Published public var lanBaseURL: String = ""
    @Published public var lanAPIKey: String = ""
    @Published public var lanModel: String = "whisper-1"
    @Published public var showLANKey: Bool = false

    // Speech status banner
    @Published public var isTestingASR: Bool = false
    @Published public var asrStatusMessage: String = ""
    @Published public var asrStatusIsError: Bool = false
    @Published public var asrStatusIsSuccess: Bool = false

    // LLM Refinement state
    @Published public var llmEnabled: Bool = false
    @Published public var sendVoiceProfileToLLM: Bool = false
    @Published public var llmPreset: LLMProviderPreset = .deepSeek
    @Published public var llmBaseURL: String = ""
    @Published public var llmAPIKey: String = ""
    @Published public var llmModel: String = ""
    @Published public var showLLMKey: Bool = false
    @Published public var isTestingLLM: Bool = false
    @Published public var llmStatusMessage: String = ""
    @Published public var llmStatusIsError: Bool = false
    @Published public var llmStatusIsSuccess: Bool = false
    @Published public var llmPromptTokensTotal: Int = 0
    @Published public var llmCompletionTokensTotal: Int = 0

    // General: Custom vocabulary, Local Voice Profile, Delivery & Privacy
    @Published public var customVocabulary: String = ""
    @Published public var soundFeedbackEnabled: Bool = true
    @Published public var autoPressEnter: Bool = false
    @Published public var smartPunctuationEnabled: Bool = true
    @Published public var saveDictationHistory: Bool = true
    @Published public var showDraftPadOnSuccess: Bool = false
    @Published public var captureSystemClipboardHistory: Bool = false
    @Published public var smartAppProfilesEnabled: Bool = true
    @Published public var launchAtLogin: Bool = false
    @Published public var historyLimit: Int = 100
    @Published public var accentProfile: AccentProfile = .standard
    @Published public var learnedTerms: [String] = []
    @Published public var learnedDictationCount: Int = 0
    @Published public var voiceprintFilterEnabled: Bool = false
    @Published public var voiceprintSamplesCount: Int = 0
    @Published public var diagnosticsStatusMessage: String = ""

    // LAN ASR Discovery
    @Published public var discoveredLANNodes: [DiscoveredLANNode] = []
    @Published public var isScanningLAN: Bool = false

    // Transcript Inbox & Clipboard History
    @Published public var inboxSegment: InboxSegment = .transcripts
    @Published public var historyRecords: [DictationRecord] = []
    @Published public var clipboardRecords: [ClipboardRecord] = []
    @Published public var historySearch: String = ""
    @Published public var copiedRecordID: UUID?
    @Published public var copiedClipboardID: UUID?

    // Permissions health
    @Published public var axGranted: Bool = false
    @Published public var micGranted: Bool = false
    @Published public var speechGranted: Bool = false

    private let settings: AppSettings
    private let refiner: LLMRefining
    private let modelManager: LocalASRModelManager
    private let historyStore: DictationHistoryStore
    private let clipboardStore: ClipboardHistoryStore
    private let whisperTester = WhisperTranscriptionService()
    private var settingsObserver: NSObjectProtocol?
    private var historyObserver: NSObjectProtocol?
    private var clipboardObserver: NSObjectProtocol?
    private var voiceProfileObserver: NSObjectProtocol?
    private var activeAppObserver: NSObjectProtocol?
    private var lanObserverID: UUID?
    private var keyCaptureMonitor: Any?

    // Snapshot of saved form fields for unsaved-edit dirty detection
    private var savedCloudBaseURL = ""
    private var savedCloudAPIKey = ""
    private var savedCloudModel = ""
    private var savedLLMBaseURL = ""
    private var savedLLMAPIKey = ""
    private var savedLLMModel = ""

    public var onSettingsChanged: (() -> Void)?
    public var onSelectHotkey: ((PushToTalkKey) -> Void)?
    public var onOpenPrivacy: ((String, Bool) -> Void)?
    public var onPermissionsRefreshed: (() -> Void)?

    public let localModelCatalog = LocalWhisperModel.catalog

    public var selectedLocalModel: LocalWhisperModel {
        LocalWhisperModel.find(id: selectedLocalModelID)
    }

    public var allRequiredPermissionsGranted: Bool {
        let speechOK = settings.isUsingNonAppleASR || speechGranted
        return axGranted && micGranted && speechOK
    }

    public var hasUnsavedEndpointEdits: Bool {
        let llmDirty = (llmBaseURL != savedLLMBaseURL || llmAPIKey != savedLLMAPIKey || llmModel != savedLLMModel)
        let cloudDirty = (selectedEngineCategory == .cloudAPI &&
                          (cloudBaseURL != savedCloudBaseURL || cloudAPIKey != savedCloudAPIKey || cloudModel != savedCloudModel))
        return llmDirty || cloudDirty
    }

    public func isLocalModelInstalled(_ model: LocalWhisperModel) -> Bool {
        installedLocalModelIDs.contains(model.id)
    }

    public func isLocalModelActive(_ model: LocalWhisperModel) -> Bool {
        activeEngine == .localWhisper &&
            settings.localWhisperModelID == model.id &&
            isLocalModelInstalled(model) &&
            runtimeAvailable
    }

    private func t(_ key: String) -> String {
        L10n.t(key, lang: uiLanguage)
    }

    public init(
        settings: AppSettings = .shared,
        refiner: LLMRefining = LLMRefiner(),
        modelManager: LocalASRModelManager = .shared,
        historyStore: DictationHistoryStore = .shared,
        clipboardStore: ClipboardHistoryStore = .shared
    ) {
        self.settings = settings
        self.refiner = refiner
        self.modelManager = modelManager
        self.historyStore = historyStore
        self.clipboardStore = clipboardStore
        reloadFromSettings()
        refreshPermissions()

        settingsObserver = NotificationCenter.default.addObserver(
            forName: .voiceInputSettingsDidChange,
            object: settings,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncExternalChanges()
            }
        }
        historyObserver = NotificationCenter.default.addObserver(
            forName: .voiceInputHistoryDidChange,
            object: historyStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.historyRecords = self?.historyStore.records ?? []
            }
        }
        clipboardObserver = NotificationCenter.default.addObserver(
            forName: .voiceInputClipboardHistoryDidChange,
            object: clipboardStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.clipboardRecords = self?.clipboardStore.records ?? []
            }
        }
        voiceProfileObserver = NotificationCenter.default.addObserver(
            forName: .voiceInputVoiceProfileDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncVoiceProfile()
            }
        }
        activeAppObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPermissions()
            }
        }
        lanObserverID = LANASRDiscoveryService.shared.addObserver { [weak self] nodes in
            Task { @MainActor [weak self] in
                self?.discoveredLANNodes = nodes
            }
        }
    }

    deinit {
        if let observer = settingsObserver { NotificationCenter.default.removeObserver(observer) }
        if let observer = historyObserver { NotificationCenter.default.removeObserver(observer) }
        if let observer = clipboardObserver { NotificationCenter.default.removeObserver(observer) }
        if let observer = voiceProfileObserver { NotificationCenter.default.removeObserver(observer) }
        if let observer = activeAppObserver { NotificationCenter.default.removeObserver(observer) }
        if let id = lanObserverID { LANASRDiscoveryService.shared.removeObserver(id) }
        if let monitor = keyCaptureMonitor { NSEvent.removeMonitor(monitor) }
    }

    public func reloadFromSettings() {
        uiLanguage = settings.uiLanguage
        activeEngine = settings.asrEngine
        language = settings.language
        hotkey = settings.pushToTalkKey
        customHotkey = settings.customHotkey
        downloadSource = settings.modelDownloadSource

        runtimeAvailable = LocalASRModelManager.isRuntimeAvailable
        selectedLocalModelID = settings.localWhisperModelID
        refreshInstalledLocalModels()
        downloadingLocalModelID = localModelCatalog.first(where: { modelManager.isDownloading($0.id) })?.id

        let savedASRURL = settings.asrBaseURL
        let savedPreset = ASRProviderPreset.detect(from: savedASRURL)
        if savedPreset == .localWhisper {
            lanBaseURL = savedASRURL
            lanAPIKey = settings.asrAPIKey.isEmpty ? "lan" : settings.asrAPIKey
            lanModel = settings.asrModel.isEmpty ? "whisper-1" : settings.asrModel
        } else {
            cloudPreset = savedPreset
            cloudBaseURL = savedASRURL
            cloudAPIKey = settings.asrAPIKey
            cloudModel = settings.asrModel
        }
        savedCloudBaseURL = cloudBaseURL
        savedCloudAPIKey = cloudAPIKey
        savedCloudModel = cloudModel

        switch activeEngine {
        case .localWhisper, .localQwen3, .appleSpeech:
            selectedEngineCategory = .onDevice
        case .whisperAPI:
            selectedEngineCategory = (savedPreset == .localWhisper) ? .lanNode : .cloudAPI
        }
        qwen3RuntimeInstalled = LocalQwen3ASRService.isRuntimeInstalled

        targetOutputLanguage = settings.targetOutputLanguage
        llmEnabled = settings.llmEnabled
        sendVoiceProfileToLLM = settings.sendVoiceProfileToLLM
        llmBaseURL = settings.llmBaseURL
        llmPreset = LLMProviderPreset.detect(from: llmBaseURL)
        llmAPIKey = settings.llmAPIKey
        llmModel = settings.llmModel
        savedLLMBaseURL = llmBaseURL
        savedLLMAPIKey = llmAPIKey
        savedLLMModel = llmModel
        llmPromptTokensTotal = settings.llmPromptTokensTotal
        llmCompletionTokensTotal = settings.llmCompletionTokensTotal

        customVocabulary = settings.customVocabulary
        soundFeedbackEnabled = settings.soundFeedbackEnabled
        autoPressEnter = settings.autoPressEnter
        smartPunctuationEnabled = settings.smartPunctuationEnabled
        saveDictationHistory = settings.saveDictationHistory
        showDraftPadOnSuccess = settings.showDraftPadOnSuccess
        captureSystemClipboardHistory = settings.captureSystemClipboardHistory
        smartAppProfilesEnabled = settings.smartAppProfilesEnabled
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
        historyLimit = settings.historyLimit
        historyLimitText = "\(settings.historyLimit)"
        syncVoiceProfile()
        historyRecords = historyStore.records
        clipboardRecords = clipboardStore.records
    }

    private func syncVoiceProfile() {
        accentProfile = PersonalVoiceProfileStore.shared.accent
        learnedTerms = PersonalVoiceProfileStore.shared.topLearnedTerms(limit: 16)
        learnedDictationCount = PersonalVoiceProfileStore.shared.totalDictations
        voiceprintFilterEnabled = PersonalVoiceProfileStore.shared.voiceprintFilterEnabled
        voiceprintSamplesCount = PersonalVoiceProfileStore.shared.voiceprintSamplesCount
    }

    public func jumpToMatchingSetting() {
        let q = settingsSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return }
        if q.contains("qwen") || q.contains("whisper") || q.contains("lan") || q.contains("mirror") || q.contains("model") || q.contains("千问") || q.contains("局域网") || q.contains("模型") || q.contains("语种") {
            selectedTab = .speech
            if q.contains("lan") || q.contains("局域网") { selectedEngineCategory = .lanNode }
            else if q.contains("cloud") || q.contains("groq") || q.contains("云端") { selectedEngineCategory = .cloudAPI }
            else { selectedEngineCategory = .onDevice }
        } else if q.contains("llm") || q.contains("ai") || q.contains("deepseek") || q.contains("openai") || q.contains("gemini") || q.contains("tab") || q.contains("润色") || q.contains("指令") {
            selectedTab = .llm
        } else if q.contains("history") || q.contains("inbox") || q.contains("clip") || q.contains("符笺") || q.contains("剪贴板") || q.contains("记录") {
            selectedTab = .history
            inboxSegment = (q.contains("clip") || q.contains("剪贴")) ? .clipboard : .transcripts
        } else if q.contains("accent") || q.contains("vocab") || q.contains("voiceprint") || q.contains("口音") || q.contains("声纹") || q.contains("词库") {
            selectedTab = .general
            preferencesSegment = .profile
        } else if q.contains("perm") || q.contains("update") || q.contains("diag") || q.contains("erase") || q.contains("权限") || q.contains("更新") || q.contains("诊断") || q.contains("清除") {
            selectedTab = .general
            preferencesSegment = .permissions
        } else {
            selectedTab = .general
            preferencesSegment = .trigger
        }
    }

    public var isLocalQwen3Active: Bool {
        activeEngine == .localQwen3 && qwen3RuntimeInstalled
    }

    public func activateLocalQwen3() {
        guard LocalQwen3ASRService.isRuntimeInstalled else {
            installLocalQwen3Runtime()
            return
        }
        qwen3RuntimeInstalled = true
        activeEngine = .localQwen3
        settings.asrEngine = .localQwen3
        setASRStatus(t("status_qwen3_activated"), isSuccess: true)
    }

    public func installLocalQwen3Runtime() {
        guard !isInstallingQwen3 else { return }
        isInstallingQwen3 = true
        let source = downloadSource
        setASRStatus(t("status_qwen3_installing"))
        Task { [weak self] in
            guard let self else { return }
            do {
                try await LocalQwen3ASRService.installRuntime(source: source) { [weak self] msg in
                    Task { @MainActor [weak self] in
                        self?.setASRStatus(msg)
                    }
                }
                isInstallingQwen3 = false
                qwen3RuntimeInstalled = LocalQwen3ASRService.isRuntimeInstalled
                if qwen3RuntimeInstalled {
                    activeEngine = .localQwen3
                    settings.asrEngine = .localQwen3
                    setASRStatus(t("status_qwen3_installed_active"), isSuccess: true)
                }
            } catch {
                isInstallingQwen3 = false
                setASRStatus(error.localizedDescription, isError: true)
            }
        }
    }

    public func selectAccentProfile(_ accent: AccentProfile) {
        accentProfile = accent
        PersonalVoiceProfileStore.shared.accent = accent
    }

    public func selectTargetOutputLanguage(_ target: TargetOutputLanguage) {
        targetOutputLanguage = target
        settings.targetOutputLanguage = target
    }

    public func setVoiceprintFilterEnabled(_ enabled: Bool) {
        voiceprintFilterEnabled = enabled
        PersonalVoiceProfileStore.shared.voiceprintFilterEnabled = enabled
    }

    public func removeLearnedTerm(_ term: String) {
        PersonalVoiceProfileStore.shared.removeLearnedTerm(term)
        syncVoiceProfile()
    }

    public func resetLocalVoiceProfile() {
        PersonalVoiceProfileStore.shared.reset()
        syncVoiceProfile()
    }

    public func saveCustomVocabulary(_ value: String) {
        customVocabulary = value
        settings.customVocabulary = value
    }

    public func setSoundFeedback(_ enabled: Bool) {
        soundFeedbackEnabled = enabled
        settings.soundFeedbackEnabled = enabled
    }

    public func setAutoPressEnter(_ enabled: Bool) {
        autoPressEnter = enabled
        settings.autoPressEnter = enabled
    }

    public func setSmartPunctuation(_ enabled: Bool) {
        smartPunctuationEnabled = enabled
        settings.smartPunctuationEnabled = enabled
    }

    public func setSaveDictationHistory(_ enabled: Bool) {
        saveDictationHistory = enabled
        settings.saveDictationHistory = enabled
    }

    public func setShowDraftPadOnSuccess(_ enabled: Bool) {
        showDraftPadOnSuccess = enabled
        settings.showDraftPadOnSuccess = enabled
    }

    public func setCaptureSystemClipboardHistory(_ enabled: Bool) {
        captureSystemClipboardHistory = enabled
        settings.captureSystemClipboardHistory = enabled
    }

    public func setSendVoiceProfileToLLM(_ enabled: Bool) {
        sendVoiceProfileToLLM = enabled
        settings.sendVoiceProfileToLLM = enabled
    }

    public func setSmartAppProfiles(_ enabled: Bool) {
        smartAppProfilesEnabled = enabled
        settings.smartAppProfilesEnabled = enabled
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            diagnosticsStatusMessage = error.localizedDescription
        }
    }

    public func setHistoryLimit(_ limit: Int) {
        let clamped = max(20, min(1000, limit))
        historyLimit = clamped
        historyLimitText = "\(clamped)"
        settings.historyLimit = clamped
        historyRecords = historyStore.records
    }

    public func commitHistoryLimitText() {
        let digits = historyLimitText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let parsed = Int(digits) {
            setHistoryLimit(parsed)
        } else {
            historyLimitText = "\(historyLimit)"
        }
    }

    public func selectUILanguage(_ lang: AppUILanguage) {
        uiLanguage = lang
        settings.uiLanguage = lang
        onSettingsChanged?()
    }

    public func checkForUpdates() {
        guard updateStatus != .checking else { return }
        updateStatus = .checking
        Task { @MainActor [weak self] in
            let result = await UpdateChecker.shared.checkForUpdates()
            self?.updateStatus = result
        }
    }

    public func openUpdateRelease(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    public func copyRedactedDiagnostics() {
        let summary = AppLogger.diagnosticSummary(
            axGranted: axGranted,
            micGranted: micGranted,
            speechGranted: speechGranted,
            activeEngine: activeEngineBadgeText,
            hotkey: hotkey.shortLabel
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(summary, forType: .string)
        diagnosticsStatusMessage = t("status_diag_copied")
    }

    public func exportDictationHistory() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json, .plainText]
        panel.nameFieldStringValue = "Voice-Transcripts.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if url.pathExtension.lowercased() == "md" || url.pathExtension.lowercased() == "txt" {
                try historyStore.exportMarkdown().write(to: url, atomically: true, encoding: .utf8)
            } else {
                let data = try historyStore.exportJSON()
                try data.write(to: url, options: .atomic)
            }
            diagnosticsStatusMessage = String(format: t("status_exported_fmt"), url.lastPathComponent)
        } catch {
            diagnosticsStatusMessage = error.localizedDescription
        }
    }

    public func eraseAllLocalData() {
        settings.eraseAllLocalData()
        reloadFromSettings()
        diagnosticsStatusMessage = t("status_erased_all")
    }

    private func refreshInstalledLocalModels() {
        installedLocalModelIDs = Set(localModelCatalog.filter { modelManager.isInstalled($0) }.map(\.id))
    }

    public func scanLANNodes() {
        isScanningLAN = true
        LANASRDiscoveryService.shared.startScanning()
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            LANASRDiscoveryService.shared.stopScanning()
            self?.isScanningLAN = false
        }
    }

    public func selectLANNode(_ node: DiscoveredLANNode) {
        lanBaseURL = node.baseURL
        if lanAPIKey.isEmpty { lanAPIKey = "lan" }
        if lanModel.isEmpty { lanModel = "whisper-1" }
        setASRStatus(String(format: t("status_lan_selected_fmt"), node.name, node.baseURL), isSuccess: true)
    }

    public var filteredClipboardHistory: [ClipboardRecord] {
        let q = historySearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return clipboardRecords }
        return clipboardRecords.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    public func copyRawHistoryRecord(_ record: DictationRecord) {
        guard let raw = record.rawText else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(raw, forType: .string)
        copiedRecordID = record.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if self?.copiedRecordID == record.id { self?.copiedRecordID = nil }
        }
    }

    public func copyClipboardRecord(_ record: ClipboardRecord) {
        clipboardStore.restoreToSystemClipboard(record)
        copiedClipboardID = record.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if self?.copiedClipboardID == record.id { self?.copiedClipboardID = nil }
        }
    }

    public func deleteClipboardRecord(_ id: UUID) {
        clipboardStore.delete(id: id)
    }

    public func clearClipboardHistory() {
        clipboardStore.clearAll()
    }

    public var filteredHistory: [DictationRecord] {
        let q = historySearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return historyRecords }
        return historyRecords.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    public func copyHistoryRecord(_ record: DictationRecord) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(record.text, forType: .string)
        copiedRecordID = record.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if self?.copiedRecordID == record.id {
                self?.copiedRecordID = nil
            }
        }
    }

    public func deleteHistoryRecord(_ id: UUID) {
        historyStore.delete(id: id)
    }

    public func clearHistory() {
        historyStore.clearAll()
    }

    public func syncExternalChanges() {
        uiLanguage = settings.uiLanguage
        activeEngine = settings.asrEngine
        language = settings.language
        targetOutputLanguage = settings.targetOutputLanguage
        hotkey = settings.pushToTalkKey
        customHotkey = settings.customHotkey
        downloadSource = settings.modelDownloadSource
        llmEnabled = settings.llmEnabled
        sendVoiceProfileToLLM = settings.sendVoiceProfileToLLM
        saveDictationHistory = settings.saveDictationHistory
        showDraftPadOnSuccess = settings.showDraftPadOnSuccess
        llmPromptTokensTotal = settings.llmPromptTokensTotal
        llmCompletionTokensTotal = settings.llmCompletionTokensTotal
        runtimeAvailable = LocalASRModelManager.isRuntimeAvailable
        selectedLocalModelID = settings.localWhisperModelID
        refreshInstalledLocalModels()
        historyLimit = settings.historyLimit
        historyLimitText = "\(settings.historyLimit)"
        syncVoiceProfile()
        refreshPermissions()
    }

    public func refreshPermissions() {
        axGranted = FnKeyMonitor.isAccessibilityGranted(prompt: false)
        let states = SpeechRecognizerService.currentPermissionStates()
        micGranted = (states.microphone == .authorized)
        speechGranted = (states.speech == .authorized)
        onPermissionsRefreshed?()
    }

    public var activeEngineBadgeText: String {
        switch activeEngine {
        case .appleSpeech:
            return t("eng_apple")
        case .localQwen3:
            return qwen3RuntimeInstalled ? t("eng_local_qwen3") : t("eng_apple")
        case .localWhisper:
            return isLocalWhisperActive ? t("eng_whisper") : t("eng_apple")
        case .whisperAPI:
            let preset = ASRProviderPreset.detect(from: settings.asrBaseURL)
            if preset == .dashScope { return t("eng_qwen") }
            if preset == .siliconFlow { return t("eng_sensevoice") }
            if preset == .groq { return t("eng_groq") }
            if preset == .localWhisper { return t("eng_lan") }
            return t("eng_cloud")
        }
    }

    public var isCloudAPIActive: Bool {
        activeEngine == .whisperAPI &&
            settings.isWhisperASRConfigured &&
            ASRProviderPreset.detect(from: settings.asrBaseURL) != .localWhisper
    }

    public var isLANNodeActive: Bool {
        activeEngine == .whisperAPI &&
            settings.isWhisperASRConfigured &&
            ASRProviderPreset.detect(from: settings.asrBaseURL) == .localWhisper
    }

    public var isLocalWhisperActive: Bool {
        activeEngine == .localWhisper &&
            installedLocalModelIDs.contains(settings.localWhisperModelID) &&
            runtimeAvailable
    }

    // MARK: - Actions: Language & Hotkey

    public func selectLanguage(_ lang: RecognitionLanguage) {
        language = lang
        settings.language = lang
        setASRStatus(String(format: t("status_lang_set_fmt"), lang.displayName), isSuccess: true)
        onSettingsChanged?()
    }

    public func selectHotkey(_ key: PushToTalkKey) {
        stopRecordingCustomKey()
        hotkeyRejectionMessage = ""
        hotkeyDetectedMessage = ""
        hotkey = key
        settings.pushToTalkKey = key
        onSelectHotkey?(key)
        onSettingsChanged?()
    }

    public func toggleRecordCustomHotkey() {
        if isRecordingCustomKey {
            stopRecordingCustomKey()
            return
        }
        hotkeyRejectionMessage = ""
        hotkeyDetectedMessage = ""
        isRecordingCustomKey = true
        keyCaptureMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self = self else { return event }
            let code = Int64(event.keyCode)

            // ESC cancels recording
            if event.type == .keyDown && Int(code) == kVK_Escape {
                Task { @MainActor [weak self] in self?.stopRecordingCustomKey() }
                return nil
            }

            if event.type == .flagsChanged {
                guard let modFlag = CustomHotkeyConfig.modifierFlag(for: code) else { return event }
                let nsFlag: NSEvent.ModifierFlags = {
                    switch modFlag {
                    case .maskSecondaryFn: return .function
                    case .maskAlternate: return .option
                    case .maskCommand: return .command
                    case .maskControl: return .control
                    case .maskShift: return .shift
                    case .maskAlphaShift: return .capsLock
                    default: return []
                    }
                }()
                guard event.modifierFlags.contains(nsFlag) else { return nil }

                let otherMods = event.modifierFlags
                    .intersection([.command, .control, .option, .shift, .function])
                    .subtracting(nsFlag)
                if let conflictKey = CustomHotkeyConfig.systemPresetConflictKey(for: code, hasOtherModifiers: !otherMods.isEmpty) {
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        self.stopRecordingCustomKey()
                        self.hotkeyRejectionMessage = self.t(conflictKey)
                    }
                    return nil
                }

                // Auto-match built-in presets (Fn, Right ⌥, Right ⌘, Right ⌃, Left ⌃) seamlessly
                if let preset = CustomHotkeyConfig.matchingPreset(for: code) {
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        self.selectHotkey(preset)
                        self.hotkeyDetectedMessage = String(format: self.t("status_hotkey_detected_fmt"), preset.shortLabel)
                    }
                    return nil
                }

                let label = CustomHotkeyConfig.keyLabel(for: code)
                let cfg = CustomHotkeyConfig(keyCode: code, isModifier: true, modifierFlagRaw: modFlag.rawValue, label: label)
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    self.applyRecordedCustomHotkey(cfg)
                    self.hotkeyDetectedMessage = String(format: self.t("status_hotkey_detected_fmt"), label)
                }
                return nil
            }

            // Regular keyDown: reject modifier combos & system preset conflicts
            let heldMods = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if let conflictKey = CustomHotkeyConfig.systemPresetConflictKey(for: code, hasOtherModifiers: !heldMods.isEmpty) {
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    self.stopRecordingCustomKey()
                    self.hotkeyRejectionMessage = self.t(conflictKey)
                }
                return nil
            }

            let label = CustomHotkeyConfig.keyLabel(for: code, characters: event.charactersIgnoringModifiers)
            let cfg = CustomHotkeyConfig(keyCode: code, isModifier: false, modifierFlagRaw: 0, label: label)
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.applyRecordedCustomHotkey(cfg)
                self.hotkeyDetectedMessage = String(format: self.t("status_hotkey_detected_fmt"), label)
            }
            return nil
        }
    }

    public func stopRecordingCustomKey() {
        isRecordingCustomKey = false
        if let monitor = keyCaptureMonitor {
            NSEvent.removeMonitor(monitor)
            keyCaptureMonitor = nil
        }
    }

    private func applyRecordedCustomHotkey(_ cfg: CustomHotkeyConfig) {
        stopRecordingCustomKey()
        hotkeyRejectionMessage = ""
        customHotkey = cfg
        settings.customHotkey = cfg
        hotkey = .custom
        settings.pushToTalkKey = .custom
        onSelectHotkey?(.custom)
        onSettingsChanged?()
    }

    public func selectDownloadSource(_ source: ModelDownloadSource) {
        downloadSource = source
        settings.modelDownloadSource = source
    }

    public func switchToAppleSpeech() {
        settings.asrEngine = .appleSpeech
        activeEngine = .appleSpeech
        setASRStatus(t("status_apple_activated"), isSuccess: true)
        onSettingsChanged?()
    }

    // MARK: - Actions: Cloud API & LAN Node

    public func selectCloudPreset(_ preset: ASRProviderPreset) {
        cloudPreset = preset
        if let url = preset.baseURL {
            cloudBaseURL = url
        }
        cloudModel = preset.suggestedModels.first ?? AppSettings.defaultASRModel
        asrStatusMessage = ""
    }

    public func testCloudASR() {
        let config = ASRConfiguration(baseURL: cloudBaseURL, apiKey: cloudAPIKey, model: cloudModel)
        runASRTest(config: config)
    }

    public func saveAndActivateCloudASR() {
        let key = cloudAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            setASRStatus(t("err_asr_missing_key"), isError: true)
            return
        }
        do {
            try settings.saveASRConfiguration(
                engine: .whisperAPI,
                baseURL: cloudBaseURL,
                apiKey: key,
                model: cloudModel
            )
            savedCloudBaseURL = cloudBaseURL
            savedCloudAPIKey = key
            savedCloudModel = cloudModel
            activeEngine = .whisperAPI
            setASRStatus(String(format: t("status_cloud_active_fmt"), cloudModel), isSuccess: true)
            onSettingsChanged?()
        } catch {
            setASRStatus(error.localizedDescription, isError: true)
        }
    }

    public func testLANASR() {
        let key = lanAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "lan" : lanAPIKey
        let config = ASRConfiguration(baseURL: lanBaseURL, apiKey: key, model: lanModel)
        runASRTest(config: config)
    }

    public func saveAndActivateLANASR() {
        let key = lanAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "lan" : lanAPIKey
        do {
            try settings.saveASRConfiguration(
                engine: .whisperAPI,
                baseURL: lanBaseURL,
                apiKey: key,
                model: lanModel
            )
            activeEngine = .whisperAPI
            setASRStatus(String(format: t("status_lan_active_fmt"), lanBaseURL), isSuccess: true)
            onSettingsChanged?()
        } catch {
            setASRStatus(error.localizedDescription, isError: true)
        }
    }

    // MARK: - Actions: Local Whisper

    public func installLocalRuntime() {
        guard !isInstallingRuntime else { return }
        isInstallingRuntime = true
        setASRStatus(t("status_brew_installing"))
        LocalASRModelManager.installRuntimeViaHomebrew { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.isInstallingRuntime = false
                self.runtimeAvailable = LocalASRModelManager.isRuntimeAvailable
                switch result {
                case .success:
                    self.setASRStatus(self.t("status_brew_ready"), isSuccess: true)
                case .failure(let err):
                    self.setASRStatus(err.localizedDescription, isError: true)
                }
                self.onSettingsChanged?()
            }
        }
    }

    public func activateLocalWhisper(model: LocalWhisperModel? = nil) {
        let target = model ?? selectedLocalModel
        guard runtimeAvailable else {
            setASRStatus(t("status_install_runtime_first"), isError: true)
            return
        }
        guard isLocalModelInstalled(target) else {
            setASRStatus(String(format: t("status_download_model_first_fmt"), target.displayName), isError: true)
            return
        }
        selectedLocalModelID = target.id
        settings.localWhisperModelID = target.id
        settings.asrEngine = .localWhisper
        activeEngine = .localWhisper
        setASRStatus(String(format: t("status_whisper_active_fmt"), target.displayName), isSuccess: true)
        onSettingsChanged?()
    }

    public func downloadOrCancelLocalModel(_ model: LocalWhisperModel? = nil) {
        let target = model ?? selectedLocalModel
        if downloadingLocalModelID == target.id {
            modelManager.cancelDownload(modelID: target.id)
            downloadingLocalModelID = nil
            downloadProgress = 0
            downloadStatusText = ""
            setASRStatus(t("status_download_cancelled"))
            return
        }

        if let prevID = downloadingLocalModelID {
            modelManager.cancelDownload(modelID: prevID)
        }
        selectedLocalModelID = target.id
        downloadingLocalModelID = target.id
        downloadProgress = 0
        downloadStatusText = String(format: t("status_connecting_fmt"), downloadSource.displayName)
        setASRStatus(String(format: t("status_downloading_fmt"), target.displayName, target.sizeDescription))

        modelManager.download(
            model: target,
            source: downloadSource,
            onProgress: { [weak self] progress, receivedMB, totalMB in
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    self.downloadProgress = progress
                    self.downloadStatusText = String(format: "%.0f%%  (%.1f / %.1f MB)", progress * 100, receivedMB, totalMB)
                }
            },
            onCompletion: { [weak self] result in
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    self.downloadingLocalModelID = nil
                    self.refreshInstalledLocalModels()
                    switch result {
                    case .success:
                        self.downloadProgress = 1.0
                        self.downloadStatusText = ""
                        self.settings.localWhisperModelID = target.id
                        if self.runtimeAvailable {
                            self.settings.asrEngine = .localWhisper
                            self.activeEngine = .localWhisper
                            self.setASRStatus(String(format: self.t("status_downloaded_active_fmt"), target.displayName), isSuccess: true)
                        } else {
                            self.setASRStatus(self.t("status_downloaded_need_rt"), isSuccess: true)
                        }
                        self.onSettingsChanged?()
                    case .failure(let error):
                        self.downloadStatusText = ""
                        self.setASRStatus(String(format: self.t("status_download_failed_fmt"), error.localizedDescription), isError: true)
                    }
                }
            }
        )
    }

    public func deleteLocalModel(_ model: LocalWhisperModel? = nil) {
        let target = model ?? selectedLocalModel
        do {
            try modelManager.deleteModel(target)
            refreshInstalledLocalModels()
            if settings.asrEngine == .localWhisper && settings.localWhisperModelID == target.id {
                if let fallback = modelManager.firstInstalledModel() {
                    settings.localWhisperModelID = fallback.id
                    selectedLocalModelID = fallback.id
                } else {
                    settings.asrEngine = .appleSpeech
                    activeEngine = .appleSpeech
                }
            }
            setASRStatus(String(format: t("status_model_removed_fmt"), target.displayName))
            onSettingsChanged?()
        } catch {
            setASRStatus(error.localizedDescription, isError: true)
        }
    }

    private func runASRTest(config: ASRConfiguration) {
        guard !isTestingASR else { return }
        isTestingASR = true
        setASRStatus(t("status_testing_asr"))
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer { self.isTestingASR = false }
            do {
                let res = try await self.whisperTester.testConnection(configuration: config)
                self.setASRStatus(String(format: self.t("status_connected_fmt"), res), isSuccess: true)
            } catch {
                self.setASRStatus(error.localizedDescription, isError: true)
            }
        }
    }

    private func setASRStatus(_ message: String, isSuccess: Bool = false, isError: Bool = false) {
        asrStatusMessage = message
        asrStatusIsSuccess = isSuccess
        asrStatusIsError = isError
    }

    // MARK: - Actions: LLM Refinement

    public func toggleLLMEnabled(_ enabled: Bool) {
        if enabled {
            if !settings.isLLMConfigured {
                let key = llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                if key.isEmpty {
                    llmEnabled = false
                    setLLMStatus(t("status_llm_need_key"), isError: true)
                    return
                }
                do {
                    try settings.saveLLMConfiguration(baseURL: llmBaseURL, apiKey: key, model: llmModel)
                    savedLLMBaseURL = llmBaseURL
                    savedLLMAPIKey = key
                    savedLLMModel = llmModel
                } catch {
                    llmEnabled = false
                    setLLMStatus(error.localizedDescription, isError: true)
                    return
                }
            }
            settings.llmEnabled = true
            llmEnabled = true
            setLLMStatus(t("status_llm_enabled"), isSuccess: true)
        } else {
            settings.llmEnabled = false
            llmEnabled = false
            setLLMStatus(t("status_llm_disabled"))
        }
        onSettingsChanged?()
    }

    public func selectLLMPreset(_ preset: LLMProviderPreset) {
        llmPreset = preset
        if let url = preset.baseURL {
            llmBaseURL = url
        }
        llmModel = preset.suggestedModels.first ?? AppSettings.defaultModel
        if preset == .ollama && llmAPIKey.isEmpty {
            llmAPIKey = "ollama"
        }
        llmStatusMessage = ""
    }

    public func testLLMConnection() {
        guard !isTestingLLM else { return }
        isTestingLLM = true
        setLLMStatus(t("status_testing_llm"))
        let config = LLMConfiguration(baseURL: llmBaseURL, apiKey: llmAPIKey, model: llmModel)
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer { self.isTestingLLM = false }
            do {
                let output = try await self.refiner.testConnection(configuration: config)
                self.setLLMStatus(String(format: self.t("status_llm_connected_fmt"), output), isSuccess: true)
            } catch {
                self.setLLMStatus(error.localizedDescription, isError: true)
            }
        }
    }

    public func saveLLMSettings() {
        do {
            try settings.saveLLMConfiguration(baseURL: llmBaseURL, apiKey: llmAPIKey, model: llmModel)
            savedLLMBaseURL = llmBaseURL
            savedLLMAPIKey = llmAPIKey
            savedLLMModel = llmModel
            let shouldEnable = llmEnabled && settings.isLLMConfigured
            settings.llmEnabled = shouldEnable
            llmEnabled = shouldEnable
            if settings.llmAPIKey.isEmpty {
                setLLMStatus(t("status_llm_saved_cleared"), isSuccess: true)
            } else {
                setLLMStatus(t("status_llm_saved"), isSuccess: true)
            }
            onSettingsChanged?()
        } catch {
            setLLMStatus(error.localizedDescription, isError: true)
        }
    }

    private func setLLMStatus(_ message: String, isSuccess: Bool = false, isError: Bool = false) {
        llmStatusMessage = message
        llmStatusIsSuccess = isSuccess
        llmStatusIsError = isError
    }
}

