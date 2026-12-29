import AVFoundation
import Foundation

public enum WhisperASRError: LocalizedError, Equatable {
    case microphoneNotAuthorized
    case invalidBaseURL
    case insecureBaseURL
    case missingAPIKey
    case missingModel
    case audioEngineFailed(String)
    case httpError(statusCode: Int, message: String)
    case malformedResponse
    case emptyResponse

    public var errorCode: String {
        switch self {
        case .microphoneNotAuthorized: return "ASR_MIC_DENIED"
        case .invalidBaseURL: return "ASR_URL_INVALID"
        case .insecureBaseURL: return "ASR_URL_INSECURE"
        case .missingAPIKey: return "ASR_KEY_MISSING"
        case .missingModel: return "ASR_MODEL_MISSING"
        case .audioEngineFailed: return "ASR_AUDIO_FAIL"
        case .httpError(let code, _): return "ASR_HTTP_\(code)"
        case .malformedResponse: return "ASR_MALFORMED"
        case .emptyResponse: return "ASR_EMPTY"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .microphoneNotAuthorized:
            return L10n.t("err_mic_not_auth")
        case .invalidBaseURL:
            return L10n.t("err_asr_invalid_url")
        case .insecureBaseURL:
            return L10n.t("err_asr_insecure_url")
        case .missingAPIKey:
            return L10n.t("err_asr_missing_key")
        case .missingModel:
            return L10n.t("err_asr_missing_model")
        case .audioEngineFailed(let msg):
            return String(format: L10n.t("err_audio_start_fmt"), msg)
        case .httpError(let code, let msg):
            return String(format: L10n.t("err_asr_http_fmt"), code, msg)
        case .malformedResponse:
            return L10n.t("err_malformed_response")
        case .emptyResponse:
            return L10n.t("err_asr_empty")
        }
    }
}

/// Blocks cross-origin or HTTPS-downgrade redirects on Cloud ASR uploads.
private final class StrictASRRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let originalURL = task.originalRequest?.url,
              let targetURL = request.url,
              LLMRefiner.isRedirectAllowed(from: originalURL, to: targetURL) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

/// Multilingual Cloud ASR service supporting both OpenAI-compatible `/audio/transcriptions`
/// (Groq Whisper, OpenAI gpt-4o-transcribe/whisper-1, SiliconFlow SenseVoiceSmall, local HTTP)
/// and Alibaba DashScope `qwen3-asr` (`/chat/completions` with `input_audio` Base64).
/// Uses `FastPCMAudioRecorder` for instant key-down capture with zero MainActor blocking.
public final class WhisperTranscriptionService: SpeechRecognizing, @unchecked Sendable {
    public var onPartialResult: ((UInt64, String) -> Void)?
    public var onAudioLevel: ((UInt64, Double) -> Void)?
    public var onError: ((UInt64, Error) -> Void)?

    private let settings: AppSettings
    private let session: URLSession
    private let redirectDelegate: StrictASRRedirectDelegate
    private let recorder: FastPCMAudioRecorder
    private let stateQueue = DispatchQueue(label: "com.voiceinput.whisper.state")
    private var currentSessionID: UInt64 = 0
    private var sessionLanguages: [UInt64: RecognitionLanguage] = [:]

