import AppKit
import Carbon
import Foundation
import Security
import XCTest
@testable import VoiceInputCore

// MARK: - Shared Test Doubles

final class InMemorySecretStore: SecretStoring, @unchecked Sendable {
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

final class MockSecItemClient: SecItemClient, @unchecked Sendable {
    private let lock = NSLock()
    var items: [String: (data: Data, accessible: String?)] = [:]
    var nextCopyStatus: OSStatus?
    var nextUpdateStatus: OSStatus?
    var nextAddStatus: OSStatus?
    var nextDeleteStatus: OSStatus?
    private(set) var lastAddedAttributes: [String: Any] = [:]

    func copyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        if let s = nextCopyStatus { return s }
        let dict = query as? [String: Any] ?? [:]
        guard let account = dict[kSecAttrAccount as String] as? String,
              let entry = items[account] else {
            return errSecItemNotFound
        }
        result?.pointee = entry.data as CFData
        return errSecSuccess
    }

    func update(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        if let s = nextUpdateStatus { return s }
        let dict = query as? [String: Any] ?? [:]
        let upd = attributesToUpdate as? [String: Any] ?? [:]
        guard let account = dict[kSecAttrAccount as String] as? String,
              items[account] != nil,
              let data = upd[kSecValueData as String] as? Data else {
            return errSecItemNotFound
        }
        items[account] = (data, upd[kSecAttrAccessible as String] as? String ?? items[account]?.accessible)
        return errSecSuccess
    }

    func add(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        if let s = nextAddStatus { return s }
        let dict = attributes as? [String: Any] ?? [:]
        lastAddedAttributes = dict
        guard let account = dict[kSecAttrAccount as String] as? String,
              let data = dict[kSecValueData as String] as? Data else {
            return errSecParam
        }
        if items[account] != nil { return errSecDuplicateItem }
        items[account] = (data, dict[kSecAttrAccessible as String] as? String)
        return errSecSuccess
    }

    func delete(_ query: CFDictionary) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        if let s = nextDeleteStatus { return s }
        let dict = query as? [String: Any] ?? [:]
        guard let account = dict[kSecAttrAccount as String] as? String else {
            return errSecParam
        }
        if items.removeValue(forKey: account) == nil {
            return errSecItemNotFound
        }
        return errSecSuccess
    }
}

final class MockSpeechRecognizer: SpeechRecognizing {
    var onPartialResult: ((UInt64, String) -> Void)?
    var onAudioLevel: ((UInt64, Double) -> Void)?
    var onError: ((UInt64, Error) -> Void)?

    private var nextSessionID: UInt64 = 0
    var startError: Error?
    var stopOutcomesBySession: [UInt64: SpeechRecognitionOutcome] = [:]
    var stopDelayNanoseconds: UInt64 = 0
    var onStopStarted: (() -> Void)?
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
        onStopStarted?()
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
final class MockTextInjector: TextInjecting {
    private(set) var injectedTexts: [String] = []
    private(set) var enterFlags: [Bool] = []
    var outcomeToReturn: TextInjectionOutcome = .injected(clipboardPreserved: true)
    var prePostDelayNanoseconds: UInt64 = 0
    var onInjectStarted: (() -> Void)?

    func inject(
        _ text: String,
        pressEnterAfterPaste: Bool,
        validateFocus: @escaping @MainActor () -> Bool
    ) async -> TextInjectionOutcome {
        onInjectStarted?()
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
        enterFlags.append(pressEnterAfterPaste)
        return outcomeToReturn
    }
}

final class MockLLMRefiner: LLMRefining, @unchecked Sendable {
    var result: Result<String, Error> = .success("refined text")
    var delayNanoseconds: UInt64 = 0
    var onRefineStarted: (() -> Void)?
    private(set) var refineCallCount = 0
    private(set) var commandCallCount = 0

    func refine(text: String, configuration: LLMConfiguration) async throws -> String {
        refineCallCount += 1
        onRefineStarted?()
        if delayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: delayNanoseconds)
        }
        return try result.get()
    }

    func executeVoiceCommand(instruction: String, selectedText: String, configuration: LLMConfiguration) async throws -> String {
        commandCallCount += 1
        if delayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: delayNanoseconds)
        }
        return try result.get()
    }

    func testConnection(configuration: LLMConfiguration) async throws -> String {
        try result.get()
    }
}

@MainActor
final class MockFocusTracker: FocusTracking {
    var onFrontmostAppChanged: ((pid_t?) -> Void)?
    var currentPID: pid_t? = 1001
    var selectedTextValue: String? = nil
    var secureContextActive: Bool = false

    func simulateAppSwitch(to pid: pid_t?) {
        currentPID = pid
        onFrontmostAppChanged?(pid)
    }

    func currentFrontmostAppPID() -> pid_t? {
        currentPID
    }

    func readSelectedText() -> String? {
        selectedTextValue
    }

    func isSecureOrBlockedInputContext() -> Bool {
        secureContextActive
    }
}

@MainActor
final class MockHUD: HUDPresenting {
    private(set) var shownPlaceholders: [String] = []
    private(set) var transcripts: [String] = []
    private(set) var audioLevels: [Double] = []
    private(set) var refiningShownCount = 0
    private(set) var successes: [String] = []
    private(set) var notices: [String] = []
    private(set) var noticeStyles: [HUDNoticeStyle] = []
    private(set) var hideCount = 0

    func showRecording(placeholder: String) { shownPlaceholders.append(placeholder) }
    func updateAudioLevel(_ normalizedRMS: Double) { audioLevels.append(normalizedRMS) }
    func updateTranscript(_ text: String) { transcripts.append(text) }
    func showRefining() { refiningShownCount += 1 }
    func showTemporarySuccess(_ message: String) { successes.append(message) }
    func showTemporaryNotice(_ message: String) {
        notices.append(message)
        noticeStyles.append(.warning)
    }
    func showTemporaryNotice(_ message: String, style: HUDNoticeStyle) {
        notices.append(message)
        noticeStyles.append(style)
    }
    func hide(completion: (() -> Void)?) {
        hideCount += 1
        completion?()
    }
}

final class MockURLProtocol: URLProtocol {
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

/// Reads request body from either `httpBody` or `httpBodyStream` (I4-ENG-P2-05).
func readHTTPBody(from request: URLRequest) -> Data {
    if let body = request.httpBody, !body.isEmpty {
        return body
    }
    guard let stream = request.httpBodyStream else { return Data() }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buf = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let count = stream.read(&buf, maxLength: buf.count)
        if count > 0 {
            data.append(buf, count: count)
        } else {
            break
        }
    }
    return data
}
