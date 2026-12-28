import AppKit
import Carbon
import Foundation
import XCTest
@testable import VoiceInputCore

// MARK: - Test Doubles

private final class InMemorySecretStore: SecretStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String] = [:]
    var readFailure: KeychainError?
    var saveFailure: KeychainError?
    var deleteFailure: KeychainError?

    func readSecret(account: String) -> Result<String?, KeychainError> {
        lock.lock()
        defer { lock.unlock() }
        if let err = readFailure { return .failure(err) }
        return .success(storage[account])
    }

    func saveSecret(_ value: String, account: String) -> Result<Void, KeychainError> {
        lock.lock()
        defer { lock.unlock() }
        if let err = saveFailure { return .failure(err) }
        storage[account] = value
        return .success(())
    }

    func deleteSecret(account: String) -> Result<Void, KeychainError> {
        lock.lock()
        defer { lock.unlock() }
        if let err = deleteFailure { return .failure(err) }
        storage.removeValue(forKey: account)
        return .success(())
    }

    func rawValue(for account: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[account]
    }
}

private final class MockSpeechRecognizer: SpeechRecognizing {
    var onPartialResult: ((UInt64, String) -> Void)?
    var onAudioLevel: ((UInt64, Double) -> Void)?
    var onError: ((UInt64, Error) -> Void)?

    private var nextSessionID: UInt64 = 0
    var startError: Error?
    var stopOutcomesBySession: [UInt64: SpeechRecognitionOutcome] = [:]
    var stopDelayNanoseconds: UInt64 = 0
    private(set) var stopCallCount = 0
    private(set) var cancelledSessionIDs: [UInt64?] = []

    func startRecording(language: RecognitionLanguage) throws -> UInt64 {
        if let err = startError {
            throw err
        }
        nextSessionID += 1
        return nextSessionID
    }

    func stopRecording(sessionID: UInt64) async -> SpeechRecognitionOutcome {
        stopCallCount += 1
        if stopDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: stopDelayNanoseconds)
        }
        return stopOutcomesBySession[sessionID] ?? SpeechRecognitionOutcome(text: "hello", isFinal: true, timedOut: false)
    }

    func cancelRecording(sessionID: UInt64?) {
        cancelledSessionIDs.append(sessionID)
    }
}

@MainActor
private final class MockTextInjector: TextInjecting {
    private(set) var injectedTexts: [String] = []
    var outcomeToReturn: TextInjectionOutcome = .injected
    var prePostDelayNanoseconds: UInt64 = 0

    func inject(_ text: String, validateFocus: @escaping @MainActor () -> Bool) async -> TextInjectionOutcome {
        if prePostDelayNanoseconds > 0 {
            do {
                try await Task.sleep(nanoseconds: prePostDelayNanoseconds)
            } catch {
                return .cancelled
            }
        }
        guard !Task.isCancelled else { return .cancelled }
        guard validateFocus() else { return .failedFocusMismatch }
        injectedTexts.append(text)
        return outcomeToReturn
    }
}

private final class MockLLMRefiner: LLMRefining, @unchecked Sendable {
    var result: Result<String, Error> = .success("refined text")
    var delayNanoseconds: UInt64 = 0
    private(set) var refineCallCount = 0

    func refine(text: String, configuration: LLMConfiguration) async throws -> String {
        refineCallCount += 1
        if delayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: delayNanoseconds)
        }
        return try result.get()
    }

    func testConnection(configuration: LLMConfiguration) async throws -> String {
        try result.get()
    }
}

@MainActor
private final class MockFocusTracker: FocusTracking {
    var onFrontmostAppChanged: ((pid_t?) -> Void)?
    var currentPID: pid_t? = 1001

    func simulateAppSwitch(to pid: pid_t?) {
        currentPID = pid
        onFrontmostAppChanged?(pid)
    }

    func currentFrontmostAppPID() -> pid_t? {
        currentPID
    }
}

@MainActor
private final class MockHUD: HUDPresenting {
    private(set) var shownPlaceholders: [String] = []
    private(set) var transcripts: [String] = []
    private(set) var audioLevels: [Double] = []
    private(set) var refiningShownCount = 0
    private(set) var successes: [String] = []
    private(set) var notices: [String] = []
    private(set) var hideCount = 0

    func showRecording(placeholder: String) { shownPlaceholders.append(placeholder) }
    func updateAudioLevel(_ normalizedRMS: Double) { audioLevels.append(normalizedRMS) }
    func updateTranscript(_ text: String) { transcripts.append(text) }
    func showRefining() { refiningShownCount += 1 }
    func showTemporarySuccess(_ message: String) { successes.append(message) }
    func showTemporaryNotice(_ message: String) { notices.append(message) }
    func hide(completion: (() -> Void)?) {
        hideCount += 1
        completion?()
    }
}

private final class MockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

// MARK: - Tests

