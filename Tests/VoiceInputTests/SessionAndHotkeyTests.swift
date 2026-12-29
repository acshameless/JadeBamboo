import AppKit
import Carbon
import Foundation
import XCTest
@testable import VoiceInputCore

final class SessionAndHotkeyTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var secretStore: InMemorySecretStore!

    override func setUp() {
        super.setUp()
        suiteName = "com.voiceinput.tests.session.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        secretStore = InMemorySecretStore()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        secretStore = nil
        super.tearDown()
    }

    // MARK: Input Source Classification

    func testCJKInputSourceDetectionDoesNotMisclassifyNonCJKNonASCII() {
        XCTAssertTrue(InputSourceManager.isCJKMetadata(sourceID: "com.apple.inputmethod.SCIM.ITABC", languages: ["zh-Hans"]))
        XCTAssertTrue(InputSourceManager.isCJKMetadata(sourceID: "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese", languages: ["ja"]))
        XCTAssertTrue(InputSourceManager.isCJKMetadata(sourceID: "im.rime.inputmethod.Squirrel.Hans", languages: ["zh-Hans"]))
        XCTAssertFalse(InputSourceManager.isCJKMetadata(sourceID: "com.apple.keylayout.ABC", languages: ["en"]))
        XCTAssertFalse(InputSourceManager.isCJKMetadata(sourceID: "com.apple.keylayout.Arabic", languages: ["ar"]))
        XCTAssertFalse(InputSourceManager.isCJKMetadata(sourceID: "com.apple.keylayout.Hebrew", languages: ["he"]))
    }

    // MARK: FnKeyStateMachine

    func testFnKeyStateMachineCombosCapsLockSyntheticEventsAndTapDisabled() {
        var sm = FnKeyStateMachine()

        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false), .fnDown(suppressEvent: true))
        XCTAssertEqual(sm.handleKeyDown(isSynthetic: true), .none(suppressEvent: false))
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: false, hasOtherModifiers: false), .fnUp(suppressEvent: true))

        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false), .fnDown(suppressEvent: true))
        XCTAssertEqual(sm.handleKeyDown(isSynthetic: false), .fnCancel(suppressEvent: false))
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: false, hasOtherModifiers: false), .none(suppressEvent: true))

        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false, capsLockActive: false), .fnDown(suppressEvent: true))
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_CapsLock), fnFlagPresent: true, hasOtherModifiers: false, capsLockActive: true), .fnCancel(suppressEvent: false))
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: false, hasOtherModifiers: false, capsLockActive: true), .none(suppressEvent: true))

        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false), .fnDown(suppressEvent: true))
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Shift), fnFlagPresent: true, hasOtherModifiers: true), .fnCancel(suppressEvent: false))
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: false, hasOtherModifiers: false), .none(suppressEvent: true))

        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false), .fnDown(suppressEvent: true))
        XCTAssertEqual(sm.handleTapDisabled(), .fnCancel(suppressEvent: false))
        XCTAssertFalse(sm.isFnDown)
    }

    func testConfigurableRightOptionAndDoubleTapToggleLock() {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertEqual(settings.pushToTalkKey, .fn)
        settings.pushToTalkKey = .rightOption
        XCTAssertEqual(AppSettings(defaults: defaults, secretStore: secretStore).pushToTalkKey, .rightOption)

        var sm = FnKeyStateMachine(hotkey: .rightOption)
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_RightOption), fnFlagPresent: true, hasOtherModifiers: false), .fnDown(suppressEvent: false))
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_RightOption), fnFlagPresent: false, hasOtherModifiers: false), .fnUp(suppressEvent: false))

        var dbl = FnKeyStateMachine(hotkey: .fn)
        XCTAssertEqual(dbl.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false, timestamp: 1.0), .fnDown(suppressEvent: true))
        XCTAssertEqual(dbl.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: false, hasOtherModifiers: false, timestamp: 1.1), .fnUp(suppressEvent: true))
        XCTAssertEqual(dbl.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false, timestamp: 1.25), .fnToggleLocked(suppressEvent: true))
        XCTAssertTrue(dbl.isToggleLocked)
        XCTAssertEqual(dbl.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: false, hasOtherModifiers: false, timestamp: 1.35), .none(suppressEvent: true))
        XCTAssertEqual(dbl.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false, timestamp: 5.0), .fnUp(suppressEvent: true))
        XCTAssertFalse(dbl.isToggleLocked)
    }

    func testCustomNonModifierHotkeyF5AndModifierComboPassthrough() {
        let f5 = CustomHotkeyConfig(keyCode: Int64(kVK_F5), isModifier: false, label: "F5")
        var sm = FnKeyStateMachine(hotkey: .custom, customHotkey: f5)

        // Plain F5 down/repeat/up
        XCTAssertEqual(sm.handleKeyDown(keyCode: Int64(kVK_F5), isAutoRepeat: false, hasModifiers: false, timestamp: 1.0), .fnDown(suppressEvent: true))
        XCTAssertEqual(sm.handleKeyDown(keyCode: Int64(kVK_F5), isAutoRepeat: true, hasModifiers: false, timestamp: 1.3), .none(suppressEvent: true))
        XCTAssertEqual(sm.handleKeyUp(keyCode: Int64(kVK_F5), timestamp: 1.6), .fnUp(suppressEvent: true))
        XCTAssertFalse(sm.isFnDown)

        // Cmd+F5 must pass BOTH keyDown and keyUp through without suppressing keyUp
        XCTAssertEqual(sm.handleKeyDown(keyCode: Int64(kVK_F5), isAutoRepeat: false, hasModifiers: true, timestamp: 2.0), .none(suppressEvent: false))
        XCTAssertEqual(sm.handleKeyUp(keyCode: Int64(kVK_F5), timestamp: 2.2), .none(suppressEvent: false))

        // Regression: Right Control with NX_NONCOALESCEDMASK (0x0100) but WITHOUT NX_DEVICERCTLKEYMASK (0x2000)
        // must still trigger press and release (many external/USB/Bluetooth keyboards omit 0x2000)
        var sideObserved = false
        let flagsWithoutSideBit = CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | 0x0100)
        let pressed = FnKeyMonitor.resolveModifierFlagPresent(
            keyCode: Int64(kVK_RightControl),
            effectiveKeyCode: Int64(kVK_RightControl),
            flags: flagsWithoutSideBit,
            targetModFlag: .maskControl,
            isCurrentlyDown: false,
            sideMaskObservedOnDown: &sideObserved
        )
        XCTAssertTrue(pressed)
        XCTAssertFalse(sideObserved)

        // Release when modifier clears
        let released = FnKeyMonitor.resolveModifierFlagPresent(
            keyCode: Int64(kVK_RightControl),
            effectiveKeyCode: Int64(kVK_RightControl),
            flags: CGEventFlags(rawValue: 0x0100),
            targetModFlag: .maskControl,
            isCurrentlyDown: true,
            sideMaskObservedOnDown: &sideObserved
        )
        XCTAssertFalse(released)

        // Auto-detect preset matching & system conflict rejection
        XCTAssertEqual(CustomHotkeyConfig.matchingPreset(for: Int64(kVK_RightControl)), .rightControl)
        XCTAssertEqual(CustomHotkeyConfig.matchingPreset(for: Int64(kVK_Function)), .fn)
        XCTAssertNotNil(CustomHotkeyConfig.systemPresetConflictKey(for: Int64(kVK_CapsLock), hasOtherModifiers: false))
        XCTAssertNotNil(CustomHotkeyConfig.systemPresetConflictKey(for: Int64(kVK_F1), hasOtherModifiers: false))
        XCTAssertNotNil(CustomHotkeyConfig.systemPresetConflictKey(for: Int64(kVK_ANSI_A), hasOtherModifiers: false))
        XCTAssertNotNil(CustomHotkeyConfig.systemPresetConflictKey(for: Int64(kVK_F5), hasOtherModifiers: true))
        XCTAssertNil(CustomHotkeyConfig.systemPresetConflictKey(for: Int64(kVK_F5), hasOtherModifiers: false))
    }

    // MARK: DictationSessionController

    private func makeTestSettings() -> AppSettings {
        let s = AppSettings(defaults: defaults, secretStore: secretStore)
        s.soundFeedbackEnabled = false
        return s
    }

    @MainActor
    func testStopReentrancyDoesNotDoubleInject() async {
        let settings = makeTestSettings()
        let speech = MockSpeechRecognizer()
        speech.stopDelayNanoseconds = 60_000_000
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "你好世界", isFinal: true, timedOut: false)

        let injector = MockTextInjector()
        let llm = MockLLMRefiner()
        let focus = MockFocusTracker()
        let hud = MockHUD()

        let controller = DictationSessionController(
            settings: settings, speechService: speech, textInjector: injector,
            llmRefiner: llm, focusTracker: focus, hud: hud
        )

        controller.handleFnDown()
        let firstTask = controller.handleFnUp()
        let secondTask = controller.handleFnUp()

        XCTAssertNotNil(firstTask)
        XCTAssertNil(secondTask)
        await firstTask?.value

        XCTAssertEqual(speech.stopCallCount, 1)
        XCTAssertEqual(injector.injectedTexts, ["你好世界。"])
        XCTAssertEqual(controller.state, .idle)
    }

    @MainActor
    func testFocusBindingFailClosedAndABASwitchSavesToDraftPad() async {
        let settings = makeTestSettings()
        let speech = MockSpeechRecognizer()
        speech.stopDelayNanoseconds = 80_000_000
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "测试文本", isFinal: true, timedOut: false)

        let injector = MockTextInjector()
        let llm = MockLLMRefiner()
        let focus = MockFocusTracker()
        let hud = MockHUD()

        let controller = DictationSessionController(
            settings: settings, speechService: speech, textInjector: injector,
            llmRefiner: llm, focusTracker: focus, hud: hud
        )

        // Fail-closed when frontmost PID is nil at start
        focus.currentPID = nil
        controller.handleFnDown()
        XCTAssertEqual(controller.state, .idle)

        // A -> B -> A mid-session switch cancels injection and shows localized notice deterministically
        speech.onStopStarted = {
            Task { @MainActor in
                focus.simulateAppSwitch(to: 2002)
                focus.simulateAppSwitch(to: 1001)
            }
        }
        focus.currentPID = 1001
        controller.handleFnDown()
        let task = controller.handleFnUp()

        await task?.value
        XCTAssertTrue(injector.injectedTexts.isEmpty)
        XCTAssertEqual(hud.notices.last, L10n.t("hud_focus_saved"))
        XCTAssertEqual(controller.state, .idle)
    }

    @MainActor
    func testCancelDuringInjectionPreventsPaste() async {
        let settings = makeTestSettings()
        let speech = MockSpeechRecognizer()
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "不应注入", isFinal: true, timedOut: false)

        let injector = MockTextInjector()
        injector.prePostDelayNanoseconds = 500_000_000
        let controller = DictationSessionController(
            settings: settings, speechService: speech, textInjector: injector,
            llmRefiner: MockLLMRefiner(), focusTracker: MockFocusTracker(), hud: MockHUD()
        )
        // Deterministically cancel right after inject() begins awaiting pre-post delay (no CI sleep race)
        injector.onInjectStarted = { [weak controller] in
            Task { @MainActor in
                controller?.handleFnCancel()
            }
        }

        controller.handleFnDown()
        let task = controller.handleFnUp()
        await task?.value

        XCTAssertTrue(injector.injectedTexts.isEmpty)
        XCTAssertEqual(controller.state, .idle)
    }

    @MainActor
    func testCancelledLLMTaskDoesNotPolluteNewSessionNotice() async throws {
        let settings = makeTestSettings()
        try settings.saveLLMConfiguration(baseURL: "https://api.openai.com/v1", apiKey: "sk-test", model: "gpt-4o-mini")
        settings.llmEnabled = true

        let speech = MockSpeechRecognizer()
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "第一句", isFinal: true, timedOut: false)
        speech.stopOutcomesBySession[2] = SpeechRecognitionOutcome(text: "第二句", isFinal: true, timedOut: false)

        let llm = MockLLMRefiner()
        llm.delayNanoseconds = 300_000_000
        llm.result = .failure(LLMRefinerError.httpError(statusCode: 500, message: "Boom"))

        var statusMessages: [String?] = []
        let controller = DictationSessionController(
            settings: settings, speechService: speech, textInjector: MockTextInjector(),
            llmRefiner: llm, focusTracker: MockFocusTracker(), hud: MockHUD()
        )
        controller.onStatusMessage = { statusMessages.append($0) }
        llm.onRefineStarted = { [weak controller] in
            Task { @MainActor in
                controller?.handleFnCancel()
                controller?.handleFnDown()
            }
        }

        controller.handleFnDown()
        let firstTask = controller.handleFnUp()
        await firstTask?.value

        XCTAssertFalse(statusMessages.compactMap { $0 }.contains(L10n.t("status_llm_fallback")))
    }

    @MainActor
    func testSpeechErrorResetsToIdleAndSalvagesPartialTranscript() async {
        let settings = makeTestSettings()
        let speech = MockSpeechRecognizer()
        var salvaged: [(String, String)] = []
        let controller = DictationSessionController(
            settings: settings, speechService: speech, textInjector: MockTextInjector(),
            llmRefiner: MockLLMRefiner(), focusTracker: MockFocusTracker(), hud: MockHUD()
        )
        controller.onDraftFallback = { salvaged.append(($0, $1)) }

        controller.handleFnDown()
        speech.onPartialResult?(1, "已经说了一半的句子")
        try? await Task.sleep(nanoseconds: 50_000_000)
        speech.onError?(1, SpeechServiceError.microphoneNotAuthorized)
        try? await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(speech.cancelledSessionIDs, [1])
        XCTAssertEqual(salvaged.first?.0, "已经说了一半的句子")
    }

    @MainActor
    func testSuccessfulLLMRefinementAndPasteFailureFallbackPreservesText() async throws {
        let settings = makeTestSettings()
        try settings.saveLLMConfiguration(baseURL: "https://api.openai.com/v1", apiKey: "sk-test", model: "gpt-4o-mini")
        settings.llmEnabled = true

        let speech = MockSpeechRecognizer()
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "配森", isFinal: true, timedOut: false)
        speech.stopOutcomesBySession[2] = SpeechRecognitionOutcome(text: "失败兜底", isFinal: true, timedOut: false)

        let injector = MockTextInjector()
        let llm = MockLLMRefiner()
        llm.result = .success("Python")
        let hud = MockHUD()
        var draftFallbacks: [(String, String)] = []

        let controller = DictationSessionController(
            settings: settings, speechService: speech, textInjector: injector,
            llmRefiner: llm, focusTracker: MockFocusTracker(), hud: hud
        )
        controller.onDraftFallback = { draftFallbacks.append(($0, $1)) }

        controller.handleFnDown()
        await controller.handleFnUp()?.value
        XCTAssertEqual(injector.injectedTexts, ["Python"])
        XCTAssertEqual(hud.refiningShownCount, 1)

        // Simulate CGEvent paste failure (SESS-P2-04): must salvage to Draft Pad instead of losing text!
        injector.outcomeToReturn = .failedEventCreation
        llm.result = .success("Salvaged after paste error")
        controller.handleFnDown()
        await controller.handleFnUp()?.value
        XCTAssertTrue(draftFallbacks.contains(where: { $0.0 == "Salvaged after paste error" }))
    }

    @MainActor
    func testConcurrentMultiAppDictationWhilePreviousRefining() async throws {
        let settings = makeTestSettings()
        try settings.saveLLMConfiguration(baseURL: "https://api.openai.com/v1", apiKey: "sk-test", model: "gpt-4o-mini")
        settings.llmEnabled = true

        let speech = MockSpeechRecognizer()
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "第一句在应用A", isFinal: true, timedOut: false)
        speech.stopOutcomesBySession[2] = SpeechRecognitionOutcome(text: "第二句在应用B", isFinal: true, timedOut: false)

        let injector = MockTextInjector()
        let llm = MockLLMRefiner()
        llm.delayNanoseconds = 80_000_000
        llm.result = .success("精修完成")

        let focus = MockFocusTracker()
        focus.currentPID = 1001
        let hud = MockHUD()
        var draftFallbacks: [(String, String)] = []

        let controller = DictationSessionController(
            settings: settings, speechService: speech, textInjector: injector,
            llmRefiner: llm, focusTracker: focus, hud: hud
        )
        controller.onDraftFallback = { draftFallbacks.append(($0, $1)) }

        controller.handleFnDown()
        let task1 = controller.handleFnUp()
        XCTAssertNotNil(task1)

        focus.simulateAppSwitch(to: 2002)
        controller.handleFnDown()
        XCTAssertEqual(controller.activeSessionCount, 2)
        let task2 = controller.handleFnUp()
        XCTAssertNotNil(task2)

        await task1?.value
        await task2?.value

        XCTAssertEqual(injector.injectedTexts, ["精修完成"])
        XCTAssertTrue(draftFallbacks.contains(where: { $0.1 == L10n.t("hint_focus_saved") }))
        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(controller.activeSessionCount, 0)
    }

    @MainActor
    func testVoiceCommandModeRewritesSelectedTextAndBlocksSecureContext() async throws {
        let settings = makeTestSettings()
        try settings.saveLLMConfiguration(baseURL: "https://api.openai.com/v1", apiKey: "sk-test", model: "gpt-4o-mini")
        settings.llmEnabled = false

        let speech = MockSpeechRecognizer()
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "翻译成英文", isFinal: true, timedOut: false)
        let injector = MockTextInjector()
        let llm = MockLLMRefiner()
        llm.result = .success("Hello, world!")

        let focus = MockFocusTracker()
        focus.selectedTextValue = "你好，世界！"
        let hud = MockHUD()

        let controller = DictationSessionController(
            settings: settings, speechService: speech, textInjector: injector,
            llmRefiner: llm, focusTracker: focus, hud: hud
        )

        // 1. Normal command mode succeeds
        controller.handleFnDown()
        controller.handleTabToggleCommandMode()
        await controller.handleFnUp()?.value
        XCTAssertEqual(injector.injectedTexts, ["Hello, world!"])
        XCTAssertEqual(llm.commandCallCount, 1)

        // 2. SEC-P0-1: Secure context blocks Tab command mode (never copies password fields)
        focus.secureContextActive = false
        controller.handleFnDown()
        focus.secureContextActive = true
        controller.handleTabToggleCommandMode()
        XCTAssertEqual(hud.notices.last, L10n.t("hud_secure_blocked"))
        controller.handleFnCancel()
    }
}
