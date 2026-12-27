import AppKit
import ApplicationServices
import Carbon
import Foundation

@MainActor
public protocol HUDPresenting: AnyObject {
    func showRecording(placeholder: String)
    func updateAudioLevel(_ normalizedRMS: Double)
    func updateTranscript(_ text: String)
    func updateStreamingTranscript(stablePrefix: String, partialTail: String)
    func showCommandMode(selectedCharCount: Int)
    func showRefining()
    func showTemporarySuccess(_ message: String)
    func showTemporaryNotice(_ message: String)
    func hide(completion: (() -> Void)?)
}

public extension HUDPresenting {
    func updateStreamingTranscript(stablePrefix: String, partialTail: String) {
        updateTranscript(stablePrefix + partialTail)
    }
    func showCommandMode(selectedCharCount: Int) {}
}

/// Snapshot of the focused window (AXUIElement + title) to detect window, browser-tab,
/// or chat-channel switches within the same application PID.
public struct WindowFocusSignature {
    public let windowElement: AXUIElement?
    public let windowTitle: String?

    public init(windowElement: AXUIElement?, windowTitle: String?) {
        self.windowElement = windowElement
        self.windowTitle = windowTitle
    }

    public func matches(_ other: WindowFocusSignature) -> Bool {
        if let a = windowElement, let b = other.windowElement, !CFEqual(a, b) {
            return false
        }
        if let t1 = windowTitle, !t1.isEmpty,
           let t2 = other.windowTitle, !t2.isEmpty,
           t1 != t2 {
            return false
        }
        return true
    }
}

@MainActor
public protocol FocusTracking: AnyObject {
    var onFrontmostAppChanged: ((pid_t?) -> Void)? { get set }
    func currentFrontmostAppPID() -> pid_t?
    func hasEditableTextInputFocus() -> Bool
    func isSecureOrBlockedInputContext() -> Bool
    func readSelectedText() -> String?
    func captureSelectedTextViaCopy() async -> String?
    func currentWindowFocusSignature(forPID pid: pid_t) -> WindowFocusSignature?
}

public extension FocusTracking {
    func hasEditableTextInputFocus() -> Bool { true }
    func isSecureOrBlockedInputContext() -> Bool { false }
    func readSelectedText() -> String? { nil }
    func captureSelectedTextViaCopy() async -> String? { readSelectedText() }
    func currentWindowFocusSignature(forPID pid: pid_t) -> WindowFocusSignature? { nil }
}

@MainActor
public final class WorkspaceFocusTracker: FocusTracking {
    public var onFrontmostAppChanged: ((pid_t?) -> Void)?
    private var observer: NSObjectProtocol?

