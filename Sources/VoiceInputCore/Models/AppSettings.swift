import Foundation

public struct LLMConfiguration: Equatable, Sendable {
    public let baseURL: String
    public let apiKey: String
    public let model: String

    public init(baseURL: String, apiKey: String, model: String) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
    }
}

public enum SettingsChangeDomain: String, Sendable {
    case engine
    case llm
    case hotkey
    case ui
    case preferences
    case all
}

public extension Notification.Name {
    static let voiceInputSettingsDidChange = Notification.Name("VoiceInput.settingsDidChange")
}

/// Thread-safe application settings store with in-memory Keychain read caching (I2-ARCH-P1-01, DATA-P1-29, I2-REL-P2-06).
public final class AppSettings: @unchecked Sendable {
    public static let shared = AppSettings()

    public enum Keys {
        public static let language = "VoiceInput.recognitionLanguage"
        public static let targetOutputLanguage = "VoiceInput.targetOutputLanguage"
        public static let uiLanguage = "VoiceInput.uiLanguage"
        public static let pushToTalkKey = "VoiceInput.pushToTalkKey"
        public static let customHotkey = "VoiceInput.customHotkey"
        public static let asrEngine = "VoiceInput.asrEngine"
        public static let localWhisperModelID = "VoiceInput.localWhisperModelID"
        public static let modelDownloadSource = "VoiceInput.modelDownloadSource"
        public static let customVocabulary = "VoiceInput.customVocabulary"
        public static let soundFeedbackEnabled = "VoiceInput.soundFeedbackEnabled"
        public static let autoPressEnter = "VoiceInput.autoPressEnter"
        public static let smartPunctuationEnabled = "VoiceInput.smartPunctuationEnabled"
        public static let captureSystemClipboardHistory = "VoiceInput.captureSystemClipboardHistory"
        public static let saveDictationHistory = "VoiceInput.saveDictationHistory"
        public static let showDraftPadOnSuccess = "VoiceInput.showDraftPadOnSuccess"
        public static let sendVoiceProfileToLLM = "VoiceInput.sendVoiceProfileToLLM"
        public static let didShowAutoEnterOnboarding = "VoiceInput.didShowAutoEnterOnboarding"
        public static let didCompleteFirstDictation = "VoiceInput.didCompleteFirstDictation"
        public static let smartAppProfilesEnabled = "VoiceInput.smartAppProfilesEnabled"
        public static let voiceIsolationEnabled = "VoiceInput.voiceIsolationEnabledV2"
        public static let legacyVoiceIsolationV1 = "VoiceInput.voiceIsolationEnabled"
        public static let provisionalPreviewEnabled = "VoiceInput.provisionalPreviewEnabled"
        public static let historyLimit = "VoiceInput.historyLimit"
        public static let asrBaseURL = "VoiceInput.asrBaseURL"
        public static let asrAPIKey = "VoiceInput.asrAPIKey"
        public static let asrModel = "VoiceInput.asrModel"
        public static let llmEnabled = "VoiceInput.llmEnabled"
        public static let llmBaseURL = "VoiceInput.llmBaseURL"
        public static let llmAPIKey = "VoiceInput.llmAPIKey"
        public static let llmModel = "VoiceInput.llmModel"
        public static let llmPromptTokensTotal = "VoiceInput.llmPromptTokensTotal"
        public static let llmCompletionTokensTotal = "VoiceInput.llmCompletionTokensTotal"
    }

    public static let defaultBaseURL = "https://api.openai.com/v1"
    public static let defaultModel = "gpt-4o-mini"
    public static let defaultASRBaseURL = "https://api.groq.com/openai/v1"
    public static let defaultASRModel = "whisper-large-v3-turbo"
    public static let defaultLocalWhisperModelID = "large-v3-turbo-q5_0"

    private let lock = NSLock()
    private let defaults: UserDefaults
    private let secretStore: SecretStoring

    private var _lastSecretError: KeychainError?
    private var _cachedASRAPIKey: String?
    private var _cachedLLMAPIKey: String?
    private var _didAttemptLegacyMigration = false

