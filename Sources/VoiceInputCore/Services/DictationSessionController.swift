import AppKit
import ApplicationServices
import Carbon
import Foundation

public enum HUDNoticeStyle: Equatable, Sendable {
    case info
    case warning
    case error
    case security
}

@MainActor
public protocol HUDPresenting: AnyObject {
    func showRecording(placeholder: String)
    func showRecording(handsFree: Bool, isCommandMode: Bool, concurrentCount: Int, targetScreenFrame: NSRect?)
    func updateAudioLevel(_ normalizedRMS: Double)
    func updateTranscript(_ text: String)
    func updateStreamingTranscript(stablePrefix: String, partialTail: String)
    func showTranscribing()
    func showCommandMode(selectedCharCount: Int)
    func showRefining()
    func showTemporarySuccess(_ message: String)
    func showTemporaryNotice(_ message: String)
    func showTemporaryNotice(_ message: String, style: HUDNoticeStyle)
    func hide(completion: (() -> Void)?)
}

public extension HUDPresenting {
    func showRecording(handsFree: Bool, isCommandMode: Bool, concurrentCount: Int, targetScreenFrame: NSRect?) {
        let placeholder: String
        if handsFree {
            placeholder = L10n.t("hud_locked")
        } else if concurrentCount > 1 {
            placeholder = "\(L10n.t("hud_listening")) (×\(concurrentCount))"
        } else {
            placeholder = L10n.t("hud_listening")
        }
        showRecording(placeholder: placeholder)
    }
    func updateStreamingTranscript(stablePrefix: String, partialTail: String) {
        updateTranscript(stablePrefix + partialTail)
    }
    func showTranscribing() {
        updateTranscript(L10n.t("hud_transcribing"))
    }
    func showCommandMode(selectedCharCount: Int) {}
    func showTemporaryNotice(_ message: String, style: HUDNoticeStyle) {
        showTemporaryNotice(message)
    }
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
    func focusedWindowScreenFrame(forPID pid: pid_t) -> NSRect?
}

public extension FocusTracking {
    func hasEditableTextInputFocus() -> Bool { true }
    func isSecureOrBlockedInputContext() -> Bool { false }
    func readSelectedText() -> String? { nil }
    func captureSelectedTextViaCopy() async -> String? { readSelectedText() }
    func currentWindowFocusSignature(forPID pid: pid_t) -> WindowFocusSignature? { nil }
    func focusedWindowScreenFrame(forPID pid: pid_t) -> NSRect? { nil }
}

@MainActor
public final class WorkspaceFocusTracker: FocusTracking {
    public var onFrontmostAppChanged: ((pid_t?) -> Void)?
    private var observer: NSObjectProtocol?
    private static let axTimeoutSeconds: Float = 0.3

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

    private static func asAXUIElement(_ ref: CFTypeRef) -> AXUIElement? {
        guard CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(ref, to: AXUIElement.self)
    }

    private static func makeSystemWideElement() -> AXUIElement {
        let el = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(el, axTimeoutSeconds)
        return el
    }

    private static func makeAppElement(pid: pid_t) -> AXUIElement {
        let el = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(el, axTimeoutSeconds)
        return el
    }