    public init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier
            Task { @MainActor [weak self] in
                self?.onFrontmostAppChanged?(pid)
            }
        }
    }

    deinit {
        if let observer = observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    public func currentFrontmostAppPID() -> pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    private static let blockedCredentialBundleIDs: Set<String> = [
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc",
        "com.dashlane.Dashlane",
        "com.lastpass.LastPass",
        "in.sinew.Enpass-Desktop"
    ]

    /// Hard privacy guard: blocks dictation & injection inside macOS Secure Event Input,
    /// AXSecureTextField password boxes, and known credential manager apps.
    public func isSecureOrBlockedInputContext() -> Bool {
        if IsSecureEventInputEnabled() {
            return true
        }
        if let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           Self.blockedCredentialBundleIDs.contains(bundleID) {
            return true
        }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
           let focusedRef = focusedRef {
            let element = focusedRef as! AXUIElement
            var subroleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success,
               let subrole = subroleRef as? String,
               subrole == (kAXSecureTextFieldSubrole as String) {
                return true
            }
        }
        return false
    }

    /// Only returns `false` when macOS Accessibility explicitly reports a focused non-text control
    /// (e.g. a Button, Menu, Outline/Finder list, Image). If an app (such as Electron/Chrome/IDE/Terminal)
    /// does not expose AX focus or returns a generic container, returns `true` so direct paste always works.
    public func hasEditableTextInputFocus() -> Bool {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focusedRef = focusedRef else {
            return true
        }
        let element = focusedRef as! AXUIElement

        var valueSettable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &valueSettable) == .success,
           valueSettable.boolValue {
            return true
        }
        var rangeSettable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(element, kAXSelectedTextRangeAttribute as CFString, &rangeSettable) == .success,
           rangeSettable.boolValue {
            return true
        }

        var roleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
           let role = roleRef as? String {
            let strictlyNonTextRoles: Set<String> = [
                kAXButtonRole as String,
                kAXImageRole as String,
                kAXToolbarRole as String,
                kAXMenuBarRole as String,
                kAXMenuRole as String,
                kAXOutlineRole as String,
                kAXTableRole as String,
                kAXListRole as String,
                kAXCheckBoxRole as String,
                kAXRadioButtonRole as String,
                kAXPopUpButtonRole as String,
                kAXSliderRole as String,
                kAXTabGroupRole as String
            ]
            if strictlyNonTextRoles.contains(role) {
                return false
            }
        }

        return true
    }

    /// Reads the currently highlighted text in the focused application via Accessibility API
    /// (zero clipboard side effects) to power Feature #5 Voice Command Mode.
    public func readSelectedText() -> String? {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focusedRef = focusedRef else {
            return nil
        }
        let element = focusedRef as! AXUIElement
        var selectedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selectedRef) == .success,
              let text = selectedRef as? String else {
            return nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= 2 ? trimmed : nil
    }

    /// Universal selected-text reader for Chrome, Electron (Cursor/VS Code/Slack), WeChat, and WebViews
    /// where `kAXSelectedTextAttribute` often returns empty. Tries AX first, then safely snapshots
    /// clipboard, posts a synthetic Cmd+C (tagged so FnKeyMonitor ignores it), reads the copied selection,
    /// and restores the previous clipboard immediately.
    public func captureSelectedTextViaCopy() async -> String? {
        if let axText = readSelectedText() {
            return axText
        }

        let pb = NSPasteboard.general
        let savedString = pb.string(forType: .string)
        let beforeCount = pb.changeCount

        let source = CGEventSource(stateID: .privateState)
        let cKeyCode = CGKeyCode(kVK_ANSI_C)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: cKeyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: cKeyCode, keyDown: false) else {
            return nil
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.setIntegerValueField(.eventSourceUserData, value: VoiceInputEventMarker.syntheticEventTag)
        up.setIntegerValueField(.eventSourceUserData, value: VoiceInputEventMarker.syntheticEventTag)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)

        // Wait up to 90ms (polling every 15ms) for target app to populate pasteboard
        var captured: String?
        for _ in 0..<6 {
            try? await Task.sleep(nanoseconds: 15_000_000)
            if pb.changeCount != beforeCount {
                captured = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }

        // Restore previous clipboard text so Command Mode never loses user's clipboard
        if pb.changeCount != beforeCount {
            pb.clearContents()
            if let prev = savedString {
                pb.setString(prev, forType: .string)
            }
        }

        if let text = captured, text.count >= 2 {
            return text
        }
        return nil
    }

    /// Captures the focused AX window element and title for the given app PID so switching
    /// windows, browser tabs, or chat channels inside the same app is detected before pasting.
    public func currentWindowFocusSignature(forPID pid: pid_t) -> WindowFocusSignature? {
        let appElement = AXUIElementCreateApplication(pid)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let winRef = winRef else {
            return nil
        }
        let windowElement = winRef as! AXUIElement
        var titleRef: CFTypeRef?
        var title: String?
        if AXUIElementCopyAttributeValue(windowElement, kAXTitleAttribute as CFString, &titleRef) == .success,
           let str = titleRef as? String {
            title = str
        }
        return WindowFocusSignature(windowElement: windowElement, windowTitle: title)
    }
}

/// Coordinates concurrent dictation sessions with strict per-session focus binding (including A->B->A),
/// idempotent stopping, serialized text injection, and non-blocking multi-app recording.
@MainActor
public final class DictationSessionController {
    public enum SessionState: Equatable {
        case idle
        case recording(sessionID: UInt64, language: RecognitionLanguage)
        case stopping(sessionID: UInt64)
        case refining(sessionID: UInt64)
    }

    private enum SessionStage {
        case recording
        case stopping
        case refining
    }

    private struct TrackedSession {
        let sessionID: UInt64
        let targetAppPID: pid_t
        let targetWindowSignature: WindowFocusSignature?
        let language: RecognitionLanguage
        var selectedText: String? = nil
        var isCommandMode: Bool = false
        var focusChanged: Bool = false
        var peakRMS: Double = 0.0
        var stage: SessionStage = .recording
        var task: Task<Void, Never>?
    }

