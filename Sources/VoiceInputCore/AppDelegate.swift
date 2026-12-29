import AppKit
import Foundation

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings.shared
    private let fnMonitor = FnKeyMonitor()
    private lazy var speechService = CompositeSpeechRecognizer(settings: settings)
    private let textInjector = TextInjector()
    private let llmRefiner = LLMRefiner()
    private let focusTracker = WorkspaceFocusTracker()

    private var hudPanel: FloatingHUDPanel!
    private var draftPanel: FloatingDraftPanel!
    private var menuBar: MenuBarController!
    private var sessionController: DictationSessionController!
    private var settingsWindowController: LLMSettingsWindowController?
    private var accessibilityPollTimer: Timer?
    private var accessibilityPollInterval: TimeInterval = 2.0
    private var settingsObserver: NSObjectProtocol?
    private var sleepObserver: NSObjectProtocol?
    private var sessionResignObserver: NSObjectProtocol?
    private var screenLockObserver: NSObjectProtocol?
    private var appActiveObserver: NSObjectProtocol?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        AppLogger.markLaunchAndCheckPreviousCrash()
        LocalCrashDiagnosticsSubscriber.shared.start()
        AppLogger.sweepOrphanedTempFiles()
        LocalWhisperService.reapOrphanedServer()
        LocalQwen3ASRService.reapOrphanedDaemon()

        setupHiddenEditMenu()

        hudPanel = FloatingHUDPanel()
        draftPanel = FloatingDraftPanel()
        menuBar = MenuBarController(settings: settings)
        sessionController = DictationSessionController(
            settings: settings,
            speechService: speechService,
            textInjector: textInjector,
            llmRefiner: llmRefiner,
            focusTracker: focusTracker,
            hud: hudPanel
        )

        bindCallbacks()
        registerLifecycleObservers()
        fnMonitor.setHotkey(settings.pushToTalkKey)
        startPermissionsAndMonitor()
        speechService.prewarm(language: settings.language)

        if AppLogger.previousSessionCrashed {
            menuBar.setNotice(L10n.t("status_crash_recovered"))
        } else if !settings.didShowAutoEnterOnboarding {
            settings.didShowAutoEnterOnboarding = true
            let welcome = L10n.t("onboard_first_launch")
            menuBar.setNotice(welcome)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard let self = self, case .idle = self.sessionController.state else { return }
                self.hudPanel.showTemporaryNotice(welcome, style: .info)
            }
        }

        settingsObserver = NotificationCenter.default.addObserver(
            forName: .voiceInputSettingsDidChange,
            object: settings,
            queue: .main
        ) { [weak self] note in
            let rawDomain = note.userInfo?[AppSettings.domainUserInfoKey] as? String
            let domain = rawDomain.flatMap(SettingsChangeDomain.init(rawValue:)) ?? .all
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.fnMonitor.setHotkey(self.settings.pushToTalkKey, customHotkey: self.settings.customHotkey)
                self.refreshPermissionWarnings()
                if domain == .engine || domain == .all {
                    self.speechService.prewarm(language: self.settings.language)
                }
            }
        }
    }

    public func applicationWillTerminate(_ notification: Notification) {
        if let observer = settingsObserver {
            NotificationCenter.default.removeObserver(observer)
            settingsObserver = nil
        }
        if let observer = sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            sleepObserver = nil
        }
        if let observer = sessionResignObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            sessionResignObserver = nil
        }
        if let observer = screenLockObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            screenLockObserver = nil
        }
        if let observer = appActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            appActiveObserver = nil
        }
        accessibilityPollTimer?.invalidate()
        accessibilityPollTimer = nil
        fnMonitor.stop()
        sessionController?.cancelAllSessions(preservePartialToHistory: true)
        DictationHistoryStore.shared.flush()
        ClipboardHistoryStore.shared.flush()
        PersonalVoiceProfileStore.shared.flush()
        speechService.shutdown()
        menuBar?.dismantle()
        AppLogger.markCleanShutdown()
    }

    private func registerLifecycleObservers() {
        let onSleepOrLock: @Sendable () -> Void = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.sessionController.cancelAllSessions(preservePartialToHistory: true)
                self.fnMonitor.resetState()
                self.llmRefiner.clearCache()
            }
        }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { _ in onSleepOrLock() }

        sessionResignObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in onSleepOrLock() }

        screenLockObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { _ in onSleepOrLock() }

        appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.recheckPermissionsAndTap()
            }
        }
    }

    private func recheckPermissionsAndTap() {
        if !fnMonitor.isTapActive && FnKeyMonitor.isAccessibilityGranted(prompt: false) {
            if fnMonitor.start() {
                accessibilityPollTimer?.invalidate()
                accessibilityPollTimer = nil
                accessibilityPollInterval = 2.0
            }
        }
        refreshPermissionWarnings()
    }

    /// Provides standard Edit shortcuts (Cmd+A/C/V/X/Z) in LSUIElement windows such as Settings.
    private func setupHiddenEditMenu() {
        let mainMenu = NSMenu()
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)
        NSApp.mainMenu = mainMenu
    }

    private func bindCallbacks() {
        fnMonitor.onFnDown = { [weak self] in
            self?.handleFnDownWithPermissionCheck(handsFreeLocked: false)
        }

        fnMonitor.onFnToggleLocked = { [weak self] in
            self?.handleFnDownWithPermissionCheck(handsFreeLocked: true)
        }

        fnMonitor.onFnUp = { [weak self] in
            _ = self?.sessionController.handleFnUp()
        }

        fnMonitor.onFnCancel = { [weak self] in
            self?.sessionController.handleFnCancel()
        }

        fnMonitor.onEscapePressed = { [weak self] in
            self?.sessionController.handleUserEscapeCancel()
        }

        fnMonitor.onTabPressed = { [weak self] in
            self?.sessionController.handleTabToggleCommandMode()
        }

        fnMonitor.onTapStatusChanged = { [weak self] active in
            guard let self = self else { return }
            if !active {
                self.startAccessibilityPolling()
            }
            self.refreshPermissionWarnings()
        }

        speechService.onEngineFallback = { [weak self] requested, actual in
            guard let self = self else { return }
            let msg = String(format: L10n.t("status_fallback_fmt"), requested.shortLabel, actual.shortLabel)
            self.menuBar.setNotice(msg, autoClearAfter: 12.0)
        }

        sessionController.onStatusMessage = { [weak self] message in
            self?.menuBar.setNotice(message)
        }

        sessionController.onStateChanged = { [weak self] state in
            self?.syncMenuBarStatus(for: state)
        }

        sessionController.onDraftFallbackWithScreen = { [weak self] text, notice, screenFrame in
            self?.draftPanel.show(text: text, notice: notice, targetScreenFrame: screenFrame)
        }

        menuBar.onStartDictation = { [weak self] in
            self?.handleFnDownWithPermissionCheck(handsFreeLocked: true)
        }

        menuBar.onStopDictation = { [weak self] in
            _ = self?.sessionController.handleFnUp()
        }

        menuBar.onCancelDictation = { [weak self] in
            self?.sessionController.cancelAllSessions(preservePartialToHistory: false)
            self?.fnMonitor.resetState()
        }

        menuBar.onNoticeClicked = { [weak self] in
            self?.openSettings(pane: .history)
        }

        menuBar.onOpenLLMSettings = { [weak self] in
            self?.openSettings(pane: .llm)
        }

        menuBar.onOpenASRSettings = { [weak self] in
            self?.openSettings(pane: .speech)
        }

        menuBar.onOpenPreferences = { [weak self] in
            self?.openSettings(pane: .general)
        }

        menuBar.onOpenInbox = { [weak self] in
            self?.openSettings(pane: .history)
        }

        menuBar.onCheckForUpdates = { [weak self] in
            self?.runUpdateCheck()
        }

        menuBar.onSelectHotkey = { [weak self] key in
            self?.fnMonitor.setHotkey(key)
        }

        menuBar.onOpenAccessibilitySettings = { [weak self] in
            self?.openPrivacySettings(anchor: "Privacy_Accessibility", promptAccessibility: true)
        }

        menuBar.onOpenMicrophoneSettings = { [weak self] in
            self?.openPrivacySettings(anchor: "Privacy_Microphone", promptAccessibility: false)
        }

        menuBar.onOpenSpeechSettings = { [weak self] in
            self?.openPrivacySettings(anchor: "Privacy_SpeechRecognition", promptAccessibility: false)
        }

        menuBar.onMenuWillOpen = { [weak self] in
            guard let self = self else { return }
            if !self.fnMonitor.isTapActive && FnKeyMonitor.isAccessibilityGranted(prompt: false) {
                _ = self.fnMonitor.start()
            }
            self.refreshPermissionWarnings()
        }

        menuBar.onOpenAbout = { [weak self] in
            self?.showAboutPanel()
        }

        menuBar.onQuit = {
            NSApp.terminate(nil)
        }
    }

    private func startPermissionsAndMonitor() {
        tryStartFnMonitor(promptIfNeeded: true)
        refreshPermissionWarnings()

        let states = SpeechRecognizerService.currentPermissionStates()
        if states.microphone == .notDetermined || states.speech == .notDetermined {
            Task { @MainActor [weak self] in
                _ = await SpeechRecognizerService.requestPermissions()
                self?.refreshPermissionWarnings()
            }
        }
    }

    private func refreshPermissionWarnings() {
        let usingNonApple = settings.isUsingNonAppleASR
        let states = SpeechRecognizerService.currentPermissionStates()
        let axMissing = !FnKeyMonitor.isAccessibilityGranted(prompt: false)
        let tapInactive = !fnMonitor.isTapActive
        let micMissing = states.microphone != .authorized
        let speechMissing = !usingNonApple && states.speech != .authorized

        menuBar.setPermissionWarnings(
            accessibility: axMissing || tapInactive,
            microphone: micMissing,
            speech: speechMissing
        )

        if case .idle = sessionController.state {
            if axMissing {
                menuBar.setStatus(.missingPermission(L10n.t("perm_ax_needed")))
            } else if tapInactive {
                menuBar.setStatus(.missingPermission(L10n.t("perm_tap_inactive")))
            } else if micMissing {
                menuBar.setStatus(.missingPermission(L10n.t("perm_mic_needed")))
            } else if speechMissing {
                menuBar.setStatus(.missingPermission(L10n.t("perm_sr_needed")))
            } else {
                menuBar.setStatus(.idle)
            }
        }
    }

    private func tryStartFnMonitor(promptIfNeeded: Bool) {
        let trusted = FnKeyMonitor.isAccessibilityGranted(prompt: promptIfNeeded)
        if trusted && fnMonitor.start() {
            accessibilityPollTimer?.invalidate()
            accessibilityPollTimer = nil
            accessibilityPollInterval = 2.0
            refreshPermissionWarnings()
        } else {
            refreshPermissionWarnings()
            startAccessibilityPolling()
        }
    }

    /// Exponential backoff (2s → 4s → 8s → 15s cap) avoids endless 2s polling when user declines Accessibility.
    private func startAccessibilityPolling() {
        guard accessibilityPollTimer == nil else { return }
        scheduleNextAccessibilityPoll()
    }

    private func scheduleNextAccessibilityPoll() {
        accessibilityPollTimer?.invalidate()
        let delay = accessibilityPollInterval
        accessibilityPollTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.accessibilityPollTimer = nil
                if FnKeyMonitor.isAccessibilityGranted(prompt: false), self.fnMonitor.start() {
                    self.accessibilityPollInterval = 2.0
                    self.refreshPermissionWarnings()
                } else {
                    self.accessibilityPollInterval = min(15.0, self.accessibilityPollInterval * 2.0)
                    self.scheduleNextAccessibilityPoll()
                }
            }
        }
    }

    private func openPrivacySettings(anchor: String, promptAccessibility: Bool) {
        if promptAccessibility {
            _ = FnKeyMonitor.isAccessibilityGranted(prompt: true)
            accessibilityPollInterval = 2.0
            startAccessibilityPolling()
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func openSettings(pane: LLMSettingsWindowController.Pane) {
        if settingsWindowController == nil {
            let controller = LLMSettingsWindowController(settings: settings, refiner: llmRefiner)
            controller.onSelectHotkey = { [weak self] key in
                self?.fnMonitor.setHotkey(key)
            }
            controller.onOpenPrivacy = { [weak self] anchor, promptAX in
                self?.openPrivacySettings(anchor: anchor, promptAccessibility: promptAX)
            }
            controller.onPermissionsRefreshed = { [weak self] in
                self?.recheckPermissionsAndTap()
            }
            controller.onWindowClosed = { [weak self] in
                self?.settingsWindowController = nil
            }
            settingsWindowController = controller
        }
        settingsWindowController?.showWindowAndFocus(pane: pane)
    }

    private func runUpdateCheck() {
        hudPanel.showTemporaryNotice(L10n.t("checking_updates"), style: .info)
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            let status = await UpdateChecker.shared.checkForUpdates()
            switch status {
            case .upToDate(let current, let commit):
                self.hudPanel.showTemporarySuccess("\(L10n.t("up_to_date")) (v\(current) · \(commit))")
            case .updateAvailable(let latest, let remoteCommit, let url, _):
                NSApp.activate(ignoringOtherApps: true)
                let alert = NSAlert()
                let remoteSuffix = remoteCommit.map { " (\($0))" } ?? ""
                alert.messageText = "\(L10n.t("brand_name")) v\(latest)\(remoteSuffix) · \(L10n.t("update_avail_title"))"
                alert.informativeText = "\(UpdateChecker.versionWithCommit) → v\(latest)\(remoteSuffix)\n\n\(L10n.t("update_ax_hint"))"
                alert.addButton(withTitle: L10n.t("open_release"))
                alert.addButton(withTitle: L10n.t("btn_copy_cli_update"))
                alert.addButton(withTitle: L10n.t("btn_later"))
                let response = alert.runModal()
                if response == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(url)
                } else if response == .alertSecondButtonReturn {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("curl -fsSL https://raw.githubusercontent.com/acshameless/voice/main/install.sh | bash", forType: .string)
                    self.hudPanel.showTemporarySuccess(L10n.t("menu_copied_recent"))
                }
            case .failed(let msg):
                self.hudPanel.showTemporaryNotice(msg, style: .error)
            default:
                break
            }
        }
    }

    private func showAboutPanel() {
        NSApp.activate(ignoringOtherApps: true)
        let credits = NSAttributedString(
            string: "\(L10n.t("brand_name")) · \(UpdateChecker.versionWithCommit)\n\(L10n.t("brand_sub"))\n\nhttps://voice.shameless.top\nhttps://github.com/acshameless/voice",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: L10n.t("brand_name"),
            .applicationVersion: UpdateChecker.versionWithCommit,
            .credits: credits
        ])
    }

    private func handleFnDownWithPermissionCheck(handsFreeLocked: Bool = false) {
        let usingNonApple = settings.isUsingNonAppleASR
        let states = SpeechRecognizerService.currentPermissionStates()

        if states.microphone == .notDetermined || (!usingNonApple && states.speech == .notDetermined) {
            NSApp.activate(ignoringOtherApps: true)
            Task { @MainActor [weak self] in
                _ = await SpeechRecognizerService.requestPermissions()
                self?.refreshPermissionWarnings()
            }
            return
        }

        if states.microphone == .denied {
            refreshPermissionWarnings()
            let msg = L10n.t("perm_mic_denied")
            menuBar.setNotice(msg)
            hudPanel.showTemporaryNotice(msg, style: .error)
            return
        }

        if !usingNonApple && states.speech == .denied {
            refreshPermissionWarnings()
            let msg = L10n.t("perm_sr_denied")
            menuBar.setNotice(msg)
            hudPanel.showTemporaryNotice(msg, style: .error)
            return
        }

        if handsFreeLocked {
            sessionController.handleFnToggleLocked()
        } else {
            sessionController.handleFnDown()
        }
    }

    private func syncMenuBarStatus(for state: DictationSessionController.SessionState) {
        switch state {
        case .idle:
            refreshPermissionWarnings()
        case .recording(_, let language):
            menuBar.setStatus(.recording(language: language))
        case .stopping:
            menuBar.setStatus(.stopping)
        case .refining:
            menuBar.setStatus(.refining)
        }
    }
}