    /// Hard privacy guard: blocks dictation, Cmd+C selection capture, & injection inside macOS Secure Event Input,
    /// AXSecureTextField password boxes, and known credential manager apps.
    public func isSecureOrBlockedInputContext() -> Bool {
        if IsSecureEventInputEnabled() {
            return true
        }
        if let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
           AppProfileRuleEngine.isCredentialManager(bundleID: bundleID) {
            return true
        }
        let systemWide = Self.makeSystemWideElement()
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
           let focusedRef = focusedRef,
           let element = Self.asAXUIElement(focusedRef) {
            AXUIElementSetMessagingTimeout(element, Self.axTimeoutSeconds)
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
        let systemWide = Self.makeSystemWideElement()
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focusedRef = focusedRef,
              let element = Self.asAXUIElement(focusedRef) else {
            return true
        }
        AXUIElementSetMessagingTimeout(element, Self.axTimeoutSeconds)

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
    /// (zero clipboard side effects) to power Voice Command Mode. Strictly blocked in secure inputs.
    public func readSelectedText() -> String? {
        guard !isSecureOrBlockedInputContext() else { return nil }
        let systemWide = Self.makeSystemWideElement()
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focusedRef = focusedRef,
              let element = Self.asAXUIElement(focusedRef) else {
            return nil
        }
        AXUIElementSetMessagingTimeout(element, Self.axTimeoutSeconds)
        var selectedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selectedRef) == .success,
              let text = selectedRef as? String else {
            return nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= 2 ? trimmed : nil
    }

    /// Universal selected-text reader for Chrome, Electron (Cursor/VS Code/Slack), WeChat, and WebViews.
    /// Strictly blocked in password fields and credential managers BEFORE synthesizing Cmd+C (SEC-P0-1).
    public func captureSelectedTextViaCopy() async -> String? {
        guard !isSecureOrBlockedInputContext() else { return nil }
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
                // Never read concealed password-manager clipboard payloads
                let types = pb.pasteboardItems?.flatMap(\.types) ?? []
                if ClipboardHistoryStore.containsSensitiveMarker(types: types) {
                    captured = nil
                } else {
                    captured = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines)
                }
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
        let appElement = Self.makeAppElement(pid: pid)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let winRef = winRef,
              let windowElement = Self.asAXUIElement(winRef) else {
            return nil
        }
        AXUIElementSetMessagingTimeout(windowElement, Self.axTimeoutSeconds)
        var titleRef: CFTypeRef?
        var title: String?
        if AXUIElementCopyAttributeValue(windowElement, kAXTitleAttribute as CFString, &titleRef) == .success,
           let str = titleRef as? String {
            title = str
        }
        return WindowFocusSignature(windowElement: windowElement, windowTitle: title)
    }

    /// Returns the Cocoa `NSScreen.visibleFrame` containing the focused window of `pid` (multi-monitor aware).
    public func focusedWindowScreenFrame(forPID pid: pid_t) -> NSRect? {
        let appElement = Self.makeAppElement(pid: pid)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let winRef = winRef,
              let windowElement = Self.asAXUIElement(winRef) else {
            return nil
        }
        AXUIElementSetMessagingTimeout(windowElement, Self.axTimeoutSeconds)
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(windowElement, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(windowElement, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, CFGetTypeID(posVal) == AXValueGetTypeID(),
              let sizeVal = sizeRef, CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        let axPos = unsafeBitCast(posVal, to: AXValue.self)
        let axSize = unsafeBitCast(sizeVal, to: AXValue.self)
        guard AXValueGetValue(axPos, .cgPoint, &pt), AXValueGetValue(axSize, .cgSize, &sz) else {
            return nil
        }
        // Convert Accessibility top-left screen coordinates to Cocoa bottom-left coordinates using primary display height
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }
        let centerX = pt.x + sz.width * 0.5
        let cocoaCenterY = primaryHeight - (pt.y + sz.height * 0.5)
        let centerPt = NSPoint(x: centerX, y: cocoaCenterY)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(centerPt) }) {
            return screen.visibleFrame
        }
        return nil
    }
}