    public var onStatusMessage: ((String?) -> Void)?
    public var onStateChanged: ((SessionState) -> Void)?
    public var onDraftFallback: ((String, String) -> Void)?

    public private(set) var state: SessionState = .idle {
        didSet {
            if oldValue != state {
                onStateChanged?(state)
            }
        }
    }

    /// Number of currently active or in-flight background dictation sessions.
    public var activeSessionCount: Int { inFlightSessions.count }

    private let settings: AppSettings
    private let speechService: SpeechRecognizing
    private let textInjector: TextInjecting
    private let llmRefiner: LLMRefining
    private let focusTracker: FocusTracking
    private let hud: HUDPresenting

    private var activeRecordingID: UInt64?
    private var inFlightSessions: [UInt64: TrackedSession] = [:]
    private var isInjecting = false
    private let transcriptState = TranscriptStateManager()

    public init(
        settings: AppSettings,
        speechService: SpeechRecognizing,
        textInjector: TextInjecting,
        llmRefiner: LLMRefining,
        focusTracker: FocusTracking,
        hud: HUDPresenting
    ) {
        self.settings = settings
        self.speechService = speechService
        self.textInjector = textInjector
        self.llmRefiner = llmRefiner
        self.focusTracker = focusTracker
        self.hud = hud

        bindCallbacks()
    }

    private func bindCallbacks() {
        focusTracker.onFrontmostAppChanged = { [weak self] newPID in
            guard let self = self, !self.inFlightSessions.isEmpty else { return }
            // Latch focus loss independently for every in-flight session whose bound app changed
            for (id, session) in self.inFlightSessions {
                if newPID != session.targetAppPID {
                    self.inFlightSessions[id]?.focusChanged = true
                }
            }
        }

        speechService.onPartialResult = { [weak self] sessionID, text in
            Task { @MainActor [weak self] in
                guard let self = self, self.activeRecordingID == sessionID else { return }
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if self.inFlightSessions[sessionID]?.isCommandMode == true {
                    guard !trimmed.isEmpty else { return }
                    self.hud.updateTranscript("✦ \(trimmed)")
                } else if let snap = self.transcriptState.acceptPartial(sessionId: sessionID, hypothesis: trimmed) {
                    self.hud.updateStreamingTranscript(stablePrefix: snap.stablePrefix, partialTail: snap.partialTail)
                } else {
                    self.hud.updateTranscript(text)
                }
            }
        }

        speechService.onAudioLevel = { [weak self] sessionID, level in
            Task { @MainActor [weak self] in
                guard let self = self, self.activeRecordingID == sessionID else { return }
                if let currentPeak = self.inFlightSessions[sessionID]?.peakRMS, level > currentPeak {
                    self.inFlightSessions[sessionID]?.peakRMS = level
                }
                self.hud.updateAudioLevel(level)
            }
        }

        speechService.onError = { [weak self] sessionID, error in
            Task { @MainActor [weak self] in
                guard let self = self, let session = self.inFlightSessions[sessionID] else { return }
                guard session.stage == .recording || session.stage == .stopping else { return }
                NSLog("VoiceInput speech error (session \(sessionID)): \(error.localizedDescription)")
                self.speechService.cancelRecording(sessionID: sessionID)
                self.onStatusMessage?("Speech error: \(error.localizedDescription)")
                if self.activeRecordingID == nil || self.activeRecordingID == sessionID {
                    self.hud.showTemporaryNotice("Speech error")
                }
                self.removeSession(sessionID)
            }
        }
    }

    public func handleFnDown() {
        startNewSession(handsFreeLocked: false)
    }

    public func handleFnToggleLocked() {
        startNewSession(handsFreeLocked: true)
    }

    private var isCapturingCommandSelection = false