    public var lastSecretError: KeychainError? {
        lock.lock()
        defer { lock.unlock() }
        return _lastSecretError
    }

    public init(
        defaults: UserDefaults = .standard,
        secretStore: SecretStoring = KeychainSecretStore()
    ) {
        self.defaults = defaults
        self.secretStore = secretStore
        // DATA-P3-02: Purge orphaned V1 key.
        if defaults.object(forKey: Keys.legacyVoiceIsolationV1) != nil {
            defaults.removeObject(forKey: Keys.legacyVoiceIsolationV1)
        }
        migrateLegacyAPIKeyIfNeeded()
    }

    public var uiLanguage: AppUILanguage {
        get {
            guard let raw = defaults.string(forKey: Keys.uiLanguage),
                  let lang = AppUILanguage(rawValue: raw) else {
                return AppUILanguage.defaultLanguage
            }
            return lang
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.uiLanguage)
            notifySettingsChanged(domain: .ui)
        }
    }

    public var language: RecognitionLanguage {
        get {
            guard let raw = defaults.string(forKey: Keys.language),
                  let lang = RecognitionLanguage(rawValue: raw) else {
                return .defaultLanguage
            }
            return lang
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.language)
            notifySettingsChanged(domain: .engine)
        }
    }

    public var pushToTalkKey: PushToTalkKey {
        get {
            guard let raw = defaults.string(forKey: Keys.pushToTalkKey),
                  let key = PushToTalkKey(rawValue: raw) else {
                return .defaultKey
            }
            return key
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.pushToTalkKey)
            notifySettingsChanged(domain: .hotkey)
        }
    }

    public var customHotkey: CustomHotkeyConfig? {
        get {
            guard let data = defaults.data(forKey: Keys.customHotkey),
                  let decoded = try? JSONDecoder().decode(CustomHotkeyConfig.self, from: data) else {
                return nil
            }
            return decoded
        }
        set {
            if let value = newValue, let data = try? JSONEncoder().encode(value) {
                defaults.set(data, forKey: Keys.customHotkey)
            } else {
                defaults.removeObject(forKey: Keys.customHotkey)
            }
            notifySettingsChanged(domain: .hotkey)
        }
    }

    public var targetOutputLanguage: TargetOutputLanguage {
        get {
            guard let raw = defaults.string(forKey: Keys.targetOutputLanguage),
                  let target = TargetOutputLanguage(rawValue: raw) else {
                return .defaultTarget
            }
            return target
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.targetOutputLanguage)
            notifySettingsChanged(domain: .llm)
        }
    }

    public var asrEngine: ASREngine {
        get {
            guard let raw = defaults.string(forKey: Keys.asrEngine),
                  let engine = ASREngine(rawValue: raw) else {
                return .defaultEngine
            }
            return engine
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.asrEngine)
            notifySettingsChanged(domain: .engine)
        }
    }

    public var localWhisperModelID: String {
        get {
            if let value = defaults.string(forKey: Keys.localWhisperModelID), !value.isEmpty {
                return value
            }
            return Self.defaultLocalWhisperModelID
        }
        set {
            defaults.set(newValue, forKey: Keys.localWhisperModelID)
            notifySettingsChanged(domain: .engine)
        }
    }

    public var modelDownloadSource: ModelDownloadSource {
        get {
            guard let raw = defaults.string(forKey: Keys.modelDownloadSource),
                  let source = ModelDownloadSource(rawValue: raw) else {
                return .defaultSource
            }
            return source
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.modelDownloadSource)
            notifySettingsChanged(domain: .preferences)
        }
    }

    public var customVocabulary: String {
        get { defaults.string(forKey: Keys.customVocabulary) ?? "" }
        set {
            defaults.set(newValue, forKey: Keys.customVocabulary)
            notifySettingsChanged(domain: .preferences)
        }
    }

    public var customVocabularyTerms: [String] {
        customVocabulary
            .components(separatedBy: CharacterSet(charactersIn: ",，\n;；"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public var soundFeedbackEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.soundFeedbackEnabled) == nil { return true }
            return defaults.bool(forKey: Keys.soundFeedbackEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.soundFeedbackEnabled)
            notifySettingsChanged(domain: .preferences)
        }
    }

    /// Default `false` (opt-in) so pasted text is never accidentally sent to the wrong chat/form.
    public var autoPressEnter: Bool {
        get { defaults.bool(forKey: Keys.autoPressEnter) }
        set {
            defaults.set(newValue, forKey: Keys.autoPressEnter)
            notifySettingsChanged(domain: .preferences)
        }
    }

    /// Automatic trailing/clause punctuation for non-LLM dictation (default `true`; skipped in Terminals/IDEs).
    public var smartPunctuationEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.smartPunctuationEnabled) == nil { return true }
            return defaults.bool(forKey: Keys.smartPunctuationEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.smartPunctuationEnabled)
            notifySettingsChanged(domain: .preferences)
        }
    }

    /// Opt-in privacy toggle (default `false`): when enabled, snapshots non-concealed prior system
    /// clipboard text into local Clipboard History before JadeBamboo pastes.
    public var captureSystemClipboardHistory: Bool {
        get { defaults.bool(forKey: Keys.captureSystemClipboardHistory) }
        set {
            defaults.set(newValue, forKey: Keys.captureSystemClipboardHistory)
            notifySettingsChanged(domain: .preferences)
        }
    }

    /// Privacy toggle (default `true`, SEC-P1-3): allows users to completely disable dictation history storage.
    public var saveDictationHistory: Bool {
        get {
            if defaults.object(forKey: Keys.saveDictationHistory) == nil { return true }
            return defaults.bool(forKey: Keys.saveDictationHistory)
        }
        set {
            defaults.set(newValue, forKey: Keys.saveDictationHistory)
            notifySettingsChanged(domain: .preferences)
        }
    }

    /// Opt-in toggle (default `false`, I5-MOTION-P3-09): by default Floating Draft Pad appears ONLY on fallback
    /// (focus switch, paste failure, or non-editable target) rather than duplicating the HUD success toast.
    public var showDraftPadOnSuccess: Bool {
        get { defaults.bool(forKey: Keys.showDraftPadOnSuccess) }
        set {
            defaults.set(newValue, forKey: Keys.showDraftPadOnSuccess)
            notifySettingsChanged(domain: .preferences)
        }
    }

    /// Explicit opt-in privacy toggle (default `false`): only when enabled are local custom
    /// vocabulary, learned terms, and accent hints appended to cloud LLM system prompts.
    public var sendVoiceProfileToLLM: Bool {
        get { defaults.bool(forKey: Keys.sendVoiceProfileToLLM) }
        set {
            defaults.set(newValue, forKey: Keys.sendVoiceProfileToLLM)
            notifySettingsChanged(domain: .llm)
        }
    }

    public var didShowAutoEnterOnboarding: Bool {
        get { defaults.bool(forKey: Keys.didShowAutoEnterOnboarding) }
        set { defaults.set(newValue, forKey: Keys.didShowAutoEnterOnboarding) }
    }

    public var didCompleteFirstDictation: Bool {
        get { defaults.bool(forKey: Keys.didCompleteFirstDictation) }
        set { defaults.set(newValue, forKey: Keys.didCompleteFirstDictation) }
    }

    /// Smart Per-App Profiles (default `true`): suppresses accidental Auto-Enter in Terminals/IDEs/Docs.
    public var smartAppProfilesEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.smartAppProfilesEnabled) == nil { return true }
            return defaults.bool(forKey: Keys.smartAppProfilesEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.smartAppProfilesEnabled)
            notifySettingsChanged(domain: .preferences)
        }
    }

    public var voiceIsolationEnabled: Bool {
        get { defaults.bool(forKey: Keys.voiceIsolationEnabled) }
        set {
            defaults.set(newValue, forKey: Keys.voiceIsolationEnabled)
            notifySettingsChanged(domain: .preferences)
        }
    }

    /// Default `false` (I4-UX-P1-01 / I6-PERF-P2-01): calm 3-section capsule shows timer rather than live subtitles,
    /// so background sliding-window provisional re-inference is off by default to eliminate wasted GPU/head-of-line lag.
    public var provisionalPreviewEnabled: Bool {
        get {
            defaults.bool(forKey: Keys.provisionalPreviewEnabled)
        }
        set {
            defaults.set(newValue, forKey: Keys.provisionalPreviewEnabled)
            notifySettingsChanged(domain: .engine)
        }
    }

    /// Configurable Transcript Inbox capacity (default 100; options: 50 / 100 / 200 / 500).
    public var historyLimit: Int {
        get {
            let stored = defaults.integer(forKey: Keys.historyLimit)
            return stored > 0 ? stored : 100
        }
        set {
            let clamped = max(20, min(1000, newValue))
            defaults.set(clamped, forKey: Keys.historyLimit)
            DictationHistoryStore.shared.trimToLimit(clamped)
            notifySettingsChanged(domain: .preferences)
        }
    }

    /// Rolling cumulative LLM token usage counters (I3-LLM-P2-01).
    public var llmPromptTokensTotal: Int {
        defaults.integer(forKey: Keys.llmPromptTokensTotal)
    }

    public var llmCompletionTokensTotal: Int {
        defaults.integer(forKey: Keys.llmCompletionTokensTotal)
    }

    public func recordLLMTokenUsage(promptTokens: Int, completionTokens: Int) {
        guard promptTokens > 0 || completionTokens > 0 else { return }
        lock.lock()
        let p = defaults.integer(forKey: Keys.llmPromptTokensTotal) + max(0, promptTokens)
        let c = defaults.integer(forKey: Keys.llmCompletionTokensTotal) + max(0, completionTokens)
        defaults.set(p, forKey: Keys.llmPromptTokensTotal)
        defaults.set(c, forKey: Keys.llmCompletionTokensTotal)
        lock.unlock()
    }

    public var isLocalWhisperReady: Bool {
        LocalASRModelManager.isRuntimeAvailable &&
        LocalASRModelManager.shared.installedModelURL(id: localWhisperModelID) != nil
    }

    public var isLocalQwen3Ready: Bool {
        LocalQwen3ASRService.isRuntimeInstalled
    }

    public var isUsingNonAppleASR: Bool {
        (asrEngine == .localWhisper && isLocalWhisperReady) ||
        (asrEngine == .localQwen3 && isLocalQwen3Ready) ||
        (asrEngine == .whisperAPI && isWhisperASRConfigured)
    }

    public var asrBaseURL: String {
        get {
            if let value = defaults.string(forKey: Keys.asrBaseURL), !value.isEmpty {
                return value
            }
            return Self.defaultASRBaseURL
        }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.asrBaseURL)
        }
    }

    public var asrAPIKey: String {
        get {
            lock.lock()
            if let cached = _cachedASRAPIKey {
                lock.unlock()
                return cached
            }
            lock.unlock()

            switch secretStore.readSecret(account: Keys.asrAPIKey) {
            case .success(let value):
                let resolved = value ?? ""
                lock.lock()
                _cachedASRAPIKey = resolved
                _lastSecretError = nil
                lock.unlock()
                return resolved
            case .failure(let error):
                lock.lock()
                _lastSecretError = error
                let fallback = _cachedASRAPIKey ?? ""
                lock.unlock()
                AppLogger.settings.error("Failed to read ASR API key from Keychain: \(error.localizedDescription, privacy: .public)")
                return fallback
            }
        }
        set {
            do {
                try setASRAPIKey(newValue)
            } catch {
                AppLogger.settings.error("Failed to save ASR API key via setter: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    public var asrModel: String {
        get {
            if let value = defaults.string(forKey: Keys.asrModel), !value.isEmpty {
                return value
            }
            return Self.defaultASRModel
        }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.asrModel)
        }
    }

    public var asrConfiguration: ASRConfiguration {
        ASRConfiguration(baseURL: asrBaseURL, apiKey: asrAPIKey, model: asrModel)
    }

    public var isWhisperASRConfigured: Bool {
        !asrBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !asrAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !asrModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func setASRAPIKey(_ value: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let result: Result<Void, KeychainError>
        if trimmed.isEmpty {
            result = secretStore.deleteSecret(account: Keys.asrAPIKey)
        } else {
            result = secretStore.saveSecret(trimmed, account: Keys.asrAPIKey)
        }
        switch result {
        case .success:
            lock.lock()
            _cachedASRAPIKey = trimmed
            _lastSecretError = nil
            lock.unlock()
        case .failure(let error):
            lock.lock()
            _lastSecretError = error
            lock.unlock()
            throw error
        }
    }

    /// Validates non-empty endpoint URL whenever `.whisperAPI` is being configured (I6-FILE-P3-01, I2-NET-P2-05).
    public func saveASRConfiguration(engine: ASREngine, baseURL: String, apiKey: String, model: String) throws {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if engine == .whisperAPI && trimmedURL.isEmpty {
            throw WhisperASRError.invalidBaseURL
        }
        if !trimmedURL.isEmpty {
            _ = try WhisperTranscriptionService.validatedTranscriptionURL(baseURL: trimmedURL)
        }
        try setASRAPIKey(apiKey)
        self.asrBaseURL = trimmedURL
        self.asrModel = model
        self.asrEngine = engine
        notifySettingsChanged(domain: .engine)
    }

    public var llmEnabled: Bool {
        get { defaults.bool(forKey: Keys.llmEnabled) }
        set {
            defaults.set(newValue, forKey: Keys.llmEnabled)
            notifySettingsChanged(domain: .llm)
        }
    }

    public var llmBaseURL: String {
        get {
            if let value = defaults.string(forKey: Keys.llmBaseURL), !value.isEmpty {
                return value
            }
            return Self.defaultBaseURL
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(trimmed, forKey: Keys.llmBaseURL)
        }
    }

    public var llmAPIKey: String {
        get {
            migrateLegacyAPIKeyIfNeeded()
            lock.lock()
            if let cached = _cachedLLMAPIKey {
                lock.unlock()
                return cached
            }
            lock.unlock()

            switch secretStore.readSecret(account: Keys.llmAPIKey) {
            case .success(let value):
                let resolved = value ?? ""
                lock.lock()
                _cachedLLMAPIKey = resolved
                _lastSecretError = nil
                lock.unlock()
                return resolved
            case .failure(let error):
                lock.lock()
                _lastSecretError = error
                let fallback = _cachedLLMAPIKey ?? ""
                lock.unlock()
                AppLogger.settings.error("Failed to read LLM API key from Keychain: \(error.localizedDescription, privacy: .public)")
                return fallback
            }
        }
        set {
            do {
                try setLLMAPIKey(newValue)
            } catch {
                AppLogger.settings.error("Failed to save LLM API key via setter: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    public var llmModel: String {
        get {
            if let value = defaults.string(forKey: Keys.llmModel), !value.isEmpty {
                return value
            }
            return Self.defaultModel
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(trimmed, forKey: Keys.llmModel)
        }
    }

    public var llmConfiguration: LLMConfiguration {
        LLMConfiguration(baseURL: llmBaseURL, apiKey: llmAPIKey, model: llmModel)
    }

    public var isLLMConfigured: Bool {
        !llmBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !llmModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var shouldUseLLM: Bool {
        llmEnabled && isLLMConfigured
    }

    /// Saves or clears the API key in Keychain first, propagating any Keychain failure.
    /// Only removes any legacy UserDefaults copy after the Keychain operation succeeds.
    public func setLLMAPIKey(_ value: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let result: Result<Void, KeychainError>
        if trimmed.isEmpty {
            result = secretStore.deleteSecret(account: Keys.llmAPIKey)
        } else {
            result = secretStore.saveSecret(trimmed, account: Keys.llmAPIKey)
        }

        switch result {
        case .success:
            lock.lock()
            _cachedLLMAPIKey = trimmed
            _lastSecretError = nil
            lock.unlock()
            defaults.removeObject(forKey: Keys.llmAPIKey)
        case .failure(let error):
            lock.lock()
            _lastSecretError = error
            lock.unlock()
            throw error
        }
    }

    /// Atomically validates and saves LLM settings: Keychain operation must succeed
    /// before Base URL and Model are updated in UserDefaults, preventing "new URL + old Key" mismatch.
    public func saveLLMConfiguration(baseURL: String, apiKey: String, model: String) throws {
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedURL.isEmpty && !trimmedKey.isEmpty {
            throw LLMRefinerError.invalidBaseURL
        }
        if !trimmedURL.isEmpty {
            _ = try LLMRefiner.validatedEndpointURL(baseURL: trimmedURL)
        }

        try setLLMAPIKey(trimmedKey)
        self.llmBaseURL = trimmedURL
        self.llmModel = model
        notifySettingsChanged(domain: .llm)
    }

    /// Erases all local API keys, preferences, history, clipboard history, and voice profile (I2-SEC-P1-05, I5-UX-P3-03).
    public func eraseAllLocalData() {
        _ = secretStore.deleteSecret(account: Keys.asrAPIKey)
        _ = secretStore.deleteSecret(account: Keys.llmAPIKey)
        lock.lock()
        _cachedASRAPIKey = ""
        _cachedLLMAPIKey = ""
        _lastSecretError = nil
        lock.unlock()
        for key in [
            Keys.language, Keys.targetOutputLanguage, Keys.pushToTalkKey, Keys.customHotkey,
            Keys.asrEngine, Keys.localWhisperModelID, Keys.modelDownloadSource, Keys.customVocabulary,
            Keys.soundFeedbackEnabled, Keys.autoPressEnter, Keys.smartPunctuationEnabled,
            Keys.captureSystemClipboardHistory, Keys.saveDictationHistory, Keys.showDraftPadOnSuccess,
            Keys.sendVoiceProfileToLLM, Keys.didShowAutoEnterOnboarding, Keys.didCompleteFirstDictation,
            Keys.smartAppProfilesEnabled, Keys.voiceIsolationEnabled, Keys.provisionalPreviewEnabled,
            Keys.historyLimit, Keys.asrBaseURL, Keys.asrModel, Keys.llmEnabled, Keys.llmBaseURL,
            Keys.llmModel, Keys.llmPromptTokensTotal, Keys.llmCompletionTokensTotal
        ] {
            defaults.removeObject(forKey: key)
        }
        DictationHistoryStore.shared.clearAll()
        ClipboardHistoryStore.shared.clearAll()
        PersonalVoiceProfileStore.shared.reset()
        notifySettingsChanged(domain: .all)
    }

    public static let domainUserInfoKey = "domain"

    private func notifySettingsChanged(domain: SettingsChangeDomain = .all) {
        NotificationCenter.default.post(
            name: .voiceInputSettingsDidChange,
            object: self,
            userInfo: [Self.domainUserInfoKey: domain.rawValue]
        )
    }

    private func migrateLegacyAPIKeyIfNeeded() {
        lock.lock()
        if _didAttemptLegacyMigration {
            lock.unlock()
            return
        }
        lock.unlock()

        guard let legacy = defaults.string(forKey: Keys.llmAPIKey) else {
            lock.lock()
            _didAttemptLegacyMigration = true
            lock.unlock()
            return
        }
        let trimmed = legacy.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            defaults.removeObject(forKey: Keys.llmAPIKey)
            lock.lock()
            _didAttemptLegacyMigration = true
            lock.unlock()
            return
        }

        switch secretStore.saveSecret(trimmed, account: Keys.llmAPIKey) {
        case .success:
            lock.lock()
            _cachedLLMAPIKey = trimmed
            _lastSecretError = nil
            _didAttemptLegacyMigration = true
            lock.unlock()
            defaults.removeObject(forKey: Keys.llmAPIKey)
        case .failure(let error):
            lock.lock()
            _lastSecretError = error
            lock.unlock()
            AppLogger.settings.error("Failed to migrate legacy API key to Keychain: \(error.localizedDescription, privacy: .public)")
        }
    }
}
