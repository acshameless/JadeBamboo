import AppKit
import Foundation

@MainActor
public final class MenuBarController: NSObject, NSMenuDelegate {
    public enum Status: Equatable {
        case idle
        case recording(language: RecognitionLanguage, handsFree: Bool = false)
        case stopping
        case refining
        case missingPermission(String)
    }

    public var onSelectLanguage: ((RecognitionLanguage) -> Void)?
    public var onSelectASREngine: ((ASREngine) -> Void)?
    public var onSelectHotkey: ((PushToTalkKey) -> Void)?
    public var onToggleLLM: ((Bool) -> Void)?
    public var onStartDictation: (() -> Void)?
    public var onStopDictation: (() -> Void)?
    public var onCancelDictation: (() -> Void)?
    public var onNoticeClicked: (() -> Void)?
    public var onOpenLLMSettings: (() -> Void)?
    public var onOpenASRSettings: (() -> Void)?
    public var onOpenPreferences: (() -> Void)?
    public var onOpenInbox: (() -> Void)?
    public var onCheckForUpdates: (() -> Void)?
    public var onOpenAccessibilitySettings: (() -> Void)?
    public var onOpenMicrophoneSettings: (() -> Void)?
    public var onOpenSpeechSettings: (() -> Void)?
    public var onMenuWillOpen: (() -> Void)?
    public var onOpenAbout: (() -> Void)?
    public var onQuit: (() -> Void)?

    private let settings: AppSettings
    private let statusItem: NSStatusItem
    private let menu = NSMenu()