    public init(
        settings: AppSettings = .shared,
        recorder: FastPCMAudioRecorder = FastPCMAudioRecorder(),
        session: URLSession? = nil
    ) {
        self.settings = settings
        self.recorder = recorder
        let delegate = StrictASRRedirectDelegate()
        self.redirectDelegate = delegate
        if let session = session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.waitsForConnectivity = false
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 30
            self.session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        }
    }

    public func prewarm() {
        recorder.prewarm()
    }

    public static func validatedTranscriptionURL(baseURL: String) throws -> URL {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw WhisperASRError.invalidBaseURL }

        let stripped = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        do {
            _ = try LLMRefiner.validatedEndpointURL(baseURL: stripped)
        } catch LLMRefinerError.insecureBaseURL {
            throw WhisperASRError.insecureBaseURL
        } catch {
            throw WhisperASRError.invalidBaseURL
        }

        guard var components = URLComponents(string: stripped),
              let host = components.host, !host.isEmpty else {
            throw WhisperASRError.invalidBaseURL
        }
        if LANASRDiscoveryService.isBlockedLinkLocalOrMetadataHost(host) {
            throw WhisperASRError.insecureBaseURL
        }
        if !components.path.hasSuffix("/audio/transcriptions") {
            let cleanPath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
            components.path = cleanPath + "/audio/transcriptions"
        }
        guard let url = components.url else {
            throw WhisperASRError.invalidBaseURL
        }
        return url
    }

    public func startRecording(language: RecognitionLanguage) throws -> UInt64 {
        let micGranted = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        guard micGranted else { throw WhisperASRError.microphoneNotAuthorized }

        let config = settings.asrConfiguration
        _ = try Self.validatedTranscriptionURL(baseURL: config.baseURL)
        guard !config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw WhisperASRError.missingAPIKey
        }
        guard !config.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw WhisperASRError.missingModel
        }

        let sessionID: UInt64 = stateQueue.sync {
            currentSessionID &+= 1
            if currentSessionID == 0 { currentSessionID = 1 }
            sessionLanguages[currentSessionID] = language
            return currentSessionID
        }

        recorder.start(
            sessionID: sessionID,
            provisionalLanguage: language,
            onProvisionalText: { [weak self] text in
                self?.onPartialResult?(sessionID, text)
            },
            onAudioLevel: { [weak self] level in
                self?.onAudioLevel?(sessionID, level)
            },
            onError: { [weak self] error in
                self?.onError?(sessionID, error)
            }
        )

        return sessionID
    }

    public func stopRecording(sessionID: UInt64) async -> SpeechRecognitionOutcome {
        let rawSamples = await recorder.stop(sessionID: sessionID)
        let trimmedSamples = FastPCMAudioRecorder.trimSilence(samples: rawSamples)
        guard trimmedSamples.count >= Int(FastPCMAudioRecorder.targetSampleRate * 0.12) else {
            return SpeechRecognitionOutcome(text: "", isFinal: true, timedOut: false)
        }
        let samples = FastPCMAudioRecorder.enhanceSpeechForASR(samples: trimmedSamples)

        var filteredSamples = samples
        let voiceProfile = PersonalVoiceProfileStore.shared
        if voiceProfile.voiceprintFilterEnabled, let refPrint = voiceProfile.enrolledVoiceprint {
            let clauses = FastPCMAudioRecorder.splitByPauses(samples: samples)
            if clauses.count > 1 {
                let kept = SpeakerVoiceprintFilter.filterClauses(clauses, referenceVoiceprint: refPrint)
                filteredSamples = kept.flatMap { $0 }
            }
        }

        let wavData = FastPCMAudioRecorder.encodeWAV(
            samples: filteredSamples,
            sampleRate: Int(FastPCMAudioRecorder.targetSampleRate)
        )
        let config = settings.asrConfiguration
        let langCode = stateQueue.sync {
            sessionLanguages.removeValue(forKey: sessionID)?.whisperLanguageCode
        }

        do {
            let text = try await transcribeWAV(wavData: wavData, configuration: config, languageCode: langCode)
            if !text.isEmpty && voiceProfile.voiceprintFilterEnabled {
                let enrollSamples = filteredSamples
                DispatchQueue.global(qos: .utility).async {
                    PersonalVoiceProfileStore.shared.enrollVoiceprint(from: enrollSamples)
                }
            }
            return SpeechRecognitionOutcome(text: text, isFinal: true, timedOut: false)
        } catch {
            let code = (error as? WhisperASRError)?.errorCode ?? "ASR_UNKNOWN"
            AppLogger.recordError(code: code, summary: error.localizedDescription)
            DispatchQueue.main.async { [weak self] in
                self?.onError?(sessionID, error)
            }
            return SpeechRecognitionOutcome(text: "", isFinal: false, timedOut: false)
        }
    }

    public func cancelRecording(sessionID: UInt64? = nil) {
        stateQueue.sync {
            if let expected = sessionID {
                sessionLanguages.removeValue(forKey: expected)
                if currentSessionID != expected { return }
            } else {
                sessionLanguages.removeAll()
            }
            currentSessionID &+= 1
            if currentSessionID == 0 { currentSessionID = 1 }
        }
        recorder.cancel(sessionID: sessionID)
    }

    public func testConnection(configuration: ASRConfiguration) async throws -> String {
        // Send a 1.0s low-amplitude tone WAV so strict cloud ASR providers don't reject tiny silent clips
        let toneSamples: [Int16] = (0..<16_000).map { i in
            Int16(sin(2.0 * Double.pi * 440.0 * Double(i) / 16_000.0) * 320.0)
        }
        let testWAV = Self.encodeWAV(samples: toneSamples, sampleRate: 16_000)
        do {
            let text = try await transcribeWAV(wavData: testWAV, configuration: configuration, languageCode: nil)
            return text.isEmpty ? L10n.t("status_endpoint_ok") : text
        } catch WhisperASRError.emptyResponse {
            return L10n.t("status_endpoint_auth_ok")
        }
    }

    private func sendWithRetry(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var attempt = 0
        while true {
            let (data, response) = try await session.data(for: request, delegate: redirectDelegate)
            guard let http = response as? HTTPURLResponse else {
                throw WhisperASRError.emptyResponse
            }
            if (200...299).contains(http.statusCode) {
                return (data, http)
            }
            let isRetryable = http.statusCode == 429 || http.statusCode == 502 || http.statusCode == 503 || http.statusCode == 504
            if isRetryable && attempt < 1 {
                attempt += 1
                let retryAfterHeader = http.value(forHTTPHeaderField: "Retry-After")
                let parsedDelay = retryAfterHeader.flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                let delaySeconds = min(5.0, max(0.5, parsedDelay ?? 1.2))
                try await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
                continue
            }
            let rawMsg = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw WhisperASRError.httpError(
                statusCode: http.statusCode,
                message: AppLogger.sanitizeForLog(rawMsg, maxLength: 160)
            )
        }
    }

    public func transcribeWAV(
        wavData: Data,
        configuration: ASRConfiguration,
        languageCode: String? = nil
    ) async throws -> String {
        let apiKey = configuration.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = configuration.model.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !apiKey.isEmpty else { throw WhisperASRError.missingAPIKey }
        guard !model.isEmpty else { throw WhisperASRError.missingModel }

        let audioSeconds = Double(max(0, wavData.count - 44)) / 32_000.0
        let requestTimeout = max(25.0, min(120.0, 20.0 + audioSeconds * 1.5))

        // Alibaba DashScope Qwen3-ASR uses OpenAI-compatible `/chat/completions` with `input_audio`
        if ASRProviderPreset.detect(from: configuration.baseURL) == .dashScope &&
            model.lowercased().hasPrefix("qwen") {
            return try await transcribeViaDashScopeChatAudio(
                wavData: wavData,
                baseURL: configuration.baseURL,
                apiKey: apiKey,
                model: model,
                languageCode: languageCode,
                timeoutInterval: requestTimeout
            )
        }

        let url = try Self.validatedTranscriptionURL(baseURL: configuration.baseURL)
        let boundary = "VoiceInput-\(UUID().uuidString)"
        let body = Self.buildMultipartBody(
            wavData: wavData,
            model: model,
            boundary: boundary,
            languageCode: languageCode
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = requestTimeout
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let (data, _) = try await sendWithRetry(request)

        let decoded: TranscriptionResponse
        do {
            decoded = try JSONDecoder().decode(TranscriptionResponse.self, from: data)
        } catch {
            throw WhisperASRError.malformedResponse
        }
        let text = decoded.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw WhisperASRError.emptyResponse
        }
        return text
    }

    private func transcribeViaDashScopeChatAudio(
        wavData: Data,
        baseURL: String,
        apiKey: String,
        model: String,
        languageCode: String? = nil,
        timeoutInterval: TimeInterval = 30.0
    ) async throws -> String {
        let url: URL
        do {
            url = try LLMRefiner.validatedEndpointURL(baseURL: baseURL)
        } catch LLMRefinerError.insecureBaseURL {
            throw WhisperASRError.insecureBaseURL
        } catch {
            throw WhisperASRError.invalidBaseURL
        }

        // DashScope Qwen3-ASR on `/compatible-mode/v1/chat/completions` requires full data URI prefix
        let audioDataURI = "data:audio/wav;base64," + wavData.base64EncodedString()
        var payload: [String: Any] = [
            "model": model,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "input_audio",
                            "input_audio": [
                                "data": audioDataURI,
                                "format": "wav"
                            ]
                        ]
                    ]
                ]
            ]
        ]
        if let lang = languageCode, !lang.isEmpty {
            payload["extra_body"] = ["asr_options": ["language": lang]]
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeoutInterval
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes])

        let (data, _) = try await sendWithRetry(request)

        let decoded: DashScopeChatAudioResponse
        do {
            decoded = try JSONDecoder().decode(DashScopeChatAudioResponse.self, from: data)
        } catch {
            throw WhisperASRError.malformedResponse
        }
        let text = decoded.choices.first?.message.content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else {
            throw WhisperASRError.emptyResponse
        }
        return text
    }

    /// Encodes mono 16-bit PCM samples into a standard RIFF WAVE file.
    public static func encodeWAV(samples: [Int16], sampleRate: Int = 16_000) -> Data {
        FastPCMAudioRecorder.encodeWAV(samples: samples, sampleRate: sampleRate)
    }

    public static func buildMultipartBody(
        wavData: Data,
        model: String,
        boundary: String,
        languageCode: String? = nil,
        prompt: String? = nil
    ) -> Data {
        var form = MultipartFormData(boundary: boundary)
        form.addField(name: "model", value: model)
        form.addField(name: "response_format", value: "json")
        if let lang = languageCode, !lang.isEmpty {
            form.addField(name: "language", value: lang)
        }
        if let prompt = prompt, !prompt.isEmpty {
            form.addField(name: "prompt", value: prompt)
        }
        form.addFile(name: "file", filename: "audio.wav", mimeType: "audio/wav", fileData: wavData)
        return form.finalize()
    }
}

private struct TranscriptionResponse: Decodable {
    let text: String
}

private struct DashScopeChatAudioResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String?
        }
        let message: Message
    }
    let choices: [Choice]
}