    /// Voice Command Mode: Press Tab during recording to toggle AI Rewrite on highlighted text.
    /// Uses AX first, then falls back to universal synthetic Cmd+C so Chrome/Electron/WeChat all work.
    public func handleTabToggleCommandMode() {
        guard let sessionID = activeRecordingID,
              let current = inFlightSessions[sessionID],
              !isCapturingCommandSelection else { return }

        if current.isCommandMode {
            inFlightSessions[sessionID]?.isCommandMode = false
            hud.updateTranscript(L10n.t("hud_listening"))
            return
        }

        if let existing = current.selectedText, !existing.isEmpty {
            inFlightSessions[sessionID]?.isCommandMode = true
            hud.showCommandMode(selectedCharCount: existing.count)
            return
        }

        isCapturingCommandSelection = true
        Task { @MainActor [weak self] in
            defer { self?.isCapturingCommandSelection = false }
            guard let self = self, self.activeRecordingID == sessionID else { return }
            let captured = await self.focusTracker.captureSelectedTextViaCopy()
            guard self.activeRecordingID == sessionID else { return }
            guard let selected = captured, !selected.isEmpty else {
                self.hud.updateTranscript(L10n.t("hud_no_selection"))
                return
            }
            self.inFlightSessions[sessionID]?.selectedText = selected
            self.inFlightSessions[sessionID]?.isCommandMode = true
            self.hud.showCommandMode(selectedCharCount: selected.count)
        }
    }

    private func startNewSession(handsFreeLocked: Bool) {
        // Allow starting a brand-new recording even while prior session(s) are still transcribing or refining!
        guard activeRecordingID == nil else { return }

        // P0 Privacy Guard: refuse recording in password fields or credential managers with zero caching
        if focusTracker.isSecureOrBlockedInputContext() {
            let msg = L10n.t("hud_secure_blocked")
            onStatusMessage?(msg)
            hud.showTemporaryNotice(msg)
            return
        }

        // Fail-closed: require a known frontmost application PID to bind focus
        guard let frontmostPID = focusTracker.currentFrontmostAppPID() else {
            onStatusMessage?("No focused target app detected")
            hud.showTemporaryNotice("No target app")
            return
        }

        let language = settings.language
        let selectedText = focusTracker.readSelectedText()
        let windowSignature = focusTracker.currentWindowFocusSignature(forPID: frontmostPID)

        do {
            let sessionID = try speechService.startRecording(language: language)
            inFlightSessions[sessionID] = TrackedSession(
                sessionID: sessionID,
                targetAppPID: frontmostPID,
                targetWindowSignature: windowSignature,
                language: language,
                selectedText: selectedText,
                stage: .recording
            )
            activeRecordingID = sessionID
            transcriptState.startSession(sessionID)
            onStatusMessage?(nil)
            refreshDerivedState()
            let placeholder: String
            if handsFreeLocked {
                placeholder = L10n.t("hud_locked")
            } else if selectedText != nil {
                placeholder = L10n.t("hud_tab_hint")
            } else if inFlightSessions.count > 1 {
                placeholder = "\(L10n.t("hud_listening")) (×\(inFlightSessions.count))"
            } else {
                placeholder = L10n.t("hud_listening")
            }
            if settings.soundFeedbackEnabled, let sound = NSSound(named: NSSound.Name("Pop")) {
                sound.volume = 0.12
                sound.play()
            }
            hud.showRecording(placeholder: placeholder)
        } catch {
            NSLog("VoiceInput failed to start recording: \(error.localizedDescription)")
            onStatusMessage?(error.localizedDescription)
            hud.showTemporaryNotice(error.localizedDescription)
            refreshDerivedState()
        }
    }