    private let statusMenuItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let noticeMenuItem = NSMenuItem(title: "", action: #selector(handleNoticeClicked), keyEquivalent: "")
    private let dictationActionItem = NSMenuItem(title: "", action: #selector(handleDictationToggle), keyEquivalent: "")
    private let cancelDictationItem = NSMenuItem(title: "", action: #selector(handleCancelDictation), keyEquivalent: "")
    private let accessibilityItem = NSMenuItem(title: "", action: #selector(handleOpenAccessibility), keyEquivalent: "")
    private let microphoneItem = NSMenuItem(title: "", action: #selector(handleOpenMicrophone), keyEquivalent: "")
    private let speechItem = NSMenuItem(title: "", action: #selector(handleOpenSpeech), keyEquivalent: "")

    private var languageMenuItems: [RecognitionLanguage: NSMenuItem] = [:]
    private let languageParent = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var targetLanguageMenuItems: [TargetOutputLanguage: NSMenuItem] = [:]
    private let targetLanguageParent = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let llmEnableItem = NSMenuItem(title: "", action: #selector(handleToggleLLM), keyEquivalent: "")
    private let inboxParent = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let recentSubmenu = NSMenu(title: "Inbox")
    private let settingsItem = NSMenuItem(title: "", action: #selector(handleOpenPreferences), keyEquivalent: ",")
    private let checkUpdatesItem = NSMenuItem(title: "", action: #selector(handleCheckForUpdates), keyEquivalent: "")
    private let aboutItem = NSMenuItem(title: "", action: #selector(handleOpenAbout), keyEquivalent: "")
    private let quitItem = NSMenuItem(title: "", action: #selector(handleQuit), keyEquivalent: "q")
    private var historyObserver: NSObjectProtocol?
    private var clipboardObserver: NSObjectProtocol?
    private var settingsObserver: NSObjectProtocol?

    private var currentStatus: Status = .idle
    private var missingAccessibility = false
    private var missingMicrophone = false
    private var missingSpeech = false
    private var lastNotice: String?
    private var noticeExpiryTask: Task<Void, Never>?
    private var recentMenuDirty = true
    private var pulseTimer: Timer?
    private var pulsePhase = false
    private var isDismantled = false

    public init(settings: AppSettings = .shared) {
        self.settings = settings
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        configureStatusItem()
        buildMenu()
        refreshMenuState()
        settingsObserver = NotificationCenter.default.addObserver(
            forName: .voiceInputSettingsDidChange,
            object: settings,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.recentMenuDirty = true
                self.refreshMenuState()
            }
        }
        historyObserver = NotificationCenter.default.addObserver(
            forName: .voiceInputHistoryDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.recentMenuDirty = true
            }
        }
        clipboardObserver = NotificationCenter.default.addObserver(
            forName: .voiceInputClipboardHistoryDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.recentMenuDirty = true
            }
        }
    }

    deinit {
        pulseTimer?.invalidate()
        noticeExpiryTask?.cancel()
        if let observer = settingsObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = historyObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if let observer = clipboardObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Cleanly tears down timers, observers, and the system status item on application termination.
    public func dismantle() {
        guard !isDismantled else { return }
        isDismantled = true
        pulseTimer?.invalidate()
        pulseTimer = nil
        noticeExpiryTask?.cancel()
        noticeExpiryTask = nil
        if let observer = settingsObserver {
            NotificationCenter.default.removeObserver(observer)
            settingsObserver = nil
        }
        if let observer = historyObserver {
            NotificationCenter.default.removeObserver(observer)
            historyObserver = nil
        }
        if let observer = clipboardObserver {
            NotificationCenter.default.removeObserver(observer)
            clipboardObserver = nil
        }
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    private func configureStatusItem() {
        updateIcon(for: .idle)
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
    }

    public func menuWillOpen(_ menu: NSMenu) {
        if recentMenuDirty {
            rebuildRecentMenu()
        }
        onMenuWillOpen?()
    }

    private func buildMenu() {
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)

        noticeMenuItem.target = self
        noticeMenuItem.isHidden = true
        menu.addItem(noticeMenuItem)

        dictationActionItem.target = self
        dictationActionItem.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: nil)
        menu.addItem(dictationActionItem)

        cancelDictationItem.target = self
        cancelDictationItem.image = NSImage(systemSymbolName: "xmark.circle", accessibilityDescription: nil)
        cancelDictationItem.isHidden = true
        menu.addItem(cancelDictationItem)

        accessibilityItem.target = self
        accessibilityItem.isHidden = true
        menu.addItem(accessibilityItem)

        microphoneItem.target = self
        microphoneItem.isHidden = true
        menu.addItem(microphoneItem)

        speechItem.target = self
        speechItem.isHidden = true
        menu.addItem(speechItem)

        menu.addItem(.separator())

        // 1. Recognition Language switcher
        languageParent.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        let languageSubmenu = NSMenu(title: "Language")
        languageSubmenu.autoenablesItems = false
        for lang in RecognitionLanguage.allCases {
            let item = NSMenuItem(title: lang.displayName, action: #selector(handleSelectLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = lang.rawValue
            languageSubmenu.addItem(item)
            languageMenuItems[lang] = item
        }
        languageParent.submenu = languageSubmenu
        menu.addItem(languageParent)

        // 1b. Target Output Language (Auto-Translate) switcher
        targetLanguageParent.image = NSImage(systemSymbolName: "character.book.closed", accessibilityDescription: nil)
        let targetSubmenu = NSMenu(title: "Output Language")
        targetSubmenu.autoenablesItems = false
        for target in TargetOutputLanguage.allCases {
            let item = NSMenuItem(title: target.localizedLabel, action: #selector(handleSelectTargetLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = target.rawValue
            targetSubmenu.addItem(item)
            targetLanguageMenuItems[target] = item
        }
        targetLanguageParent.submenu = targetSubmenu
        menu.addItem(targetLanguageParent)

        // 2. Direct 1-click AI Refinement toggle
        llmEnableItem.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        llmEnableItem.target = self
        menu.addItem(llmEnableItem)

        // 3. Direct Transcript Inbox & Clipboard submenu (click any item to copy immediately)
        inboxParent.image = NSImage(systemSymbolName: "tray.full", accessibilityDescription: nil)
        inboxParent.submenu = recentSubmenu
        menu.addItem(inboxParent)

        menu.addItem(.separator())

        // 4. Settings & Update Check
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        settingsItem.target = self
        menu.addItem(settingsItem)

        checkUpdatesItem.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        checkUpdatesItem.target = self
        menu.addItem(checkUpdatesItem)

        menu.addItem(.separator())

        aboutItem.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil)
        aboutItem.target = self
        menu.addItem(aboutItem)

        quitItem.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        quitItem.target = self
        menu.addItem(quitItem)
    }

    public func setStatus(_ status: Status) {
        currentStatus = status
        updateIcon(for: status)
        refreshMenuState()
    }

    public func setPermissionWarnings(accessibility: Bool, microphone: Bool, speech: Bool) {
        missingAccessibility = accessibility
        missingMicrophone = microphone
        missingSpeech = speech
        refreshMenuState()
    }

    public func setNotice(_ message: String?, autoClearAfter seconds: TimeInterval = 30.0) {
        noticeExpiryTask?.cancel()
        noticeExpiryTask = nil
        lastNotice = message
        refreshMenuState()
        if let msg = message, !msg.isEmpty, seconds > 0 {
            noticeExpiryTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                guard let self = self, !Task.isCancelled, self.lastNotice == msg else { return }
                self.lastNotice = nil
                self.refreshMenuState()
            }
        }
    }

    public func refreshMenuState() {
        let activeLang = settings.language
        let lockControls: Bool
        let isRecordingNow: Bool
        switch currentStatus {
        case .recording:
            lockControls = true
            isRecordingNow = true
        case .stopping, .refining:
            lockControls = true
            isRecordingNow = false
        case .idle, .missingPermission:
            lockControls = false
            isRecordingNow = false
        }

        for (lang, item) in languageMenuItems {
            item.state = (lang == activeLang) ? .on : .off
            item.isEnabled = !lockControls
        }

        let activeTarget = settings.targetOutputLanguage
        for (target, item) in targetLanguageMenuItems {
            item.title = target.localizedLabel
            item.state = (target == activeTarget) ? .on : .off
            item.isEnabled = !lockControls
        }

        let lang = settings.uiLanguage
        accessibilityItem.title = L10n.t("perm_ax_grant", lang: lang)
        microphoneItem.title = L10n.t("perm_mic_grant", lang: lang)
        speechItem.title = L10n.t("perm_sr_grant", lang: lang)
        languageParent.title = L10n.t("menu_rec_lang", lang: lang)
        targetLanguageParent.title = activeTarget == .sameAsSpoken
            ? L10n.t("menu_target_lang", lang: lang)
            : "\(L10n.t("menu_target_lang", lang: lang)) · \(activeTarget.localizedLabel)"
        inboxParent.title = L10n.t("menu_inbox", lang: lang)
        settingsItem.title = L10n.t("menu_settings", lang: lang)
        checkUpdatesItem.title = L10n.t("menu_check_updates", lang: lang)
        aboutItem.title = L10n.t("menu_about", lang: lang)
        quitItem.title = L10n.t("menu_quit", lang: lang)

        // Accessible pointer-driven dictation start/stop & cancel actions
        dictationActionItem.title = isRecordingNow
            ? L10n.t("menu_stop_dictation", lang: lang)
            : L10n.t("menu_start_dictation", lang: lang)
        dictationActionItem.isEnabled = isRecordingNow || (!lockControls && !missingMicrophone)
        cancelDictationItem.title = L10n.t("menu_cancel_dictation", lang: lang)
        cancelDictationItem.isHidden = !lockControls

        llmEnableItem.state = settings.llmEnabled ? .on : .off
        llmEnableItem.title = L10n.t("menu_ai_refine", lang: lang)
        llmEnableItem.isEnabled = !lockControls

        accessibilityItem.isHidden = !missingAccessibility
        microphoneItem.isHidden = !missingMicrophone
        speechItem.isHidden = !missingSpeech

        if let notice = lastNotice, !notice.isEmpty {
            noticeMenuItem.title = notice
            noticeMenuItem.isHidden = false
            noticeMenuItem.isEnabled = true
        } else {
            noticeMenuItem.isHidden = true
        }

        let engineLabel: String
        switch settings.asrEngine {
        case .localWhisper where settings.isLocalWhisperReady:
            engineLabel = L10n.t("eng_whisper", lang: lang)
        case .localQwen3 where LocalQwen3ASRService.isRuntimeInstalled:
            engineLabel = L10n.t("eng_local_qwen3", lang: lang)
        case .whisperAPI where settings.isWhisperASRConfigured:
            let preset = ASRProviderPreset.detect(from: settings.asrBaseURL)
            switch preset {
            case .dashScope: engineLabel = L10n.t("eng_qwen", lang: lang)
            case .siliconFlow: engineLabel = L10n.t("eng_sensevoice", lang: lang)
            case .groq: engineLabel = L10n.t("eng_groq", lang: lang)
            case .localWhisper: engineLabel = L10n.t("eng_lan", lang: lang)
            default: engineLabel = L10n.t("eng_cloud", lang: lang)
            }
        default:
            engineLabel = L10n.t("eng_apple", lang: lang)
        }

        let activeHotkey = settings.pushToTalkKey
        switch currentStatus {
        case .idle:
            statusMenuItem.title = "\(L10n.t("menu_hold", lang: lang)) \(activeHotkey.shortLabel) · \(engineLabel) (\(activeLang == .auto ? L10n.t("lang_auto", lang: lang) : activeLang.shortLabel))"
        case .recording(_, let handsFree):
            statusMenuItem.title = handsFree ? L10n.t("hud_badge_locked", lang: lang) : L10n.t("hud_listening", lang: lang)
        case .stopping:
            statusMenuItem.title = L10n.t("hud_transcribing", lang: lang)
        case .refining:
            statusMenuItem.title = L10n.t("hud_refining", lang: lang)
        case .missingPermission(let detail):
            statusMenuItem.title = detail
        }
    }

    private func updateIcon(for status: Status) {
        pulseTimer?.invalidate()
        pulseTimer = nil
        pulsePhase = false

        guard statusItem.button != nil else { return }
        let lang = settings.uiLanguage

        switch status {
        case .idle:
            applySymbol("mic.fill", description: L10n.t("a11y_menubar_idle", lang: lang))
        case .recording, .stopping:
            applySymbol("record.circle.fill", description: L10n.t("a11y_menubar_recording", lang: lang), paletteColors: [.systemRed])
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let timer = Timer(timeInterval: 0.55, repeats: true) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        self.pulsePhase.toggle()
                        let symbol = self.pulsePhase ? "waveform.circle.fill" : "record.circle.fill"
                        self.applySymbol(symbol, description: L10n.t("a11y_menubar_recording", lang: self.settings.uiLanguage), paletteColors: [.systemRed])
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
                pulseTimer = timer
            }
        case .refining:
            applySymbol("sparkles", description: L10n.t("a11y_menubar_refining", lang: lang), paletteColors: [.systemBlue])
        case .missingPermission:
            if missingMicrophone {
                applySymbol("mic.slash", description: L10n.t("a11y_menubar_permission", lang: lang), paletteColors: [.systemOrange])
            } else {
                // Two-layer SF Symbol palette: dark exclamation mark inside bright yellow warning triangle
                let darkGlyph = NSColor(srgbRed: 0.10, green: 0.08, blue: 0.06, alpha: 1.0)
                applySymbol(
                    "exclamationmark.triangle.fill",
                    description: L10n.t("a11y_menubar_permission", lang: lang),
                    paletteColors: [darkGlyph, .systemYellow]
                )
            }
        }
    }

    private func applySymbol(_ symbolName: String, description: String, paletteColors: [NSColor]? = nil) {
        guard let button = statusItem.button,
              let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: description) else {
            return
        }
        if let colors = paletteColors, !colors.isEmpty {
            let config = NSImage.SymbolConfiguration(paletteColors: colors)
            let tinted = image.withSymbolConfiguration(config) ?? image
            tinted.isTemplate = false
            button.image = tinted
            // Never override multi-layer palette rendering with a flat contentTintColor
            button.contentTintColor = (colors.count == 1) ? colors[0] : nil
        } else {
            image.isTemplate = true
            button.image = image
            button.contentTintColor = nil
        }
    }

    @objc private func handleDictationToggle() {
        if case .recording = currentStatus {
            onStopDictation?()
        } else {
            onStartDictation?()
        }
    }

    @objc private func handleCancelDictation() {
        onCancelDictation?()
    }

    @objc private func handleNoticeClicked() {
        setNotice(nil)
        onNoticeClicked?()
    }

    @objc private func handleOpenASRSettings() {
        onOpenASRSettings?()
    }

    @objc private func handleOpenPreferences() {
        onOpenPreferences?()
    }

    @objc private func handleOpenInbox() {
        onOpenInbox?()
    }

    @objc private func handleCheckForUpdates() {
        onCheckForUpdates?()
    }

    @objc private func handleSelectLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let lang = RecognitionLanguage(rawValue: raw) else { return }
        settings.language = lang
        refreshMenuState()
        onSelectLanguage?(lang)
    }

    @objc private func handleSelectTargetLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let target = TargetOutputLanguage(rawValue: raw) else { return }
        settings.targetOutputLanguage = target
        refreshMenuState()
        if target != .sameAsSpoken && !settings.isLLMConfigured {
            onOpenLLMSettings?()
        }
    }

    @objc private func handleToggleLLM() {
        let next = !settings.llmEnabled
        if next && !settings.isLLMConfigured {
            onOpenLLMSettings?()
            return
        }
        settings.llmEnabled = next
        refreshMenuState()
        onToggleLLM?(next)
    }

    @objc private func handleOpenAccessibility() {
        onOpenAccessibilitySettings?()
    }

    @objc private func handleOpenMicrophone() {
        onOpenMicrophoneSettings?()
    }

    @objc private func handleOpenSpeech() {
        onOpenSpeechSettings?()
    }

    @objc private func handleOpenAbout() {
        onOpenAbout?()
    }

    private func rebuildRecentMenu() {
        recentMenuDirty = false
        recentSubmenu.removeAllItems()
        let uiLang = settings.uiLanguage
        let recent = DictationHistoryStore.shared.recentRecords(limit: 12)
        if recent.isEmpty {
            let empty = NSMenuItem(title: L10n.t("menu_empty", lang: uiLang), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            recentSubmenu.addItem(empty)
        } else {
            for record in recent {
                let snippet = record.text.count > 44 ? String(record.text.prefix(44)) + "…" : record.text
                let item = NSMenuItem(title: snippet, action: #selector(handleCopyRecent(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = record.text
                item.toolTip = "\(record.engineLabel) · \(record.latencyMs) ms"
                recentSubmenu.addItem(item)
            }
        }

        let clipItems = ClipboardHistoryStore.shared.recentRecords(limit: 8)
        if !clipItems.isEmpty {
            recentSubmenu.addItem(.separator())
            let header = NSMenuItem(title: L10n.t("menu_clipboard_header", lang: uiLang), action: nil, keyEquivalent: "")
            header.isEnabled = false
            recentSubmenu.addItem(header)
            for clip in clipItems {
                let snippet = clip.text.count > 44 ? String(clip.text.prefix(44)) + "…" : clip.text
                let item = NSMenuItem(title: snippet, action: #selector(handleCopyRecent(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = clip.text
                item.toolTip = clip.sourceLabel
                recentSubmenu.addItem(item)
            }
        }

        recentSubmenu.addItem(.separator())
        let openInbox = NSMenuItem(title: L10n.t("menu_open_inbox", lang: uiLang), action: #selector(handleOpenInbox), keyEquivalent: "")
        openInbox.target = self
        recentSubmenu.addItem(openInbox)
    }

    @objc private func handleCopyRecent(_ sender: NSMenuItem) {
        guard let text = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        setNotice(L10n.t("menu_copied_recent", lang: settings.uiLanguage), autoClearAfter: 8.0)
    }

    @objc private func handleQuit() {
        onQuit?()
    }
}