/// Coordinates concurrent dictation sessions with strict per-session focus binding (including A->B->A),
/// idempotent stopping, serialized text injection, session watchdogs, and non-blocking multi-app recording.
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
        let targetScreenFrame: NSRect?
        let language: RecognitionLanguage
        let createdAt: CFAbsoluteTime
        var selectedText: String? = nil
        var isCommandMode: Bool = false
        var focusChanged: Bool = false
        var peakRMS: Double = 0.0
        var stage: SessionStage = .recording
        var task: Task<Void, Never>?
        var watchdogTask: Task<Void, Never>?
    }

    public var onStatusMessage: ((String?) -> Void)?
    public var onStateChanged: ((SessionState) -> Void)?
    public var onDraftFallback: ((String, String) -> Void)?
    public var onDraftFallbackWithScreen: ((String, String, NSRect?) -> Void)?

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
    private static let postStopWatchdogSeconds: UInt64 = 90
    private static let staleSessionSweepSeconds: CFAbsoluteTime = 180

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

    private func emitDraftFallback(text: String, hint: String, screenFrame: NSRect?) {
        if let withScreen = onDraftFallbackWithScreen {
            withScreen(text, hint, screenFrame)
        } else {
            onDraftFallback?(text, hint)
        }
    }

    private func bindCallbacks() {
        focusTracker.onFrontmostAppChanged = { [weak self] newPID in
            guard let self = self, !self.inFlightSessions.isEmpty else { return }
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
                AppLogger.recordError(code: "SESSION_SPEECH_ERR", summary: error.localizedDescription)

                // Salvage any partial transcript captured so far so the user never loses spoken words on mid-recording error
                let partialSnap = self.transcriptState.currentSnapshot()
                if partialSnap.sessionId == sessionID {
                    let salvaged = partialSnap.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !salvaged.isEmpty {
                        let appInfo = AppProfileRuleEngine.appInfo(forPID: session.targetAppPID)
                        DictationHistoryStore.shared.append(
                            text: salvaged,
                            rawText: salvaged,
                            sourceAppName: appInfo.name,
                            engineLabel: self.settings.asrEngine.shortLabel,
                            languageLabel: session.language.shortLabel,
                            latencyMs: 0
                        )
                        self.emitDraftFallback(text: salvaged, hint: L10n.t("hint_partial_salvaged"), screenFrame: session.targetScreenFrame)
                    }
                }

                self.transcriptState.cancelSession(sessionID)
                self.speechService.cancelRecording(sessionID: sessionID)
                let msg = String(format: L10n.t("status_speech_error_fmt"), error.localizedDescription)
                self.onStatusMessage?(msg)
                if self.activeRecordingID == nil || self.activeRecordingID == sessionID {
                    self.hud.showTemporaryNotice(L10n.t("hud_speech_error"), style: .error)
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
    /// Re-verifies secure-input context and waits for any active paste to finish before running Cmd+C.
    public func handleTabToggleCommandMode() {
        guard let sessionID = activeRecordingID,
              let current = inFlightSessions[sessionID],
              !isCapturingCommandSelection else { return }

        // P0 SEC-P0-1: Strictly refuse reading or copying selected text inside password fields / credential managers
        if focusTracker.isSecureOrBlockedInputContext() {
            let msg = L10n.t("hud_secure_blocked")
            onStatusMessage?(msg)
            hud.showTemporaryNotice(msg, style: .security)
            return
        }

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
            guard let self = self else { return }
            // SESS-P1-12: Wait for any in-flight Cmd+V injection to finish before issuing synthetic Cmd+C
            while self.isInjecting {
                try? await Task.sleep(nanoseconds: 25_000_000)
                guard self.activeRecordingID == sessionID else { return }
            }
            guard !self.focusTracker.isSecureOrBlockedInputContext() else {
                let msg = L10n.t("hud_secure_blocked")
                self.onStatusMessage?(msg)
                self.hud.showTemporaryNotice(msg, style: .security)
                return
            }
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

    private func sweepStaleSessions() {
        let now = CFAbsoluteTimeGetCurrent()
        let staleIDs = inFlightSessions.values
            .filter { $0.sessionID != activeRecordingID && (now - $0.createdAt) > Self.staleSessionSweepSeconds }
            .map(\.sessionID)
        for id in staleIDs {
            AppLogger.lifecycle.warning("Sweeping stale in-flight session \(id)")
            inFlightSessions[id]?.task?.cancel()
            inFlightSessions[id]?.watchdogTask?.cancel()
            inFlightSessions.removeValue(forKey: id)
            transcriptState.cancelSession(id)
            speechService.cancelRecording(sessionID: id)
        }
        if !staleIDs.isEmpty {
            refreshDerivedState()
        }
    }

    private func startNewSession(handsFreeLocked: Bool) {
        sweepStaleSessions()
        guard activeRecordingID == nil else { return }

        // P0 Privacy Guard: refuse recording in password fields or credential managers with zero caching
        if focusTracker.isSecureOrBlockedInputContext() {
            let msg = L10n.t("hud_secure_blocked")
            onStatusMessage?(msg)
            hud.showTemporaryNotice(msg, style: .security)
            return
        }

        // Fail-closed: require a known frontmost application PID to bind focus
        guard let frontmostPID = focusTracker.currentFrontmostAppPID() else {
            onStatusMessage?(L10n.t("status_no_target_app"))
            hud.showTemporaryNotice(L10n.t("hud_no_target_app"), style: .warning)
            return
        }

        let language = settings.language
        let selectedText = focusTracker.readSelectedText()
        let windowSignature = focusTracker.currentWindowFocusSignature(forPID: frontmostPID)
        let screenFrame = focusTracker.focusedWindowScreenFrame(forPID: frontmostPID)

        do {
            let sessionID = try speechService.startRecording(language: language)
            inFlightSessions[sessionID] = TrackedSession(
                sessionID: sessionID,
                targetAppPID: frontmostPID,
                targetWindowSignature: windowSignature,
                targetScreenFrame: screenFrame,
                language: language,
                createdAt: CFAbsoluteTimeGetCurrent(),
                selectedText: selectedText,
                stage: .recording
            )
            activeRecordingID = sessionID
            transcriptState.startSession(sessionID)
            onStatusMessage?(nil)
            refreshDerivedState()
            if settings.soundFeedbackEnabled, let sound = NSSound(named: NSSound.Name("Pop")) {
                sound.volume = 0.12
                sound.play()
            }
            hud.showRecording(
                handsFree: handsFreeLocked,
                isCommandMode: false,
                concurrentCount: inFlightSessions.count,
                targetScreenFrame: screenFrame
            )
        } catch {
            AppLogger.recordError(code: "SESSION_START_ERR", summary: error.localizedDescription)
            onStatusMessage?(error.localizedDescription)
            hud.showTemporaryNotice(error.localizedDescription, style: .error)
            refreshDerivedState()
        }
    }

    @discardableResult
    public func handleFnUp() -> Task<Void, Never>? {
        guard let sessionID = activeRecordingID,
              var session = inFlightSessions[sessionID] else { return nil }

        let stopStartTime = CFAbsoluteTimeGetCurrent()
        let recordingDuration = stopStartTime - session.createdAt
        let recordedPeakRMS = session.peakRMS
        let screenFrame = session.targetScreenFrame

        activeRecordingID = nil
        session.stage = .stopping
        inFlightSessions[sessionID] = session
        refreshDerivedState()

        if settings.isUsingNonAppleASR {
            hud.showTranscribing()
        }

        // 90s watchdog prevents hung ASR/LLM requests from leaving sessions or HUD stuck forever
        let watchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.postStopWatchdogSeconds * 1_000_000_000)
            guard !Task.isCancelled, let self = self, let stuck = self.inFlightSessions[sessionID] else { return }
            AppLogger.recordError(code: "SESSION_WATCHDOG", summary: "Session \(sessionID) exceeded \(Self.postStopWatchdogSeconds)s timeout")
            stuck.task?.cancel()
            self.speechService.cancelRecording(sessionID: sessionID)
            self.transcriptState.cancelSession(sessionID)
            self.onStatusMessage?(L10n.t("status_session_timeout"))
            if self.activeRecordingID == nil {
                self.hud.showTemporaryNotice(L10n.t("hud_session_timeout"), style: .error)
            }
            self.removeSession(sessionID)
        }
        inFlightSessions[sessionID]?.watchdogTask = watchdog

        let task = Task { @MainActor [weak self] in
            guard let self = self else { return }
            let outcome = await self.speechService.stopRecording(sessionID: sessionID)

            guard !Task.isCancelled, self.inFlightSessions[sessionID] != nil else {
                return
            }

            let rawText = outcome.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawText.isEmpty else {
                // If user spoke for >2s with dead-zero mic level, surface actionable mic-input guidance
                if recordingDuration > 2.0 && recordedPeakRMS < 0.001 {
                    let msg = L10n.t("status_mic_silent")
                    self.onStatusMessage?(msg)
                    if self.activeRecordingID == nil {
                        self.hud.showTemporaryNotice(L10n.t("hud_mic_silent"), style: .warning)
                    }
                } else if self.activeRecordingID == nil && self.inFlightSessions.count <= 1 {
                    self.hud.hide(completion: nil)
                }
                self.removeSession(sessionID)
                return
            }

            if outcome.timedOut {
                AppLogger.asr.info("Final speech result timed out; using latest partial transcript.")
            }

            var finalText = rawText
            var llmSucceeded = false
            let isCommandMode = self.inFlightSessions[sessionID]?.isCommandMode ?? false
            let selectedForCommand = self.inFlightSessions[sessionID]?.selectedText

            if isCommandMode, let selected = selectedForCommand, !selected.isEmpty {
                guard self.settings.isLLMConfigured else {
                    self.onStatusMessage?(L10n.t("status_cmd_need_llm"))
                    if self.activeRecordingID == nil {
                        self.hud.showTemporaryNotice(L10n.t("hud_cmd_need_llm"), style: .warning)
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
                    AppLogger.recordError(code: "VOICE_CMD_FAIL", summary: error.localizedDescription)
                    self.onStatusMessage?(String(format: L10n.t("status_cmd_failed_fmt"), error.localizedDescription))
                    if self.activeRecordingID == nil {
                        self.hud.showTemporaryNotice(L10n.t("hud_cmd_failed"), style: .error)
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
                    guard !Task.isCancelled, self.inFlightSessions[sessionID] != nil else {
                        return
                    }
                    AppLogger.recordError(code: "LLM_REFINE_FALLBACK", summary: error.localizedDescription)
                    self.onStatusMessage?(L10n.t("status_llm_fallback"))
                    finalText = rawText
                }

                guard !Task.isCancelled, self.inFlightSessions[sessionID] != nil else {
                    return
                }
            }

            let capturedTargetPID = self.inFlightSessions[sessionID]?.targetAppPID
            let targetAppInfo = AppProfileRuleEngine.appInfo(forPID: capturedTargetPID)

            // Apply zero-latency local phonetic term fixer; skip UnitNormalizer & SmartPunctuator in Terminals/IDEs
            if !isCommandMode {
                finalText = LLMRefiner.applyInstantTermCorrections(finalText)
                if targetAppInfo.category != .terminalOrIDE {
                    finalText = UnitNormalizer.normalize(finalText)
                }
                if !llmSucceeded && self.settings.smartPunctuationEnabled && targetAppInfo.category != .terminalOrIDE {
                    finalText = SmartPunctuator.punctuate(finalText)
                }
            }
            _ = self.transcriptState.commitFinal(sessionId: sessionID, text: finalText)
            let peakRMS = self.inFlightSessions[sessionID]?.peakRMS ?? 0.0
            let sessionLang = self.inFlightSessions[sessionID]?.language ?? self.settings.language
            let tone = DetectedTone.infer(text: finalText, peakRMS: peakRMS)

            // Learn personal vocabulary from raw spoken transcript (skip Command Mode) off MainActor
            if !isCommandMode {
                let rawForLearning = rawText
                DispatchQueue.global(qos: .utility).async {
                    PersonalVoiceProfileStore.shared.learn(from: rawForLearning)
                }
            }

            let latencyMs = Int((CFAbsoluteTimeGetCurrent() - stopStartTime) * 1000)
            let langWithTone = "\(sessionLang.shortLabel) · \(tone.rawValue)"

            // Focus validator (fail-closed: checks secure context, PID, A->B->A latch, AND focused AX window/title)
            let validateFocus: @MainActor () -> Bool = { [weak self] in
                guard let self = self,
                      !self.focusTracker.isSecureOrBlockedInputContext(),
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

            let saveAndCopyFallback: @MainActor (String, String, String, HUDNoticeStyle, Bool) -> Void = { statusMsg, hudMsg, draftHint, style, writeClipboard in
                DictationHistoryStore.shared.append(
                    text: finalText,
                    rawText: rawText,
                    sourceAppName: targetAppInfo.name,
                    engineLabel: self.settings.asrEngine.shortLabel,
                    languageLabel: langWithTone,
                    latencyMs: latencyMs
                )
                if self.settings.captureSystemClipboardHistory {
                    ClipboardHistoryStore.shared.captureCurrentSystemClipboard(sourceLabel: L10n.t("clip_source_prev"))
                }
                ClipboardHistoryStore.shared.append(text: finalText, sourceLabel: targetAppInfo.name ?? "JadeBamboo")
                if writeClipboard && !self.isInjecting {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(finalText, forType: .string)
                }
                self.onStatusMessage?(statusMsg)
                if self.activeRecordingID == nil {
                    self.hud.showTemporaryNotice(hudMsg, style: style)
                }
                self.emitDraftFallback(text: finalText, hint: draftHint, screenFrame: screenFrame)
            }

            guard validateFocus() else {
                AppLogger.inject.info("Focus changed or secure input active during dictation \(sessionID); saving to Draft Pad & clipboard.")
                saveAndCopyFallback(
                    L10n.t("status_focus_saved"),
                    L10n.t("hud_focus_saved"),
                    L10n.t("hint_focus_saved"),
                    .warning,
                    true
                )
                self.removeSession(sessionID)
                return
            }

            let isOwnApp = (capturedTargetPID == ProcessInfo.processInfo.processIdentifier)
            guard !isOwnApp && self.focusTracker.hasEditableTextInputFocus() else {
                AppLogger.inject.info("Own app or non-text focus; copied transcript to clipboard only.")
                DictationHistoryStore.shared.append(
                    text: finalText,
                    rawText: rawText,
                    sourceAppName: targetAppInfo.name,
                    engineLabel: self.settings.asrEngine.shortLabel,
                    languageLabel: langWithTone,
                    latencyMs: latencyMs
                )
                if self.settings.captureSystemClipboardHistory {
                    ClipboardHistoryStore.shared.captureCurrentSystemClipboard(sourceLabel: L10n.t("clip_source_prev"))
                }
                ClipboardHistoryStore.shared.append(text: finalText, sourceLabel: targetAppInfo.name ?? "JadeBamboo")
                if !self.isInjecting {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(finalText, forType: .string)
                }
                if self.settings.soundFeedbackEnabled, let sound = NSSound(named: NSSound.Name("Tink")) {
                    sound.volume = 0.22
                    sound.play()
                }
                self.onStatusMessage?(L10n.t("status_copied_clipboard"))
                if self.activeRecordingID == nil {
                    self.hud.showTemporarySuccess(L10n.t("hud_copied_clipboard"))
                }
                self.emitDraftFallback(text: finalText, hint: L10n.t("hint_copied_no_enter"), screenFrame: screenFrame)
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

            if self.settings.captureSystemClipboardHistory {
                ClipboardHistoryStore.shared.captureCurrentSystemClipboard(sourceLabel: L10n.t("clip_source_prev"))
            }
            ClipboardHistoryStore.shared.append(text: finalText, sourceLabel: targetAppInfo.name ?? "JadeBamboo")

            // Keep HUD visible through paste (non-activating panel never steals focus, avoiding hide->show flash)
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
            case .injected(let clipboardPreserved):
                DictationHistoryStore.shared.append(
                    text: finalText,
                    rawText: rawText,
                    sourceAppName: targetAppInfo.name,
                    engineLabel: self.settings.asrEngine.shortLabel,
                    languageLabel: langWithTone,
                    latencyMs: latencyMs
                )
                self.settings.didCompleteFirstDictation = true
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
                if self.settings.showDraftPadOnSuccess {
                    let hint: String
                    if shouldAutoEnter {
                        hint = clipboardPreserved ? L10n.t("hint_sent_clip_kept") : L10n.t("hint_sent_clip_unrestored")
                    } else if self.settings.autoPressEnter {
                        hint = L10n.t("hint_safe_no_enter")
                    } else {
                        hint = clipboardPreserved ? L10n.t("hint_inserted_clip_kept") : L10n.t("hint_inserted_clip_unrestored")
                    }
                    self.emitDraftFallback(text: finalText, hint: hint, screenFrame: screenFrame)
                }
            case .skippedEmpty, .cancelled:
                if self.activeRecordingID == nil && self.inFlightSessions.count <= 1 {
                    self.hud.hide(completion: nil)
                }
            case .failedFocusMismatch:
                saveAndCopyFallback(
                    L10n.t("status_focus_saved"),
                    L10n.t("hud_focus_saved"),
                    L10n.t("hint_focus_saved"),
                    .warning,
                    true
                )
            case .failedCJKSwitch:
                saveAndCopyFallback(
                    L10n.t("status_cjk_switch_failed"),
                    L10n.t("hud_cjk_switch_failed"),
                    L10n.t("hint_paste_failed_saved"),
                    .error,
                    true
                )
            case .failedClipboardWrite:
                saveAndCopyFallback(
                    L10n.t("status_clipboard_failed"),
                    L10n.t("hud_clipboard_failed"),
                    L10n.t("hint_clipboard_failed_saved"),
                    .error,
                    false
                )
            case .failedEventCreation:
                saveAndCopyFallback(
                    L10n.t("status_paste_event_failed"),
                    L10n.t("hud_paste_event_failed"),
                    L10n.t("hint_paste_failed_saved"),
                    .error,
                    true
                )
            }

            self.removeSession(sessionID)
        }

        inFlightSessions[sessionID]?.task = task
        return task
    }

    public func handleUserEscapeCancel() {
        guard activeRecordingID != nil else { return }
        cancelActiveRecording()
        onStatusMessage?(L10n.t("status_recording_cancelled"))
        hud.showTemporaryNotice(L10n.t("hud_recording_cancelled"), style: .info)
    }

    /// Cancels ONLY the currently active recording without disturbing already-submitted background transcriptions.
    public func cancelActiveRecording() {
        guard let recID = activeRecordingID else { return }
        activeRecordingID = nil
        inFlightSessions[recID]?.task?.cancel()
        inFlightSessions[recID]?.watchdogTask?.cancel()
        inFlightSessions.removeValue(forKey: recID)
        transcriptState.cancelSession(recID)
        speechService.cancelRecording(sessionID: recID)
        if inFlightSessions.isEmpty {
            hud.hide(completion: nil)
        }
        refreshDerivedState()
    }

    /// Explicitly cancels ALL active and in-flight sessions (e.g. from menu bar "Cancel Dictation" or system sleep).
    public func cancelAllSessions(preservePartialToHistory: Bool = false) {
        if preservePartialToHistory, let recID = activeRecordingID {
            let snap = transcriptState.currentSnapshot()
            if snap.sessionId == recID {
                let text = snap.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    let appName = AppProfileRuleEngine.appInfo(forPID: inFlightSessions[recID]?.targetAppPID).name
                    DictationHistoryStore.shared.append(
                        text: text,
                        rawText: text,
                        sourceAppName: appName,
                        engineLabel: settings.asrEngine.shortLabel,
                        languageLabel: (inFlightSessions[recID]?.language ?? settings.language).shortLabel,
                        latencyMs: 0
                    )
                }
            }
        }
        activeRecordingID = nil
        for (id, session) in inFlightSessions {
            session.task?.cancel()
            session.watchdogTask?.cancel()
            transcriptState.cancelSession(id)
            speechService.cancelRecording(sessionID: id)
        }
        inFlightSessions.removeAll()
        hud.hide(completion: nil)
        refreshDerivedState()
    }

    /// Called by hotkey cancel (combo key pressed while holding hotkey or tap disabled).
    public func handleFnCancel() {
        if activeRecordingID != nil {
            cancelActiveRecording()
            return
        }
        guard !inFlightSessions.isEmpty else { return }
        cancelAllSessions(preservePartialToHistory: false)
    }

    private func removeSession(_ sessionID: UInt64) {
        if activeRecordingID == sessionID {
            activeRecordingID = nil
        }
        inFlightSessions[sessionID]?.watchdogTask?.cancel()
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