    @discardableResult
    public func handleFnUp() -> Task<Void, Never>? {
        guard let sessionID = activeRecordingID,
              var session = inFlightSessions[sessionID] else { return nil }

        // Synchronously release the mic recording slot so the user can immediately start
        // a concurrent dictation in this app or another app while this one transcribes/refines.
        let stopStartTime = CFAbsoluteTimeGetCurrent()
        activeRecordingID = nil
        session.stage = .stopping
        inFlightSessions[sessionID] = session
        refreshDerivedState()

        if settings.isUsingNonAppleASR {
            hud.updateTranscript(L10n.t("hud_transcribing"))
        }

        let task = Task { @MainActor [weak self] in
            guard let self = self else { return }
            let outcome = await self.speechService.stopRecording(sessionID: sessionID)

            // Verify session was not cancelled while awaiting
            guard !Task.isCancelled, self.inFlightSessions[sessionID] != nil else {
                return
            }

            let rawText = outcome.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawText.isEmpty else {
                if self.activeRecordingID == nil && self.inFlightSessions.count <= 1 {
                    self.hud.hide(completion: nil)
                }
                self.removeSession(sessionID)
                return
            }

            if outcome.timedOut {
                NSLog("VoiceInput: Final speech result timed out; using latest partial transcript.")
            }

            var finalText = rawText
            var llmSucceeded = false
            let isCommandMode = self.inFlightSessions[sessionID]?.isCommandMode ?? false
            let selectedForCommand = self.inFlightSessions[sessionID]?.selectedText

            if isCommandMode, let selected = selectedForCommand, !selected.isEmpty {
                guard self.settings.isLLMConfigured else {
                    self.onStatusMessage?("指令模式需先配置 AI 大模型 API")
                    if self.activeRecordingID == nil {
                        self.hud.showTemporaryNotice("请先在设置 → AI 精修配置大模型 API")
                    }
                    self.removeSession(sessionID)
                    return
                }
                self.inFlightSessions[sessionID]?.stage = .refining
                self.refreshDerivedState()
                if self.activeRecordingID == nil {
                    self.hud.showRefining()
                }
                let config = self.settings.llmConfiguration
                do {
                    finalText = try await self.llmRefiner.executeVoiceCommand(
                        instruction: rawText,
                        selectedText: selected,
                        configuration: config
                    )
                    llmSucceeded = true
                } catch {
                    guard !Task.isCancelled, self.inFlightSessions[sessionID] != nil else { return }
                    NSLog("VoiceInput Voice Command failed: \(error.localizedDescription)")
                    self.onStatusMessage?("指令执行失败：\(error.localizedDescription)")
                    if self.activeRecordingID == nil {
                        self.hud.showTemporaryNotice("指令执行失败")
                    }
                    self.removeSession(sessionID)
                    return
                }
                guard !Task.isCancelled, self.inFlightSessions[sessionID] != nil else { return }
            } else if self.settings.shouldUseLLM || (self.settings.targetOutputLanguage != .sameAsSpoken && self.settings.isLLMConfigured) {
                self.inFlightSessions[sessionID]?.stage = .refining
                self.refreshDerivedState()
                if self.activeRecordingID == nil {
                    self.hud.showRefining()
                }

                let config = self.settings.llmConfiguration
                let targetLang = self.settings.targetOutputLanguage
                do {
                    finalText = try await self.llmRefiner.refine(
                        text: rawText,
                        configuration: config,
                        targetOutputLanguage: targetLang
                    )
                    llmSucceeded = true
                } catch {
                    // Check cancellation & session identity FIRST so stale cancelled LLM errors
                    // never pollute a newer session's menu notice
                    guard !Task.isCancelled, self.inFlightSessions[sessionID] != nil else {
                        return
                    }
                    NSLog("VoiceInput LLM refinement failed (falling back to raw text): \(error.localizedDescription)")
                    self.onStatusMessage?("LLM failed; injected raw text")
                    finalText = rawText
                }

                // Re-verify session identity after LLM await
                guard !Task.isCancelled, self.inFlightSessions[sessionID] != nil else {
                    return
                }
            }

            let capturedTargetPID = self.inFlightSessions[sessionID]?.targetAppPID
            let targetAppInfo = AppProfileRuleEngine.appInfo(forPID: capturedTargetPID)

            // Apply zero-latency local phonetic term fixer + deterministic technical unit normalizer;
            // only apply SmartPunctuator when LLM didn't already punctuate, punctuation is enabled,
            // and target is not a Terminal/IDE.
            if !isCommandMode {
                finalText = LLMRefiner.applyInstantTermCorrections(finalText)
                finalText = UnitNormalizer.normalize(finalText)
                if !llmSucceeded && self.settings.smartPunctuationEnabled && targetAppInfo.category != .terminalOrIDE {
                    finalText = SmartPunctuator.punctuate(finalText)
                }
            }
            _ = self.transcriptState.commitFinal(sessionId: sessionID, text: finalText)
            let peakRMS = self.inFlightSessions[sessionID]?.peakRMS ?? 0.0
            let sessionLang = self.inFlightSessions[sessionID]?.language ?? self.settings.language
            let tone = DetectedTone.infer(text: finalText, peakRMS: peakRMS)
            PersonalVoiceProfileStore.shared.learn(from: finalText)

            let latencyMs = Int((CFAbsoluteTimeGetCurrent() - stopStartTime) * 1000)
            let langWithTone = "\(sessionLang.shortLabel) · \(tone.rawValue)"

            // Focus validator (fail-closed: checks PID, A->B->A latch, AND focused AX window/title)
            let validateFocus: @MainActor () -> Bool = { [weak self] in
                guard let self = self,
                      let current = self.inFlightSessions[sessionID],
                      !current.focusChanged,
                      let activePID = self.focusTracker.currentFrontmostAppPID(),
                      activePID == current.targetAppPID else {
                    return false
                }
                if let expectedWin = current.targetWindowSignature,
                   let currentWin = self.focusTracker.currentWindowFocusSignature(forPID: activePID),
                   !expectedWin.matches(currentWin) {
                    return false
                }
                return true
            }

            guard validateFocus() else {
                NSLog("VoiceInput: Focus changed during dictation \(sessionID); saving to Draft Pad & clipboard.")
                DictationHistoryStore.shared.append(
                    text: finalText,
                    rawText: rawText,
                    sourceAppName: targetAppInfo.name,
                    engineLabel: self.settings.asrEngine.shortLabel,
                    languageLabel: langWithTone,
                    latencyMs: latencyMs
                )
                if self.settings.captureSystemClipboardHistory {
                    ClipboardHistoryStore.shared.captureCurrentSystemClipboard(sourceLabel: "Previous Clipboard")
                }
                ClipboardHistoryStore.shared.append(text: finalText, sourceLabel: targetAppInfo.name ?? "VoiceInput")
                if !self.isInjecting {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(finalText, forType: .string)
                }
                self.onStatusMessage?("Focus changed — saved to 青竹传音笺")
                if self.activeRecordingID == nil {
                    self.hud.showTemporaryNotice("Focus changed — cancelled")
                }
                self.onDraftFallback?(finalText, "窗口已切换，已存传音笺并复制")
                self.removeSession(sessionID)
                return
            }

            let isOwnApp = (capturedTargetPID == ProcessInfo.processInfo.processIdentifier)
            guard !isOwnApp && self.focusTracker.hasEditableTextInputFocus() else {
                NSLog("VoiceInput: Own app or non-text focus; copied transcript to clipboard only.")
                DictationHistoryStore.shared.append(
                    text: finalText,
                    rawText: rawText,
                    sourceAppName: targetAppInfo.name,
                    engineLabel: self.settings.asrEngine.shortLabel,
                    languageLabel: langWithTone,
                    latencyMs: latencyMs
                )
                if self.settings.captureSystemClipboardHistory {
                    ClipboardHistoryStore.shared.captureCurrentSystemClipboard(sourceLabel: "Previous Clipboard")
                }
                ClipboardHistoryStore.shared.append(text: finalText, sourceLabel: targetAppInfo.name ?? "VoiceInput")
                if !self.isInjecting {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(finalText, forType: .string)
                }
                if self.settings.soundFeedbackEnabled, let sound = NSSound(named: NSSound.Name("Tink")) {
                    sound.volume = 0.22
                    sound.play()
                }
                self.onStatusMessage?("已复制到剪贴板 (⌘V 粘贴)")
                if self.activeRecordingID == nil {
                    self.hud.showTemporarySuccess("✓ 已复制到剪贴板 (⌘V)")
                }
                self.onDraftFallback?(finalText, "已复制到剪贴板，未自动回车")
                self.removeSession(sessionID)
                return
            }

            // Serialize clipboard + Cmd+V injection so two concurrent sessions never collide
            while self.isInjecting {
                try? await Task.sleep(nanoseconds: 25_000_000)
                guard !Task.isCancelled, self.inFlightSessions[sessionID] != nil else { return }
            }
            self.isInjecting = true
            defer { self.isInjecting = false }

            // Optionally snapshot prior non-concealed clipboard into Clipboard History before paste
            if self.settings.captureSystemClipboardHistory {
                ClipboardHistoryStore.shared.captureCurrentSystemClipboard(sourceLabel: "Previous Clipboard")
            }
            ClipboardHistoryStore.shared.append(text: finalText, sourceLabel: targetAppInfo.name ?? "VoiceInput")

            if self.activeRecordingID == nil {
                self.hud.hide(completion: nil)
            }
            let shouldAutoEnter = !isCommandMode && AppProfileRuleEngine.shouldAutoPressEnter(
                globalAutoEnter: self.settings.autoPressEnter,
                smartProfilesEnabled: self.settings.smartAppProfilesEnabled,
                category: targetAppInfo.category
            )
            let injectionResult = await self.textInjector.inject(
                finalText,
                pressEnterAfterPaste: shouldAutoEnter,
                validateFocus: validateFocus
            )

            guard self.inFlightSessions[sessionID] != nil else { return }

            switch injectionResult {
            case .injected:
                DictationHistoryStore.shared.append(
                    text: finalText,
                    rawText: rawText,
                    sourceAppName: targetAppInfo.name,
                    engineLabel: self.settings.asrEngine.shortLabel,
                    languageLabel: langWithTone,
                    latencyMs: latencyMs
                )
                if self.settings.soundFeedbackEnabled, let sound = NSSound(named: NSSound.Name("Tink")) {
                    sound.volume = 0.22
                    sound.play()
                }
                if self.activeRecordingID == nil {
                    let toast = shouldAutoEnter
                        ? "\(L10n.t("hud_sent")) (\(latencyMs)ms)"
                        : "\(L10n.t("hud_inserted")) (\(latencyMs)ms)"
                    self.hud.showTemporarySuccess(toast)
                }
                let hint = shouldAutoEnter
                    ? "已自动回车 · 原剪贴板已保留"
                    : (self.settings.autoPressEnter ? "终端/文档防误发回车 · 已插入" : "已插入 · 原剪贴板已保留")
                self.onDraftFallback?(finalText, hint)
            case .skippedEmpty, .cancelled:
                break
            case .failedFocusMismatch:
                DictationHistoryStore.shared.append(
                    text: finalText,
                    rawText: rawText,
                    sourceAppName: targetAppInfo.name,
                    engineLabel: self.settings.asrEngine.shortLabel,
                    languageLabel: langWithTone,
                    latencyMs: latencyMs
                )
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(finalText, forType: .string)
                self.onStatusMessage?("Focus changed — saved to 青竹传音笺")
                if self.activeRecordingID == nil {
                    self.hud.showTemporaryNotice("Focus changed — cancelled")
                }
                self.onDraftFallback?(finalText, "窗口已切换，已存传音笺并复制")
            case .failedCJKSwitch:
                self.onStatusMessage?("Failed to switch CJK input source; paste cancelled")
                if self.activeRecordingID == nil {
                    self.hud.showTemporaryNotice("Input source switch failed")
                }
            case .failedClipboardWrite:
                self.onStatusMessage?("Failed to write clipboard; paste cancelled")
                if self.activeRecordingID == nil {
                    self.hud.showTemporaryNotice("Clipboard write failed")
                }
            case .failedEventCreation:
                self.onStatusMessage?("Failed to simulate Cmd+V")
                if self.activeRecordingID == nil {
                    self.hud.showTemporaryNotice("Paste failed")
                }
            }

            self.removeSession(sessionID)
        }

        inFlightSessions[sessionID]?.task = task
        return task
    }

