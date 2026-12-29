import Foundation

/// Routes speech recognition dynamically to built-in Apple Speech (streaming),
/// Local Offline Whisper (`whisper.cpp` Metal-accelerated), or Cloud Multilingual ASR
/// based on `AppSettings.asrEngine`.
public final class CompositeSpeechRecognizer: SpeechRecognizing, @unchecked Sendable {
    public var onPartialResult: ((UInt64, String) -> Void)? {
        didSet { bindInnerCallbacks() }
    }
    public var onAudioLevel: ((UInt64, Double) -> Void)? {
        didSet { bindInnerCallbacks() }
    }
    public var onError: ((UInt64, Error) -> Void)? {
        didSet { bindInnerCallbacks() }
    }
    /// Invoked when the requested ASR engine is unavailable and falls back to another engine.
    public var onEngineFallback: ((_ requested: ASREngine, _ actual: ASREngine) -> Void)?

    private let settings: AppSettings
    private let appleSpeech: SpeechRecognizerService
    private let localWhisper: LocalWhisperService
    private let localQwen3: LocalQwen3ASRService
    private let whisperASR: WhisperTranscriptionService

    private let lock = NSLock()
    private var nextGlobalSessionID: UInt64 = 0
    private var activeSessions: [UInt64: (engine: ASREngine, nativeID: UInt64)] = [:]

    public init(
        settings: AppSettings = .shared,
        appleSpeech: SpeechRecognizerService = SpeechRecognizerService(),
        localWhisper: LocalWhisperService? = nil,
        localQwen3: LocalQwen3ASRService? = nil,
        whisperASR: WhisperTranscriptionService? = nil
    ) {
        self.settings = settings
        self.appleSpeech = appleSpeech
        let sharedRecorder = FastPCMAudioRecorder()
        self.localWhisper = localWhisper ?? LocalWhisperService(settings: settings, recorder: sharedRecorder)
        self.localQwen3 = localQwen3 ?? LocalQwen3ASRService(settings: settings, recorder: sharedRecorder)
        self.whisperASR = whisperASR ?? WhisperTranscriptionService(settings: settings, recorder: sharedRecorder)
        bindInnerCallbacks()
    }

    public var resolvedActiveEngine: ASREngine {
        resolvedEngine(notifyFallback: false)
    }

    public func prewarm(language: RecognitionLanguage) {
        switch resolvedEngine(notifyFallback: false) {
        case .appleSpeech:
            appleSpeech.prewarm(language: language)
            localWhisper.shutdownServer()
            localQwen3.shutdownDaemon()
        case .localWhisper:
            localWhisper.prewarm()
            localQwen3.shutdownDaemon()
        case .localQwen3:
            localQwen3.prewarm()
            localWhisper.shutdownServer()
        case .whisperAPI:
            whisperASR.prewarm()
            localWhisper.shutdownServer()
            localQwen3.shutdownDaemon()
        }
    }

    public func shutdown() {
        localWhisper.shutdownServer()
        localQwen3.shutdownDaemon()
    }

    private func resolvedEngine(notifyFallback: Bool) -> ASREngine {
        let requested = settings.asrEngine
        let actual: ASREngine
        switch requested {
        case .localWhisper:
            actual = settings.isLocalWhisperReady ? .localWhisper : .appleSpeech
        case .localQwen3:
            // Kick off background daemon warm-up if installed; seamlessly fall back to Local Whisper
            // or Apple Speech while the 400 MB Qwen3 weights finish downloading/loading so dictation NEVER fails!
            if LocalQwen3ASRService.isRuntimeInstalled {
                if localQwen3.isDaemonReady {
                    actual = .localQwen3
                } else {
                    localQwen3.prewarm()
                    actual = settings.isLocalWhisperReady ? .localWhisper : .appleSpeech
                }
            } else {
                actual = settings.isLocalWhisperReady ? .localWhisper : .appleSpeech
            }
        case .whisperAPI:
            actual = settings.isWhisperASRConfigured ? .whisperAPI : .appleSpeech
        case .appleSpeech:
            actual = .appleSpeech
        }

        if notifyFallback && actual != requested {
            AppLogger.asr.info("ASR engine fallback: requested=\(requested.rawValue, privacy: .public), actual=\(actual.rawValue, privacy: .public)")
            let callback = onEngineFallback
            DispatchQueue.main.async {
                callback?(requested, actual)
            }
        }
        return actual
    }