final class VoiceInputTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var secretStore: InMemorySecretStore!

    override func setUp() {
        super.setUp()
        suiteName = "com.voiceinput.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        secretStore = InMemorySecretStore()
    }

    override func tearDown() {
        MockURLProtocol.handler = nil
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        secretStore = nil
        super.tearDown()
    }

    // MARK: Settings & Keychain Error Propagation (P1-03)

    func testDefaultLanguageIsAutoDetectAndPersists() {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertEqual(settings.language, .auto)
        XCTAssertEqual(settings.language.rawValue, "auto")
        XCTAssertNil(settings.language.whisperLanguageCode)

        settings.language = .japanese
        let reloaded = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertEqual(reloaded.language, .japanese)
        XCTAssertEqual(reloaded.language.whisperLanguageCode, "ja")
    }

    func testAllSixLanguagesAvailable() {
        let codes = Set(RecognitionLanguage.allCases.map(\.rawValue))
        XCTAssertEqual(codes, ["auto", "zh-CN", "en-US", "ja-JP", "ko-KR", "fr-FR"])
    }

    func testLLMSettingsAtomicSaveAndKeychainFailureDoesNotCorruptExistingConfig() throws {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        try settings.saveLLMConfiguration(
            baseURL: "https://api.openai.com/v1",
            apiKey: "sk-initial-key",
            model: "gpt-4o-mini"
        )
        XCTAssertNil(defaults.string(forKey: AppSettings.Keys.llmAPIKey))
        XCTAssertEqual(secretStore.rawValue(for: AppSettings.Keys.llmAPIKey), "sk-initial-key")

        // Simulate Keychain write failure when switching provider: URL & Model must NOT update
        secretStore.saveFailure = .osStatus(errSecAuthFailed)
        XCTAssertThrowsError(try settings.saveLLMConfiguration(
            baseURL: "https://api.other-provider.com/v1",
            apiKey: "sk-new-key",
            model: "other-model"
        ))
        XCTAssertEqual(settings.llmBaseURL, "https://api.openai.com/v1")
        XCTAssertEqual(settings.llmModel, "gpt-4o-mini")
        XCTAssertEqual(secretStore.rawValue(for: AppSettings.Keys.llmAPIKey), "sk-initial-key")

        // Simulate Keychain delete failure when clearing API key
        secretStore.saveFailure = nil
        secretStore.deleteFailure = .osStatus(errSecInteractionNotAllowed)
        XCTAssertThrowsError(try settings.saveLLMConfiguration(
            baseURL: "https://api.openai.com/v1",
            apiKey: "",
            model: "gpt-4o-mini"
        ))
        XCTAssertEqual(secretStore.rawValue(for: AppSettings.Keys.llmAPIKey), "sk-initial-key")

        // When delete succeeds, API key is fully cleared
        secretStore.deleteFailure = nil
        try settings.saveLLMConfiguration(
            baseURL: "https://api.openai.com/v1",
            apiKey: "",
            model: "gpt-4o-mini"
        )
        XCTAssertEqual(settings.llmAPIKey, "")
        XCTAssertFalse(settings.isLLMConfigured)
    }

    func testLegacyUserDefaultsAPIKeyMigratesAndPreservesOnFailure() {
        defaults.set("sk-legacy-secret", forKey: AppSettings.Keys.llmAPIKey)
        secretStore.saveFailure = .osStatus(errSecAuthFailed)

        let failedSettings = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertNotNil(failedSettings.lastSecretError)
        // Legacy key is not silently dropped when Keychain save fails
        XCTAssertEqual(defaults.string(forKey: AppSettings.Keys.llmAPIKey), "sk-legacy-secret")

        // Once Keychain recovers, migration completes and deletes plaintext copy
        secretStore.saveFailure = nil
        XCTAssertEqual(failedSettings.llmAPIKey, "sk-legacy-secret")
        XCTAssertNil(defaults.string(forKey: AppSettings.Keys.llmAPIKey))
        XCTAssertEqual(secretStore.rawValue(for: AppSettings.Keys.llmAPIKey), "sk-legacy-secret")
    }

    // MARK: Waveform & RMS

    func testWaveformEnvelopeAttackReleaseAndBarWeights() {
        XCTAssertEqual(WaveformEnvelope.barWeights, [0.5, 0.8, 1.0, 0.75, 0.55])
        XCTAssertEqual(WaveformEnvelope.attackRate, 0.40, accuracy: 1e-9)
        XCTAssertEqual(WaveformEnvelope.releaseRate, 0.15, accuracy: 1e-9)

        var env = WaveformEnvelope()
        XCTAssertEqual(env.update(targetLevel: 1.0), 0.40, accuracy: 1e-9)
        XCTAssertEqual(env.update(targetLevel: 0.0), 0.34, accuracy: 1e-9)

        let bars = env.barLevels(jitterGenerator: { 0.0 })
        XCTAssertEqual(bars.count, 5)
        for (idx, weight) in WaveformEnvelope.barWeights.enumerated() {
            XCTAssertEqual(bars[idx], 0.34 * weight, accuracy: 1e-9)
        }

        let jittered = env.barLevels()
        for (idx, weight) in WaveformEnvelope.barWeights.enumerated() {
            let expected = 0.34 * weight
            XCTAssertLessThanOrEqual(abs(jittered[idx] - expected), 0.04 + 1e-9)
        }
    }

    func testRMSNormalization() {
        let quiet = SpeechRecognizerService.normalizeRMS(0.001)
        let normal = SpeechRecognizerService.normalizeRMS(0.05)
        let loud = SpeechRecognizerService.normalizeRMS(0.3)

        XCTAssertLessThan(quiet, normal)
        XCTAssertLessThan(normal, loud)
        XCTAssertGreaterThanOrEqual(quiet, 0.0)
        XCTAssertLessThanOrEqual(loud, 1.0)
    }

    // MARK: Input Source Classification

    func testCJKInputSourceDetectionDoesNotMisclassifyNonCJKNonASCII() {
        XCTAssertTrue(InputSourceManager.isCJKMetadata(
            sourceID: "com.apple.inputmethod.SCIM.ITABC",
            languages: ["zh-Hans"]
        ))
        XCTAssertTrue(InputSourceManager.isCJKMetadata(
            sourceID: "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese",
            languages: ["ja"]
        ))
        XCTAssertTrue(InputSourceManager.isCJKMetadata(
            sourceID: "im.rime.inputmethod.Squirrel.Hans",
            languages: ["zh-Hans"]
        ))
        XCTAssertFalse(InputSourceManager.isCJKMetadata(
            sourceID: "com.apple.keylayout.ABC",
            languages: ["en"]
        ))
        XCTAssertFalse(InputSourceManager.isCJKMetadata(
            sourceID: "com.apple.keylayout.Arabic",
            languages: ["ar"]
        ))
        XCTAssertFalse(InputSourceManager.isCJKMetadata(
            sourceID: "com.apple.keylayout.Hebrew",
            languages: ["he"]
        ))
    }

    // MARK: Fn Key State Machine (P2-01, P3-01)

    func testFnKeyStateMachineCombosCapsLockSyntheticEventsAndTapDisabled() {
        var sm = FnKeyStateMachine()

        // Press & release Fn alone
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false),
            .fnDown(suppressEvent: true)
        )
        // Synthetic keyDown (our own Cmd+V or third-party) must NOT cancel Fn
        XCTAssertEqual(sm.handleKeyDown(isSynthetic: true), .none(suppressEvent: false))
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: false, hasOtherModifiers: false),
            .fnUp(suppressEvent: true)
        )

        // Hardware keyDown cancels Fn
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false),
            .fnDown(suppressEvent: true)
        )
        XCTAssertEqual(sm.handleKeyDown(isSynthetic: false), .fnCancel(suppressEvent: false))
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: false, hasOtherModifiers: false),
            .none(suppressEvent: true)
        )

        // Fn + CapsLock cancels Fn (P3-01)
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false, capsLockActive: false),
            .fnDown(suppressEvent: true)
        )
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_CapsLock), fnFlagPresent: true, hasOtherModifiers: false, capsLockActive: true),
            .fnCancel(suppressEvent: false)
        )
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: false, hasOtherModifiers: false, capsLockActive: true),
            .none(suppressEvent: true)
        )

        // Fn + Shift cancels Fn
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false),
            .fnDown(suppressEvent: true)
        )
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_Shift), fnFlagPresent: true, hasOtherModifiers: true),
            .fnCancel(suppressEvent: false)
        )
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: false, hasOtherModifiers: false),
            .none(suppressEvent: true)
        )

        // Event tap disabled while Fn held -> fnCancel
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false),
            .fnDown(suppressEvent: true)
        )
        XCTAssertEqual(sm.handleTapDisabled(), .fnCancel(suppressEvent: false))
        XCTAssertFalse(sm.isFnDown)
    }

    func testConfigurableRightOptionHotkeyStateMachineAndPersistence() {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertEqual(settings.pushToTalkKey, .fn)
        settings.pushToTalkKey = .rightOption
        XCTAssertEqual(AppSettings(defaults: defaults, secretStore: secretStore).pushToTalkKey, .rightOption)

        var sm = FnKeyStateMachine(hotkey: .rightOption)
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_RightOption), fnFlagPresent: true, hasOtherModifiers: false),
            .fnDown(suppressEvent: false)
        )
        XCTAssertEqual(
            sm.handleFlagsChanged(keyCode: Int64(kVK_RightOption), fnFlagPresent: false, hasOtherModifiers: false),
            .fnUp(suppressEvent: false)
        )
    }

    // MARK: LLM URL, Redirect Policy, Truncation, Conservative Guard & HTTP Contract

    func testLLMEndpointURLAndRedirectPolicy() {
        XCTAssertEqual(
            LLMRefiner.buildEndpointURL(baseURL: "https://api.openai.com/v1")?.absoluteString,
            "https://api.openai.com/v1/chat/completions"
        )
        XCTAssertEqual(
            LLMRefiner.buildEndpointURL(baseURL: "http://localhost:11434/v1")?.absoluteString,
            "http://localhost:11434/v1/chat/completions"
        )
        XCTAssertThrowsError(try LLMRefiner.validatedEndpointURL(baseURL: "http://example.com/v1")) { error in
            XCTAssertEqual(error as? LLMRefinerError, .insecureBaseURL)
        }

        // Redirect policy (P1-04)
        let origHTTPS = URL(string: "https://api.openai.com/v1/chat/completions")!
        let sameOriginHTTPS = URL(string: "https://api.openai.com/v2/chat/completions")!
        let downgradeHTTP = URL(string: "http://api.openai.com/v1/chat/completions")!
        let crossOriginHTTPS = URL(string: "https://evil.example.com/v1/chat/completions")!

        XCTAssertTrue(LLMRefiner.isRedirectAllowed(from: origHTTPS, to: sameOriginHTTPS))
        XCTAssertFalse(LLMRefiner.isRedirectAllowed(from: origHTTPS, to: downgradeHTTP))
        XCTAssertFalse(LLMRefiner.isRedirectAllowed(from: origHTTPS, to: crossOriginHTTPS))
    }

    func testLLMConservativeOutputGuard() {
        // Legitimate phonetic tech-term fix passes
        XCTAssertTrue(LLMRefiner.isConservativeOutput(original: "配森和杰森", refined: "Python 和 JSON"))
        // Identical text passes
        XCTAssertTrue(LLMRefiner.isConservativeOutput(original: "今天天气不错", refined: "今天天气不错"))
        // Chatty prefix rejected
        XCTAssertFalse(LLMRefiner.isConservativeOutput(
            original: "今天天气不错",
            refined: "修正后的文本：今天天气不错"
        ))
        // Added markdown code fence rejected
        XCTAssertFalse(LLMRefiner.isConservativeOutput(
            original: "写一个配森函数",
            refined: "```python\ndef foo(): pass\n```"
        ))
        // Severe truncation on long input rejected
        XCTAssertFalse(LLMRefiner.isConservativeOutput(
            original: "这是一段比较长的中文语音听写内容用来测试模型是否把后半段给截断或者总结掉了",
            refined: "这是一段中文"
        ))
    }

    func testLLMRefinerPayloadHeadersTruncationAndRedirectBlocking() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let refiner = LLMRefiner(session: session)
        let llmConfig = LLMConfiguration(
            baseURL: "https://api.openai.com/v1",
            apiKey: "sk-mock",
            model: "gpt-4o-mini"
        )

        // 1. Verify headers + JSON request body (model, temperature, system prompt, user content)
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-mock")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")

            if let bodyData = request.httpBody,
               let json = try JSONSerialization.jsonObject(with: bodyData) as? [String: Any] {
                XCTAssertEqual(json["model"] as? String, "gpt-4o-mini")
                XCTAssertEqual(json["temperature"] as? Double, 0.0)
                let messages = json["messages"] as? [[String: String]]
                XCTAssertEqual(messages?.count, 2)
                XCTAssertEqual(messages?.first?["role"], "system")
                XCTAssertEqual(messages?.last?["content"], "配森和杰森")
            }

            let responseJSON = #"{"choices":[{"finish_reason":"stop","message":{"content":"Python 和 JSON"}}]}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(responseJSON.utf8))
        }

        let refined = try await refiner.refine(text: "配森和杰森", configuration: llmConfig)
        XCTAssertEqual(refined, "Python 和 JSON")

        // 2. Truncated finish_reason="length" must be rejected (P2-04) — use distinct input to bypass LRU cache
        MockURLProtocol.handler = { request in
            let body = #"{"choices":[{"finish_reason":"length","message":{"content":"Python 和"}}]}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        do {
            _ = try await refiner.refine(text: "配森和杰森截断测试", configuration: llmConfig)
            XCTFail("Expected truncatedResponse error")
        } catch let error as LLMRefinerError {
            XCTAssertEqual(error, .truncatedResponse(reason: "length"))
        }

        // 3. Blocked 307 redirect must fail with redirectBlocked (P1-04)
        MockURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 307,
                httpVersion: nil,
                headerFields: ["Location": "http://evil.example.com/steal"]
            )!
            return (response, Data())
        }

        do {
            _ = try await refiner.refine(text: "测试", configuration: llmConfig)
            XCTFail("Expected redirectBlocked error")
        } catch let error as LLMRefinerError {
            XCTAssertEqual(error, .redirectBlocked("http://evil.example.com/steal"))
        }
    }

    // MARK: DictationSessionController (P1-01, P1-02, P2-03, P2-05, P3-03)

    @MainActor
    func testStopReentrancyDoesNotDoubleInject() async {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        let speech = MockSpeechRecognizer()
        speech.stopDelayNanoseconds = 60_000_000
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "你好世界", isFinal: true, timedOut: false)

        let injector = MockTextInjector()
        let llm = MockLLMRefiner()
        let focus = MockFocusTracker()
        let hud = MockHUD()

        let controller = DictationSessionController(
            settings: settings,
            speechService: speech,
            textInjector: injector,
            llmRefiner: llm,
            focusTracker: focus,
            hud: hud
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
    func testFocusBindingFailClosedAndABASwitchCancelsInjection() async {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        let speech = MockSpeechRecognizer()
        speech.stopDelayNanoseconds = 40_000_000
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "测试文本", isFinal: true, timedOut: false)

        let injector = MockTextInjector()
        let llm = MockLLMRefiner()
        let focus = MockFocusTracker()
        let hud = MockHUD()

        let controller = DictationSessionController(
            settings: settings,
            speechService: speech,
            textInjector: injector,
            llmRefiner: llm,
            focusTracker: focus,
            hud: hud
        )

        // 1. Fail-closed when frontmost PID is nil at start (P1-02)
        focus.currentPID = nil
        controller.handleFnDown()
        XCTAssertEqual(controller.state, .idle)

        // 2. A -> B -> A mid-session switch cancels injection (P2-05)
        focus.currentPID = 1001
        controller.handleFnDown()
        let task = controller.handleFnUp()
        try? await Task.sleep(nanoseconds: 10_000_000)
        focus.simulateAppSwitch(to: 2002) // switched to B
        focus.simulateAppSwitch(to: 1001) // switched back to A

        await task?.value
        XCTAssertTrue(injector.injectedTexts.isEmpty)
        XCTAssertEqual(hud.notices.last, "Focus changed — cancelled")
        XCTAssertEqual(controller.state, .idle)
    }

    @MainActor
    func testCancelDuringInjectionPreventsPaste() async {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        let speech = MockSpeechRecognizer()
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "不应注入", isFinal: true, timedOut: false)

        let injector = MockTextInjector()
        injector.prePostDelayNanoseconds = 60_000_000
        let llm = MockLLMRefiner()
        let focus = MockFocusTracker()
        let hud = MockHUD()

        let controller = DictationSessionController(
            settings: settings,
            speechService: speech,
            textInjector: injector,
            llmRefiner: llm,
            focusTracker: focus,
            hud: hud
        )

        controller.handleFnDown()
        let task = controller.handleFnUp()
        try? await Task.sleep(nanoseconds: 15_000_000)
        controller.handleFnCancel()
        await task?.value

        XCTAssertTrue(injector.injectedTexts.isEmpty)
        XCTAssertEqual(controller.state, .idle)
    }

    @MainActor
    func testCancelledLLMTaskDoesNotPolluteNewSessionNotice() async throws {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        try settings.saveLLMConfiguration(baseURL: "https://api.openai.com/v1", apiKey: "sk-test", model: "gpt-4o-mini")
        settings.llmEnabled = true

        let speech = MockSpeechRecognizer()
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "第一句", isFinal: true, timedOut: false)
        speech.stopOutcomesBySession[2] = SpeechRecognitionOutcome(text: "第二句", isFinal: true, timedOut: false)

        let injector = MockTextInjector()
        let llm = MockLLMRefiner()
        llm.delayNanoseconds = 60_000_000
        llm.result = .failure(LLMRefinerError.httpError(statusCode: 500, message: "Boom"))

        let focus = MockFocusTracker()
        let hud = MockHUD()
        var statusMessages: [String?] = []

        let controller = DictationSessionController(
            settings: settings,
            speechService: speech,
            textInjector: injector,
            llmRefiner: llm,
            focusTracker: focus,
            hud: hud
        )
        controller.onStatusMessage = { statusMessages.append($0) }

        controller.handleFnDown()
        let firstTask = controller.handleFnUp()
        try? await Task.sleep(nanoseconds: 15_000_000)

        // Cancel session 1 while LLM is in flight, then start session 2
        controller.handleFnCancel()
        controller.handleFnDown()
        await firstTask?.value

        // Session 1's cancelled LLM failure must NOT emit "LLM failed; injected raw text"
        XCTAssertFalse(statusMessages.compactMap { $0 }.contains("LLM failed; injected raw text"))
    }

    @MainActor
    func testSpeechErrorDuringRecordingResetsControllerToIdle() async {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        let speech = MockSpeechRecognizer()
        let injector = MockTextInjector()
        let llm = MockLLMRefiner()
        let focus = MockFocusTracker()
        let hud = MockHUD()

        let controller = DictationSessionController(
            settings: settings,
            speechService: speech,
            textInjector: injector,
            llmRefiner: llm,
            focusTracker: focus,
            hud: hud
        )

        controller.handleFnDown()
        XCTAssertNotEqual(controller.state, .idle)

        speech.onError?(1, SpeechServiceError.microphoneNotAuthorized)
        try? await Task.sleep(nanoseconds: 20_000_000)

        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(speech.cancelledSessionIDs, [1])
    }

    @MainActor
    func testSuccessfulLLMRefinementInjectsRefinedText() async throws {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        try settings.saveLLMConfiguration(baseURL: "https://api.openai.com/v1", apiKey: "sk-test", model: "gpt-4o-mini")
        settings.llmEnabled = true

        let speech = MockSpeechRecognizer()
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "配森", isFinal: true, timedOut: false)

        let injector = MockTextInjector()
        let llm = MockLLMRefiner()
        llm.result = .success("Python")

        let focus = MockFocusTracker()
        let hud = MockHUD()

        let controller = DictationSessionController(
            settings: settings,
            speechService: speech,
            textInjector: injector,
            llmRefiner: llm,
            focusTracker: focus,
            hud: hud
        )

        controller.handleFnDown()
        await controller.handleFnUp()?.value

        XCTAssertEqual(injector.injectedTexts, ["Python"])
        XCTAssertEqual(hud.refiningShownCount, 1)
        XCTAssertEqual(controller.state, .idle)
    }

    // MARK: Multilingual ASR (Whisper / SenseVoice)

    func testASRSettingsPersistenceAndKeychainStorage() throws {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertEqual(settings.asrEngine, .appleSpeech)
        XCTAssertFalse(settings.isWhisperASRConfigured)

        try settings.saveASRConfiguration(
            engine: .whisperAPI,
            baseURL: "https://api.siliconflow.cn/v1",
            apiKey: "sk-asr-secret",
            model: "FunAudioLLM/SenseVoiceSmall"
        )

        XCTAssertEqual(settings.asrEngine, .whisperAPI)
        XCTAssertTrue(settings.isWhisperASRConfigured)
        XCTAssertNil(defaults.string(forKey: AppSettings.Keys.asrAPIKey))
        XCTAssertEqual(secretStore.rawValue(for: AppSettings.Keys.asrAPIKey), "sk-asr-secret")

        let reloaded = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertEqual(reloaded.asrEngine, .whisperAPI)
        XCTAssertEqual(reloaded.asrBaseURL, "https://api.siliconflow.cn/v1")
        XCTAssertEqual(reloaded.asrModel, "FunAudioLLM/SenseVoiceSmall")
        XCTAssertEqual(reloaded.asrAPIKey, "sk-asr-secret")
    }

    func testWhisperWAVEncodingAndMultipartPayload() throws {
        let samples: [Int16] = [0, 1000, -1000, 32767, -32768]
        let wav = WhisperTranscriptionService.encodeWAV(samples: samples, sampleRate: 16_000)

        XCTAssertEqual(wav.count, 44 + samples.count * 2)
        XCTAssertEqual(String(data: wav.subdata(in: 0..<4), encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wav.subdata(in: 8..<12), encoding: .ascii), "WAVE")
        XCTAssertEqual(String(data: wav.subdata(in: 36..<40), encoding: .ascii), "data")

        let body = WhisperTranscriptionService.buildMultipartBody(
            wavData: wav,
            model: "whisper-large-v3-turbo",
            boundary: "TestBoundary"
        )
        let bodyPrefix = String(data: body.prefix(300), encoding: .utf8) ?? ""
        XCTAssertTrue(bodyPrefix.contains("name=\"model\"\r\n\r\nwhisper-large-v3-turbo"))
        XCTAssertTrue(bodyPrefix.contains("name=\"response_format\"\r\n\r\njson"))
        XCTAssertTrue(bodyPrefix.contains("filename=\"audio.wav\""))
    }

    func testWhisperTranscriptionURLValidationAndPresetDetection() throws {
        let groqURL = try WhisperTranscriptionService.validatedTranscriptionURL(
            baseURL: "https://api.groq.com/openai/v1"
        )
        XCTAssertEqual(groqURL.absoluteString, "https://api.groq.com/openai/v1/audio/transcriptions")

        let localURL = try WhisperTranscriptionService.validatedTranscriptionURL(
            baseURL: "http://127.0.0.1:8080/v1"
        )
        XCTAssertEqual(localURL.absoluteString, "http://127.0.0.1:8080/v1/audio/transcriptions")

        XCTAssertThrowsError(
            try WhisperTranscriptionService.validatedTranscriptionURL(baseURL: "http://remote.example.com/v1")
        ) { error in
            XCTAssertEqual(error as? WhisperASRError, .insecureBaseURL)
        }

        XCTAssertEqual(ASRProviderPreset.detect(from: "https://api.groq.com/openai/v1"), .groq)
        XCTAssertEqual(ASRProviderPreset.detect(from: "https://dashscope.aliyuncs.com/compatible-mode/v1"), .dashScope)
        XCTAssertEqual(ASRProviderPreset.detect(from: "https://api.siliconflow.cn/v1"), .siliconFlow)
        XCTAssertEqual(ASRProviderPreset.detect(from: "https://api.openai.com/v1"), .openAI)
        XCTAssertEqual(ASRProviderPreset.detect(from: "http://127.0.0.1:8080/v1"), .localWhisper)
    }

    func testWhisperTranscribeWAVHTTPContract() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        let service = WhisperTranscriptionService(settings: settings, session: session)

        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.absoluteString, "https://api.groq.com/openai/v1/audio/transcriptions")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer gsk-test")
            XCTAssertTrue(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)

            let body = #"{"text":"我在用 VoiceInput，like とても便利だし 정말 좋아요!"}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let wav = WhisperTranscriptionService.encodeWAV(samples: [0, 500, -500], sampleRate: 16_000)
        let asrConfig = ASRConfiguration(
            baseURL: "https://api.groq.com/openai/v1",
            apiKey: "gsk-test",
            model: "whisper-large-v3-turbo"
        )
        let transcript = try await service.transcribeWAV(wavData: wav, configuration: asrConfig)
        XCTAssertEqual(transcript, "我在用 VoiceInput，like とても便利だし 정말 좋아요!")
    }

    func testLocalWhisperCatalogManagerAndTranscriptCleaning() throws {
        XCTAssertEqual(LocalWhisperModel.catalog.count, 3)
        XCTAssertEqual(LocalWhisperModel.catalog.first?.id, "large-v3-turbo-q5_0")
        XCTAssertEqual(LocalWhisperModel.find(id: "large-v3-turbo-q5_0").filename, "ggml-large-v3-turbo-q5_0.bin")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("voiceinput-models-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = LocalASRModelManager(modelsDirectory: tempDir)
        let tinyModel = LocalWhisperModel(
            id: "tiny-test",
            displayName: "Tiny Test",
            filename: "ggml-tiny-test.bin",
            sizeDescription: "1 KB",
            detailDescription: "Test model",
            expectedMinBytes: 100
        )

        XCTAssertFalse(manager.isInstalled(tinyModel))
        let fileURL = manager.modelURL(for: tinyModel)
        try Data(repeating: 0xAB, count: 128).write(to: fileURL)
        XCTAssertTrue(manager.isInstalled(tinyModel))

        try manager.deleteModel(tinyModel)
        XCTAssertFalse(manager.isInstalled(tinyModel))

        XCTAssertEqual(LocalWhisperService.cleanTranscript("  [BLANK_AUDIO]  "), "")
        XCTAssertEqual(LocalWhisperService.cleanTranscript("  Hello 世界 こんにちは 안녕하세요 \n"), "Hello 世界 こんにちは 안녕하세요")

        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertEqual(settings.localWhisperModelID, "large-v3-turbo-q5_0")

        // ModelDownloadSource URLs & persistence
        let turbo = LocalWhisperModel.find(id: "large-v3-turbo-q5_0")
        XCTAssertEqual(
            turbo.downloadURL(for: .modelScope).absoluteString,
            "https://modelscope.cn/models/iceCream2025/whisper.cpp/resolve/master/ggml-large-v3-turbo-q5_0.bin"
        )
        XCTAssertEqual(
            turbo.downloadURL(for: .hfMirror).absoluteString,
            "https://hf-mirror.com/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin"
        )
        XCTAssertEqual(
            turbo.downloadURL(for: .huggingFace).absoluteString,
            "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin"
        )
        settings.modelDownloadSource = .huggingFace
        XCTAssertEqual(AppSettings(defaults: defaults, secretStore: secretStore).modelDownloadSource, .huggingFace)
    }

    func testVADSilenceTrimmingAndHistoryStoreAndVocabulary() {
        // 0.5s leading silence + 0.3s speech tone + 0.5s trailing silence at 16kHz
        let silence = Array(repeating: Int16(0), count: 8_000)
        let speech = (0..<4_800).map { Int16(sin(Double($0) * 0.1) * 4000.0) }
        let combined = silence + speech + silence
        let trimmed = FastPCMAudioRecorder.trimSilence(samples: combined, sampleRate: 16_000)

        XCTAssertGreaterThan(trimmed.count, speech.count)
        XCTAssertLessThan(trimmed.count, combined.count)

        // Pure silence trims to empty (prevents Whisper silence hallucinations)
        XCTAssertTrue(FastPCMAudioRecorder.trimSilence(samples: silence, sampleRate: 16_000).isEmpty)

        // Multi-clause pause splitting (for per-clause ZH/EN/JA/KO auto language detection)
        let clause1 = (0..<6_400).map { Int16(sin(Double($0) * 0.1) * 4000.0) } // 400ms
        let pause = Array(repeating: Int16(0), count: 6_400)                    // 400ms pause
        let clause2 = (0..<6_400).map { Int16(sin(Double($0) * 0.12) * 4000.0) } // 400ms
        let clauses = FastPCMAudioRecorder.splitByPauses(samples: clause1 + pause + clause2, sampleRate: 16_000)
        XCTAssertEqual(clauses.count, 2)

        // History store append, ordering, delete, clear
        let history = DictationHistoryStore(defaults: defaults)
        history.append(text: "第一条", engineLabel: "Local Whisper", languageLabel: "Auto", latencyMs: 240)
        history.append(text: "第二条", engineLabel: "Qwen3", languageLabel: "中文", latencyMs: 310)
        XCTAssertEqual(history.records.count, 2)
        XCTAssertEqual(history.records.first?.text, "第二条")
        XCTAssertEqual(history.records.first?.latencyMs, 310)

        history.delete(id: history.records[0].id)
        XCTAssertEqual(history.records.count, 1)
        history.clearAll()
        XCTAssertTrue(history.records.isEmpty)

        // Custom vocabulary parsing & LLM privacy toggle default (false)
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertFalse(settings.sendVoiceProfileToLLM)
        settings.sendVoiceProfileToLLM = true
        XCTAssertTrue(AppSettings(defaults: defaults, secretStore: secretStore).sendVoiceProfileToLLM)
        settings.customVocabulary = "VoiceInput, Qwen3-ASR，ModelScope\nCloudflare"
        XCTAssertEqual(settings.customVocabularyTerms, ["VoiceInput", "Qwen3-ASR", "ModelScope", "Cloudflare"])

        // SmartPunctuator tone & pause inference
        XCTAssertEqual(SmartPunctuator.punctuate("今天天气怎么样"), "今天天气怎么样？")
        XCTAssertEqual(SmartPunctuator.punctuate("这个功能可以吗"), "这个功能可以吗？")
        XCTAssertEqual(SmartPunctuator.punctuate("这个设计太棒了"), "这个设计太棒了！")
        XCTAssertEqual(SmartPunctuator.punctuate("我已经完成了全部重构工作"), "我已经完成了全部重构工作。")
        XCTAssertEqual(SmartPunctuator.punctuate("what time is it"), "what time is it?")
        XCTAssertEqual(SmartPunctuator.punctuate("hello world"), "hello world.")

        // PersonalVoiceProfileStore local learning, accent override & tone inference
        let profile = PersonalVoiceProfileStore(defaults: defaults)
        profile.accent = .englishUK
        XCTAssertEqual(profile.accent.englishLocaleOverride?.identifier, "en-GB")
        profile.learn(from: "Deploy VoiceInput to Cloudflare Pages")
        profile.learn(from: "Cloudflare Workers and VoiceInput")
        XCTAssertTrue(profile.topLearnedTerms().contains("VoiceInput"))
        XCTAssertTrue(profile.topLearnedTerms().contains("Cloudflare"))
        XCTAssertEqual(DetectedTone.infer(text: "这个可以吗？", peakRMS: 0.3), .inquisitive)
        XCTAssertEqual(DetectedTone.infer(text: "太棒了！", peakRMS: 0.8), .energetic)
        profile.reset()
        XCTAssertTrue(profile.topLearnedTerms().isEmpty)
    }

    func testSpeakerVoiceprintExtractionSimilarityFilteringAndEnrollment() {
        // Primary speaker: rich low-mid harmonics (180Hz + 360Hz + 540Hz)
        let primaryA: [Int16] = (0..<8_000).map { i in
            let t = Double(i) / 16_000.0
            let s = 0.55 * sin(2 * .pi * 180 * t) + 0.30 * sin(2 * .pi * 360 * t) + 0.15 * sin(2 * .pi * 540 * t)
            return Int16(s * 9000.0)
        }
        let primaryB: [Int16] = (0..<8_000).map { i in
            let t = Double(i) / 16_000.0
            let s = 0.52 * sin(2 * .pi * 185 * t) + 0.32 * sin(2 * .pi * 370 * t) + 0.16 * sin(2 * .pi * 555 * t)
            return Int16(s * 8500.0)
        }
        // Interrupting background speaker: distinct high-pitched formant profile (1200Hz + 2400Hz)
        let interrupter: [Int16] = (0..<8_000).map { i in
            let t = Double(i) / 16_000.0
            let s = 0.6 * sin(2 * .pi * 1200 * t) + 0.4 * sin(2 * .pi * 2400 * t)
            return Int16(s * 6000.0)
        }

        let vecA = SpeakerVoiceprintFilter.extractVector(from: primaryA)
        let vecB = SpeakerVoiceprintFilter.extractVector(from: primaryB)
        let vecOther = SpeakerVoiceprintFilter.extractVector(from: interrupter)

        XCTAssertNotNil(vecA)
        XCTAssertNotNil(vecB)
        XCTAssertNotNil(vecOther)
        XCTAssertEqual(vecA?.count, SpeakerVoiceprintFilter.vectorDimension)

        let sameSim = SpeakerVoiceprintFilter.cosineSimilarity(vecA!, vecB!)
        let otherSim = SpeakerVoiceprintFilter.cosineSimilarity(vecA!, vecOther!)
        XCTAssertGreaterThan(sameSim, 0.90)
        XCTAssertLessThan(otherSim, sameSim - 0.25)

        // Filtering drops interrupting background speaker while preserving primary speaker's clause
        let kept = SpeakerVoiceprintFilter.filterClauses([primaryB, interrupter], referenceVoiceprint: vecA!)
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(kept[0].count, primaryB.count)

        // PersonalVoiceProfileStore requires 3 samples before activating enrolledVoiceprint
        let profile = PersonalVoiceProfileStore(defaults: defaults)
        XCTAssertNil(profile.enrolledVoiceprint)
        profile.enrollVoiceprint(from: primaryA)
        profile.enrollVoiceprint(from: primaryB)
        XCTAssertNil(profile.enrolledVoiceprint)
        profile.enrollVoiceprint(from: primaryA)
        XCTAssertNotNil(profile.enrolledVoiceprint)
        XCTAssertEqual(profile.voiceprintSamplesCount, 3)
    }

    @MainActor
    func testConcurrentMultiAppDictationWhilePreviousRefining() async throws {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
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
        focus.currentPID = 1001 // App A
        let hud = MockHUD()
        var draftFallbacks: [(String, String)] = []

        let controller = DictationSessionController(
            settings: settings,
            speechService: speech,
            textInjector: injector,
            llmRefiner: llm,
            focusTracker: focus,
            hud: hud
        )
        controller.onDraftFallback = { text, hint in
            draftFallbacks.append((text, hint))
        }

        // Session 1 starts in App A and releases -> enters slow LLM refining
        controller.handleFnDown()
        let task1 = controller.handleFnUp()
        XCTAssertNotNil(task1)

        // Immediately switch to App B and start Session 2 while Session 1 is still refining!
        focus.simulateAppSwitch(to: 2002)
        controller.handleFnDown()
        XCTAssertEqual(controller.activeSessionCount, 2)
        let task2 = controller.handleFnUp()
        XCTAssertNotNil(task2)

        await task1?.value
        await task2?.value

        // Session 1 (App A) saw focus change -> saved safely to Draft Pad without pasting into App B
        // Session 2 (App B) stayed focused -> pasted cleanly into App B!
        XCTAssertEqual(injector.injectedTexts, ["精修完成"])
        XCTAssertTrue(draftFallbacks.contains(where: { $0.1.contains("窗口已切换") }))
        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(controller.activeSessionCount, 0)
    }

    func testSpeechEnhancementAGCHPFAndInstantTermCorrectionsAndHallucinationGuard() {
        // Quiet 440Hz speech + large DC offset (+3000) -> enhanceSpeechForASR strips DC & boosts level cleanly
        let quietWithDC: [Int16] = (0..<3_200).map { i in
            let t = Double(i) / 16_000.0
            return Int16(3000.0 + sin(2 * .pi * 440.0 * t) * 400.0)
        }
        let enhanced = FastPCMAudioRecorder.enhanceSpeechForASR(samples: quietWithDC, sampleRate: 16_000)
        XCTAssertEqual(enhanced.count, quietWithDC.count)
        let meanAfter = abs(enhanced.map(Double.init).reduce(0, +) / Double(enhanced.count))
        XCTAssertLessThan(meanAfter, 150.0) // DC offset removed
        let peakAfter = enhanced.map { abs(Int($0)) }.max() ?? 0
        XCTAssertGreaterThan(peakAfter, 1000) // Quiet speech boosted
        XCTAssertLessThanOrEqual(peakAfter, 32_767) // Zero clipping

        // Zero-latency instant term corrections (works even with LLM disabled)
        XCTAssertEqual(LLMRefiner.applyInstantTermCorrections("用配森写一个码克当工具"), "用Python写一个Markdown工具")
        XCTAssertEqual(LLMRefiner.applyInstantTermCorrections("今天天气不错"), "今天天气不错")

        // Whisper phantom hallucination stripping
        XCTAssertEqual(LocalWhisperService.cleanTranscript("Thanks for watching!"), "")
        XCTAssertEqual(LocalWhisperService.cleanTranscript("ご視聴ありがとうございました。"), "")
        XCTAssertEqual(LocalWhisperService.cleanTranscript("[MUSIC] 你好"), "你好")
    }

    func testDashScopeQwen3ASRUsesChatCompletionsInputAudioContract() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        let service = WhisperTranscriptionService(settings: settings, session: session)

        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.absoluteString, "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-dash")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")

            var bodyData = request.httpBody ?? Data()
            if bodyData.isEmpty, let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var buf = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let read = stream.read(&buf, maxLength: buf.count)
                    if read > 0 { bodyData.append(buf, count: read) } else { break }
                }
            }
            let bodyStr = String(data: bodyData, encoding: .utf8) ?? ""
            XCTAssertTrue(bodyStr.contains("\"input_audio\""))
            XCTAssertTrue(bodyStr.contains("base64,"))

            let responseJSON = #"{"choices":[{"message":{"content":"千问三语识别测试成功"}}]}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(responseJSON.utf8))
        }

        let wav = WhisperTranscriptionService.encodeWAV(samples: [0, 500, -500], sampleRate: 16_000)
        let dashConfig = ASRConfiguration(
            baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1",
            apiKey: "sk-dash",
            model: "qwen3-asr-flash"
        )
        let text = try await service.transcribeWAV(wavData: wav, configuration: dashConfig)
        XCTAssertEqual(text, "千问三语识别测试成功")
    }

    func testVoiceInput20FeaturesClipboardPerAppLANDoubleTapLock() {
        // 1. ClipboardHistoryStore dedup + ordering + delete
        let clip = ClipboardHistoryStore(defaults: defaults)
        clip.append(text: "old-secret-code", sourceLabel: "Previous Clipboard")
        clip.append(text: "dictated line", sourceLabel: "Cursor")
        clip.append(text: "old-secret-code", sourceLabel: "Previous Clipboard") // bubbles to top
        XCTAssertEqual(clip.records.count, 2)
        XCTAssertEqual(clip.records.first?.text, "old-secret-code")

        // 2. Per-App Profile Auto-Enter safety
        XCTAssertEqual(AppProfileRuleEngine.classify(bundleID: "com.apple.Terminal"), .terminalOrIDE)
        XCTAssertEqual(AppProfileRuleEngine.classify(bundleID: "com.tencent.xinWeChat"), .chatOrIM)
        XCTAssertFalse(AppProfileRuleEngine.shouldAutoPressEnter(globalAutoEnter: true, smartProfilesEnabled: true, category: .terminalOrIDE))
        XCTAssertTrue(AppProfileRuleEngine.shouldAutoPressEnter(globalAutoEnter: true, smartProfilesEnabled: true, category: .chatOrIM))
        XCTAssertTrue(AppProfileRuleEngine.shouldAutoPressEnter(globalAutoEnter: true, smartProfilesEnabled: false, category: .terminalOrIDE))

        // 3. Private LAN host validation (strict RFC1918 + loopback allowed; unauthenticated .local & public HTTP rejected per JD-005/JD4-002)
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("192.168.1.50"))
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("10.0.0.12"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("gpu-box.local"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("api.example.com"))
        XCTAssertNoThrow(try LLMRefiner.validatedEndpointURL(baseURL: "http://192.168.1.50:8080/v1"))

        // 4. Double-Tap Toggle Lock (Hands-Free Mode)
        var sm = FnKeyStateMachine(hotkey: .fn)
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false, timestamp: 1.0), .fnDown(suppressEvent: true))
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: false, hasOtherModifiers: false, timestamp: 1.1), .fnUp(suppressEvent: true))
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false, timestamp: 1.25), .fnToggleLocked(suppressEvent: true))
        XCTAssertTrue(sm.isToggleLocked)
        // Release does NOT stop recording while locked
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: false, hasOtherModifiers: false, timestamp: 1.35), .none(suppressEvent: true))
        // Pressing again stops hands-free recording
        XCTAssertEqual(sm.handleFlagsChanged(keyCode: Int64(kVK_Function), fnFlagPresent: true, hasOtherModifiers: false, timestamp: 5.0), .fnUp(suppressEvent: true))
        XCTAssertFalse(sm.isToggleLocked)
    }

    @MainActor
    func testVoiceCommandModeTabToggleRewritesSelectedText() async throws {
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        try settings.saveLLMConfiguration(baseURL: "https://api.openai.com/v1", apiKey: "sk-test", model: "gpt-4o-mini")
        // Note: Command Mode works even when regular llmEnabled is false, as long as LLM API is configured
        settings.llmEnabled = false

        let speech = MockSpeechRecognizer()
        speech.stopOutcomesBySession[1] = SpeechRecognitionOutcome(text: "翻译成英文", isFinal: true, timedOut: false)
        let injector = MockTextInjector()
        let llm = MockLLMRefiner()
        llm.result = .success("Hello, world!")

        final class SelectedTextFocusTracker: FocusTracking {
            var onFrontmostAppChanged: ((pid_t?) -> Void)?
            func currentFrontmostAppPID() -> pid_t? { 1001 }
            func readSelectedText() -> String? { "你好，世界！" }
        }
        let focus = SelectedTextFocusTracker()
        let hud = MockHUD()

        let controller = DictationSessionController(
            settings: settings,
            speechService: speech,
            textInjector: injector,
            llmRefiner: llm,
            focusTracker: focus,
            hud: hud
        )

        controller.handleFnDown()
        controller.handleTabToggleCommandMode()
        await controller.handleFnUp()?.value

        XCTAssertEqual(injector.injectedTexts, ["Hello, world!"])
        XCTAssertEqual(controller.state, .idle)
    }

    @MainActor
    func testCodeReviewSecurityAndCorrectnessFixes() async {
        // 1. Concealed/transient password-manager pasteboard types are detected
        XCTAssertTrue(ClipboardHistoryStore.containsSensitiveMarker(types: [
            .string,
            NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        ]))
        XCTAssertTrue(ClipboardHistoryStore.containsSensitiveMarker(types: [
            NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
        ]))
        XCTAssertFalse(ClipboardHistoryStore.containsSensitiveMarker(types: [.string]))

        // 2. Safe defaults (opt-in Auto-Enter, opt-in system clipboard capture, opt-in voiceprint filter)
        let settings = AppSettings(defaults: defaults, secretStore: secretStore)
        XCTAssertFalse(settings.autoPressEnter)
        XCTAssertFalse(settings.captureSystemClipboardHistory)
        XCTAssertTrue(settings.smartPunctuationEnabled)
        let profile = PersonalVoiceProfileStore(defaults: defaults)
        XCTAssertFalse(profile.voiceprintFilterEnabled)

        // 3. Smart Per-App Profiles blocks Auto-Enter in Terminals/IDEs/Docs while allowing Chat & general apps
        XCTAssertTrue(AppProfileRuleEngine.shouldAutoPressEnter(
            globalAutoEnter: true,
            smartProfilesEnabled: true,
            category: .general
        ))
        XCTAssertFalse(AppProfileRuleEngine.shouldAutoPressEnter(
            globalAutoEnter: true,
            smartProfilesEnabled: true,
            category: .documentOrMail
        ))

        // 4. Same-PID window/tab/channel switch is caught by WindowFocusSignature
        let sigA = WindowFocusSignature(windowElement: nil, windowTitle: "Slack - #general")
        let sigB = WindowFocusSignature(windowElement: nil, windowTitle: "Slack - #boss-dm")
        XCTAssertTrue(sigA.matches(sigA))
        XCTAssertFalse(sigA.matches(sigB))

        // 5. Real "Thank you." is preserved on normal speech, stripped only when near-silent
        XCTAssertEqual(LocalWhisperService.cleanTranscript("Thank you.", isNearSilent: false), "Thank you.")
        XCTAssertEqual(LocalWhisperService.cleanTranscript("Thank you.", isNearSilent: true), "")

        // 6. Reasoning-model <think> blocks are stripped
        XCTAssertEqual(LLMRefiner.stripThinkBlocks("<think>checking spelling</think>\n使用 Python 写脚本"), "使用 Python 写脚本")

        // 7. All catalog Whisper models have pinned 64-char SHA-256 hashes
        for model in LocalWhisperModel.catalog {
            XCTAssertEqual(model.expectedSHA256.count, 64)
        }
    }

    func testCustomNonModifierHotkeyStateMachineF5() {
        let f5 = CustomHotkeyConfig(keyCode: Int64(kVK_F5), isModifier: false, label: "F5")
        var sm = FnKeyStateMachine(hotkey: .custom, customHotkey: f5)

        XCTAssertEqual(sm.handleKeyDown(keyCode: Int64(kVK_F5), isAutoRepeat: false, hasModifiers: false, timestamp: 1.0), .fnDown(suppressEvent: true))
        XCTAssertEqual(sm.handleKeyDown(keyCode: Int64(kVK_F5), isAutoRepeat: true, hasModifiers: false, timestamp: 1.3), .none(suppressEvent: true))
        XCTAssertEqual(sm.handleKeyUp(keyCode: Int64(kVK_F5), timestamp: 1.6), .fnUp(suppressEvent: true))
        XCTAssertFalse(sm.isFnDown)
    }

    func testUnitNormalizerEngineeringUnitsAndLiteralProtection() {
        XCTAssertEqual(UnitNormalizer.normalize("主频一百兆赫兹"), "主频100 MHz")
        XCTAssertEqual(UnitNormalizer.normalize("延迟十到二十毫秒"), "延迟10–20 ms")
        XCTAssertEqual(UnitNormalizer.normalize("需要两个G内存"), "需要2 GB内存")
        XCTAssertEqual(UnitNormalizer.normalize("升级到三点五版本"), "升级到3.5 版本")
        XCTAssertEqual(UnitNormalizer.normalize("准确率百分之九十九点五"), "准确率99.5%")

        // Radio 5G / 5G-A must NEVER be converted to 5 GB
        XCTAssertEqual(UnitNormalizer.normalize("测试5G基站和5G-A网络"), "测试5G基站和5G-A网络")

        // CLI commands, URLs, and quoted literals are strictly protected
        let cli = "执行 git commit -m \"一百兆赫兹\" 然后看 https://example.com/100"
        XCTAssertEqual(UnitNormalizer.normalize(cli), cli)
    }

    func testTranscriptStateManagerLocalAgreementAndSessionIsolation() {
        let mgr = TranscriptStateManager()
        mgr.startSession(42)

        // First partial has no prior hypothesis, so stablePrefix starts empty
        let s1 = mgr.acceptPartial(sessionId: 42, hypothesis: "今天下午三点")
        XCTAssertEqual(s1?.stablePrefix, "")
        XCTAssertEqual(s1?.partialTail, "今天下午三点")

        // Second partial agrees on "今天下午三点" -> promoted to stablePrefix
        let s2 = mgr.acceptPartial(sessionId: 42, hypothesis: "今天下午三点开会")
        XCTAssertEqual(s2?.stablePrefix, "今天下午三点")
        XCTAssertEqual(s2?.partialTail, "开会")

        // Stale session ID is strictly rejected
        XCTAssertNil(mgr.acceptPartial(sessionId: 41, hypothesis: "旧会话污染"))

        // Final commit seals transcript
        let fin = mgr.commitFinal(sessionId: 42, text: "今天下午三点开会。")
        XCTAssertEqual(fin?.finalText, "今天下午三点开会。")
        XCTAssertNil(mgr.acceptPartial(sessionId: 42, hypothesis: "晚到的partial"))
    }

    func testSchmittHysteresisVADPreservesQuietEnding() {
        let vad = SchmittHysteresisVAD(enterRMS: 200.0, exitRMS: 80.0, hangoverFrames: 2)
        let quietNoise = [Int16](repeating: 100, count: 320)
        let loudSpeech = [Int16](repeating: 500, count: 320)
        let softTail = [Int16](repeating: 100, count: 320)
        let silence = [Int16](repeating: 10, count: 320)

        // 100 RMS is below enterRMS(200) -> stays non-speech
        XCTAssertFalse(quietNoise.withUnsafeBufferPointer { vad.processFrame(samples16k: $0).isSpeech })
        // 500 RMS exceeds enterRMS(200) -> enters speech
        XCTAssertTrue(loudSpeech.withUnsafeBufferPointer { vad.processFrame(samples16k: $0).isSpeech })
        // 100 RMS is above exitRMS(80) -> stays speech (hysteresis preserves quiet ending!)
        XCTAssertTrue(softTail.withUnsafeBufferPointer { vad.processFrame(samples16k: $0).isSpeech })
        // Hangover absorbs 2 brief silent frames before dropping out of speech
        XCTAssertTrue(silence.withUnsafeBufferPointer { vad.processFrame(samples16k: $0).isSpeech })
        XCTAssertTrue(silence.withUnsafeBufferPointer { vad.processFrame(samples16k: $0).isSpeech })
        XCTAssertFalse(silence.withUnsafeBufferPointer { vad.processFrame(samples16k: $0).isSpeech })
    }

    func testPrivateHostValidationRejectsSpoofedDNSNamesJD4002() {
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("localhost"))
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("127.0.0.1"))
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("::1"))
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("10.0.0.5"))
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("172.16.0.1"))
        XCTAssertTrue(LANASRDiscoveryService.isPrivateOrLoopbackHost("192.168.1.50"))

        // Spoofed DNS names with 4 numeric labels or prefixes MUST be rejected
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("10.1.1.1.evil.com"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("192.168.1.1.attacker.cn"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("10.evil.com"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("evil.local"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("172.32.0.1"))
        XCTAssertFalse(LANASRDiscoveryService.isPrivateOrLoopbackHost("8.8.8.8"))
    }

    @MainActor
    func testLANNodeDefaultURLIsBlankToPreventAccidentalExfiltrationJD4004() {
        let vm = SettingsViewModel()
        XCTAssertEqual(vm.lanBaseURL, "")
    }
}