    public func handleUserEscapeCancel() {
        // Only cancel an actively recording session; never abort background transcriptions
        // when the user presses Esc in another app (e.g. closing a dialog or exiting vim insert mode).
        guard activeRecordingID != nil else { return }
        handleFnCancel()
        onStatusMessage?("已取消录音")
        hud.showTemporaryNotice("已取消录音")
    }

    public func handleFnCancel() {
        if let recID = activeRecordingID {
            activeRecordingID = nil
            inFlightSessions[recID]?.task?.cancel()
            inFlightSessions.removeValue(forKey: recID)
            speechService.cancelRecording(sessionID: recID)
            if inFlightSessions.isEmpty {
                hud.hide(completion: nil)
            }
            refreshDerivedState()
            return
        }

        guard !inFlightSessions.isEmpty else { return }
        for (id, session) in inFlightSessions {
            session.task?.cancel()
            speechService.cancelRecording(sessionID: id)
        }
        inFlightSessions.removeAll()
        hud.hide(completion: nil)
        refreshDerivedState()
    }

    private func removeSession(_ sessionID: UInt64) {
        if activeRecordingID == sessionID {
            activeRecordingID = nil
        }
        inFlightSessions.removeValue(forKey: sessionID)
        refreshDerivedState()
    }

    private func refreshDerivedState() {
        if let recID = activeRecordingID, let rec = inFlightSessions[recID] {
            state = .recording(sessionID: recID, language: rec.language)
            return
        }
        if let newest = inFlightSessions.values.max(by: { $0.sessionID < $1.sessionID }) {
            switch newest.stage {
            case .recording:
                state = .recording(sessionID: newest.sessionID, language: newest.language)
            case .stopping:
                state = .stopping(sessionID: newest.sessionID)
            case .refining:
                state = .refining(sessionID: newest.sessionID)
            }
            return
        }
        state = .idle
    }
}