    private func globalSessionID(for engine: ASREngine, nativeID: UInt64) -> UInt64? {
        lock.lock()
        defer { lock.unlock() }
        return activeSessions.first(where: { $0.value.engine == engine && $0.value.nativeID == nativeID })?.key
    }

    private func bindInnerCallbacks() {
        func bind(_ service: SpeechRecognizing, engine: ASREngine) {
            service.onPartialResult = { [weak self] nativeID, text in
                guard let self = self, let gid = self.globalSessionID(for: engine, nativeID: nativeID) else { return }
                self.onPartialResult?(gid, text)
            }
            service.onAudioLevel = { [weak self] nativeID, level in
                guard let self = self, let gid = self.globalSessionID(for: engine, nativeID: nativeID) else { return }
                self.onAudioLevel?(gid, level)
            }
            service.onError = { [weak self] nativeID, error in
                guard let self = self, let gid = self.globalSessionID(for: engine, nativeID: nativeID) else { return }
                self.onError?(gid, error)
            }
        }

        bind(appleSpeech, engine: .appleSpeech)
        bind(localWhisper, engine: .localWhisper)
        bind(localQwen3, engine: .localQwen3)
        bind(whisperASR, engine: .whisperAPI)
    }

    public func startRecording(language: RecognitionLanguage) throws -> UInt64 {
        let engine = resolvedEngine(notifyFallback: true)
        let nativeID: UInt64
        switch engine {
        case .appleSpeech:
            nativeID = try appleSpeech.startRecording(language: language)
        case .localWhisper:
            nativeID = try localWhisper.startRecording(language: language)
        case .localQwen3:
            nativeID = try localQwen3.startRecording(language: language)
        case .whisperAPI:
            nativeID = try whisperASR.startRecording(language: language)
        }

        lock.lock()
        nextGlobalSessionID &+= 1
        if nextGlobalSessionID == 0 { nextGlobalSessionID = 1 }
        let globalID = nextGlobalSessionID
        activeSessions[globalID] = (engine, nativeID)
        lock.unlock()
        return globalID
    }

    public func stopRecording(sessionID: UInt64) async -> SpeechRecognitionOutcome {
        // Keep activeSessions[sessionID] mapped for the entire duration of stopRecording so
        // async error/partial callbacks emitted during transcription can still resolve globalSessionID!
        let entry: (engine: ASREngine, nativeID: UInt64)? = {
            lock.lock()
            defer { lock.unlock() }
            return activeSessions[sessionID]
        }()
        guard let entry = entry else {
            return SpeechRecognitionOutcome(text: "", isFinal: false, timedOut: false)
        }

        defer {
            // Drain main queue before removing mapping so any main-dispatched onError emitted
            // inside stopRecording runs before the session ID is retired.
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.lock.lock()
                self.activeSessions.removeValue(forKey: sessionID)
                self.lock.unlock()
            }
        }

        switch entry.engine {
        case .appleSpeech:
            return await appleSpeech.stopRecording(sessionID: entry.nativeID)
        case .localWhisper:
            return await localWhisper.stopRecording(sessionID: entry.nativeID)
        case .localQwen3:
            return await localQwen3.stopRecording(sessionID: entry.nativeID)
        case .whisperAPI:
            return await whisperASR.stopRecording(sessionID: entry.nativeID)
        }
    }

    public func cancelRecording(sessionID: UInt64?) {
        if let sessionID = sessionID {
            let entry: (engine: ASREngine, nativeID: UInt64)? = {
                lock.lock()
                defer { lock.unlock() }
                return activeSessions.removeValue(forKey: sessionID)
            }()
            if let entry = entry {
                switch entry.engine {
                case .appleSpeech:
                    appleSpeech.cancelRecording(sessionID: entry.nativeID)
                case .localWhisper:
                    localWhisper.cancelRecording(sessionID: entry.nativeID)
                case .localQwen3:
                    localQwen3.cancelRecording(sessionID: entry.nativeID)
                case .whisperAPI:
                    whisperASR.cancelRecording(sessionID: entry.nativeID)
                }
            }
        } else {
            lock.lock()
            activeSessions.removeAll()
            lock.unlock()
            appleSpeech.cancelRecording(sessionID: nil)
            localWhisper.cancelRecording(sessionID: nil)
            localQwen3.cancelRecording(sessionID: nil)
            whisperASR.cancelRecording(sessionID: nil)
        }
    }
}
